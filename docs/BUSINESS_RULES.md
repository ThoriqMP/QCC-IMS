# BUSINESS_RULES.md — Aturan Bisnis & Integritas Data

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Acuan: `docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md` & `database/schema.sql`

---

## 1. State Machine Transisi Status

Setiap `job_batches` memiliki **dua dimensi status** yang bekerja paralel:
1. **`status` (linear tertutup):** `DIKIRIM` → `DITERIMA` → `SELESAI_PROSES` → `DIKIRIM_BALIK` → `CLOSED`.
2. **`discrepancy_status` (penahan anomali):** `NONE` | `OPEN` | `RESOLVED` (dengan `discrepancy_stage`: `PENERIMAAN` | `KONVERSI` | `TERIMA_BALIK` saat ≠ `NONE`).

```mermaid
stateDiagram-v2
    [*] --> DIKIRIM: Pengirim buat batch + QR
    DIKIRIM --> DITERIMA: Penerima scan cocok (qty_diterima = qty_kirim)
    DIKIRIM --> FLAG_PENERIMAAN: qty_diterima != qty_kirim
    FLAG_PENERIMAAN --> DIKIRIM: Leader resolve (discrepancy OPEN -> RESOLVED)
    FLAG_PENERIMAAN --> DITERIMA: Leader resolve & advance

    DITERIMA --> SELESAI_PROSES: Penerima input hasil & balance OK
    DITERIMA --> FLAG_KONVERSI: selisih_raw > toleransi atau < 0
    FLAG_KONVERSI --> DITERIMA: Leader resolve
    FLAG_KONVERSI --> SELESAI_PROSES: Leader resolve & advance

    SELESAI_PROSES --> DIKIRIM_BALIK: Penerima konfirmasi kirim balik
    DIKIRIM_BALIK --> CLOSED: Pengirim scan cocok (qty_terima_balik = qty_jadi)
    DIKIRIM_BALIK --> FLAG_TERIMA_BALIK: qty_terima_balik != qty_jadi
    FLAG_TERIMA_BALIK --> DIKIRIM_BALIK: Leader resolve
    FLAG_TERIMA_BALIK --> CLOSED: Leader resolve & advance

    CLOSED --> CLOSED: Hanya koreksi Leader (SET LOCAL allow_leader_adjustment = true)
```

### Matriks Transisi Resmi

| Status Saat Ini | `discrepancy_status` | Aksi / Endpoint | Role | Syarat Utama | Status Baru |
| :--- | :--- | :--- | :--- | :--- | :--- |
| *(baru)* | `NONE` | `POST /api/batches` | `pengirim` | `qty_kirim > 0`, RAW ≠ FG | `DIKIRIM` |
| `DIKIRIM` | `NONE` / `RESOLVED` | `receive` | `penerima` | `qty_diterima = qty_kirim` | `DITERIMA` |
| `DIKIRIM` | `NONE` / `RESOLVED` | `discrepancy` (`PENERIMAAN`) | `penerima` | Alasan + foto wajib | `DIKIRIM` (`OPEN`) |
| `DITERIMA` | `NONE` / `RESOLVED` | `convert` | `penerima` | `0 <= selisih_raw <= batas` | `SELESAI_PROSES` |
| `DITERIMA` | `NONE` / `RESOLVED` | `discrepancy` (`KONVERSI`) | `penerima` | Alasan + foto wajib | `DITERIMA` (`OPEN`) |
| `SELESAI_PROSES` | `NONE` / `RESOLVED` | `return` | `penerima` | Tidak ada `OPEN` | `DIKIRIM_BALIK` |
| `DIKIRIM_BALIK` | `NONE` / `RESOLVED` | `close` | `pengirim` | `qty_terima_balik = qty_jadi` | `CLOSED` |
| `DIKIRIM_BALIK` | `NONE` / `RESOLVED` | `discrepancy` (`TERIMA_BALIK`) | `pengirim` | Alasan + foto wajib | `DIKIRIM_BALIK` (`OPEN`) |
| *apa pun* | `OPEN` | `approve` | `leader` | Alasan koreksi wajib | Tetap / lanjut (`RESOLVED`) |
| `CLOSED` | `NONE` / `RESOLVED` | `approve` (`CLOSED_ADJUSTMENT`) | `leader` | `SET LOCAL` + alasan wajib | `CLOSED` |

> [!CAUTION]
> **Blokir Mutlak `discrepancy_status = OPEN` & Penahanan `status`:**
> * Saat `FLAG_SELISIH` diajukan pada tahap mana pun, **`job_batches.status` TETAP tertahan di fase sebelumnya** (tidak maju otomatis):
>   * Tahap `PENERIMAAN` → `status` tetap `DIKIRIM` (`received_at = NULL`).
>   * Tahap `KONVERSI` → `status` tetap `DITERIMA` (`processed_at = NULL`, **tidak** maju ke `SELESAI_PROSES`).
>   * Tahap `TERIMA_BALIK` → `status` tetap `DIKIRIM_BALIK` (`closed_at = NULL`).
> * Selama `discrepancy_status = 'OPEN'`, **semua** transisi maju (`receive`, `convert`, `return`, `close`) **WAJIB DITOLAK** dengan HTTP `409 DISCREPANCY_OPEN`. Di level database, constraint `chk_closed_requires_timestamps` juga mencegah status `CLOSED` bila `discrepancy_status = 'OPEN'`.
> * Nilai kuantitas kandidat yang dilaporkan pada `FLAG_SELISIH` (mis. `qty_jadi`, `qty_ng`, `qty_sisa` pada kasus `QCC-2026-004`) tetap dicatat di `movement_logs` dan dapat disimpan pada `job_batches` agar `v_qcc_batch_summary` langsung menampilkan selisih untuk tinjauan `Leader` (namun **dikecualikan** dari agregasi KPI `avg_yield_pct` di Dashboard QCC selama `discrepancy_status = 'OPEN'`).
> * **Perilaku `APPROVAL_KOREKSI`:** Mendukung 2 mode eksplisit untuk batch `OPEN`:
>   1. **`RESOLVE_AND_ADVANCE` (Default):** Menetapkan `discrepancy_status = 'RESOLVED'` dan **otomatis memajukan `status` 1 tahap** sesuai `discrepancy_stage` (`PENERIMAAN` → `DITERIMA`, `KONVERSI` → `SELESAI_PROSES`, `TERIMA_BALIK` → `CLOSED`), tanpa perlu operator submit ulang.
>   2. **`RESOLVE_ONLY`:** Menetapkan `discrepancy_status = 'RESOLVED'` sementara `status` tetap di tahap saat ini sehingga **operator harus melakukan submit ulang** dengan angka yang benar.

---

## 2. Rumus *Material Balance* & Contoh Perhitungan

### 2.1 Rumus Resmi (Phase 3 — Validasi Backend)

Sumber parameter `rasio_konversi` dan `tolerance_loss_pct` diambil dari baris **item FG** (`items` via `job_batches.item_fg_id`), karena satu bahan baku `RAW` (mis. Aluminium Ingot ADC12 dalam `kg`) dapat diproduksi menjadi berbagai SKU `FG` dengan bobot per `pcs` dan tingkat susut berbeda.

$$\text{Total RAW Terhitung} = \big((\text{qty\_jadi} + \text{qty\_ng}) \times \text{rasio\_konversi}\big) + \text{qty\_sisa}$$

$$\text{Selisih RAW} = \text{qty\_diterima} - \text{Total RAW Terhitung}$$

$$\text{Batas Toleransi RAW} = \text{qty\_diterima} \times \frac{\text{tolerance\_loss\_pct}}{100}$$

**Syarat Lolos Resmi (Wajib Kedua Batas Dipenuhi):**
```text
selisih_raw >= 0 AND selisih_raw <= batas_toleransi_raw
```
*(Sama dengan kolom `is_within_tolerance` pada view `v_qcc_batch_summary`. Nilai negatif `selisih_raw < 0` **tidak boleh** lolos meskipun secara aljabar `<= batas_toleransi_raw`.)*

* Semua perhitungan backend dibulatkan **3 desimal** (`ROUND(..., 3)`), selaras dengan tipe `NUMERIC(14,3)` di PostgreSQL.
* Gunakan aritmatika desimal aman di TypeScript (mis. integer scaled `×1000` atau library decimal) untuk menghindari *floating-point drift* seperti `0.1 + 0.2 = 0.30000000000000004`.

### 2.2 Contoh Perhitungan Lengkap

Asumsi parameter:
* `qty_diterima` = **100,000 kg** (Aluminium Ingot ADC12)
* `rasio_konversi` = **0,5000 kg/pcs FG** (`FG-BRK-001`)
* `tolerance_loss_pct` = **2,00%**
* `batas_toleransi_raw` = $100 \times (2 / 100) = \mathbf{2{,}000\text{ kg}}$

| Kasus | `qty_jadi` | `qty_ng` | `qty_sisa` | `total_raw_terhitung` | `selisih_raw` | Evaluasi | Hasil |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **A. Normal (di bawah batas)** | 190 pcs | 4 pcs | 2,000 kg | $((190+4)\times0{,}5)+2 = \mathbf{99{,}000}$ | `1,000 kg` | `0 <= 1,000 <= 2,000` | **LOLOS** → `SELESAI_PROSES` |
| **B. Tepat di batas toleransi (`<=`)** | 180 pcs | 6 pcs | 5,000 kg | $((180+6)\times0{,}5)+5 = \mathbf{98{,}000}$ | `2,000 kg` | `0 <= 2,000 <= 2,000` | **LOLOS** → `SELESAI_PROSES` |
| **C. Melewati batas (`>`)** | 170 pcs | 6 pcs | 5,000 kg | $((170+6)\times0{,}5)+5 = \mathbf{93{,}000}$ | `7,000 kg` | `7,000 > 2,000` | **DITOLAK** (`422`) → `FLAG_SELISIH` (status tertahan `DITERIMA`) |
| **D. Anomali negatif (`< 0`)** | 200 pcs | 6 pcs | 5,000 kg | $((200+6)\times0{,}5)+5 = \mathbf{108{,}000}$ | `-8,000 kg` | `-8,000 < 0` (gagal cek `>= 0`!) | **DITOLAK** (`422`) → `FLAG_SELISIH` (status tertahan `DITERIMA`) |

> [!NOTE]
> **Penanganan Kasus D (`selisih_raw < 0`):** Secara matematis nilai negatif lebih kecil dari batas toleransi positif, **tetapi secara fisik mustahil** (hasil melebihi bahan baku yang diterima). Backend tetap menolak dan memicu `FLAG_SELISIH` agar `Leader` memeriksa apakah terjadi salah ketik angka, timbangan tidak terkalibrasi, atau `rasio_konversi` master item sudah usang.

---

## 3. Penguncian Data & Perilaku Trigger PostgreSQL

### 3.1 Trigger `fn_lock_closed_batch()` pada `job_batches`
* Terpasang `BEFORE UPDATE OR DELETE` dengan nama `trg_01_job_batches_lock_closed` (berjalan **sebelum** trigger `updated_at`).
* **Saat `DELETE` batch `CLOSED`:** Selalu gagal dengan exception `BATCH_LOCKED` (`ERRCODE = 'QCC01'`, `HINT = 'BATCH_LOCKED'`), bahkan jika `app.allow_leader_adjustment = 'true'`.
* **Saat `UPDATE` batch `CLOSED`:**
  * Tanpa `SET LOCAL app.allow_leader_adjustment = 'true'` → **ditolak** dengan `ERRCODE = 'QCC01'` (`BATCH_LOCKED`). Backend memetakan ke HTTP `409 Conflict`.
  * Dengan `SET LOCAL app.allow_leader_adjustment = 'true'` di dalam transaksi Leader → **diizinkan**. Pengaturan `LOCAL` otomatis hilang saat `COMMIT`/`ROLLBACK` sehingga aman untuk koneksi Supabase Transaction Pooler.

**Urutan Transaksi Wajib Koreksi Leader:**
```sql
BEGIN;
SELECT * FROM public.job_batches WHERE id = $1 FOR UPDATE;
SET LOCAL app.allow_leader_adjustment = 'true';
UPDATE public.job_batches SET ... WHERE id = $1;
INSERT INTO public.movement_logs (
    batch_id, tahap, user_id, approved_by, catatan, payload_diff
) VALUES (
    $1, 'APPROVAL_KOREKSI', $leader_id, $leader_id, $catatan, $diff_jsonb
);
COMMIT;
```

### 3.2 Trigger `fn_prevent_log_mutation()` pada `movement_logs`
* Terpasang `BEFORE UPDATE OR DELETE`.
* **Semua** operasi `UPDATE` dan `DELETE` ditolak tanpa pengecualian (`ERRCODE = 'QCC02'`, `HINT = 'LOG_IMMUTABLE'`, tidak bentrok dengan kode bawaan PostgreSQL `P0002 = no_data_found`).

### 3.3 Constraint Integritas Penting
| Constraint | Tabel | Aturan | Error DB → HTTP |
| :--- | :--- | :--- | :--- |
| `chk_closed_requires_timestamps` | `job_batches` | Status `CLOSED` wajib memiliki seluruh timestamp (`sent_at` s.d. `closed_at`), aktor, kuantitas, dan `discrepancy_status <> 'OPEN'` | `23514` → `400` |
| `chk_distinct_raw_fg` | `job_batches` | `item_raw_id <> item_fg_id` | `23514` → `400` |
| `chk_movement_logs_flag_requires_evidence` | `movement_logs` | `FLAG_SELISIH` wajib `catatan` dan `foto_bukti` non-kosong | `23514` → `400` |
| `chk_movement_logs_approval_requires_reason` | `movement_logs` | `APPROVAL_KOREKSI` wajib `approved_by` dan `catatan` non-kosong | `23514` → `400` |

---

## 4. Concurrency Locking & Idempotency

1. **Row-Level Locking (`SELECT ... FOR UPDATE`):**
   Jika dua operator memindai QR yang sama secara bersamaan, transaksi pertama mengunci baris `job_batches` hingga `COMMIT`. Transaksi kedua membaca status terbaru setelah kunci dilepas dan akan ditolak bersih dengan `409 INVALID_TRANSITION` (tidak pernah menimpa data).
2. **Idempotency Replay (`Idempotency-Key`):**
   * Klien Android menghasilkan UUID v4 baru saat pengguna memulai suatu aksi submit dan **memakai ulang key yang sama** jika retry otomatis/manual akibat koneksi terputus.
   * Setiap mutasi sukses menyimpan `request_hash` (SHA-256 payload kanonis) beserta snapshot `response_status` dan `response_body` di tabel `idempotency_keys` (dalam transaksi DB yang sama).
   * Sebelum menjalankan mutasi (dan juga saat menangkap `ERRCODE = '23505'` pada `uq_idempotency_keys_scope` / `uq_*_idempotency_key` saat *race*), server **wajib membaca `idempotency_keys`** dan membandingkan `request_hash`:
     * **Payload identik → Replay sukses:** Kembalikan snapshot respons asli (`response_status` + `response_body`) disertai header `Idempotency-Replayed: true` dan `meta.replayed: true` — tetap akurat walau status batch sudah berubah setelahnya — dan **bukan** error `409 DUPLICATE_KEY` atau `500` dari `23505`.
     * **Payload berbeda → Konflik:** Kembalikan `409 IDEMPOTENCY_CONFLICT`.

---

## 5. Penomoran Batch & Format Label QR (50×50 mm)

### 5.1 Format `batch_no`
* Pola: `QCC-YYYY-NNN` (contoh: `QCC-2026-001`, reset urutan setiap tahun baru berdasarkan `APP_TIMEZONE = Asia/Jakarta`).
* Dibuat **server-side** di dalam transaksi pembuatan batch dengan perlindungan unique constraint + retry jika terjadi benturan paralel (atau advisory lock tahunan `pg_advisory_xact_lock`).

### 5.2 Spesifikasi Label QR 50×50 mm

```text
┌────────────────────────────────────┐
│  PT PROGRESS DIECAST — QCC IMS     │  (header kecil, bold)
│                                    │
│        ┌──────────────────┐        │
│        │                  │        │
│        │   QR CODE        │        │  ~30×30 mm, Error Correction: M / Q
│        │   (qr_token)     │        │  Quiet zone minimal 2 mm tiap sisi
│        │                  │        │
│        └──────────────────┘        │
│                                    │
│          QCC-2026-001              │  Fallback teks besar & tegas
│   RAW: ADC12  →  FG: FG-BRK-001    │  Teks bantu visual (opsional kecil)
└────────────────────────────────────┘
```

* **Isi QR Code (wajib):** **HANYA `qr_token`** (UUID v4, 36 karakter). Jangan menaruh JSON panjang, SKU, kuantitas, nama vendor, atau URL rahasia.
* **Fallback teks wajib:** `batch_no` (`QCC-2026-001`) dicetak jelas di bawah QR untuk input manual jika label tergores/kotor.
* **Opsi layout PDF:**
  * `label_50x50` (default): 1 halaman ukuran 50×50 mm untuk printer label thermal.
  * `a4_grid`: kisi label 50×50 mm pada kertas A4 untuk printer kantor biasa.
* **Rekomendasi fisik pabrik:** Gunakan stiker tahan oli/panas (synthetics/PP) atau *slip* pelindung plastik tahan debu di area *die casting*.

---

## 6. SLA `due_at` & Metrik QCC (`v_qcc_batch_summary`)

* **Zona Waktu:** Penyimpanan DB wajib `TIMESTAMPTZ` (UTC); tampilan & batas tanggal filter memakai `Asia/Jakarta` (`UTC+7`).
* **Acuan `sent_at` vs `created_at`:** `sent_at` adalah timestamp operasional resmi pengiriman batch (dipakai untuk `lead_time_jam`, `elapsed_jam`, filter periode dashboard, dan urutan default). `created_at` hanya metadata audit waktu insert database (disetarakan dengan `sent_at` pada `seed.sql` agar kronologi konsisten).
* **Default `due_at` (asumsi sementara):** `48 jam` sejak `sent_at` (dapat diubah pengguna saat membuat batch hingga kebijakan final dikunci).
* **`is_overdue`:** `true` jika dan hanya jika `status <> 'CLOSED' AND NOW() > due_at`.
* **`yield_pct`:** `(qty_jadi / (qty_jadi + qty_ng)) * 100`, bernilai `NULL` jika belum ada output (`qty_jadi + qty_ng = 0`). Pada agregasi KPI Dashboard QCC (`avg_yield_pct`), batch dengan `discrepancy_status = 'OPEN'` **wajib dikecualikan** agar angka kandidat yang belum disetujui `Leader` tidak membiaskan metrik.
* **`lead_time_jam`:** Dihitung `(closed_at - sent_at)` dalam jam **hanya untuk batch `CLOSED`** agar rata-rata *lead time* QCC tidak bias oleh batch yang masih berjalan. Untuk monitoring umur batch berjalan, gunakan kolom `elapsed_jam`.

---

## 7. Asumsi Terbuka dari PRD v1.1 (Menunggu Konfirmasi Klien)

1. **Arah proses (internal vs. eksternal):** Desain dibuat agnostik sehingga role `penerima` dapat dipakai oleh line internal maupun vendor/maklon.
2. **Pengiriman parsial (*partial return*):** Saat ini 1 batch = 1 pengiriman balik penuh. *Partial return* ditunda ke Fase 2.
3. **Saldo wadah (`polybox/pallet`):** Belum masuk tabel maupun validasi stok MVP.
4. **Standar satuan & `tolerance_loss_pct`:** Data di `database/seed.sql` hanya contoh uji (perlu nilai aktual per SKU).
5. **Durasi SLA `due_at`:** Default sementara `48 jam`; dapat disesuaikan menjadi per item/shift setelah konfirmasi klien.
