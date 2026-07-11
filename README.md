# Docker Port Doctor

A small PowerShell utility for changing a Docker Compose service's host port
through a `.env` variable, recreating the service, and optionally waiting for an
HTTP health check.

## What it does

- Rejects ports that are already in use.
- Updates or creates a `.env` value such as `SERVER_PORT=18080`.
- Backs up an existing `.env` file before changing it.
- Starts Docker Desktop when Docker is not ready.
- Recreates one Compose service.
- Optionally waits for an HTTP endpoint and opens it in a browser.
- Supports a dry-run mode.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7
- Docker Desktop with Docker Compose
- A Compose file whose port mapping uses an environment variable

Example:

```yaml
services:
  demo:
    image: nginx:alpine
    ports:
      - "${SERVER_PORT:-18080}:80"
```

## Usage

Preview the operation without changing anything:

```powershell
.\docker-port-doctor.ps1 `
  -ComposeFile .\examples\docker-compose.yml `
  -Service demo `
  -Port 18080 `
  -EnvFile .\examples\.env `
  -HealthUrl http://localhost:18080 `
  -DryRun
```

Apply it:

```powershell
.\docker-port-doctor.ps1 `
  -ComposeFile .\examples\docker-compose.yml `
  -Service demo `
  -Port 18080 `
  -EnvFile .\examples\.env `
  -HealthUrl http://localhost:18080 `
  -OpenBrowser
```

Use `-PortVariable` when the Compose file expects a different variable name.

## Safety

The script only edits the selected `.env` file. Existing files receive a
timestamped backup before modification. Use `-DryRun` to inspect the intended
operation first.

## License

MIT
