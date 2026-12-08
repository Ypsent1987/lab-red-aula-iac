# Pipeline Red Aula U3 para PowerShell en VS Code.
# Uso: .\scripts\pipeline-u3.ps1 check|plan|apply|verify|destroy
# Tras una falla: .\scripts\pipeline-u3.ps1 verify -FailedInstanceId i-...

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('check', 'plan', 'apply', 'verify', 'destroy')]
    [string]$Stage,
    [ValidatePattern('^i-[0-9a-f]+$')]
    [string]$FailedInstanceId
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''
$root = Split-Path -Parent $PSScriptRoot
$region = 'us-east-1'
$asg = 'lab-red-aula-u3-asg'
$planFile = Join-Path $root 'u3-pipeline.tfplan'

Set-Location $root

function Assert-Exit([string]$Action) {
    if ($LASTEXITCODE -ne 0) {
        throw "Fallo $Action (codigo $LASTEXITCODE)."
    }
}

function Require-Command([string]$Name) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Falta $Name en esta terminal."
    }
}

function Aws-Text([string[]]$Arguments) {
    $result = & aws @Arguments
    Assert-Exit 'la consulta de AWS'
    return (($result -join ' ').Trim())
}

function Count-Ids([string]$Text) {
    if (-not $Text -or $Text -eq 'None') { return 0 }
    return @($Text -split '\s+' | Where-Object { $_ }).Count
}

function Ensure-HttpCidrs {
    if (-not $env:TF_VAR_allowed_http_cidr) {
        try {
            $publicIp = (Invoke-RestMethod -Uri 'https://checkip.amazonaws.com' -TimeoutSec 10).Trim()
        }
        catch {
            throw 'No se pudo obtener la IPv4 publica de esta terminal para el acceso HTTP al ALB.'
        }
        $address = $null
        if ($publicIp -notmatch '^(?:[0-9]{1,3}\.){3}[0-9]{1,3}$' -or
            -not [System.Net.IPAddress]::TryParse($publicIp, [ref]$address) -or
            $address.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
            throw "La respuesta de checkip.amazonaws.com no es una IPv4: $publicIp"
        }
        $env:TF_VAR_allowed_http_cidr = "$publicIp/32"
    }
    if (-not $env:TF_VAR_observer_http_cidr) {
        $env:TF_VAR_observer_http_cidr = $env:TF_VAR_allowed_http_cidr
    }
    if ($env:TF_VAR_allowed_http_cidr -eq '0.0.0.0/0' -or
        $env:TF_VAR_observer_http_cidr -eq '0.0.0.0/0') {
        throw 'No se permite abrir el portal a todo Internet.'
    }
    Write-Host "Acceso HTTP al ALB: $env:TF_VAR_allowed_http_cidr; observador: $env:TF_VAR_observer_http_cidr"
}

function Preflight {
    Require-Command 'aws'
    Require-Command 'terraform'

    $account = Aws-Text @(
        'sts', 'get-caller-identity',
        '--query', 'Account',
        '--output', 'text'
    )
    Write-Host "Cuenta AWS: $account"

    Ensure-HttpCidrs

    foreach ($az in @('us-east-1a', 'us-east-1b')) {
        $offered = Aws-Text @(
            'ec2', 'describe-instance-type-offerings',
            '--region', $region,
            '--location-type', 'availability-zone',
            '--filters', 'Name=instance-type,Values=m7i-flex.large',
                         "Name=location,Values=$az",
            '--query', 'length(InstanceTypeOfferings)',
            '--output', 'text'
        )
        if ($offered -ne '1') {
            throw "m7i-flex.large no aparece disponible en $az."
        }
    }

    foreach ($r in @('us-east-1', 'us-west-2')) {
        $count = Aws-Text @(
            'ec2', 'describe-instances',
            '--region', $r,
            '--filters', 'Name=instance-state-name,Values=pending,running,stopping,stopped',
            '--query', 'length(Reservations[].Instances[])',
            '--output', 'text'
        )
        Write-Host "EC2 no terminadas en ${r}: $count"
    }

    Write-Host 'Revise presupuesto, cuota de vCPU y tiempo restante del Learner Lab.'
}

function Check {
    Require-Command 'terraform'

    terraform fmt -check -recursive
    Assert-Exit 'terraform fmt'

    terraform init -backend=false -input=false
    Assert-Exit 'terraform init'

    terraform validate
    Assert-Exit 'terraform validate'

    Write-Host 'Comprobacion de Terraform correcta.'
}

function Plan {
    Preflight

    terraform init -input=false
    Assert-Exit 'terraform init'

    terraform fmt -check -recursive
    Assert-Exit 'terraform fmt'

    terraform validate
    Assert-Exit 'terraform validate'

    if (Test-Path -LiteralPath $planFile) {
        Remove-Item -LiteralPath $planFile -Force
        Write-Host 'Plan anterior descartado.'
    }

    terraform plan -input=false "-out=$planFile"
    Assert-Exit 'terraform plan'

    terraform show -no-color $planFile
    Assert-Exit 'terraform show'

    Write-Host "Plan guardado en: $planFile"
}

function Apply-Plan {
    Preflight

    if (-not (Test-Path -LiteralPath $planFile)) {
        throw 'Primero ejecute la etapa plan.'
    }

    terraform show -no-color $planFile
    Assert-Exit 'terraform show'

    $answer = Read-Host 'Revise el plan. Escriba APLICAR para continuar'
    if ($answer -cne 'APLICAR') {
        throw 'Aplicacion cancelada.'
    }

    terraform apply -input=false $planFile
    Assert-Exit 'terraform apply'

    Write-Host 'Aplicacion terminada. Continue con verify.'
}

function Verify {
    Preflight

    $desired = Aws-Text @(
        'autoscaling', 'describe-auto-scaling-groups',
        '--region', $region,
        '--auto-scaling-group-names', $asg,
        '--query', 'AutoScalingGroups[0].DesiredCapacity',
        '--output', 'text'
    )
    if ($desired -ne '2') {
        throw "Capacidad deseada inesperada: $desired."
    }

    $targetGroup = & terraform output -raw target_group_arn
    Assert-Exit 'terraform output target_group_arn'

    $portalUrl = & terraform output -raw portal_url
    Assert-Exit 'terraform output portal_url'
    $checkUrl = "$($portalUrl.TrimEnd('/'))/api/check"
    $groupUrl = "$($portalUrl.TrimEnd('/'))/api/group"

    for ($attempt = 1; $attempt -le 30; $attempt++) {
        $members = Aws-Text @(
            'autoscaling', 'describe-auto-scaling-groups',
            '--region', $region,
            '--auto-scaling-group-names', $asg,
            '--query',
            'AutoScalingGroups[0].Instances[?LifecycleState==`InService` && HealthStatus==`Healthy`].InstanceId',
            '--output', 'text'
        )

        $targets = Aws-Text @(
            'elbv2', 'describe-target-health',
            '--region', $region,
            '--target-group-arn', $targetGroup,
            '--query',
            'TargetHealthDescriptions[?TargetHealth.State==`healthy`].Target.Id',
            '--output', 'text'
        )

        $httpCode = 'sin respuesta'
        try {
            $response = Invoke-WebRequest -Uri $checkUrl -Method Get `
                -TimeoutSec 10 -UseBasicParsing
            $httpCode = [string]$response.StatusCode
        }
        catch {
            $httpCode = 'sin respuesta'
        }

        $groupReady = $false
        try {
            $groupStatus = Invoke-RestMethod -Uri $groupUrl -Method Get -TimeoutSec 10
            $groupReady = $groupStatus.available -eq $true -and
                $groupStatus.ready_for_fault -eq $true -and
                [int]$groupStatus.healthy_count -ge 2
        }
        catch {
            $groupReady = $false
        }

        $memberCount = Count-Ids $members
        $targetCount = Count-Ids $targets
        $replacementObserved = $true
        if ($FailedInstanceId) {
            $healthyMemberIds = @($members -split '\s+' | Where-Object { $_ })
            $healthyTargetIds = @($targets -split '\s+' | Where-Object { $_ })
            $replacementObserved = $FailedInstanceId -notin $healthyMemberIds -and
                $FailedInstanceId -notin $healthyTargetIds
        }
        $healthLine = "Salud ${attempt}/30: miembros=$memberCount destinos=$targetCount HTTP=$httpCode grupoAWS=$groupReady"
        if ($FailedInstanceId) {
            $healthLine += " reemplazo=$replacementObserved"
        }
        Write-Host $healthLine

        if ($memberCount -ge 2 -and $targetCount -ge 2 -and $httpCode -eq '200' -and
            $groupReady -and $replacementObserved) {
            break
        }
        if ($attempt -lt 30) {
            Start-Sleep -Seconds 30
        }
    }

    if ($memberCount -lt 2) {
        throw 'Hay menos de dos miembros sanos en el ASG.'
    }
    if ($targetCount -lt 2) {
        throw 'Hay menos de dos destinos sanos en el ALB.'
    }
    if ($httpCode -ne '200') {
        throw "El portal devolvio HTTP $httpCode."
    }
    if (-not $groupReady) {
        throw 'El portal no confirmo dos destinos saludables mediante /api/group desde la EC2.'
    }
    if (-not $replacementObserved) {
        throw "La instancia fallada $FailedInstanceId sigue como miembro o destino saludable."
    }

    terraform plan -input=false -detailed-exitcode -no-color
    if ($LASTEXITCODE -ne 0) {
        throw "El plan posterior no esta limpio (codigo $LASTEXITCODE). Reviselo."
    }

    if ($FailedInstanceId) {
        Write-Host "Recuperacion verificada: $FailedInstanceId ya no es miembro ni destino saludable; dos miembros, dos destinos, HTTP 200, /api/group y plan sin cambios."
    }
    else {
        Write-Host 'Salud actual verificada: dos miembros, dos destinos, HTTP 200, /api/group y plan sin cambios.'
    }
}

function Destroy-Lab {
    Require-Command 'terraform'
    Require-Command 'aws'

    $answer = Read-Host 'Se eliminara Red Aula U3. Escriba DESTRUIR-U3'
    if ($answer -cne 'DESTRUIR-U3') {
        throw 'Destruccion cancelada.'
    }

    Ensure-HttpCidrs
    terraform destroy -input=false -auto-approve
    Assert-Exit 'terraform destroy'

    Write-Host 'Recursos restantes en el estado Terraform:'
    terraform state list
    Assert-Exit 'terraform state list'

    Write-Host 'ASG restantes con el nombre del laboratorio:'
    aws autoscaling describe-auto-scaling-groups --region $region `
        --auto-scaling-group-names $asg `
        --query 'AutoScalingGroups[].AutoScalingGroupName' --output text
    Assert-Exit 'la comprobacion del ASG'

    Write-Host 'Compruebe tambien EC2 y ALB desde AWS antes de cerrar.'
}

switch ($Stage) {
    'check'   { Check }
    'plan'    { Plan }
    'apply'   { Apply-Plan }
    'verify'  { Verify }
    'destroy' { Destroy-Lab }
}
