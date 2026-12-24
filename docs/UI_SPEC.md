# UI_SPEC.md — Peta Layar & Perilaku UX Flutter (Android `.apk`)

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Platform: **Flutter (Android `.apk` internal/sideload, tanpa Play Store)**  
Bahasa antarmuka: **Bahasa Indonesia**

---

## 1. Prinsip UX Lingkungan Pabrik

1. **Zero Secret in APK:** Aplikasi Flutter hanya menyimpan `API_BASE_URL` (HTTPS) dan token sesi di `flutter_secure_storage` (Android Keystore).
2. **Ramah Area Produksi (*Shop-Floor Ready*):**
   * Target sentuh tombol utama minimal **48×48 dp** (nyaman dipakai satu tangan atau dengan sarung tangan ringan).
   * Kontras warna tinggi untuk pencahayaan gudang yang bervariasi.
   * Semua input angka memakai **numeric keyboard** (`decimal: true` untuk `kg`, bulat/desimal sesuai satuan `pcs`).
3. **Anti Double-Submit:** Setiap tombol aksi utama (`Simpan`, `Kirim`, `Konfirmasi Terima`, `Ajukan Selisih`, `Setujui Koreksi`) **wajib langsung nonaktif (*disabled*)** dan menampilkan spinner begitu diketuk hingga respons diterima.
4. **Tahan Sinyal Lemah:** Draf input form dan foto terkompresi disimpan sementara secara lokal beserta `Idempotency-Key` persisten agar retry tidak menciptakan duplikasi.
5. **Kompresi Foto Sebelum Upload:** Foto bukti selisih dikompres di perangkat Android sebelum diunggah langsung ke Supabase Storage via Signed Upload URL (target ukuran **~200–500 KB**, dimensi maks. 1280 px, format JPEG).

---

## 2. Peta Navigasi per Role

```text
[Splash / Cek Versi APK]
   ├── version_code < min_version_code ──► [Force Update Screen] (blokir akses)
   ├── belum login / refresh gagal     ──► [Login Screen]
   └── sesi valid ──► Shell sesuai role:
         ├── pengirim : Tab [Beranda] | [Scan Terima Balik] | [Batch Saya] | [Profil]
         ├── penerima : Tab [Beranda] | [Scan QR]           | [Tugas]      | [Profil]
         └── leader   : Tab [Dashboard] | [Antrean Approval] | [Batch]     | [Master] | [Profil]
```

*(Opsional: jika `min_version_code <= version_code < version_code_terbaru`, tampilkan banner peringatan **Update Tersedia** yang dapat ditutup sementara di bagian atas Beranda.)*

---

## 3. Spesifikasi Layar Detail

### 3.1 Splash & Force Update (`FR-13`)
* **Trigger:** Saat app dibuka (*cold start*).
* **Aksi:** Panggil `GET /api/app/version?platform=android`.
* **State:**
  * *Force Update* (`version_code < min_version_code`): Layar penuh tidak dapat di-*back*, menampilkan versi terpasang vs. versi wajib, `release_notes`, dan tombol besar **`Unduh Pembaruan (.apk)`** (membuka `download_url` via browser/downloader Android).
  * *Offline saat cek versi*: Jika token sesi masih valid, izinkan masuk dalam mode terbatas dengan banner *"Tidak dapat memeriksa pembaruan versi (offline)"*.

### 3.2 Login (`FR-01`)
* **Komponen:** Logo/judul PT Progress Diecast — QCC IMS, input `Username`, input `Kata Sandi` (dengan tombol lihat/sembunyikan), tombol **`Masuk`**.
* **Validasi:** Field wajib terisi; spasi tepi pada username di-*trim*.
* **Error Copy:**
  * 401: *"Username atau kata sandi salah. Silakan periksa kembali."*
  * 429: *"Terlalu banyak percobaan masuk. Tunggu 1 menit lalu coba lagi."*
  * Timeout/Offline: *"Koneksi ke server bermasalah. Periksa sinyal Wi-Fi/seluler Anda."*

### 3.3 Beranda & Buat Batch + Cetak Label QR (`pengirim`, `FR-03`)
* **Beranda `pengirim`:** Ringkasan cepat batch `DIKIRIM`, `DIKIRIM_BALIK` (siap di-scan terima balik), `OPEN` (butuh perhatian), dan tombol utama **`+ Buat Batch Baru`**.
* **Form Buat Batch:**
  * Dropdown/search **Item Bahan Mentah (`RAW`)** (tampilkan `kode_part`, `nama_item`, `satuan`).
  * Dropdown/search **Target Barang Jadi (`FG`)** (tampilkan `rasio_konversi` & `tolerance_loss_pct` sebagai info).
  * Input **`qty_kirim`** (`> 0`, numeric pad).
  * Picker **Batas Waktu / SLA (`due_at`)** (default otomatis `NOW + 48 jam`, dapat diubah).
  * Catatan opsional.
  * Tombol **`Buat Batch & Generate QR`** (disabled saat proses + kirim `Idempotency-Key`).
* **Sukses Buat Batch (Layar Label QR):**
  * Menampilkan `batch_no` besar (contoh: `QCC-2026-008`), preview PDF label 50×50 mm (dari `GET /api/batches/:id/qr-pdf`).
  * Tombol **`Cetak / Bagikan PDF`** (membuka *Share Intent* Android / *print service* / opsi layout A4 grid).
  * Catatan desain: *printer thermal Bluetooth* (ESC/POS atau CPCL) disiapkan sebagai tombol opsional di rilis lanjutan.

### 3.4 Scanner QR Native (`FR-04`, `FR-08`)
* **Akses:** Tab tengah menonjol (`pengirim` & `penerima`; opsional *quick action* `leader`).
* **Komponen:**
  * Kamera *native* (`mobile_scanner` atau setara) dengan bingkai pandu tengah.
  * Tombol **Flash / Torch** (ON/OFF) untuk area gudang redup.
  * Feedback getar (*haptic*) & bunyi singkat saat QR terbaca.
  * **Input Fallback Manual:** Tombol/panel bawah **`Masukkan Nomor Batch Manual`** (mis. `QCC-2026-001`) ketika stiker QR kotor, terkelupas, atau rusak.
* **Alur:** Setelah `qr_token` / `batch_no` diperoleh → panggil `GET /api/scan/lookup` → arahkan otomatis ke layar aksi sesuai `status` dan `role`.
* **Izin Kamera:** Jika izin ditolak, tampilkan penjelasan Bahasa Indonesia + tombol **`Buka Pengaturan`** serta tetap sediakan input manual `batch_no`.

### 3.5 Konfirmasi Terima Bahan (`penerima`, Phase 2 — `FR-04`)
* **Info otomatis (read-only, tanpa ketik ulang SKU):** `batch_no`, item `RAW` → target `FG`, `qty_kirim`, pengirim, `due_at`.
* **Input:** `qty_diterima` (numeric pad), catatan opsional.
* **Perilaku Cerdas:**
  * Jika `qty_diterima == qty_kirim` → tombol hijau **`Konfirmasi Terima`**.
  * Jika `qty_diterima != qty_kirim` → tampil kotak peringatan kuning *"Jumlah fisik berbeda dari surat jalan (selisih: X kg)"* dan tombol utama berubah menjadi oranye **`Ajukan Flag Selisih (Wajib Foto)`**.

### 3.6 Input Hasil Konversi & Kirim Balik (`penerima`, Phase 3 & 4a — `FR-06`, `FR-07`)
* **Form Konversi (`status = DITERIMA`):**
  * Info read-only: `qty_diterima`, `rasio_konversi`, `tolerance_loss_pct` (batas toleransi absolut dalam satuan `RAW`).
  * Input `qty_jadi`, `qty_ng`, `qty_sisa` (`>= 0`, numeric pad).
  * **Kartu Kalkulator Real-Time (informasional):** menampilkan `Total RAW Terhitung`, `Selisih RAW`, `Batas Toleransi`, dan estimasi `Yield (%)` dengan indikator hijau (dalam batas) atau merah (di luar toleransi / negatif).
  * **Sumber kebenaran tetap backend:** jika API mengembalikan `422 MATERIAL_BALANCE_EXCEEDED`, otomatis tawarkan tombol menuju layar `Flag Selisih`.
* **Aksi Kirim Balik (`status = SELESAI_PROSES`):**
  * Ringkasan `qty_jadi` yang siap dikirim balik, catatan opsional, tombol **`Konfirmasi Kirim Balik`**.
  * Jika `discrepancy_status == OPEN`, tombol dinonaktifkan dengan pesan *"Menunggu persetujuan Leader untuk selisih yang masih terbuka."*

### 3.7 Form `Flag Selisih` Wajib Bukti (`FR-05`)
* **Akses:** Dari cabang selisih pada layar Terima, Konversi, atau Terima Balik.
* **Field wajib:**
  1. **Alasan / Kronologi** (`minLength` disarankan >= 10 karakter agar informatif).
  2. **Foto Bukti** (kamera langsung prioritas; opsional galeri).
* **Alur Kompresi & Upload:**
  1. Kompres foto secara lokal (~200–500 KB, maks. 1280 px, kualitas JPEG adaptif) dan tampilkan ukuran hasil kompresi (mis. *"320 KB siap diunggah"*).
  2. Minta *Signed Upload URL* (`POST /api/storage/upload-url`).
  3. Unggah byte gambar langsung ke Supabase Storage dengan indikator progres % (mendukung tombol *Coba Lagi* bila gagal di tengah jalan).
  4. Setelah upload sukses, kirim `POST /api/batches/:id/discrepancy` beserta `object_path` dan `Idempotency-Key`.
* **Validasi Tombol Submit:** Tombol **`Kirim Laporan Selisih`** tetap nonaktif hingga alasan terisi dan foto selesai dipilih (atau menampilkan error inline Bahasa Indonesia).

### 3.8 Terima Balik & Close (`pengirim`, Phase 4b — `FR-08`)
* **Info otomatis:** `batch_no`, target `FG`, `qty_jadi` yang dikirim balik dari line.
* **Input:** `qty_terima_balik`, catatan opsional.
* **Perilaku:**
  * Cocok (`qty_terima_balik == qty_jadi`) → tombol **`Terima & Tutup Batch (CLOSED)`** dengan dialog konfirmasi *"Setelah ditutup, data batch akan terkunci permanen dan hanya dapat dikoreksi oleh Leader."*
  * Beda → alihkan ke **`Ajukan Flag Selisih (Wajib Foto)`** (`stage: TERIMA_BALIK`).

### 3.9 Dashboard Leader & Alert Overdue (`leader`, `FR-10`, `FR-12`)
* **Filter Rentang Tanggal:** Preset cepat (`7 Hari`, `30 Hari`, `Bulan Ini`, `Kustom`).
* **Badge Notifikasi Internal (`FR-12`):** Ikon lonceng / tab `Antrean Approval` menampilkan angka gabungan `open_discrepancy_count + overdue_count`.
* **KPI Cards:** Total Batch, **Selisih OPEN** (merah bila > 0), **Overdue** (oranye bila > 0), Rata-rata Lead Time (jam), Rata-rata Yield (%), Discrepancy Rate (%).
* **Grafik / Distribusi Status:** Bar ringkas jumlah batch per fase (`DIKIRIM` → `CLOSED`).
* **Daftar Alert Overdue:** Kartu batch yang melewati `due_at`, mengetuk kartu membuka halaman Detail Batch.
* **Tombol Ekspor:** Ikon/tombol **`Export`** untuk memilih `.xlsx` atau `.pdf`.

### 3.10 Detail Batch, Audit Trail & Approval Selisih (`FR-09`)
* **Detail Batch:** Menampilkan header status badge (`DIKIRIM`, `OPEN`, `OVERDUE`, `CLOSED — TERKUNCI`), rincian angka kuantitas, kalkulasi *material balance* dari backend, dan timeline **Audit Trail (`movement_logs`)** secara kronologis (read-only).
* **Preview Foto Bukti:** Setiap log `FLAG_SELISIH` menampilkan thumbnail/tombol **`Lihat Foto Bukti`** yang memanggil `GET /api/storage/download-url` (Signed URL berumur pendek; tampilkan indikator *loading* & pesan bila kedaluwarsa dengan tombol muat ulang).
* **Form Approval / Koreksi (`leader` saja):**
  * Untuk batch `OPEN`: pilihan **`Setujui & Lanjutkan Status`** atau **`Selesaikan Tanpa Pindah Status`**, input nilai kuantitas koreksi bila diperlukan, dan **`Catatan Persetujuan` (wajib)**.
  * Untuk batch `CLOSED`: tombol **`Koreksi Data Batch Terkunci`** dengan banner peringatan merah *"Aksi ini akan tercatat permanen sebagai APPROVAL_KOREKSI pada audit trail."*

### 3.11 Master Item & Master User (`leader`, `FR-02`)
* Untuk `leader`: daftar dengan pencarian, filter (`RAW`/`FG`, role, aktif), tombol `+ Tambah`, edit inline/halaman penuh, toggle `Aktif / Nonaktif`.
* Untuk `pengirim` / `penerima`: hanya tampilan baca (jika diakses dari menu Profil).

### 3.12 Export & Share Intent (`leader`, `FR-11`)
* Bottom sheet pilihan:
  * **Format:** Excel (`.xlsx`) atau Laporan Ringkas (`.pdf`).
  * **Periode:** Mengikuti filter tanggal dashboard.
* **Alur:** Panggil `GET /api/reports/export?format=...` → simpan ke folder cache/download sementara → otomatis tawarkan **`Bagikan`** (*Android Share Intent*: WhatsApp, Email, Google Drive) atau **`Buka File`**.

---

## 4. State UI Standar (Bahasa Indonesia)

| State | Tampilan & Contoh Copywriting |
| :--- | :--- |
| **Loading** | Skeleton shimmer untuk daftar/KPI; progress overlay/spinner di dalam tombol saat mutasi. |
| **Empty State** | Ikon sederhana + pesan kontekstual, mis.: *"Belum ada batch aktif. Tekan + Buat Batch Baru untuk memulai."* / *"Tidak ada selisih terbuka — semua batch berjalan sesuai toleransi."* |
| **Error State** | Pesan Bahasa Indonesia ramah (dari `error.message` API) + tombol **`Coba Lagi`**. |
| **Offline / Sinyal Lemah** | Banner kuning tipis di atas layar: *"Koneksi terputus. Perubahan Anda disimpan sebagai draf di HP ini."* + daftar draf tertunda dengan tombol **`Kirim Ulang`**. |
| **Akses Ditolak (403)** | *"Akun Anda tidak memiliki akses untuk tindakan ini."* |
| **Batch Terkunci (`CLOSED`)** | Badge gembok abu-abu/biru tua *"CLOSED — Terkunci"* pada kartu & detail. |

---

## 5. Penyimpanan Draf Lokal (*Offline Resilience*)

* Draf yang disimpan sementara di perangkat (SQLite/Hive/SharedPreferences non-sensitif — **tanpa password/secret**):
  * Form pembuatan batch, penerimaan, konversi, dan flag selisih yang gagal terkirim karena timeout/offline.
  * Path file foto lokal hasil kompresi + `Idempotency-Key` yang terikat pada draf tersebut.
* Saat sinyal kembali pulih (tombol manual `Kirim Ulang` atau *retry* otomatis saat app aktif), klien mengirimkan ulang menggunakan **`Idempotency-Key` yang sama**, sehingga aman dari duplikasi data.
* Saat user **Logout**, bersihkan token sesi di Android Keystore dan konfirmasi bila masih ada draf yang belum terkirim.
