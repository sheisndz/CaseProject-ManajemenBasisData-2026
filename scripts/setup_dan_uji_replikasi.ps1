<#
.SYNOPSIS
    Setup & Pengujian Lengkap Replikasi Source-Replica Docker (Bab 4.4B - Tabel 24 & 29)
.DESCRIPTION
    Menjalankan 2 kontainer MySQL 8.0 (mysql-source:3307 dan mysql-replica:3308),
    memuat snapshot olist_db dari backups/, mengonfigurasi GTID replication,
    dan mengeksekusi seluruh 6 uji wajib + pembagian beban baca.
#>

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BackupDir   = Join-Path $ProjectRoot "backups"
$RootPwd     = "rootpassword123"
$ReplPwd     = "ReplOlist#2026!"

# 1. Pastikan Docker Engine berjalan
Write-Host "`n=== PERSIAPAN: CEK DOCKER & BERKAS BACKUP ===" -ForegroundColor Cyan
$ErrorActionPreference = "Continue"
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Desktop belum berjalan. Buka Docker Desktop terlebih dahulu, tunggu hingga Engine siap, lalu jalankan ulang skrip ini."
}

$LatestBackup = Get-ChildItem -Path $BackupDir -Filter "olist_db_full_*.sql" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (-not $LatestBackup) {
    throw "Berkas backup olist_db_full_*.sql tidak ditemukan di $BackupDir. Jalankan backup_olist.ps1 dulu."
}
Write-Host "Menggunakan snapshot backup: $($LatestBackup.Name)"

Push-Location $ProjectRoot
try {
    Write-Host "`n=== LANGKAH 1: JALANKAN 2 KONTAINER DOCKER (SOURCE & REPLICA) ===" -ForegroundColor Cyan
    docker compose down -v *> $null
    docker compose up -d
    if ($LASTEXITCODE -ne 0) { throw "docker compose up gagal." }

    function Wait-MySqlReady([string]$Container) {
        # Login sungguhan (bukan mysqladmin ping) agar server init sementara tidak dianggap siap.
        # Wajib sukses 3x berturut-turut supaya lolos dari restart akhir proses inisialisasi.
        $okStreak = 0
        for ($i = 1; $i -le 60; $i++) {
            docker exec -e MYSQL_PWD=$RootPwd $Container mysql -u root -e "SELECT 1" *> $null
            if ($LASTEXITCODE -eq 0) {
                $okStreak++
                if ($okStreak -ge 3) { return }
            } else {
                $okStreak = 0
            }
            Start-Sleep -Seconds 2
        }
        throw "Kontainer $Container tidak kunjung siap setelah 120 detik. Cek: docker logs $Container"
    }

    Write-Host "Menunggu mysql-source dan mysql-replica siap..."
    Wait-MySqlReady "mysql-source"
    Wait-MySqlReady "mysql-replica"
    Write-Host "Kedua kontainer siap!" -ForegroundColor Green

    function Run-DockerSql([string]$Container, [string]$Sql, [string]$Db = "", [switch]$AllowError) {
        $argsList = @("exec", "-i", "-e", "MYSQL_PWD=$RootPwd", $Container, "mysql", "-u", "root", "--default-character-set=utf8mb4", "--table")
        if ($Db) { $argsList += $Db }
        $tmp = [System.IO.Path]::GetTempFileName()
        $out = [System.IO.Path]::GetTempFileName()
        $err = [System.IO.Path]::GetTempFileName()
        try {
            [System.IO.File]::WriteAllText($tmp, $Sql, [System.Text.UTF8Encoding]::new($false))
            $p = Start-Process -FilePath "docker" -ArgumentList $argsList `
                -RedirectStandardInput $tmp -RedirectStandardOutput $out -RedirectStandardError $err `
                -Wait -NoNewWindow -PassThru
            $stdOut = if (Test-Path $out) { Get-Content $out -Raw } else { "" }
            $stdErr = if (Test-Path $err) { Get-Content $err -Raw } else { "" }
            if ($p.ExitCode -ne 0 -and -not $AllowError) {
                throw "SQL di $Container gagal: $stdErr"
            }
            return [PSCustomObject]@{ ExitCode = $p.ExitCode; Out = $stdOut; Err = $stdErr }
        } finally {
            Remove-Item $tmp, $out, $err -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host "`n=== LANGKAH 2: MUAT OLIST_DB & BUAT AKUN REPLIKASI DI SOURCE ===" -ForegroundColor Cyan
    Run-DockerSql "mysql-source" "CREATE DATABASE IF NOT EXISTS olist_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" | Out-Null

    Write-Host "Mengimpor $($LatestBackup.Name) ke mysql-source..."
    docker exec -e MYSQL_PWD=$RootPwd mysql-source sh -c "mysql -u root --default-character-set=utf8mb4 olist_db < /backups/$($LatestBackup.Name)"
    if ($LASTEXITCODE -ne 0) { throw "Impor backup ke mysql-source gagal." }

    Run-DockerSql "mysql-source" @"
CREATE USER IF NOT EXISTS 'repl'@'%' IDENTIFIED BY '$ReplPwd';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%';
FLUSH PRIVILEGES;
SHOW MASTER STATUS;
"@ | ForEach-Object { Write-Host $_.Out }

    Write-Host "`n=== LANGKAH 3 & 4: SALIN DATA AWAL KE REPLICA & HUBUNGKAN REPLIKASI ===" -ForegroundColor Cyan
    $initFileHost = Join-Path $BackupDir "_repl_init_source.sql"
    docker exec -e MYSQL_PWD=$RootPwd mysql-source sh -c "mysqldump -u root --default-character-set=utf8mb4 --single-transaction --routines --triggers --events --set-gtid-purged=ON --databases olist_db --result-file=/backups/_repl_init_source.sql"
    if ($LASTEXITCODE -ne 0) { throw "mysqldump dari source gagal." }

    $errImp = [System.IO.Path]::GetTempFileName()
    try {
        $pImp = Start-Process -FilePath "docker" `
            -ArgumentList @("exec", "-i", "-e", "MYSQL_PWD=$RootPwd", "mysql-replica", "mysql", "-u", "root", "--default-character-set=utf8mb4") `
            -RedirectStandardInput $initFileHost -RedirectStandardError $errImp -Wait -NoNewWindow -PassThru
        if ($pImp.ExitCode -ne 0) {
            throw "Impor snapshot awal ke mysql-replica gagal: $(Get-Content $errImp -Raw)"
        }
    } finally {
        Remove-Item $errImp, $initFileHost -Force -ErrorAction SilentlyContinue
    }

    Run-DockerSql "mysql-replica" @"
STOP REPLICA;
CHANGE REPLICATION SOURCE TO
    SOURCE_HOST = 'mysql-source',
    SOURCE_USER = 'repl',
    SOURCE_PASSWORD = '$ReplPwd',
    SOURCE_AUTO_POSITION = 1,
    GET_SOURCE_PUBLIC_KEY = 1;
START REPLICA;
"@ | Out-Null
    Start-Sleep -Seconds 3

    Write-Host "`n=== UJI 1: STATUS REPLIKASI (SHOW REPLICA STATUS) ===" -ForegroundColor Yellow
    $r1 = Run-DockerSql "mysql-replica" "SHOW REPLICA STATUS\G"
    $r1.Out -split "`n" | Where-Object { $_ -match "Replica_IO_Running:|Replica_SQL_Running:|Seconds_Behind_Source:|Source_Host:|Executed_Gtid_Set:" } | ForEach-Object { Write-Host $_ }

    Write-Host "`n=== UJI 2: SINKRONISASI DATA (INSERT, UPDATE, DELETE) ===" -ForegroundColor Yellow
    $testOrd = "repl_test_ord_000000000000000001"
    Run-DockerSql "mysql-source" @"
INSERT INTO orders (order_id, customer_unique_id, order_status, order_purchase_timestamp, order_estimated_delivery_date)
SELECT '$testOrd', customer_unique_id, 'created', NOW(), DATE_ADD(NOW(), INTERVAL 7 DAY)
FROM customers LIMIT 1;
"@ "olist_db" | Out-Null
    Start-Sleep -Seconds 1
    $chkIns = Run-DockerSql "mysql-replica" "SELECT order_id, order_status FROM orders WHERE order_id = '$testOrd';" "olist_db"
    Write-Host "[Setelah INSERT di source -> cek di replica:]"
    Write-Host $chkIns.Out

    Run-DockerSql "mysql-source" "UPDATE orders SET order_status = 'approved' WHERE order_id = '$testOrd';" "olist_db" | Out-Null
    Start-Sleep -Seconds 1
    $chkUpd = Run-DockerSql "mysql-replica" "SELECT order_id, order_status FROM orders WHERE order_id = '$testOrd';" "olist_db"
    Write-Host "[Setelah UPDATE di source -> cek di replica:]"
    Write-Host $chkUpd.Out

    Run-DockerSql "mysql-source" "DELETE FROM orders WHERE order_id = '$testOrd';" "olist_db" | Out-Null
    Start-Sleep -Seconds 1
    $chkDel = Run-DockerSql "mysql-replica" "SELECT COUNT(*) AS sisa_baris_di_replica FROM orders WHERE order_id = '$testOrd';" "olist_db"
    Write-Host "[Setelah DELETE di source -> cek di replica (membuktikan DELETE ikut tereplikasi):]"
    Write-Host $chkDel.Out

    Write-Host "`n=== UJI 3: PROTEKSI REPLICA (INSERT LANGSUNG DITOLAK) ===" -ForegroundColor Yellow
    Run-DockerSql "mysql-replica" "SET GLOBAL super_read_only = ON;" | Out-Null
    $r3 = Run-DockerSql "mysql-replica" "INSERT INTO product_categories (product_category_name, product_category_name_english) VALUES ('uji_ilegal', 'illegal_test');" "olist_db" -AllowError
    Write-Host "Hasil penulisan langsung di replica (ExitCode=$($r3.ExitCode)):"
    if ($r3.Err) { Write-Host ($r3.Err.Trim()) -ForegroundColor Red }

    Write-Host "`n=== UJI 4: KETERLAMBATAN REPLIKASI (BEBAN TULIS 1.000 BARIS) ===" -ForegroundColor Yellow
    Run-DockerSql "mysql-source" @"
DROP TABLE IF EXISTS repl_beban_uji;
CREATE TABLE repl_beban_uji (id INT AUTO_INCREMENT PRIMARY KEY, catatan VARCHAR(100), waktu TIMESTAMP DEFAULT CURRENT_TIMESTAMP);
DROP PROCEDURE IF EXISTS sp_isi_repl;
DELIMITER //
CREATE PROCEDURE sp_isi_repl()
BEGIN
    DECLARE i INT DEFAULT 1;
    START TRANSACTION;
    WHILE i <= 1000 DO
        INSERT INTO repl_beban_uji (catatan) VALUES (CONCAT('Data uji ke-', i));
        SET i = i + 1;
    END WHILE;
    COMMIT;
END //
DELIMITER ;
CALL sp_isi_repl();
DROP PROCEDURE IF EXISTS sp_isi_repl;
"@ "olist_db" | Out-Null
    $lagOut = Run-DockerSql "mysql-replica" "SHOW REPLICA STATUS\G"
    $lagOut.Out -split "`n" | Where-Object { $_ -match "Seconds_Behind_Source:" } | ForEach-Object { Write-Host $_ }
    Start-Sleep -Seconds 2
    $cntRepl = Run-DockerSql "mysql-replica" "SELECT COUNT(*) AS total_baris_repl_beban_uji FROM repl_beban_uji;" "olist_db"
    Write-Host $cntRepl.Out

    Write-Host "`n=== UJI 5: KETAHANAN (STOP & START ULANG REPLICA) ===" -ForegroundColor Yellow
    Write-Host "Menghentikan mysql-replica..."
    docker stop mysql-replica | Out-Null
    Run-DockerSql "mysql-source" "INSERT INTO repl_beban_uji (catatan) VALUES ('Transaksi_Saat_Replica_Mati');" "olist_db" | Out-Null
    Write-Host "Menyalakan kembali mysql-replica..."
    docker start mysql-replica | Out-Null
    Wait-MySqlReady "mysql-replica"
    Start-Sleep -Seconds 3
    $chkRes = Run-DockerSql "mysql-replica" "SELECT * FROM repl_beban_uji WHERE catatan = 'Transaksi_Saat_Replica_Mati';" "olist_db"
    Write-Host "[Data yang ditulis di source saat replica mati -> otomatis tersinkron:]"
    Write-Host $chkRes.Out

    Write-Host "`n=== UJI 6A: PEMANFAATAN REPLICA UNTUK QUERY BACA (LOAD OFFLOAD) ===" -ForegroundColor Yellow
    $srcQ1 = (Run-DockerSql "mysql-source" "SHOW GLOBAL STATUS LIKE 'Com_select';").Out
    Run-DockerSql "mysql-replica" "SELECT * FROM v_ringkasan_penjualan LIMIT 5;" "olist_db" | ForEach-Object { Write-Host $_.Out }
    $repQ  = (Run-DockerSql "mysql-replica" "SHOW GLOBAL STATUS LIKE 'Com_select';").Out
    $srcQ2 = (Run-DockerSql "mysql-source" "SHOW GLOBAL STATUS LIKE 'Com_select';").Out
    Write-Host "Com_select di Source (sebelum & sesudah query baca di Replica):"
    Write-Host ($srcQ1.Trim() + "`n" + $srcQ2.Trim())
    Write-Host "Com_select di Replica (menangani query baca laporan):"
    Write-Host ($repQ.Trim())

    Write-Host "`n=== UJI 6B: FAILOVER MANUAL (PROMOSI REPLICA MENJADI SOURCE) ===" -ForegroundColor Yellow
    Run-DockerSql "mysql-replica" @"
STOP REPLICA;
RESET REPLICA ALL;
SET GLOBAL super_read_only = OFF;
SET GLOBAL read_only = OFF;
INSERT INTO repl_beban_uji (catatan) VALUES ('Failover_Promosi_Berhasil');
SELECT * FROM repl_beban_uji WHERE catatan = 'Failover_Promosi_Berhasil';
"@ "olist_db" | ForEach-Object { Write-Host $_.Out }

    Write-Host "`nSEMUA PENGUJIAN REPLIKASI 4.4B SELESAI!" -ForegroundColor Green
}
finally {
    Pop-Location
}
