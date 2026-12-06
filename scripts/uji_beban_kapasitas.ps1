<#
.SYNOPSIS
    Perhitungan Kapasitas, Grafik Proyeksi, dan Uji Beban mysqlslap (Bab 4.4A)
.DESCRIPTION
    1. Mengambil total baris dan ukuran (MB) aktual dari information_schema.TABLES
       untuk tabel inti olist_db.
    2. Menghitung proyeksi kebutuhan kapasitas Tahun 1 & Tahun 3 berdasarkan data
       pertumbuhan historis Bab 2.4 (+135.07%/tahun: 2.871 -> 6.749 pesanan/bulan),
       lalu membuat grafik PNG di backups/grafik_proyeksi_kapasitas.png.
    3. Menjalankan uji beban bertahap dengan mysqlslap (10, 50, 100, 140 koneksi)
       dan merekam TPS, waktu respons (ms), CPU (%), serta Memori (%) untuk Tabel 23.
#>

param(
    [string]$DatabaseName   = "olist_db",
    [string]$MySqlHost      = "127.0.0.1",
    [int]$MySqlPort         = 3306,
    [string]$MySqlUser      = "root",
    [string]$MySqlPassword  = "",
    [int]$NumQueries        = 1500,
    [int]$Iterations        = 3
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ConfigAuth  = Join-Path $ProjectRoot "config\backup_auth.cnf"
$ChartScript = Join-Path $PSScriptRoot "plot_proyeksi_4_4.py"
$ChartOut    = Join-Path $ProjectRoot "backups\grafik_proyeksi_kapasitas.png"

$MySqlExe = @(
    "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe",
    "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

$SlapExe = @(
    "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqlslap.exe",
    "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysqlslap.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $MySqlExe -or -not $SlapExe) {
    throw "mysql.exe atau mysqlslap.exe tidak ditemukan."
}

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

$BaseArgs = $AuthArgs + @("--host=$MySqlHost", "--port=$MySqlPort")

try {
    Write-Host "`n=== BAGIAN 1: UKURAN AKTUAL & PROYEKSI KAPASITAS (BAB 2.4) ===" -ForegroundColor Cyan

    $sizeQuery = @"
ANALYZE TABLE geolocation, product_categories, customers, sellers, products, orders, order_items, order_payments, order_reviews, app_users, log_audit;
SELECT CONCAT(
    IFNULL(SUM(table_rows), 0), '|',
    ROUND(IFNULL(SUM(data_length + index_length), 0) / 1024 / 1024, 2)
)
FROM information_schema.TABLES
WHERE table_schema = '$DatabaseName'
  AND table_type = 'BASE TABLE'
  AND table_name NOT LIKE 'stg_%'
  AND table_name <> 'log_transaksi_partisi';
"@

    $tmpSql = [System.IO.Path]::GetTempFileName()
    $tmpOut = [System.IO.Path]::GetTempFileName()
    $tmpErr = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmpSql, $sizeQuery, [System.Text.UTF8Encoding]::new($false))
        $p = Start-Process -FilePath $MySqlExe -ArgumentList ($BaseArgs + @("-N", "-B", $DatabaseName)) `
            -RedirectStandardInput $tmpSql -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr `
            -Wait -NoNewWindow -PassThru
        if ($p.ExitCode -ne 0) {
            $e = Get-Content $tmpErr -Raw
            throw "Query kapasitas gagal: $e"
        }
        $last = (Get-Content $tmpOut | Select-Object -Last 1).Trim()
    } finally {
        Remove-Item $tmpSql, $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    }

    $parts = $last.Split("|")
    $baseRows = [double]$parts[0]
    $baseMb   = [double]$parts[1]

    # Laju pertumbuhan tahunan historis Bab 2.4: (6749 - 2871) / 2871 = 1.350749 (135.07%)
    $rate = (6749.0 - 2871.0) / 2871.0

    $projRows = @()
    foreach ($item in @(
        @{ Label = "Saat Ini (Tahun 0)"; N = 0; Spec = "2 vCPU / 2 GB RAM" },
        @{ Label = "Tahun 1";            N = 1; Spec = "2 vCPU / 4 GB RAM" },
        @{ Label = "Tahun 3";            N = 3; Spec = "4 vCPU / 8 GB RAM" }
    )) {
        $factor = [math]::Pow((1.0 + $rate), $item.N)
        $rEst   = [math]::Round($baseRows * $factor, 0)
        $gbEst  = [math]::Round(($baseMb * $factor) / 1024.0, 3)
        $projRows += [PSCustomObject]@{
            Periode          = $item.Label
            Jumlah_Baris     = ("{0:N0}" -f $rEst)
            Penyimpanan_GB   = "$gbEst GB"
            Memori_CPU       = $item.Spec
        }
    }

    Write-Host ("Total Tabel Inti Saat Ini: {0:N0} baris | {1} MB ({2} GB)" -f $baseRows, $baseMb, [math]::Round($baseMb/1024.0, 3))
    Write-Host ("Laju Pertumbuhan Tahunan (Bab 2.4: 2.871 -> 6.749 pesanan/bulan): +{0}%" -f [math]::Round($rate * 100, 2))
    $projRows | Format-Table -AutoSize

    # Buat grafik PNG
    if (Get-Command python -ErrorAction SilentlyContinue) {
        python $ChartScript $ChartOut $baseMb $baseRows ([math]::Round($rate, 4))
    }

    Write-Host "`n=== BAGIAN 2: UJI BEBAN BERTAHAP MYSQLSLAP (10, 50, 100, 140 KONEKSI) ===" -ForegroundColor Cyan
    $slapQuery = "SELECT o.order_id, o.order_status, oi.price FROM orders o INNER JOIN order_items oi ON o.order_id = oi.order_id WHERE o.order_status = 'delivered' AND o.order_purchase_timestamp >= '2018-08-01 00:00:00' LIMIT 20;"
    $slapQueryFile = Join-Path $ProjectRoot "backups\_tmp_slap_query.sql"
    [System.IO.File]::WriteAllText($slapQueryFile, $slapQuery, [System.Text.UTF8Encoding]::new($false))

    $loadResults = @()
    try {
      foreach ($c in @(10, 50, 100, 140)) {
        Write-Host "  Menjalankan mysqlslap pada $c koneksi ($NumQueries query x $Iterations iterasi)..."
        $slapOutFile = [System.IO.Path]::GetTempFileName()
        $slapErrFile = [System.IO.Path]::GetTempFileName()
        try {
            $slapArgs = $BaseArgs + @(
                "--create-schema=$DatabaseName",
                "--no-drop",
                "--concurrency=$c",
                "--iterations=$Iterations",
                "--number-of-queries=$NumQueries",
                "--query=`"$slapQueryFile`""
            )

            $proc = Start-Process -FilePath $SlapExe -ArgumentList $slapArgs `
                -RedirectStandardOutput $slapOutFile -RedirectStandardError $slapErrFile `
                -NoNewWindow -PassThru
            $null = $proc.Handle

            $cpuSamples = @()
            while (-not $proc.HasExited) {
                $cpuVal = (Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
                if ($null -ne $cpuVal) { $cpuSamples += [double]$cpuVal }
                Start-Sleep -Milliseconds 300
            }
            $proc.WaitForExit()

            if ($null -ne $proc.ExitCode -and $proc.ExitCode -ne 0) {
                $rawErr = if (Test-Path $slapErrFile) { Get-Content $slapErrFile -Raw } else { "" }
                $errTxt = if ($rawErr) { $rawErr.Trim() } else { "ExitCode=$($proc.ExitCode)" }
                throw "mysqlslap gagal pada koneksi $c : $errTxt"
            }

            if ($cpuSamples.Count -eq 0) {
                $cpuSamples += [double](Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
            }
            $avgCpu = [math]::Round(($cpuSamples | Measure-Object -Average).Average, 1)

            $os = Get-CimInstance Win32_OperatingSystem
            $memPct = [math]::Round((($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize) * 100.0, 1)

            $outText = Get-Content $slapOutFile -Raw
            $m = [regex]::Match($outText, 'Average number of seconds to run all queries:\s*([0-9.]+)')
            if (-not $m.Success) {
                throw "Tidak bisa membaca durasi dari output mysqlslap:`n$outText"
            }
            $avgSec = [double]$m.Groups[1].Value
            $tps    = if ($avgSec -gt 0) { [math]::Round($NumQueries / $avgSec, 1) } else { 0 }
            $respMs = [math]::Round(($avgSec * 1000.0 * $c) / $NumQueries, 2)

            $loadResults += [PSCustomObject]@{
                Jumlah_Koneksi      = $c
                Rata_Waktu_Batch_s  = $avgSec
                Transaksi_per_Detik = $tps
                Waktu_Respons_ms    = $respMs
                CPU_Persen          = "$avgCpu%"
                Memori_Persen       = "$memPct%"
            }
        } finally {
            Remove-Item $slapOutFile, $slapErrFile -Force -ErrorAction SilentlyContinue
        }
      }
    } finally {
        Remove-Item $slapQueryFile -Force -ErrorAction SilentlyContinue
    }

    Write-Host "`n=== RINGKASAN UNTUK TABEL 23 (HASIL UJI BEBAN) ===" -ForegroundColor Yellow
    $loadResults | Format-Table -AutoSize
}
finally {
    if ($ClearedEnvPwd) {
        Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
    }
}
