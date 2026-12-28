# restore-test.ps1 — verify the newest backup actually restores.
#
# A backup you have not restored is a hope, not a backup. Run this monthly
# (or wire it up as a second scheduled task).
#
# Creates a scratch database, restores the newest .dump into it, counts a
# couple of key tables, then drops the scratch DB. Exits non-zero on failure
# so a scheduled task flags it.

$ErrorActionPreference = "Stop"

$PgRestore  = if ($env:GOODDOWN_PGRESTORE) { $env:GOODDOWN_PGRESTORE } else { "C:\Program Files\PostgreSQL\16\bin\pg_restore.exe" }
$Psql       = if ($env:GOODDOWN_PSQL)      { $env:GOODDOWN_PSQL }      else { "C:\Program Files\PostgreSQL\16\bin\psql.exe" }
$PgHost     = if ($env:GOODDOWN_PGHOST)    { $env:GOODDOWN_PGHOST }    else { "localhost" }
$PgPort     = if ($env:GOODDOWN_PGPORT)    { $env:GOODDOWN_PGPORT }    else { "5432" }
$PgUser     = if ($env:GOODDOWN_PGUSER)    { $env:GOODDOWN_PGUSER }    else { "postgres" }
$BackupRoot = if ($env:GOODDOWN_BACKUP_DIR) { $env:GOODDOWN_BACKUP_DIR } else { "D:\gooddown-backups" }

$ScratchDb = "gooddown_restore_test_" + (Get-Date -Format "yyyyMMddHHmmss")

$Latest = Get-ChildItem $BackupRoot -Filter "gooddown_*.dump" |
          Sort-Object LastWriteTime -Descending |
          Select-Object -First 1

if (-not $Latest) {
    Write-Error "No backups found in $BackupRoot"
    exit 1
}

Write-Host "Restore-testing: $($Latest.FullName)" -ForegroundColor Cyan

try {
    & $Psql -h $PgHost -p $PgPort -U $PgUser -d postgres -c "CREATE DATABASE $ScratchDb;" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "CREATE DATABASE failed" }

    & $PgRestore -h $PgHost -p $PgPort -U $PgUser -d $ScratchDb --no-owner --no-privileges $Latest.FullName
    if ($LASTEXITCODE -ne 0) { throw "pg_restore failed" }

    # Sanity: both master tables should have rows after seed.
    $owners    = & $Psql -h $PgHost -p $PgPort -U $PgUser -d $ScratchDb -t -A -c "SELECT COUNT(*) FROM vehicle_owners;"
    $materials = & $Psql -h $PgHost -p $PgPort -U $PgUser -d $ScratchDb -t -A -c "SELECT COUNT(*) FROM materials;"

    Write-Host "vehicle_owners: $owners rows"
    Write-Host "materials:      $materials rows"

    if ([int]$owners -le 0 -or [int]$materials -le 0) {
        throw "Restored DB has empty master tables - backup looks corrupt."
    }

    Write-Host "Restore test PASSED." -ForegroundColor Green
}
finally {
    # Always drop the scratch DB, even on failure.
    & $Psql -h $PgHost -p $PgPort -U $PgUser -d postgres -c "DROP DATABASE IF EXISTS $ScratchDb;" | Out-Null
}
