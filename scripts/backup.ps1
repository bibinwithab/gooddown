# backup.ps1 — daily PostgreSQL backup with grandfather-father-son retention.
#
# Scheduled via register-backup-task.ps1 (runs under SYSTEM at 02:00 daily).
#
# Retention policy:
#   - Daily  dumps kept for 7 days
#   - Weekly dumps (Sunday) kept for 31 days
#   - Monthly dumps (1st of month) kept for 190 days
#
# Credentials: DO NOT hardcode the password here.
# Use %APPDATA%\postgresql\pgpass.conf for the user running this task:
#   localhost:5432:*:postgres:<password>
# ACL the file to that user only.
#
# Config: override any of the $env:GOODDOWN_* vars via scheduled task.

$ErrorActionPreference = "Stop"

# --- Config (override via env vars in the scheduled task if needed) ---
$PgDump     = if ($env:GOODDOWN_PGDUMP)   { $env:GOODDOWN_PGDUMP }   else { "C:\Program Files\PostgreSQL\16\bin\pg_dump.exe" }
$PgHost     = if ($env:GOODDOWN_PGHOST)   { $env:GOODDOWN_PGHOST }   else { "localhost" }
$PgPort     = if ($env:GOODDOWN_PGPORT)   { $env:GOODDOWN_PGPORT }   else { "5432" }
$PgUser     = if ($env:GOODDOWN_PGUSER)   { $env:GOODDOWN_PGUSER }   else { "postgres" }
$PgDb       = if ($env:GOODDOWN_PGDB)     { $env:GOODDOWN_PGDB }     else { "gooddown" }
$BackupRoot = if ($env:GOODDOWN_BACKUP_DIR) { $env:GOODDOWN_BACKUP_DIR } else { "D:\gooddown-backups" }

# --- Preflight ---
if (-not (Test-Path $PgDump)) {
    Write-Error "pg_dump not found at $PgDump. Set GOODDOWN_PGDUMP or edit this script."
    exit 1
}
New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null

$Date    = Get-Date -Format "yyyy-MM-dd_HHmm"
$OutFile = Join-Path $BackupRoot "gooddown_$Date.dump"
$LogFile = Join-Path $BackupRoot "backup.log"

# --- Dump ---
# -Fc = custom (compressed, restorable with pg_restore), -Z 6 = compression level.
# No password on command line — pg_dump reads pgpass.conf automatically.
try {
    & $PgDump `
        -h $PgHost `
        -p $PgPort `
        -U $PgUser `
        -d $PgDb `
        -Fc -Z 6 `
        -f $OutFile

    if ($LASTEXITCODE -ne 0) {
        throw "pg_dump exited with code $LASTEXITCODE"
    }

    $size = (Get-Item $OutFile).Length
    "$Date  OK   $size bytes  $OutFile" | Add-Content $LogFile
    Write-Host "Backup OK: $OutFile ($size bytes)"
}
catch {
    "$Date  FAIL $($_.Exception.Message)" | Add-Content $LogFile
    Write-Error "Backup failed: $($_.Exception.Message)"
    exit 1
}

# --- Retention sweep ---
# A file is kept if: age <= 7d, OR (Sunday AND age <= 31d), OR (day == 1 AND age <= 190d).
$Now = Get-Date
Get-ChildItem $BackupRoot -Filter "gooddown_*.dump" | ForEach-Object {
    $age       = ($Now - $_.LastWriteTime).Days
    $d         = $_.LastWriteTime
    $isWeekly  = $d.DayOfWeek -eq 'Sunday'
    $isMonthly = $d.Day -eq 1

    $keep =
        ($age -le 7) -or
        ($isWeekly  -and $age -le 31) -or
        ($isMonthly -and $age -le 190)

    if (-not $keep) {
        Remove-Item $_.FullName -Force
        "$Date  PRUNE $($_.Name) (age $age d)" | Add-Content $LogFile
    }
}

# --- Light sanity check: did the file actually get written and is it non-trivial? ---
if ((Get-Item $OutFile).Length -lt 1024) {
    "$Date  WARN dump is suspiciously small (<1KB)" | Add-Content $LogFile
    Write-Warning "Dump is suspiciously small. Check DB connectivity and permissions."
    exit 2
}
