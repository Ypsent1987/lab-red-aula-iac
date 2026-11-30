# Observa la comprobación funcional cada dos segundos.
# Guarda cada intento en un CSV temporal, incluso si falla.
$url = terraform output -raw portal_url
$log = Join-Path $env:TEMP ("red-aula-u2-{0}.csv" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
Write-Host "Registro: $log"

while ($true) {
    $utc = (Get-Date).ToUniversalTime().ToString("o")
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $status = 0
    $version = ""
    $build = ""
    $instance = ""
    $check = ""
    $failure = ""

    try {
        $response = Invoke-RestMethod -Uri "$url/api/check" -TimeoutSec 5 -ErrorAction Stop
        $status = 200
        $version = $response.version
        $build = $response.build_ref
        $instance = $response.instance_id
        $check = $response.functional_check
    }
    catch {
        $failure = $_.Exception.Message
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $status = [int]$_.Exception.Response.StatusCode
        }
    }

    $timer.Stop()
    [pscustomobject]@{
        utc = $utc
        status = $status
        duration_ms = $timer.ElapsedMilliseconds
        version = $version
        build_ref = $build
        instance_id = $instance
        functional_check = $check
        error = $failure
    } | Export-Csv -Path $log -NoTypeInformation -Append -Encoding UTF8

    Write-Host "$utc HTTP=$status version=$version instance=$instance check=$check"
    Start-Sleep -Seconds 2
}