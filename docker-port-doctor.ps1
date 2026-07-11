[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ComposeFile,

    [Parameter(Mandatory)]
    [string]$Service,

    [ValidateRange(1024, 49151)]
    [int]$Port = 18080,

    [string]$EnvFile,

    [ValidatePattern("^[A-Za-z_][A-Za-z0-9_]*$")]
    [string]$PortVariable = "SERVER_PORT",

    [string]$HealthUrl,

    [ValidateRange(10, 600)]
    [int]$DockerTimeoutSeconds = 180,

    [ValidateRange(5, 600)]
    [int]$HealthTimeoutSeconds = 120,

    [string]$DockerDesktop = "C:\Program Files\Docker\Docker\Docker Desktop.exe",

    [switch]$OpenBrowser,

    [string]$OpenUrl,

    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Resolve-ExistingPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label was not found: $Path"
    }

    return (Resolve-Path -LiteralPath $Path).Path
}

function Test-TcpPortAvailable {
    param([int]$CandidatePort)

    $listener = [System.Net.Sockets.TcpListener]::new(
        [System.Net.IPAddress]::Loopback,
        $CandidatePort
    )

    try {
        $listener.Start()
        return $true
    } catch {
        return $false
    } finally {
        $listener.Stop()
    }
}

function Set-DotEnvValue {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Value
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $lines = if (Test-Path -LiteralPath $Path) {
        Get-Content -LiteralPath $Path
    } else {
        @()
    }

    $pattern = "^\s*$([regex]::Escape($Name))\s*="
    $updated = [System.Collections.Generic.List[string]]::new()
    $replaced = $false

    foreach ($line in $lines) {
        if (-not $replaced -and $line -match $pattern) {
            $updated.Add("$Name=$Value")
            $replaced = $true
        } else {
            $updated.Add($line)
        }
    }

    if (-not $replaced) {
        $updated.Add("$Name=$Value")
    }

    if (Test-Path -LiteralPath $Path) {
        $backup = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $Path -Destination $backup
        Write-Host "Backup: $backup"
    }

    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllLines($Path, $updated, $utf8NoBom)
    Write-Host "Updated: $Path ($Name=$Value)"
}

function Wait-DockerReady {
    param([int]$TimeoutSeconds)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        & docker info *> $null
        if ($LASTEXITCODE -eq 0) {
            return
        }

        Write-Host "Waiting for Docker..."
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)

    throw "Docker did not become ready within $TimeoutSeconds seconds."
}

function Wait-HttpHealthy {
    param(
        [Parameter(Mandatory)]
        [string]$Url,

        [int]$TimeoutSeconds
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 5
            if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 400) {
                return
            }
        } catch {
            # The service may still be starting.
        }

        Write-Host "Waiting for $Url ..."
        Start-Sleep -Seconds 3
    } while ((Get-Date) -lt $deadline)

    throw "The health URL did not become ready within $TimeoutSeconds seconds: $Url"
}

$composePath = Resolve-ExistingPath -Path $ComposeFile -Label "Compose file"
$composeDirectory = Split-Path -Parent $composePath
$envPath = if ($EnvFile) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EnvFile)
} else {
    Join-Path $composeDirectory ".env"
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "The docker command was not found. Install Docker Desktop and reopen PowerShell."
}

if (-not (Test-TcpPortAvailable -CandidatePort $Port)) {
    throw "Port $Port is already in use."
}

Write-Host "Compose file: $composePath"
Write-Host "Service:      $Service"
Write-Host "Port:         $Port"
Write-Host "Environment:  $envPath"

if ($DryRun) {
    Write-Host ""
    Write-Host "Dry run only. No files or containers were changed."
    Write-Host "Would set $PortVariable=$Port and recreate service '$Service'."
    return
}

Set-DotEnvValue -Path $envPath -Name $PortVariable -Value $Port

& docker info *> $null
if ($LASTEXITCODE -ne 0) {
    if (-not (Test-Path -LiteralPath $DockerDesktop -PathType Leaf)) {
        throw "Docker is not ready and Docker Desktop was not found: $DockerDesktop"
    }

    Write-Host "Starting Docker Desktop..."
    Start-Process -FilePath $DockerDesktop -WindowStyle Hidden
}

Wait-DockerReady -TimeoutSeconds $DockerTimeoutSeconds

Write-Host "Recreating service '$Service'..."
& docker compose --env-file $envPath -f $composePath up -d --force-recreate $Service
if ($LASTEXITCODE -ne 0) {
    throw "docker compose failed with exit code $LASTEXITCODE."
}

if ($HealthUrl) {
    Wait-HttpHealthy -Url $HealthUrl -TimeoutSeconds $HealthTimeoutSeconds
    Write-Host "Healthy: $HealthUrl"
}

if ($OpenBrowser) {
    $targetUrl = if ($OpenUrl) { $OpenUrl } else { "http://localhost:$Port" }
    Start-Process $targetUrl
}

Write-Host ""
Write-Host "Done. '$Service' is running on host port $Port."
