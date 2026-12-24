# Product Requirements Document (PRD)
## Sistem Inventori Siklus Tertutup QCC (*Closed-Loop Raw-to-FG Tracker*)

| Atribut | Detail |
| :--- | :--- |
| **Nama Produk** | Sistem Inventori Siklus Tertutup QCC (*Closed-Loop Raw-to-FG Tracker*) |
| **Klien / Unit** | PT Progress Diecast — Tim *Quality Control Circle* (QCC) |
| **Versi Dokumen** | v1.1 (Arsitektur Android `.apk` + Vercel API-Only + Supabase) |
| **Tanggal** | 22 Desember 2026 |
| **Penyusun** | Thoriq Muhammad Pasya |
| **Arsitektur Cloud** | Backend API-Only di **Vercel**, Database & Storage di **Supabase**, Klien **Android `.apk`** |

---

## 1. Ringkasan Eksekutif & Latar Belakang

### 1.1 Latar Belakang Masalah
Pada alur kirim-balik **bahan mentah → proses menjadi barang jadi → kirim balik**, pencatatan manual (kertas surat jalan atau *spreadsheet* terpisah) umumnya menimbulkan empat masalah operasional utama:
1. Kesalahan ketik (*typo*) nama *part* atau kuantitas saat serah terima berulang.
2. Selisih antara bahan mentah yang dikirim dengan hasil barang jadi, NG, dan sisa bahan yang sulit ditelusuri sumbernya.
3. Ketiadaan visibilitas *real-time* atas *batch* mana yang masih diproses atau tertahan (*overdue*).
4. Rekap data *Before vs. After* untuk evaluasi dan presentasi QCC memakan waktu lama karena harus mencocokkan dokumen fisik satu per satu.

### 1.2 Tujuan Produk
Membangun aplikasi Android ramping (*lean MVP*) yang terhubung ke *cloud* API-Only untuk mengunci satu siklus pengiriman dalam **1 Nomor Batch & QR Code tunggal**, memangkas pengetikan ulang manual, menegakkan validasi *material balance* serta bukti foto saat terjadi selisih, dan menghasilkan metrik performa QCC secara otomatis.

### 1.3 Asumsi Desain
Selama batas arah proses akhir belum dikunci bersama tim klien, sistem dirancang agnostik sehingga dapat digunakan baik untuk pergerakan **internal antar-divisi** di PT Progress Diecast maupun **eksternal ke vendor/maklon**.

---

## 2. Arsitektur Teknis (*API-Only Cloud*)

```text
[ Android App (.apk) ]
   ├── UI Pengirim / Penerima (Scan QR native + kamera + printer thermal opsional)
   └── UI Leader (Dashboard QCC, Approval Selisih, Export PDF/XLSX)
          │                                       │
          │ HTTPS (JSON + JWT)                    │ Upload / Download langsung
          ▼                                       │ via Signed URL
[ Vercel Serverless API ]                         ▼
   ├── Auth & RBAC Middleware             [ Supabase Storage ]
   ├── Validasi Material Balance            └── Bucket privat: bukti-selisih
   ├── Generate PDF Label QR & XLSX             (foto terkompresi ~200–500 KB)
   └── Endpoint Cek Versi APK
          │
          │ Postgres Transaction Pooler (SSL, server-side only)
          ▼
[ Supabase PostgreSQL ]
   └── 4 Tabel Inti + app_versions + View + RLS Locked
```

### Prinsip Teknis Penting
* **Pemisahan Rahasia (*Zero Secret in APK*):** File `.apk` tidak boleh menyimpan *connection string* Postgres, `SUPABASE_SERVICE_ROLE_KEY`, maupun *secret* JWT. Seluruh kunci rahasia hanya disimpan di *Environment Variables* Vercel.
* **Upload Foto Langsung (*Direct Signed URL*):** Untuk menghindari batas ukuran *request body* fungsi *serverless* Vercel, `.apk` meminta *Signed Upload URL* dari Vercel API, mengompres foto di perangkat, lalu mengunggahnya langsung ke bucket privat Supabase Storage.
* **Koneksi Database *Serverless*:** Vercel API menggunakan **Transaction Pooler** Supabase (SSL) agar koneksi database tidak habis saat banyak pengguna memindai QR secara bersamaan.
* **RLS Terkunci:** Row Level Security (RLS) diaktifkan pada seluruh tabel tanpa *policy* publik sehingga tidak ada akses langsung melalui *anon key* Supabase.

---

## 3. Ruang Lingkup (*Scope*)

### 3.1 Termasuk dalam MVP (*In-Scope*)
* Login berbasis akun (`username` + *password*) dengan 3 peran (`pengirim`, `penerima`, `leader`).
* Pengelolaan master data item (`RAW` dan `FG`), satuan, `rasio_konversi`, serta `tolerance_loss_pct`.
* Pembuatan *batch* pengiriman, *generate* nomor unik (contoh: `QCC-2026-001`), dan cetak label QR (PDF / *thermal*).
* Alur *scan* QR *native* Android pada 4 fase utama (*Dikirim → Diterima → Selesai Proses → Dikirim Balik & Closed*).
* Mekanisme `Flag Selisih` wajib mengisi alasan dan unggah foto bukti.
* Validasi *material balance* otomatis saat input hasil produksi.
* Penguncian data otomatis saat status `CLOSED` dan mekanisme koreksi hanya melalui persetujuan *Leader* yang tercatat di `movement_logs`.
* *Dashboard* QCC di dalam aplikasi (*real-time status*, *alert overdue*, *lead time*, rasio *OK vs. NG*, *discrepancy rate*) dan ekspor laporan ke Excel (`.xlsx`) serta PDF.
* Mekanisme pengecekan versi `.apk` (*in-app update / force update*).

### 3.2 Di Luar Cakupan MVP (*Out-of-Scope*)
* Penggantian ERP pabrik penuh, modul akuntansi, HPP, atau faktur pajak.
* Integrasi perangkat keras RFID, sensor IoT, timbangan digital otomatis, atau mesin *die casting*.
* Pelacakan *mold/dies shot count*, *preventive maintenance*, dan *AI demand forecasting* lanjutan.
* Pengiriman parsial (*partial return* multi-surat jalan dalam 1 *batch*)—dijadwalkan sebagai opsi Fase 2 bila dibutuhkan lapangan.
* Publikasi aplikasi ke Google Play Store (MVP didistribusikan via `.apk` internal).

---

## 4. Pengguna & Matriks Hak Akses (RBAC)

| Modul / Aksi | Pengirim *(Admin / Gudang Asal)* | Penerima *(Operator / Vendor / Line)* | Leader *(Supervisor / Tim QCC)* |
| :--- | :---: | :---: | :---: |
| Kelola Master User & Item | Read | Read | Create / Read / Update |
| Buat Batch & Cetak QR (Phase 1) | Create / Read | — | Read |
| Scan Terima & Cek Fisik (Phase 2) | Read | Execute | Read |
| Input Hasil Jadi / NG / Sisa (Phase 3) | Read | Execute | Read |
| Kirim Balik Barang Jadi (Phase 4) | Read | Execute | Read |
| Scan Terima Balik & *Close* Batch | Execute | Read | Read |
| Kirim `Flag Selisih` + Foto Bukti | Ya (saat Phase 4) | Ya (saat Phase 2/3) | Read |
| *Approval* Koreksi Data / Resolusi Selisih | — | — | Execute (wajib alasan) |
| Lihat *Dashboard* QCC & *Audit Trail* | Terbatas (*batch* sendiri) | Terbatas (*batch* terkait) | Full Access |
| Ekspor Laporan Excel / PDF | — | — | Execute |

---

## 5. Alur Proses & *State Machine*

Aplikasi menerapkan transisi linear tertutup untuk setiap nomor *batch*:

```text
DIKIRIM ──(scan cocok)──► DITERIMA ──(input hasil & balance OK)──► SELESAI_PROSES
   │                         │                                           │
   └─(beda qty)─► Flag OPEN  └─(di luar toleransi)─► Flag OPEN           │
                  (tunggu Leader RESOLVED)           (tunggu RESOLVED)   ▼
                                                                   DIKIRIM_BALIK
                                                                         │
                                      ┌──(beda qty)─► Flag OPEN          │
                                      │               (tunggu RESOLVED)  │
                                      ▼                                  │
                                   CLOSED (Data Terkunci) ◄──(cocok)─────┘
```

* **`status` utama:** `DIKIRIM` → `DITERIMA` → `SELESAI_PROSES` → `DIKIRIM_BALIK` → `CLOSED`.
* **`discrepancy_status` paralel:** `NONE` (normal), `OPEN` (ada selisih aktif, memblokir penutupan `CLOSED` hingga ditindaklanjuti), dan `RESOLVED` (sudah ditinjau/dikoreksi oleh `Leader`).

---

## 6. Kebutuhan Fungsional (*Functional Requirements*)

| ID | Fitur / Modul | Prioritas | Deskripsi & Kriteria Penerimaan (*Acceptance Criteria*) |
| :--- | :--- | :---: | :--- |
| **FR-01** | Autentikasi JWT & RBAC | Must | Pengguna masuk memakai *username* dan kata sandi. API mengeluarkan JWT (*Access Token* pendek + *Refresh Token*) yang disimpan di *secure storage* Android (`Keystore`). Akses lintas *role* ditolak dengan HTTP 403. |
| **FR-02** | Master Item & Konversi | Must | *Leader* dapat menambah/mengubah data item `RAW` dan `FG`, satuan, `rasio_konversi`, dan `tolerance_loss_pct` (0–100%). Kode *part* wajib unik. |
| **FR-03** | Buat Batch & Cetak QR | Must | *Pengirim* memilih item `RAW`, target `FG`, `qty_kirim > 0`, dan `due_at`. API membuat `batch_no` unik (`QCC-YYYY-NNN`), `qr_token` UUID acak, log `DIKIRIM`, serta mengembalikan PDF label QR (siap cetak 50×50 mm atau A4). Opsional cetak langsung ke *printer thermal Bluetooth*. |
| **FR-04** | Scan QR Native Terima Bahan | Must | *Penerima* memindai QR memakai kamera *native* Android (lengkap dengan tombol *flash/torch*). Sistem menampilkan detail *batch* otomatis tanpa ketik ulang SKU. Jika `qty_diterima = qty_kirim`, status berubah ke `DITERIMA`. |
| **FR-05** | `Flag Selisih` Wajib Bukti | Must | Bila kuantitas fisik tidak cocok (Phase 2/4) atau melanggar *material balance* (Phase 3), formulir mewajibkan **alasan** dan **foto bukti** (dikompres di HP, unggah langsung ke Supabase Storage via *Signed Upload URL*). Status `discrepancy_status` menjadi `OPEN` dan memicu notifikasi ke *Leader*. |
| **FR-06** | Input Produksi & Validasi *Material Balance* | Must | *Penerima* menginput `qty_jadi`, `qty_ng`, dan `qty_sisa` ($\ge 0$). Sistem menghitung otomatis *material balance*; jika selisih dalam toleransi, status naik ke `SELESAI_PROSES`. Jika di luar toleransi, sistem memunculkan peringatan anomali dan mengarahkan ke alur `Flag Selisih`. |
| **FR-07** | Kirim Balik Barang Jadi | Must | Dari status `SELESAI_PROSES` (tanpa `Flag` terbuka), *Penerima* mengonfirmasi kirim balik. Sistem mencatat `returned_at` dan mengubah status menjadi `DIKIRIM_BALIK`. |
| **FR-08** | Scan Terima Balik & *Closed* | Must | *Pengirim* memindai QR yang sama saat barang jadi tiba dan memasukkan `qty_terima_balik`. Jika cocok dengan `qty_jadi`, status menjadi `CLOSED` dan *trigger* database mengunci data agar tidak bisa diubah langsung. |
| **FR-09** | *Approval* Koreksi & *Audit Trail* | Must | *Leader* meninjau *batch* `OPEN`, melihat foto bukti via *Signed Download URL*, menyetujui koreksi kuantitas dengan catatan wajib, serta menelusuri kronologi lengkap `movement_logs`. |
| **FR-10** | *Dashboard* QCC & *Alert Overdue* | Must | Menampilkan ringkasan jumlah *batch* per status, daftar *batch* melewati `due_at` (*overdue*), rata-rata *lead time* (jam), persentase *yield* (OK vs. NG), dan tingkat selisih (*discrepancy rate*) berdasarkan filter rentang tanggal. |
| **FR-11** | Ekspor Laporan QCC | Should | *Leader* dapat meminta ekspor Excel (`.xlsx`) dan PDF ringkas dari Vercel API lalu menyimpannya ke memori HP atau membagikannya melalui *share intent* (WhatsApp/Email/Drive). |
| **FR-12** | Notifikasi Internal | Should | Menampilkan lencana peringatan di antarmuka *Leader* setiap kali ada `Flag Selisih` baru atau *batch* melewati `due_at`. |
| **FR-13** | Kontrol Versi & Update APK | Must | Saat aplikasi dibuka, `.apk` memanggil `GET /api/app/version`. Jika `version_code < min_version_code`, tampilkan layar wajib unduh `.apk` terbaru beserta catatan rilis. |

---

## 7. Aturan Bisnis & Kontrol Anti-*Human Error*

1. **Rumus *Material Balance* (Validasi Phase 3):**
   Saat `Penerima` menginput hasil konversi, *backend* menghitung pemakaian bahan mentah teoritis terhadap bahan yang diterima:
   $$\text{Total RAW Terhitung} = \big((\text{qty\_jadi} + \text{qty\_ng}) \times \text{rasio\_konversi}\big) + \text{qty\_sisa}$$
   $$\text{Selisih RAW} = \text{qty\_diterima} - \text{Total RAW Terhitung}$$
   Batas toleransi yang diperbolehkan adalah:
   $$\text{Selisih RAW} \le \text{qty\_diterima} \times \frac{\text{tolerance\_loss\_pct}}{100}$$
   *Contoh:* Jika diterima `100 kg` bahan mentah dengan standar `0,5 kg/pcs FG` dan toleransi susut `2%` (`2 kg`), maka input `qty_jadi = 180 pcs`, `qty_ng = 6 pcs`, dan `qty_sisa = 5 kg` menghasilkan total terhitung $(186 \times 0{,}5) + 5 = 98\text{ kg}$ (selisih `2 kg` = tepat di batas toleransi → lanjut). Jika `qty_jadi = 170 pcs` (total terhitung `93 kg`, selisih `7 kg` > `2 kg`), sistem otomatis memicu `Flag Selisih`.

2. **Validasi Transaksi & *Locking*:** Seluruh perpindahan status dan penulisan ke `movement_logs` berjalan dalam satu transaksi database (`BEGIN ... COMMIT`) menggunakan `SELECT ... FOR UPDATE` pada baris `job_batches` untuk mencegah *double submit* atau bentrokan *scan*.
3. **Koreksi Batch `CLOSED`:** Hanya `Leader` yang dapat melakukan koreksi dalam satu transaksi khusus yang menyalakan `SET LOCAL app.allow_leader_adjustment = 'true';` dan wajib menulis entri `APPROVAL_KOREKSI` di `movement_logs`.
4. **Desain QR Minimalis:** Isi kode QR hanya menyimpan `qr_token` (UUID acak) tanpa mengekspos data sensitif barang secara polos di luar aplikasi.
5. **Input Angka Aman:** Kolom kuantitas tidak menerima nilai negatif (`>= 0`, dan `qty_kirim > 0`), menggunakan *numeric pad* pada Android, serta mencegah pengiriman ganda (*disable button* dan dukungan *idempotency key*).

---

## 8. Skema Database Ringkas (Supabase PostgreSQL 15+)

Struktur database terdiri dari 5 tabel dan 1 *view*:
* `users`: Akun pengguna, `password_hash`, `role` (`pengirim`, `penerima`, `leader`), dan `lokasi`.
* `items`: Master barang `RAW` dan `FG`, `kode_part`, `satuan`, `rasio_konversi`, dan `tolerance_loss_pct`.
* `job_batches`: Header transaksi 1 siklus *closed-loop* (`batch_no`, `qr_token`, kuantitas tiap fase, `status`, `discrepancy_status`, aktor, dan *timestamp* SLA).
* `movement_logs`: *Audit trail append-only* (tidak mengizinkan `UPDATE`/`DELETE`), menyimpan `tahap`, `qty_input`, `catatan`, `foto_bukti`, dan `payload_diff` JSONB.
* `app_versions`: Daftar rilis `.apk` Android (`version_name`, `version_code`, `min_version_code`, `download_url`).
* `v_qcc_batch_summary`: *View* agregasi otomatis untuk `total_raw_terhitung`, `selisih_raw`, `yield_pct`, `lead_time_jam`, dan status `is_overdue`.

---

## 9. Kebutuhan Non-Fungsional (*Non-Functional Requirements*)

* **Performa:** Pemrosesan API *scan* QR dan pembaruan status ditargetkan selesai di bawah ~1,5 detik pada koneksi 4G standar; unggahan foto bukti dikompres otomatis di perangkat Android (target ~200–500 KB).
* **Keamanan:** Wajib HTTPS/TLS, *hashing* kata sandi kuat (Argon2/bcrypt), *zero secret* Supabase di dalam `.apk`, RLS terkunci tanpa akses publik, *rate limit* dasar di Vercel API, serta akses foto bukti melalui *signed URL* berumur pendek.
* **Ketahanan Jaringan:** Draf input disimpan sementara secara lokal di HP saat sinyal di area gudang putus, dilengkapi *idempotency key* agar pengiriman ulang tidak membuat *batch* ganda.
* **Keandalan & Pencadangan:** *Backup* otomatis database Supabase; pada *free tier*, siapkan *scheduled ping* ringan agar proyek tidak masuk mode *pause* saat periode *pilot run* atau presentasi QCC.

---

## 10. Metrik Keberhasilan QCC (*Before vs. After*)

Nilai **Baseline (*Before*)** diambil dari observasi lapangan tim QCC sebelum sistem dipakai. Angka target bersifat indikatif untuk disepakati bersama manajemen.

| Indikator (KPI) | Sumber Data / Cara Ukur | Target Indikatif MVP (*After*) |
| :--- | :--- | :--- |
| Waktu pencatatan serah terima per *batch* | *Stopwatch* observasi lapangan vs. durasi proses *scan* | Lebih cepat sekitar 50–70% dibanding pencatatan manual |
| Tingkat selisih tak terlacak (*Unexplained Discrepancy*) | `COUNT(discrepancy_status = 'OPEN') / Total Batch` | Turun signifikan (selisih selalu terdokumentasi bukti foto) |
| Rata-rata *Lead Time* siklus (jam) | `AVG(lead_time_jam)` di `v_qcc_batch_summary` | Terpantau *real-time*; *batch overdue* turun minimal 30% |
| Waktu penyusunan laporan mingguan QCC | Waktu rekap manual Excel vs. klik *export* aplikasi | Dari hitungan jam menjadi di bawah ~5 menit |

---

## 11. Rekomendasi *Tech Stack* & Tahapan Pengembangan (*Milestone*)

* **Backend API (Vercel):** Hono atau Next.js (*API Route Handlers only*) + TypeScript + Zod + `pdfkit` + `exceljs`.
* **Aplikasi Android (`.apk`):** Flutter atau React Native (Expo) dengan dukungan *scanner* QR *native*, kompresi gambar, *secure storage*, dan *share intent*.
* **Database & File Storage:** Supabase (PostgreSQL 15+ dengan Transaction Pooler + Storage bucket privat `bukti-selisih`).

| Minggu | Fokus Milestone | Output Utama |
| :--- | :--- | :--- |
| **Minggu 1** | Finalisasi & Setup Cloud | Konfirmasi poin terbuka klien, setup Supabase (tabel + RLS + bucket), *skeleton* Vercel API & autentikasi JWT. |
| **Minggu 2–3** | Pengembangan Inti | Endpoint API & UI Android untuk master item, pembuatan *batch* + PDF QR, *scan* QR *native*, validasi *material balance*, `Flag Selisih` + *signed URL* foto, dan *approval Leader*. |
| **Minggu 4** | Dashboard, Ekspor & Rilis APK | *Dashboard* KPI QCC, ekspor `.xlsx`/PDF, endpoint cek versi `.apk`, build `.apk` rilis, dan UAT bersama perwakilan pengguna. |
| **Minggu 5–6** | *Pilot Run* (Opsional) | Uji pakai paralel selama 1–2 minggu di lini terpilih untuk mengumpulkan data *Before vs. After* presentasi QCC. |

---

## 12. Risiko Utama & Poin Konfirmasi Terbuka

| Risiko Operasional / Teknis | Mitigasi |
| :--- | :--- |
| Sinyal seluler/Wi-Fi lemah di sudut gudang atau area proses | Kompresi foto di perangkat, *signed upload URL* langsung ke Supabase, penyimpanan draf lokal + *idempotency key*. |
| Label QR rusak, kotor, atau terkelupas saat proses *die casting/machining* | Cetak `batch_no` jelas di bawah QR sebagai cadangan input manual, serta gunakan stiker tahan oli/panas atau *slip* pelindung plastik. |
| Pengguna tidak memperbarui `.apk` saat ada perbaikan *bug* | Endpoint `GET /api/app/version` dengan dukungan *force update* (`min_version_code`). |
| Proyek Supabase *free tier* jeda (*pause*) karena tidak aktif | Penjadwalan *ping* API ringan atau pertimbangan peningkatan paket saat operasional harian berjalan. |

**Poin yang perlu dikonfirmasi sebelum mengunci PRD ke v1.2:**
1. Arah pengiriman: antar-bagian internal di dalam PT Progress Diecast atau keluar ke pihak eksternal/vendor (*maklon*)?
2. Apakah hasil barang jadi untuk 1 *batch* kembali sekaligus dalam satu pengiriman, atau sering dicicil bertahap (*partial return*)?
3. Apakah wadah kirim balik (*polybox/pallet*) juga perlu dicatat saldonya?
4. Standar satuan konversi (`pcs`, `kg`, atau keduanya) dan batas `tolerance_loss_pct` yang berlaku di lini terkait.
5. Kebijakan durasi target SLA (`due_at`) sebelum sebuah *batch* dianggap *overdue*.