<#
.SYNOPSIS
    Skrip Backup Otomatis Basis Data olist_db (Bab 4.2 - Aturan 3-2-1 & Retensi 30 Hari)
.DESCRIPTION
    Menjalankan mysqldump secara konsisten (--single-transaction) beserta seluruh
    Stored Procedure, Function, Trigger, Event, dan merotasi binary log (--flush-logs)
    untuk mendukung Point-in-Time Recovery (PITR).
    Untuk jadwal otomatis (Task Scheduler), dapat memakai file config/backup_auth.cnf
    agar password tidak perlu ditulis di argumen Task Scheduler.
#>

param(
    [string]$DatabaseName   = "olist_db",
    [string]$MySqlHost      = "127.0.0.1",
    [int]$MySqlPort         = 3306,
    [string]$MySqlUser      = "root",
    [string]$MySqlPassword  = "",
    [string]$SecondaryDir   = "C:\Backup_Olist",
    [int]$RetentionDays     = 30
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$PrimaryDir  = Join-Path $ProjectRoot "backups"
$ConfigAuth  = Join-Path $ProjectRoot "config\backup_auth.cnf"
$LogFile     = Join-Path $PrimaryDir "backup_history.log"
$ErrLogFile  = Join-Path $PrimaryDir "backup_error.log"

if (-not (Test-Path $PrimaryDir)) {
    New-Item -ItemType Directory -Path $PrimaryDir -Force | Out-Null
}

$ClearedEnvPwd = $false

try {
    if (-not (Test-Path $SecondaryDir)) {
        New-Item -ItemType Directory -Path $SecondaryDir -Force | Out-Null
    }

    # 1. Cari binary mysqldump.exe versi MySQL 8.0 lokal
    $DumpCandidates = @(
        "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqldump.exe",
        "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysqldump.exe"
    )
    $MySqlDumpExe = $DumpCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $MySqlDumpExe) {
        $cmd = Get-Command mysqldump.exe -ErrorAction SilentlyContinue
        if ($cmd) { $MySqlDumpExe = $cmd.Source }
    }
    if (-not $MySqlDumpExe) {
        throw "mysqldump.exe tidak ditemukan. Pastikan MySQL 8.0 terpasang."
    }

    # 2. Siapkan argumen kredensial (prioritas: config/backup_auth.cnf -> -MySqlPassword -> MYSQL_PWD -> prompt interaktif)
    $DumpArgs = @()
    if (Test-Path $ConfigAuth) {
        # --defaults-extra-file WAJIB menjadi argumen pertama untuk mysqldump
        $DumpArgs += "--defaults-extra-file=$ConfigAuth"
    } else {
        if ($MySqlPassword) {
            $env:MYSQL_PWD = $MySqlPassword
            $ClearedEnvPwd = $true
        } elseif (-not $env:MYSQL_PWD) {
            if (-not [Environment]::UserInteractive) {
                throw "Kredensial tidak tersedia di mode non-interaktif. Buat file config/backup_auth.cnf atau berikan parameter -MySqlPassword."
            }
            $secPwd = Read-Host "Masukkan password MySQL untuk user '$MySqlUser'" -AsSecureString
            $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPwd)
            try {
                $env:MYSQL_PWD = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
                $ClearedEnvPwd = $true
            } finally {
                [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
            }
        }
        $DumpArgs += "--user=$MySqlUser"
    }

    $Timestamp  = Get-Date -Format "yyyy-MM-dd_HHmmss"
    $FileName   = "${DatabaseName}_full_${Timestamp}.sql"
    $PrimaryOut = Join-Path $PrimaryDir $FileName
    $SecondOut  = Join-Path $SecondaryDir $FileName

    $DumpArgs += @(
        "--host=$MySqlHost",
        "--port=$MySqlPort",
        "--default-character-set=utf8mb4",
        "--single-transaction",
        "--routines",
        "--triggers",
        "--events",
        "--flush-logs",
        "--set-gtid-purged=OFF",
        "--result-file=$PrimaryOut",
        $DatabaseName
    )

    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Host "Memulai full backup '$DatabaseName' menggunakan: $MySqlDumpExe" -ForegroundColor Cyan

    $errTemp = [System.IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process -FilePath $MySqlDumpExe -ArgumentList $DumpArgs `
            -RedirectStandardError $errTemp -Wait -NoNewWindow -PassThru
        if ($proc.ExitCode -ne 0 -or -not (Test-Path $PrimaryOut)) {
            $errMsg = if (Test-Path $errTemp) { (Get-Content $errTemp -Raw).Trim() } else { "" }
            if (Test-Path $PrimaryOut) { Remove-Item $PrimaryOut -Force }
            throw "mysqldump gagal (exit $($proc.ExitCode)): $errMsg"
        }
    } finally {
        Remove-Item $errTemp -Force -ErrorAction SilentlyContinue
    }

    # Salin ke lokasi terpisah (Aturan 3-2-1: beda partisi/folder)
    Copy-Item -Path $PrimaryOut -Destination $SecondOut -Force

    # Terapkan kebijakan retensi (hapus file backup .sql lebih lama dari $RetentionDays hari)
    $CutoffDate = (Get-Date).AddDays(-$RetentionDays)
    Get-ChildItem -Path $PrimaryDir -Filter "${DatabaseName}_full_*.sql" |
        Where-Object { $_.LastWriteTime -lt $CutoffDate } |
        Remove-Item -Force
    Get-ChildItem -Path $SecondaryDir -Filter "${DatabaseName}_full_*.sql" |
        Where-Object { $_.LastWriteTime -lt $CutoffDate } |
        Remove-Item -Force

    $Stopwatch.Stop()
    $SizeMB = [math]::Round((Get-Item $PrimaryOut).Length / 1MB, 2)
    $ElapsedSec = [math]::Round($Stopwatch.Elapsed.TotalSeconds, 2)

    $LogEntry = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | STATUS=OK | FILE=$FileName | SIZE=${SizeMB}MB | DURATION=${ElapsedSec}s | COPY=$SecondOut"
    Add-Content -Path $LogFile -Value $LogEntry

    Write-Host "Backup BERHASIL!" -ForegroundColor Green
    Write-Host "  Lokasi 1 (Utama)    : $PrimaryOut"
    Write-Host "  Lokasi 2 (3-2-1)    : $SecondOut"
    Write-Host "  Ukuran File         : $SizeMB MB"
    Write-Host "  Waktu Backup        : $ElapsedSec detik"
}
catch {
    $ErrLine = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | STATUS=ERROR | $($_.Exception.Message)"
    Add-Content -Path $ErrLogFile -Value $ErrLine
    Write-Error $_.Exception.Message
    exit 1
}
finally {
    if ($ClearedEnvPwd) {
        Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
    }
}
