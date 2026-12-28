# Gooddown — Deployment & Backup

Target host: a Windows machine on the LAN with **Node.js** and **PostgreSQL** installed. No other runtimes required.

## 1. One-time setup on the deploy host

Open PowerShell **as Administrator**.

### 1a. Install PM2 and its helpers

```powershell
npm i -g pm2 pm2-windows-startup pm2-logrotate
pm2-startup install
pm2 set pm2-logrotate:max_size 10M
pm2 set pm2-logrotate:retain 14
```

`pm2-windows-startup` wires PM2 into the Windows boot sequence. After this, PM2 (and anything it is managing) comes up automatically on every reboot.

### 1b. Clone the repo and configure env

```powershell
git clone https://github.com/bibinwithab/gooddown.git C:\gooddown
cd C:\gooddown\backend
```

Create `backend\.env`:

```
PGHOST=localhost
PGUSER=postgres
PGPASSWORD=<your-password>
PGDATABASE=gooddown
PGPORT=5432
PORT=4000
```

### 1c. First build + start

```powershell
cd C:\gooddown\frontend
npm ci
npm run build

cd C:\gooddown\backend
npm ci --omit=dev
pm2 start ecosystem.config.cjs
pm2 save        # persist the process list so it comes back on reboot
```

Verify:

```powershell
pm2 status
curl http://localhost:4000/api/health
```

The health endpoint returns `{"status":"ok","db":"up",...}` when both Node and Postgres are reachable.

### 1d. Keep the machine awake

Shop PCs sleep by default. A sleeping PC means a sleeping app.

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change disk-timeout-ac 0
powercfg /hibernate off
```

## 2. Day-to-day deploys

From any machine that has the repo checked out on the deploy host:

```powershell
cd C:\gooddown
.\scripts\deploy.ps1
```

That script pulls, rebuilds the frontend, reinstalls prod deps, and does a zero-downtime `pm2 reload`. No reboot needed, no .bat.

Useful PM2 commands:

| Command | What it does |
|---|---|
| `pm2 status` | Process table — CPU, RAM, restarts, uptime |
| `pm2 logs gooddown` | Tail stdout + stderr |
| `pm2 logs gooddown --lines 500` | Dump the last 500 lines |
| `pm2 reload gooddown` | Zero-downtime restart |
| `pm2 restart gooddown` | Hard restart |
| `pm2 monit` | Live CPU/memory dashboard |

## 3. Lifecycle — when is the app up?

| Event | Result |
|---|---|
| Windows boots | PM2 starts → gooddown starts automatically |
| App crashes | PM2 restarts it in ms |
| App exceeds 400 MB RAM | PM2 restarts it (`max_memory_restart`) |
| Power cut, Windows Update reboot | App comes back on next boot |
| You run `deploy.ps1` | Zero-downtime reload |

The app stays up for as long as the machine is up. Nobody double-clicks a .bat anymore.

## 4. Backups

### 4a. Store the Postgres password securely

Create `%APPDATA%\postgresql\pgpass.conf` for the user the backup task runs as (the SYSTEM account for a scheduled task — put it under `C:\Windows\System32\config\systemprofile\AppData\Roaming\postgresql\pgpass.conf`):

```
localhost:5432:*:postgres:<password>
```

Restrict it:

```powershell
icacls "<path to pgpass.conf>" /inheritance:r /grant:r "SYSTEM:(R)"
```

### 4b. Configure the backup location

Edit `scripts\backup.ps1` or set env vars on the scheduled task. Defaults:

```
GOODDOWN_PGDUMP      = C:\Program Files\PostgreSQL\16\bin\pg_dump.exe
GOODDOWN_PGHOST      = localhost
GOODDOWN_PGPORT      = 5432
GOODDOWN_PGUSER      = postgres
GOODDOWN_PGDB        = gooddown
GOODDOWN_BACKUP_DIR  = D:\gooddown-backups
```

**Pick a different physical drive or a cloud-synced folder** (OneDrive / Google Drive). Backups on the same disk as the DB protect you from user error only, not hardware failure.

### 4c. Register the daily task

```powershell
cd C:\gooddown
.\scripts\register-backup-task.ps1
```

Creates a Task Scheduler entry `Gooddown DB Backup` that runs every day at 02:00 as SYSTEM.

Retention (grandfather-father-son):
- Daily dumps: 7 days
- Sunday dumps: 31 days
- 1st-of-month dumps: 190 days

Check history:

```powershell
Get-ScheduledTaskInfo -TaskName "Gooddown DB Backup"
Get-Content D:\gooddown-backups\backup.log -Tail 20
```

Force a run now:

```powershell
Start-ScheduledTask -TaskName "Gooddown DB Backup"
```

### 4d. Test the restore

A backup you have not restored is a hope, not a backup. Run monthly:

```powershell
.\scripts\restore-test.ps1
```

This creates a throwaway DB, restores the newest dump into it, counts rows in `vehicle_owners` and `materials`, and drops the scratch DB. Non-zero exit = corrupted backup.

### 4e. Restore for real

```powershell
# Stop the app so nothing writes during restore
pm2 stop gooddown

# Drop and recreate the live DB (destructive)
psql -U postgres -d postgres -c "DROP DATABASE gooddown;"
psql -U postgres -d postgres -c "CREATE DATABASE gooddown;"

# Restore from the chosen dump
pg_restore -U postgres -d gooddown --no-owner --no-privileges `
  D:\gooddown-backups\gooddown_<date>.dump

pm2 start gooddown
```

## 5. What this does NOT cover

- **Postgres service is already managed by Windows** as an auto-start service. PM2 only watches the Node app. If Postgres dies, the health endpoint will return 503.
- **Hardware failure on the host** — only off-box backups save you here.
- **HTTPS** — not configured. Fine on a closed LAN. If this is ever exposed to the internet, put Caddy or Nginx in front.
- **Schema DDL is not in the repo.** `seedMasterData.js` seeds master data but assumes the tables already exist. Worth adding a `schema.sql` in a follow-up so a fresh host can be rebuilt from backup alone.
