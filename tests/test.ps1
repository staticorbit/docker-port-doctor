$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $projectRoot "docker-port-doctor.ps1"
$composePath = Join-Path $projectRoot "examples\docker-compose.yml"

$listener = [System.Net.Sockets.TcpListener]::new(
    [System.Net.IPAddress]::Loopback,
    0
)
$listener.Start()
$testPort = $listener.LocalEndpoint.Port
$listener.Stop()

$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile(
    $scriptPath,
    [ref]$tokens,
    [ref]$errors
) | Out-Null

if ($errors.Count -gt 0) {
    $errors | Format-List | Out-String | Write-Error
    throw "PowerShell parser validation failed."
}

& $scriptPath `
    -ComposeFile $composePath `
    -Service demo `
    -Port $testPort `
    -EnvFile (Join-Path $env:TEMP "docker-port-doctor-test\.env") `
    -DryRun

Write-Host "All tests passed."
