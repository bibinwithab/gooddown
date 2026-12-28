# register-backup-task.ps1 — register the daily Postgres backup with Task Scheduler.
#
# Run ONCE, as Administrator:
#   powershell -ExecutionPolicy Bypass -File .\scripts\register-backup-task.ps1
#
# Creates a task "Gooddown DB Backup" that runs backup.ps1 every day at 02:00
# under the SYSTEM account (so it runs even when nobody is logged in).
#
# To remove:
#   Unregister-ScheduledTask -TaskName "Gooddown DB Backup" -Confirm:$false

$ErrorActionPreference = "Stop"

$TaskName   = "Gooddown DB Backup"
$ScriptPath = Join-Path $PSScriptRoot "backup.ps1"

if (-not (Test-Path $ScriptPath)) {
    Write-Error "backup.ps1 not found at $ScriptPath"
    exit 1
}

# Remove existing registration so this script is idempotent.
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "Removed existing task '$TaskName'"
}

$action = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""

$trigger = New-ScheduledTaskTrigger -Daily -At 2:00AM

# SYSTEM, highest run level, no interactive session required.
$principal = New-ScheduledTaskPrincipal `
    -UserId "SYSTEM" `
    -LogonType ServiceAccount `
    -RunLevel Highest

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 10) `
    -ExecutionTimeLimit (New-TimeSpan -Hours 1)

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $action `
    -Trigger $trigger `
    -Principal $principal `
    -Settings $settings `
    -Description "Daily pg_dump of gooddown with GFS retention." | Out-Null

Write-Host "Registered '$TaskName' (daily @ 02:00 as SYSTEM)." -ForegroundColor Green
Write-Host "Run now with:  Start-ScheduledTask -TaskName '$TaskName'"
Write-Host "View history:  Get-ScheduledTaskInfo -TaskName '$TaskName'"
