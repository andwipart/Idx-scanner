# IDX Stock Scanner (Flutter + Yahoo Finance)

Aplikasi Android scanner saham Bursa Efek Indonesia (IDX) yang mengambil data langsung dari **Yahoo Finance** (`query1.finance.yahoo.com/v8/finance/chart/{TICKER}.JK`) dan dilengkapi workflow **GitHub Actions** untuk build file `.apk` gratis otomatis.

## Fitur Utama
- Daftar awal 20 saham likuid IDX (`BBCA`, `BBRI`, `BMRI`, `TLKM`, `ASII`, dll.) + tombol tambah ticker bebas.
- Kalkulasi otomatis di aplikasi: **% Change**, **Volume Ratio (vs rata-rata 10 hari)**, **RSI (14)**, **SMA (20)**, dan **Range 20 Hari**.
- Filter sinyal cepat: `BREAKOUT`, `OVERSOLD`, `MOMENTUM`, `OVERBOUGHT`.
- Pencarian kode saham, pengurutan (`% Change`, `Volume Spike`, `RSI Terendah`), dan *pull-to-refresh*.

## Cara Build Menjadi File APK Gratis (Tanpa Install Android Studio)
1. Buat repositori baru di **GitHub** (bisa *Public* atau *Private*).
2. Ekstrak file zip ini, lalu **upload seluruh isinya** (pastikan folder `.github/workflows/build-apk.yml`, `lib/main.dart`, dan `pubspec.yaml` ikut ter-upload) ke branch `main`.
3. Buka tab **Actions** di repositori GitHub Anda. Workflow **Build IDX Scanner APK** akan berjalan otomatis (sekitar 3–5 menit).
4. Setelah selesai (centang hijau), klik workflow tersebut → gulir ke bagian **Artifacts** → unduh **`idx-stock-scanner-apk`**.
5. Ekstrak zip tersebut di HP Android, lalu install **`app-release.apk`**.

## Catatan Sumber Data
- Endpoint Yahoo Finance bersifat tidak resmi; bila suatu saat terkena *rate limit* atau keterlambatan data, tarik layar ke bawah untuk memuat ulang atau tambah jeda batch di `lib/main.dart`.
- Informasi teknikal bersifat alat bantu screening dan bukan rekomendasi beli/jual.
