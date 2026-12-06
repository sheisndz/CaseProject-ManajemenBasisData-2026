-- ============================================================================
-- FILE: 04_query_informasi.sql
-- PERAN: Orang 2 - Query & Logic Developer (Sub-bab 3.4)
-- DATABASE: olist_db (Skema 3NF 9 Tabel sesuai Bab 2.6 & 2.7)
-- DBMS: MySQL 8.0 (InnoDB, utf8mb4)
-- ============================================================================

USE olist_db;

-- ----------------------------------------------------------------------------
-- Query 1: Daftar 20 pesanan terbaru berstatus canceled atau unavailable
-- Teknik SQL: SELECT, WHERE, IN, ORDER BY, LIMIT
-- Kebutuhan: Memantau pesanan gagal/dibatalkan terbaru (K-02)
-- ----------------------------------------------------------------------------
SELECT
    order_id,
    customer_unique_id,
    order_status,
    order_purchase_timestamp
FROM orders
WHERE order_status IN ('canceled', 'unavailable')
ORDER BY order_purchase_timestamp DESC
LIMIT 20;

-- ----------------------------------------------------------------------------
-- Query 2: Daftar 20 item pesanan termahal beserta kategori (EN) & asal penjual
-- Teknik SQL: INNER JOIN multi-tabel, ORDER BY, LIMIT
-- Kebutuhan: Identifikasi produk bernilai tinggi dan lokasi penjual (K-02)
-- ----------------------------------------------------------------------------
SELECT
    oi.order_id,
    oi.order_item_id,
    p.product_id,
    pc.product_category_name_english AS kategori,
    g.geolocation_state AS asal_penjual,
    oi.price,
    oi.freight_value
FROM order_items oi
INNER JOIN products p ON oi.product_id = p.product_id
INNER JOIN product_categories pc ON p.product_category_name = pc.product_category_name
INNER JOIN sellers s ON oi.seller_id = s.seller_id
INNER JOIN geolocation g ON s.seller_zip_code_prefix = g.zip_code_prefix
ORDER BY oi.price DESC
LIMIT 20;

-- ----------------------------------------------------------------------------
-- Query 3: Rekap pesanan yang belum memiliki detail item per status pesanan
-- Teknik SQL: LEFT JOIN, IS NULL, GROUP BY, ORDER BY
-- Kebutuhan: Mendeteksi pesanan tanpa item akibat pembatalan/kendala sistem
-- ----------------------------------------------------------------------------
SELECT
    o.order_status,
    COUNT(*) AS jumlah_pesanan_tanpa_item
FROM orders o
LEFT JOIN order_items oi ON o.order_id = oi.order_id
WHERE oi.order_id IS NULL
GROUP BY o.order_status
ORDER BY jumlah_pesanan_tanpa_item DESC;

-- ----------------------------------------------------------------------------
-- Query 4: Kategori produk dengan omzet tertinggi (minimal 500 item terjual)
-- Teknik SQL: INNER JOIN, GROUP BY, HAVING, COUNT, SUM, AVG
-- Kebutuhan: Analisis omzet dan rata-rata ongkir per kategori produk (K-02)
-- ----------------------------------------------------------------------------
SELECT
    pc.product_category_name_english AS kategori,
    COUNT(*) AS total_item_terjual,
    ROUND(SUM(oi.price), 2) AS total_omzet,
    ROUND(AVG(oi.freight_value), 2) AS rata_rata_ongkir
FROM order_items oi
INNER JOIN products p ON oi.product_id = p.product_id
INNER JOIN product_categories pc ON p.product_category_name = pc.product_category_name
GROUP BY pc.product_category_name_english
HAVING COUNT(*) >= 500
ORDER BY total_omzet DESC
LIMIT 15;

-- ----------------------------------------------------------------------------
-- Query 5: Distribusi metode pembayaran, rata-rata cicilan, & persentase nilai
-- Teknik SQL: GROUP BY, fungsi agregat, Scalar Subquery
-- Kebutuhan: Analisis distribusi metode pembayaran pelanggan (K-02)
-- ----------------------------------------------------------------------------
SELECT
    payment_type,
    COUNT(*) AS jumlah_transaksi,
    ROUND(AVG(payment_installments), 2) AS rata_rata_cicilan,
    ROUND(SUM(payment_value), 2) AS total_nilai,
    ROUND(
        SUM(payment_value) * 100.0 /
        (SELECT SUM(payment_value) FROM order_payments),
        2
    ) AS persentase_nilai
FROM order_payments
GROUP BY payment_type
ORDER BY total_nilai DESC;

-- ----------------------------------------------------------------------------
-- Query 6: Produk populer (>= 20 terjual) dengan harga di atas rata-rata kategorinya
-- Teknik SQL: Correlated Subquery, CTE (WITH), INNER JOIN, GROUP BY, HAVING
-- Kebutuhan: Identifikasi produk segmen premium di tiap kategori (K-02)
-- ----------------------------------------------------------------------------
WITH rata_produk AS (
    SELECT
        p.product_id,
        p.product_category_name,
        pc.product_category_name_english AS kategori,
        COUNT(*) AS jumlah_terjual,
        AVG(oi.price) AS rata_harga_produk
    FROM order_items oi
    INNER JOIN products p ON oi.product_id = p.product_id
    INNER JOIN product_categories pc ON p.product_category_name = pc.product_category_name
    WHERE p.product_category_name <> 'uncategorized'
    GROUP BY p.product_id, p.product_category_name, pc.product_category_name_english
    HAVING COUNT(*) >= 20
),
rata_kategori AS (
    SELECT
        p2.product_category_name,
        AVG(oi2.price) AS rata_harga_kategori
    FROM order_items oi2
    INNER JOIN products p2 ON oi2.product_id = p2.product_id
    GROUP BY p2.product_category_name
)
SELECT
    rp.product_id,
    rp.kategori,
    rp.jumlah_terjual,
    ROUND(rp.rata_harga_produk, 2) AS rata_harga_produk
FROM rata_produk rp
WHERE rp.rata_harga_produk > (
    SELECT rk.rata_harga_kategori
    FROM rata_kategori rk
    WHERE rk.product_category_name = rp.product_category_name
)
ORDER BY rp.rata_harga_produk DESC
LIMIT 20;

-- ----------------------------------------------------------------------------
-- Query 7: Rata-rata skor ulasan pelanggan dan sebaran bintang per kategori produk
-- Teknik SQL: INNER JOIN multi-tabel, CASE WHEN, AVG, GROUP BY, HAVING
-- Kebutuhan: Analisis tingkat kepuasan & rata-rata skor ulasan pelanggan (K-02)
-- ----------------------------------------------------------------------------
SELECT
    pc.product_category_name_english AS kategori,
    COUNT(*) AS total_item_diulas,
    ROUND(AVG(r.review_score), 2) AS rata_rata_skor,
    SUM(CASE WHEN r.review_score = 5 THEN 1 ELSE 0 END) AS ulasan_bintang_5,
    SUM(CASE WHEN r.review_score = 1 THEN 1 ELSE 0 END) AS ulasan_bintang_1
FROM order_reviews r
INNER JOIN orders o ON r.order_id = o.order_id
INNER JOIN order_items oi ON o.order_id = oi.order_id
INNER JOIN products p ON oi.product_id = p.product_id
INNER JOIN product_categories pc ON p.product_category_name = pc.product_category_name
GROUP BY pc.product_category_name_english
HAVING COUNT(*) >= 100
ORDER BY rata_rata_skor DESC, total_item_diulas DESC
LIMIT 15;

-- ----------------------------------------------------------------------------
-- Query 8: Performa waktu pengiriman aktual vs estimasi per negara bagian pelanggan
-- Teknik SQL: DATEDIFF, CASE WHEN, AVG, INNER JOIN, GROUP BY
-- Kebutuhan: Evaluasi ketepatan waktu logistik pengiriman per wilayah
-- ----------------------------------------------------------------------------
SELECT
    g.geolocation_state AS negara_bagian,
    COUNT(*) AS total_terkirim,
    ROUND(AVG(DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp)), 2) AS rata_hari_kirim,
    SUM(CASE WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 ELSE 0 END) AS jumlah_terlambat,
    ROUND(
        SUM(CASE WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 ELSE 0 END) * 100.0 / COUNT(*),
        2
    ) AS persentase_terlambat
FROM orders o
INNER JOIN customers c ON o.customer_unique_id = c.customer_unique_id
INNER JOIN geolocation g ON c.customer_zip_code_prefix = g.zip_code_prefix
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
GROUP BY g.geolocation_state
ORDER BY total_terkirim DESC;

-- ----------------------------------------------------------------------------
-- Query 9: 10 pelanggan loyal (> 1 pesanan) dengan total pengeluaran tertinggi
-- Teknik SQL: INNER JOIN, COUNT(DISTINCT), SUM, GROUP BY, HAVING
-- Kebutuhan: Identifikasi pelanggan bernilai tinggi untuk retensi bisnis
-- ----------------------------------------------------------------------------
SELECT
    c.customer_unique_id,
    g.geolocation_state AS negara_bagian,
    COUNT(DISTINCT o.order_id) AS frekuensi_pesanan,
    ROUND(SUM(op.payment_value), 2) AS total_belanja
FROM customers c
INNER JOIN geolocation g ON c.customer_zip_code_prefix = g.zip_code_prefix
INNER JOIN orders o ON c.customer_unique_id = o.customer_unique_id
INNER JOIN order_payments op ON o.order_id = op.order_id
WHERE o.order_status <> 'canceled'
GROUP BY c.customer_unique_id, g.geolocation_state
HAVING COUNT(DISTINCT o.order_id) > 1
ORDER BY total_belanja DESC
LIMIT 10;

-- ----------------------------------------------------------------------------
-- Query 10: Tren jumlah pesanan dan total GMV bulanan (seluruh periode)
-- Teknik SQL: DATE_FORMAT, COUNT(DISTINCT), SUM, GROUP BY, ORDER BY
-- Kebutuhan: Memantau pertumbuhan volume pesanan dan pendapatan bulanan (K-02)
-- ----------------------------------------------------------------------------
SELECT
    DATE_FORMAT(o.order_purchase_timestamp, '%Y-%m') AS bulan,
    COUNT(DISTINCT o.order_id) AS jumlah_pesanan,
    ROUND(SUM(oi.price + oi.freight_value), 2) AS total_gmv
FROM orders o
INNER JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status <> 'canceled'
GROUP BY DATE_FORMAT(o.order_purchase_timestamp, '%Y-%m')
ORDER BY bulan;

-- ----------------------------------------------------------------------------
-- Query 11: Peringkat 3 penjual beromzet tertinggi di tiap negara bagian
-- Teknik SQL: CTE (WITH) dan Window Function (RANK() OVER)
-- Kebutuhan: Evaluasi performa penjual terbaik per wilayah (K-02)
-- ----------------------------------------------------------------------------
WITH omzet_penjual AS (
    SELECT
        g.geolocation_state AS negara_bagian,
        s.seller_id,
        ROUND(SUM(oi.price), 2) AS total_omzet
    FROM sellers s
    INNER JOIN geolocation g ON s.seller_zip_code_prefix = g.zip_code_prefix
    INNER JOIN order_items oi ON s.seller_id = oi.seller_id
    GROUP BY g.geolocation_state, s.seller_id
),
peringkat_penjual AS (
    SELECT
        negara_bagian,
        seller_id,
        total_omzet,
        RANK() OVER (PARTITION BY negara_bagian ORDER BY total_omzet DESC) AS peringkat
    FROM omzet_penjual
)
SELECT
    negara_bagian,
    peringkat,
    seller_id,
    total_omzet
FROM peringkat_penjual
WHERE peringkat <= 3
ORDER BY negara_bagian, peringkat;
