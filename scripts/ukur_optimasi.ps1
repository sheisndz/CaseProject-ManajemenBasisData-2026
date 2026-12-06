<#
.SYNOPSIS
    Pengukuran Otomatis Performa Query Sebelum & Sesudah Optimasi (Bab 4.3)
.DESCRIPTION
    Menjalankan Q1-Q4 masing-masing 10 kali pada kondisi SEBELUM optimasi dan
    SESUDAH optimasi (mengabaikan eksekusi ke-1 sebagai warm-up cache, lalu
    menghitung rata-rata eksekusi ke-2 s.d. ke-10 dalam milidetik), sekaligus
    mencatat estimasi baris EXPLAIN dan menghitung persentase peningkatan.
#>

param(
    [string]$DatabaseName   = "olist_db",
    [string]$MySqlHost      = "127.0.0.1",
    [int]$MySqlPort         = 3306,
    [string]$MySqlUser      = "root",
    [string]$MySqlPassword  = ""
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ConfigAuth  = Join-Path $ProjectRoot "config\backup_auth.cnf"

$MySqlExe = @(
    "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe",
    "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $MySqlExe) { throw "mysql.exe tidak ditemukan." }

$ClearedEnvPwd = $false
$AuthArgs = @()
if (Test-Path $ConfigAuth) {
    $AuthArgs = @("--defaults-extra-file=$ConfigAuth")
} else {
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
    $AuthArgs = @("--user=$MySqlUser")
}

$BaseArgs = $AuthArgs + @("--host=$MySqlHost", "--port=$MySqlPort", "--default-character-set=utf8mb4")

function Invoke-SqlScalar([string]$SqlText, [string]$Db = $DatabaseName) {
    $tmp = [System.IO.Path]::GetTempFileName()
    $err = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $SqlText, [System.Text.UTF8Encoding]::new($false))
        $argsList = $BaseArgs + @("-N", "-B", $Db)
        $out = [System.IO.Path]::GetTempFileName()
        $p = Start-Process -FilePath $MySqlExe -ArgumentList $argsList `
            -RedirectStandardInput $tmp -RedirectStandardOutput $out -RedirectStandardError $err `
            -Wait -NoNewWindow -PassThru
        if ($p.ExitCode -ne 0) {
            $rawErr = if (Test-Path $err) { Get-Content $err -Raw } else { "" }
            $errTxt = if ($rawErr) { $rawErr.Trim() } else { "Exit code $($p.ExitCode)" }
            throw "MySQL gagal: $errTxt"
        }
        $lines = Get-Content $out
        return ($lines | Select-Object -Last 1)
    } finally {
        Remove-Item $tmp, $err, $out -Force -ErrorAction SilentlyContinue
    }
}

function Measure-Query10x([string]$QuerySql) {
    # Jalankan 10x dalam satu sesi MySQL agar bebas overhead spawn proses.
    # Run ke-1 = warm-up; rata-rata dihitung dari run ke-2 s.d. ke-10 (9 eksekusi).
    $cleanSql = $QuerySql.Trim().TrimEnd(';')
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("SET @t0 = SYSDATE(6);")
    [void]$sb.AppendLine($cleanSql + ";")
    [void]$sb.AppendLine("SET @t_warmup = TIMESTAMPDIFF(MICROSECOND, @t0, SYSDATE(6));")

    for ($i = 1; $i -le 9; $i++) {
        [void]$sb.AppendLine("SET @s$i = SYSDATE(6);")
        [void]$sb.AppendLine($cleanSql + ";")
        [void]$sb.AppendLine("SET @d$i = TIMESTAMPDIFF(MICROSECOND, @s$i, SYSDATE(6)) / 1000.0;")
    }
    [void]$sb.AppendLine("SELECT ROUND((@d1+@d2+@d3+@d4+@d5+@d6+@d7+@d8+@d9)/9.0, 2) AS avg_ms;")

    $lastLine = Invoke-SqlScalar $sb.ToString()
    return [double]$lastLine
}

function Get-ExplainSummary([string]$QuerySql) {
    $sql = "EXPLAIN " + $QuerySql.Trim().TrimEnd(';') + ";"
    $tmp = [System.IO.Path]::GetTempFileName()
    $out = [System.IO.Path]::GetTempFileName()
    $err = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $sql, [System.Text.UTF8Encoding]::new($false))
        $argsList = $BaseArgs + @("-N", "-B", $DatabaseName)
        $p = Start-Process -FilePath $MySqlExe -ArgumentList $argsList `
            -RedirectStandardInput $tmp -RedirectStandardOutput $out -RedirectStandardError $err `
            -Wait -NoNewWindow -PassThru
        if ($p.ExitCode -ne 0) { throw (Get-Content $err -Raw) }
        $firstRow = (Get-Content $out | Select-Object -First 1).Split("`t")
        # Kolom EXPLAIN: 0:id,1:select_type,2:table,3:partitions,4:type,5:possible_keys,6:key,7:key_len,8:ref,9:rows,10:filtered,11:Extra
        return [PSCustomObject]@{
            Type  = $firstRow[4]
            Key   = if ($firstRow[6] -eq "NULL") { "-" } else { $firstRow[6] }
            Rows  = [int64]$firstRow[9]
        }
    } finally {
        Remove-Item $tmp, $out, $err -Force -ErrorAction SilentlyContinue
    }
}

$Q1 = @"
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20
"@

$Q2 = @"
SELECT o.order_id, o.order_purchase_timestamp, oi.product_id, oi.price, oi.freight_value
FROM orders o
INNER JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_purchase_timestamp BETWEEN '2018-08-01 00:00:00' AND '2018-08-07 23:59:59'
  AND o.order_status = 'delivered'
ORDER BY oi.price DESC
LIMIT 20
"@

$Q3 = @"
SELECT seller_id, COUNT(*) AS total_item, ROUND(SUM(price), 2) AS total_omzet
FROM order_items
WHERE price >= 1000.00
GROUP BY seller_id
ORDER BY total_omzet DESC
LIMIT 20
"@

$Q4Before = @"
SELECT COUNT(*) AS jumlah_pesanan,
       MIN(order_purchase_timestamp) AS awal,
       MAX(order_purchase_timestamp) AS akhir
FROM orders
WHERE DATE_FORMAT(order_purchase_timestamp, '%Y-%m') = '2018-08'
"@

$Q4After = @"
SELECT COUNT(*) AS jumlah_pesanan,
       MIN(order_purchase_timestamp) AS awal,
       MAX(order_purchase_timestamp) AS akhir
FROM orders
WHERE order_purchase_timestamp >= '2018-08-01 00:00:00'
  AND order_purchase_timestamp <  '2018-09-01 00:00:00'
"@

try {
    Write-Host "`n=== TAHAP 1: BERSIHKAN INDEKS & UKUR BASELINE (10x PER QUERY) ===" -ForegroundColor Cyan
    $dropSql = @"
DROP PROCEDURE IF EXISTS sp_drop_idx_tmp;
DELIMITER //
CREATE PROCEDURE sp_drop_idx_tmp(IN p_tbl VARCHAR(64), IN p_idx VARCHAR(64))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = '$DatabaseName' AND TABLE_NAME = p_tbl AND INDEX_NAME = p_idx) THEN
        SET @d = CONCAT('DROP INDEX ', p_idx, ' ON ', p_tbl);
        PREPARE s FROM @d; EXECUTE s; DEALLOCATE PREPARE s;
    END IF;
END //
DELIMITER ;
CALL sp_drop_idx_tmp('orders',      'idx_orders_status_purchase');
CALL sp_drop_idx_tmp('orders',      'idx_orders_purchase_ts');
CALL sp_drop_idx_tmp('order_items', 'idx_order_items_order_price');
CALL sp_drop_idx_tmp('order_items', 'idx_order_items_price_seller');
DROP PROCEDURE IF EXISTS sp_drop_idx_tmp;
ANALYZE TABLE orders, order_items;
SELECT 'OK';
"@
    Invoke-SqlScalar $dropSql | Out-Null

    $cases = @(
        @{ Kode = "Q1 (WHERE+ORDER BY)";   Before = $Q1;       After = $Q1;       Teknik = "Indeks komposit (order_status, order_purchase_timestamp)" },
        @{ Kode = "Q2 (JOIN+WHERE+ORDER)"; Before = $Q2;       After = $Q2;       Teknik = "Indeks komposit orders + covering index order_items" },
        @{ Kode = "Q3 (GROUP BY+SUM)";     Before = $Q3;       After = $Q3;       Teknik = "Covering index (price, seller_id)" },
        @{ Kode = "Q4 (DATE_FORMAT->Range)"; Before = $Q4Before; After = $Q4After; Teknik = "Indeks order_purchase_timestamp + Query Rewrite SARGable" }
    )

    $beforeStats = @{}
    foreach ($c in $cases) {
        $exp = Get-ExplainSummary $c.Before
        $ms  = Measure-Query10x $c.Before
        $beforeStats[$c.Kode] = @{ Type = $exp.Type; Key = $exp.Key; Rows = $exp.Rows; Ms = $ms }
        Write-Host ("  [Sebelum] {0,-24} | type={1,-5} | rows={2,7} | avg={3,7} ms" -f $c.Kode, $exp.Type, $exp.Rows, $ms)
    }

    Write-Host "`n=== TAHAP 2: PASANG INDEKS & UKUR SESUDAH OPTIMASI (10x PER QUERY) ===" -ForegroundColor Cyan
    $createIdxSql = @"
CREATE INDEX idx_orders_status_purchase   ON orders (order_status, order_purchase_timestamp);
CREATE INDEX idx_order_items_order_price  ON order_items (order_id, price, product_id, freight_value);
CREATE INDEX idx_order_items_price_seller ON order_items (price, seller_id);
CREATE INDEX idx_orders_purchase_ts       ON orders (order_purchase_timestamp);
ANALYZE TABLE orders, order_items;
SELECT 'OK';
"@
    Invoke-SqlScalar $createIdxSql | Out-Null

    $results = @()
    foreach ($c in $cases) {
        $b   = $beforeStats[$c.Kode]
        $exp = Get-ExplainSummary $c.After
        $ms  = Measure-Query10x $c.After
        $pctTime = if ($b.Ms -gt 0) { [math]::Round((($b.Ms - $ms) / $b.Ms) * 100, 1) } else { 0 }
        $pctRows = if ($b.Rows -gt 0) { [math]::Round((($b.Rows - $exp.Rows) / $b.Rows) * 100, 1) } else { 0 }

        Write-Host ("  [Sesudah] {0,-24} | type={1,-5} | rows={2,7} | avg={3,7} ms | speed +{4}%" -f $c.Kode, $exp.Type, $exp.Rows, $ms, $pctTime) -ForegroundColor Green

        $results += [PSCustomObject]@{
            Query            = $c.Kode
            Type_Sebelum     = $b.Type
            Type_Sesudah     = $exp.Type
            Baris_Sebelum    = $b.Rows
            Baris_Sesudah    = $exp.Rows
            Hemat_Baris_Pct  = "$pctRows%"
            Waktu_Sebelum_ms = "$($b.Ms) ms"
            Waktu_Sesudah_ms = "$ms ms"
            Peningkatan_Pct  = "$pctTime%"
            Teknik           = $c.Teknik
        }
    }

    Write-Host "`n=== RINGKASAN UNTUK TABEL 20 & TABEL ILUSTRASI LAPORAN 4.3 ===" -ForegroundColor Yellow
    $results | Format-Table -AutoSize
}
finally {
    if ($ClearedEnvPwd) {
        Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
    }
}
