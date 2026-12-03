param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Check', 'Plan', 'Apply', 'Rollout', 'Verify')]
    [string]$Stage,

    [ValidateSet('v1', 'v2')]
    [string]$ExpectedVersion,

    [int]$TimeoutSeconds = 900
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$region = 'us-east-1'
$groupName = 'lab-red-aula-u2-asg'
$planFile = Join-Path $repo 'u2-pipeline.tfplan'

function Run-Native {
    param(
        [string]$Name,
        [string[]]$Arguments
    )

    $result = & $Name @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "$Name fallo: $($result -join ' ')"
    }

    return ($result -join "`n")
}

function Check-AwsSession {
    $null = Run-Native 'aws' @(
        'sts', 'get-caller-identity',
        '--region', $region,
        '--output', 'json',
        '--no-cli-pager'
    )
}

function Get-Group {
    $json = Run-Native 'aws' @(
        'autoscaling', 'describe-auto-scaling-groups',
        '--region', $region,
        '--auto-scaling-group-names', $groupName,
        '--output', 'json',
        '--no-cli-pager'
    )

    $group = ($json | ConvertFrom-Json).AutoScalingGroups[0]
    if ($null -eq $group) {
        throw "No se encontro el ASG $groupName."
    }
    if (@($group.TargetGroupARNs).Count -ne 1) {
        throw 'Se esperaba exactamente un Target Group en el ASG.'
    }

    return $group
}

function Get-HealthyTargetIds {
    param([string]$TargetGroupArn)

    $json = Run-Native 'aws' @(
        'elbv2', 'describe-target-health',
        '--region', $region,
        '--target-group-arn', $TargetGroupArn,
        '--output', 'json',
        '--no-cli-pager'
    )

    return @(
        ($json | ConvertFrom-Json).TargetHealthDescriptions |
            Where-Object { $_.TargetHealth.State -eq 'healthy' } |
            ForEach-Object { $_.Target.Id }
    )
}

function Wait-Ready {
    param(
        [int]$Count,
        [string]$AbsentId = '',
        [switch]$CurrentOnly,
        [switch]$ExactMembers
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

    do {
        $group = Get-Group
        $members = @($group.Instances)
        $ready = @(
            $members | Where-Object {
                $_.LifecycleState -eq 'InService' -and
                $_.HealthStatus -eq 'Healthy'
            }
        )
        $targets = @(
            Get-HealthyTargetIds $group.TargetGroupARNs[0]
        )

        Write-Host "ASG=$($ready.Count) targets=$($targets.Count) template=$($group.LaunchTemplate.Version) members=$($members.Count)"

        if ($ready.Count -lt 2 -or $targets.Count -lt 2) {
            throw 'La capacidad saludable bajo de 2. Detenga la maniobra y revise los monitores.'
        }

        $matchingTargets = @(
            $ready | Where-Object {
                $targets -contains $_.InstanceId
            }
        ).Count -eq $Count

        $oldAbsent = (
            $AbsentId -eq '' -or
            @($members | Where-Object { $_.InstanceId -eq $AbsentId }).Count -eq 0
        )

        $versionsMatch = (
            -not $CurrentOnly -or
            @(
                $ready | Where-Object {
                    $_.LaunchTemplate.Version -ne $group.LaunchTemplate.Version
                }
            ).Count -eq 0
        )

        $membersMatch = (
            -not $ExactMembers -or
            $members.Count -eq $Count
        )

        if (
            $ready.Count -eq $Count -and
            $targets.Count -eq $Count -and
            $matchingTargets -and
            $oldAbsent -and
            $versionsMatch -and
            $membersMatch
        ) {
            return $group
        }

        Start-Sleep -Seconds 10
    }
    while ((Get-Date) -lt $deadline)

    throw "No se alcanzo el estado esperado en $TimeoutSeconds segundos."
}

function Verify-Portal {
    param([string]$Version)

    $url = (
        Run-Native 'terraform' @('output', '-raw', 'portal_url')
    ).TrimEnd('/')

    $response = Invoke-RestMethod `
        -Uri "$url/api/check" `
        -TimeoutSec 5 `
        -ErrorAction Stop

    if (
        $response.version -ne $Version -or
        $response.functional_check -ne 'ok'
    ) {
        throw "Portal inesperado: version=$($response.version), check=$($response.functional_check)."
    }

    Write-Host "Portal HTTP 200; version=$($response.version); instance=$($response.instance_id); check=ok"
}

if (
    $Stage -in @('Rollout', 'Verify') -and
    -not $ExpectedVersion
) {
    throw 'Indique -ExpectedVersion v1 o v2.'
}

Push-Location $repo

try {
    if ($Stage -eq 'Check') {
        Write-Host (Run-Native 'terraform' @(
            'fmt', '-check', '-recursive'
        ))
        Write-Host (Run-Native 'terraform' @(
            'validate', '-no-color'
        ))
        Write-Host 'Check completado.'
    }

    elseif ($Stage -eq 'Plan') {
        Check-AwsSession

        Write-Host (Run-Native 'terraform' @(
            'fmt', '-check', '-recursive'
        ))
        Write-Host (Run-Native 'terraform' @(
            'init', '-input=false', '-no-color'
        ))
        Write-Host (Run-Native 'terraform' @(
            'validate', '-no-color'
        ))
        Write-Host (Run-Native 'terraform' @(
            'plan', '-input=false', '-no-color',
            "-out=$planFile"
        ))

        Write-Host "Plan guardado: $planFile"
    }

    elseif ($Stage -eq 'Apply') {
        Check-AwsSession

        if (-not (Test-Path -LiteralPath $planFile)) {
            throw 'No existe el plan guardado. Ejecute primero -Stage Plan.'
        }

        Write-Host (Run-Native 'terraform' @(
            'show', '-no-color', $planFile
        ))

        $approval = Read-Host 'Revise el plan. Escriba APLICAR para ejecutar exactamente ese plan'
        if ($approval -cne 'APLICAR') {
            Write-Host 'Aplicacion cancelada.'
        }
        else {
            Write-Host (Run-Native 'terraform' @(
                'apply', '-input=false', '-no-color', $planFile
            ))
            Write-Host 'Apply completado.'
        }
    }

    elseif ($Stage -eq 'Rollout') {
        Check-AwsSession

        $group = Get-Group
        if (
            $group.MinSize -ne 2 -or
            $group.MaxSize -lt 3 -or
            $group.DesiredCapacity -ne 2
        ) {
            throw 'El ASG debe comenzar con minimo 2, deseado 2 y maximo al menos 3.'
        }

        $group = Wait-Ready -Count 2 -ExactMembers

        $oldIds = @(
            $group.Instances |
                Where-Object {
                    $_.LaunchTemplate.Version -ne
                    $group.LaunchTemplate.Version
                } |
                ForEach-Object { $_.InstanceId }
        )

        if ($oldIds.Count -gt 0) {
            $approval = Read-Host "Se reemplazaran $($oldIds.Count) instancias una por una. Escriba REEMPLAZAR"
            if ($approval -cne 'REEMPLAZAR') {
                throw 'Reemplazo cancelado.'
            }

            $null = Run-Native 'aws' @(
                'autoscaling', 'update-auto-scaling-group',
                '--region', $region,
                '--auto-scaling-group-name', $groupName,
                '--desired-capacity', '3'
            )

            $group = Wait-Ready -Count 3

            $newInstances = @(
                $group.Instances | Where-Object {
                    $_.LaunchTemplate.Version -eq
                    $group.LaunchTemplate.Version -and
                    $_.LifecycleState -eq 'InService'
                }
            )
            if ($newInstances.Count -eq 0) {
                throw 'No aparecio una instancia con la plantilla nueva.'
            }

            foreach ($id in $oldIds) {
                Write-Host "Retirando instancia anterior $id"

                $null = Run-Native 'aws' @(
                    'autoscaling',
                    'terminate-instance-in-auto-scaling-group',
                    '--region', $region,
                    '--instance-id', $id,
                    '--no-should-decrement-desired-capacity',
                    '--no-cli-pager'
                )

                $group = Wait-Ready -Count 3 -AbsentId $id
            }

            $group = Wait-Ready `
                -Count 3 `
                -CurrentOnly `
                -ExactMembers

            $null = Run-Native 'aws' @(
                'autoscaling', 'update-auto-scaling-group',
                '--region', $region,
                '--auto-scaling-group-name', $groupName,
                '--desired-capacity', '2'
            )

            $group = Wait-Ready `
                -Count 2 `
                -CurrentOnly `
                -ExactMembers
        }
        else {
            Write-Host 'Las dos instancias ya usan la plantilla actual.'
        }

        Verify-Portal $ExpectedVersion
        Write-Host 'Rollout terminado. Mantenga ambos monitores al menos 120 segundos mas.'
    }

    elseif ($Stage -eq 'Verify') {
        Check-AwsSession

        $group = Get-Group
        if ($group.DesiredCapacity -ne 2) {
            throw "Capacidad deseada=$($group.DesiredCapacity); se esperaban 2."
        }

        $group = Wait-Ready `
            -Count 2 `
            -CurrentOnly `
            -ExactMembers

        $zones = @(
            $group.Instances |
                Select-Object -ExpandProperty AvailabilityZone -Unique
        )
        if ($zones.Count -ne 2) {
            throw 'Las dos instancias no estan en zonas distintas.'
        }

        Verify-Portal $ExpectedVersion

        Write-Host (Run-Native 'terraform' @(
            'plan', '-input=false', '-no-color',
            '-detailed-exitcode'
        ))

        Write-Host 'Verify completado: revise que el plan indique No changes.'
    }
}
finally {
    Pop-Location
}