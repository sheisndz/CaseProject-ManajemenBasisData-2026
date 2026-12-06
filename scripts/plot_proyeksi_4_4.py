"""Generate capacity growth projection chart for Bab 4.4A."""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def main():
    if len(sys.argv) < 5:
        print("Usage: plot_proyeksi_4_4.py <out_png> <base_mb> <base_rows> <annual_growth_rate>")
        sys.exit(1)

    out_png = sys.argv[1]
    base_mb = float(sys.argv[2])
    base_rows = float(sys.argv[3])
    rate = float(sys.argv[4])  # e.g. 1.3507 for 135.07%

    years = [0, 1, 2, 3]
    labels = ["Saat Ini\n(Tahun 0)", "Tahun 1", "Tahun 2", "Tahun 3"]
    sizes_gb = [(base_mb * ((1.0 + rate) ** n)) / 1024.0 for n in years]
    rows_m = [(base_rows * ((1.0 + rate) ** n)) / 1_000_000.0 for n in years]

    fig, ax1 = plt.subplots(figsize=(8.2, 4.6), dpi=150)

    bars = ax1.bar(labels, sizes_gb, width=0.45, color="#2563EB", alpha=0.88, label="Penyimpanan (GB)")
    ax1.set_ylabel("Kebutuhan Penyimpanan (GB)", color="#1E3A8A", fontweight="bold")
    ax1.tick_params(axis="y", labelcolor="#1E3A8A")
    ax1.set_ylim(0, max(sizes_gb) * 1.25)
    ax1.grid(axis="y", linestyle="--", alpha=0.35)

    for bar, val in zip(bars, sizes_gb):
        ax1.text(
            bar.get_x() + bar.get_width() / 2,
            bar.get_height() + max(sizes_gb) * 0.025,
            f"{val:.2f} GB",
            ha="center",
            va="bottom",
            fontsize=9,
            fontweight="bold",
            color="#1E3A8A",
        )

    ax2 = ax1.twinx()
    ax2.plot(labels, rows_m, color="#DC2626", marker="o", linewidth=2.2, label="Total Baris (Juta)")
    ax2.set_ylabel("Estimasi Jumlah Baris (Juta)", color="#991B1B", fontweight="bold")
    ax2.tick_params(axis="y", labelcolor="#991B1B")
    ax2.set_ylim(0, max(rows_m) * 1.25)

    for x, y in zip(labels, rows_m):
        ax2.annotate(
            f"{y:.2f} jt",
            (x, y),
            textcoords="offset points",
            xytext=(0, 8),
            ha="center",
            fontsize=8.5,
            color="#991B1B",
        )

    plt.title(
        f"Proyeksi Pertumbuhan Kapasitas olist_db (Laju Historis Bab 2.4: +{rate*100:.1f}%/tahun)",
        fontsize=11,
        fontweight="bold",
        pad=14,
    )
    fig.tight_layout()
    plt.savefig(out_png)
    print(f"Grafik disimpan ke: {out_png}")


if __name__ == "__main__":
    main()
