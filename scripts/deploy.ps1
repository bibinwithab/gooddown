# deploy.ps1 — one-command deploy for gooddown on the Windows host.
#
# What it does, in order:
#   1. git pull --ff-only          (abort if the branch has diverged)
#   2. build the frontend          (vite writes into backend/public)
#   3. install prod deps in backend
#   4. pm2 reload gooddown         (zero-downtime restart)
#
# Run from any directory:
#   powershell -ExecutionPolicy Bypass -File C:\path\to\gooddown\scripts\deploy.ps1
#
# Or from inside the repo:
#   .\scripts\deploy.ps1

$ErrorActionPreference = "Stop"

# Repo root = parent of this script's folder
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "==> Repo: $RepoRoot" -ForegroundColor Cyan

# 1. Pull latest. --ff-only protects against surprise merges on the host.
Write-Host "==> git pull --ff-only" -ForegroundColor Cyan
git pull --ff-only
if ($LASTEXITCODE -ne 0) {
    Write-Error "git pull failed. The deploy host has local commits or diverged history. Resolve manually."
    exit 1
}

# 2. Build frontend. vite.config.js writes into ../backend/public.
Write-Host "==> npm ci + npm run build (frontend)" -ForegroundColor Cyan
Push-Location frontend
try {
    npm ci
    if ($LASTEXITCODE -ne 0) { throw "frontend npm ci failed" }
    npm run build
    if ($LASTEXITCODE -ne 0) { throw "frontend build failed" }
}
finally {
    Pop-Location
}

# 3. Install backend prod deps.
Write-Host "==> npm ci --omit=dev (backend)" -ForegroundColor Cyan
Push-Location backend
try {
    npm ci --omit=dev
    if ($LASTEXITCODE -ne 0) { throw "backend npm ci failed" }

    # 4. Reload the running PM2 process. --update-env picks up any env changes.
    Write-Host "==> pm2 reload gooddown" -ForegroundColor Cyan
    pm2 reload gooddown --update-env
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "pm2 reload failed. Is pm2 installed and is 'gooddown' registered?"
        Write-Warning "First-time setup: pm2 start ecosystem.config.cjs; pm2 save"
        exit 1
    }
}
finally {
    Pop-Location
}

Write-Host "==> Done. Check 'pm2 status' and 'pm2 logs gooddown'." -ForegroundColor Green
