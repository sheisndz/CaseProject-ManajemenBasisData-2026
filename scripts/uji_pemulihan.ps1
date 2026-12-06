<#
.SYNOPSIS
    Pengujian Restore Full & Point-in-Time Recovery (PITR) Bab 4.2
.DESCRIPTION
    1. Mengukur waktu aktual full restore dari berkas backup terbaru ke database uji
       'olist_db_restore', lalu menjalankan 9_verifikasi_restore.sql.
    2. Mensimulasikan transaksi sah (T1 -> T_Aman) lalu kesalahan penghapusan (T3),
       kemudian menguji Point-in-Time Recovery (PITR) menggunakan mysqlbinlog
       ke 'olist_db_restore' dengan --stop-datetime dan --rewrite-db.
#>

param(
    [string]$SourceDb       = "olist_db",
    [string]$RestoreDb      = "olist_db_restore",
    [string]$MySqlHost      = "127.0.0.1",
    [int]$MySqlPort         = 3306,
    [string]$MySqlUser      = "root",
    [string]$MySqlPassword  = ""
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BackupDir   = Join-Path $ProjectRoot "backups"
$VerifySql   = Join-Path $ProjectRoot "sql\9_verifikasi_restore.sql"

# 1. Cari berkas full backup terbaru
$LatestBackup = Get-ChildItem -Path $BackupDir -Filter "${SourceDb}_full_*.sql" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (-not $LatestBackup) {
    throw "Belum ada berkas backup '${SourceDb}_full_*.sql' di $BackupDir. Jalankan backup_olist.ps1 dulu."
}

# 2. Cari binary mysql.exe dan mysqlbinlog.exe versi 8.0
$MySqlExe = @(
    "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe",
    "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

$BinlogExe = @(
    "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqlbinlog.exe",
    "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysqlbinlog.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $MySqlExe -or -not $BinlogExe) {
    throw "mysql.exe atau mysqlbinlog.exe tidak ditemukan."
}

# 3. Kredensial aman
$ClearedEnvPwd = $false
if ($MySqlPassword) {
    $env:MYSQL_PWD = $MySqlPassword
    $ClearedEnvPwd = $true
} elseif (-not $env:MYSQL_PWD) {
    $secPwd = Read-Host "Masukkan password MySQL untuk user '$MySqlUser'" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPwd)
    try {
        $env:MYSQL_PWD = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        $ClearedEnvPwd = $true
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

$CommonArgs = @("--host=$MySqlHost", "--port=$MySqlPort", "--user=$MySqlUser", "--default-character-set=utf8mb4")

function Invoke-MySqlQuery([string]$Query, [string]$Db = "") {
    $argsList = $CommonArgs + @("-N", "-B")
    if ($Db) { $argsList += $Db }
    $argsList += @("-e", $Query)
    $out = & $MySqlExe @argsList
    if ($LASTEXITCODE -ne 0) { throw "Query gagal: $Query" }
    return $out
}

function Invoke-MySqlFile([string]$FilePath, [string]$Db) {
    $errLog = [System.IO.Path]::GetTempFileName()
    try {
        $argsList = $CommonArgs + @($Db)
        $proc = Start-Process -FilePath $MySqlExe -ArgumentList $argsList `
            -RedirectStandardInput $FilePath -RedirectStandardError $errLog `
            -Wait -NoNewWindow -PassThru
        if ($proc.ExitCode -ne 0) {
            $errText = Get-Content $errLog -Raw
            throw "Eksekusi file SQL gagal (exit $($proc.ExitCode)): $errText"
        }
    } finally {
        Remove-Item $errLog -Force -ErrorAction SilentlyContinue
    }
}

try {
    Write-Host "`n=== SKENARIO 1: UJI FULL RESTORE KE '$RestoreDb' ===" -ForegroundColor Cyan
    Write-Host "Berkas backup: $($LatestBackup.Name)"

    Invoke-MySqlQuery "DROP DATABASE IF EXISTS $RestoreDb; CREATE DATABASE $RestoreDb CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

    $swFull = [System.Diagnostics.Stopwatch]::StartNew()
    Invoke-MySqlFile -FilePath $LatestBackup.FullName -Db $RestoreDb
    $swFull.Stop()
    $fullSec = [math]::Round($swFull.Elapsed.TotalSeconds, 2)

    Write-Host "Full restore SELESAI dalam $fullSec detik (Target RTO: 3600 detik / 1 jam)." -ForegroundColor Green

    Write-Host "`n--- Verifikasi Jumlah Baris & Objek ($SourceDb vs $RestoreDb) ---" -ForegroundColor Yellow
    $verifyArgs = $CommonArgs + @("--table")
    Get-Content $VerifySql -Raw -Encoding UTF8 | & $MySqlExe @verifyArgs
    if ($LASTEXITCODE -ne 0) { throw "Verifikasi restore gagal." }

    Write-Host "`n=== SKENARIO 2: UJI POINT-IN-TIME RECOVERY (PITR) ===" -ForegroundColor Cyan
    # Rotasi binary log agar file log uji bersih & ringkas
    Invoke-MySqlQuery "FLUSH BINARY LOGS;"
    $ActiveBinlog = (Invoke-MySqlQuery "SHOW BINARY LOGS;" | Select-Object -Last 1).Split("`t")[0].Trim()
    $TStart = (Invoke-MySqlQuery "SELECT DATE_FORMAT(NOW(), '%Y-%m-%d %H:%i:%s');").Trim()
    Write-Host "Binary log aktif : $ActiveBinlog"
    Write-Host "Waktu mulai (T1) : $TStart"

    # Transaksi sah: sisipkan 1 order uji ke olist_db
    $TestOrderId = "pitr_test_order_0000000000000001"
    Invoke-MySqlQuery "DELETE FROM orders WHERE order_id = '$TestOrderId';" $SourceDb | Out-Null
    Invoke-MySqlQuery @"
INSERT INTO orders (order_id, customer_unique_id, order_status, order_purchase_timestamp, order_estimated_delivery_date)
SELECT '$TestOrderId', customer_unique_id, 'created', NOW(), DATE_ADD(NOW(), INTERVAL 7 DAY)
FROM customers LIMIT 1;
"@ $SourceDb | Out-Null

    Start-Sleep -Seconds 2
    $TAman = (Invoke-MySqlQuery "SELECT DATE_FORMAT(NOW(), '%Y-%m-%d %H:%i:%s');").Trim()
    Write-Host "Transaksi sah berhasil. Batas aman PITR (T_Aman): $TAman"

    # Jeda 2 detik lalu simulasi kesalahan penghapusan data
    Start-Sleep -Seconds 2
    $TSalah = (Invoke-MySqlQuery "SELECT DATE_FORMAT(NOW(), '%Y-%m-%d %H:%i:%s');").Trim()
    Invoke-MySqlQuery "DELETE FROM orders WHERE order_id = '$TestOrderId';" $SourceDb | Out-Null
    Write-Host "Simulasi kesalahan (DELETE keliru) dilakukan pada: $TSalah" -ForegroundColor Yellow

    # Jalankan PITR ke olist_db_restore hanya sampai $TAman
    $PitrSql = Join-Path $env:TEMP "pitr_replay_${RestoreDb}.sql"
    $swPitr = [System.Diagnostics.Stopwatch]::StartNew()

    & $BinlogExe `
        --read-from-remote-server `
        --host=$MySqlHost `
        --port=$MySqlPort `
        --user=$MySqlUser `
        --start-datetime="$TStart" `
        --stop-datetime="$TAman" `
        --rewrite-db="${SourceDb}->${RestoreDb}" `
        --result-file="$PitrSql" `
        $ActiveBinlog

    if ($LASTEXITCODE -ne 0) { throw "mysqlbinlog gagal dengan exit code $LASTEXITCODE." }

    Invoke-MySqlFile -FilePath $PitrSql -Db $RestoreDb
    $swPitr.Stop()
    $pitrSec = [math]::Round($swPitr.Elapsed.TotalSeconds, 2)
    Remove-Item $PitrSql -Force -ErrorAction SilentlyContinue

    # Bersihkan jejak uji di log_audit olist_db agar database utama tetap bersih
    Invoke-MySqlQuery "DELETE FROM log_audit WHERE keterangan LIKE '%$TestOrderId%';" $SourceDb | Out-Null

    Write-Host "`n--- Hasil Uji PITR (Durasi: $pitrSec detik) ---" -ForegroundColor Green
    & $MySqlExe @CommonArgs --table -e @"
SELECT '$SourceDb (setelah kesalahan DELETE)' AS kondisi_database,
       COUNT(*) AS keberadaan_order_uji
FROM ${SourceDb}.orders WHERE order_id = '$TestOrderId'
UNION ALL
SELECT '$RestoreDb (dipulihkan PITR s.d. $TAman)',
       COUNT(*)
FROM ${RestoreDb}.orders WHERE order_id = '$TestOrderId';
"@
}
finally {
    if ($ClearedEnvPwd) {
        Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
    }
}
