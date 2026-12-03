# Observa el grupo y los destinos del balanceador durante el reemplazo escalonado.
# Guarda cada consulta, incluso los errores, en un CSV temporal.
$region = "us-east-1"
$groupName = "lab-red-aula-u2-asg"
$targetGroupName = "lab-red-aula-tg"
$log = Join-Path $env:TEMP ("red-aula-u2-capacity-{0}.csv" -f (Get-Date -Format "yyyyMMdd-HHmmss"))

$targetGroupArn = aws elbv2 describe-target-groups --region $region --names $targetGroupName --query 'TargetGroups[0].TargetGroupArn' --output text
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($targetGroupArn) -or $targetGroupArn -eq 'None') {
    throw "No se pudo obtener el Target Group $targetGroupName."
}
Write-Host "Registro de capacidad: $log"

while ($true) {
    $utc = (Get-Date).ToUniversalTime().ToString("o")
    $desired = ""
    $minimum = ""
    $maximum = ""
    $template = ""
    $asgHealthy = ""
    $targetHealthy = ""
    $instances = ""
    $targets = ""
    $failure = ""

    try {
        $groupRaw = aws autoscaling describe-auto-scaling-groups --region $region --auto-scaling-group-names $groupName --output json 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Consulta ASG: $($groupRaw -join ' ')" }
        $group = (($groupRaw -join "`n") | ConvertFrom-Json).AutoScalingGroups[0]
        if ($null -eq $group) { throw "No se encontró el ASG $groupName." }
        $desired = $group.DesiredCapacity
        $minimum = $group.MinSize
        $maximum = $group.MaxSize
        $template = $group.LaunchTemplate.Version
        $asgHealthy = @($group.Instances | Where-Object { $_.LifecycleState -eq 'InService' -and $_.HealthStatus -eq 'Healthy' }).Count
        $instances = (@($group.Instances | ForEach-Object { "$($_.InstanceId)/$($_.LaunchTemplate.Version)/$($_.LifecycleState)/$($_.HealthStatus)/$($_.AvailabilityZone)" }) -join ';')

        $targetRaw = aws elbv2 describe-target-health --region $region --target-group-arn $targetGroupArn --output json 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Consulta Target Group: $($targetRaw -join ' ')" }
        $targetList = (($targetRaw -join "`n") | ConvertFrom-Json).TargetHealthDescriptions
        $targetHealthy = @($targetList | Where-Object { $_.TargetHealth.State -eq 'healthy' }).Count
        $targets = (@($targetList | ForEach-Object { "$($_.Target.Id)/$($_.TargetHealth.State)/$($_.TargetHealth.Reason)" }) -join ';')
    }
    catch {
        $failure = $_.Exception.Message
    }

    [pscustomobject]@{
        utc = $utc
        desired = $desired
        min = $minimum
        max = $maximum
        template_version = $template
        asg_healthy = $asgHealthy
        target_healthy = $targetHealthy
        instances = $instances
        targets = $targets
        error = $failure
    } | Export-Csv -Path $log -NoTypeInformation -Append -Encoding UTF8

    Write-Host "$utc desired=$desired asg_healthy=$asgHealthy target_healthy=$targetHealthy template=$template instances=$instances error=$failure"
    Start-Sleep -Seconds 10
}