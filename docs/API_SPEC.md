# API_SPEC.md — Kontrak REST API

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Platform: **Vercel Serverless API-Only** (Hono + TypeScript + Zod)  
Database: **Supabase PostgreSQL 15+** (Transaction Pooler) + Storage Bucket Privat `bukti-selisih`  
Base URL (contoh): `https://api-qcc-ims.vercel.app`

---

## 1. Konvensi Umum

### 1.1 Header Standar
| Header | Wajib | Keterangan |
| :--- | :---: | :--- |
| `Content-Type` | Ya (POST/PATCH) | `application/json` |
| `Authorization` | Ya (kecuali endpoint publik) | `Bearer <access_token>` |
| `Idempotency-Key` | Wajib untuk mutasi batch | String unik (disarankan UUID v4) per aksi pengguna di Flutter. Dipakai ulang saat retry jaringan agar tidak terjadi duplikasi batch/log; retry dengan key yang sudah tersimpan & payload sama akan mengembalikan **replay respons sukses** (`Idempotency-Replayed: true`), bukan `409`/`500`. |

### 1.2 Format Respons Amplop (*Envelope*)

**Sukses:**
```json
{
  "success": true,
  "data": {},
  "meta": {
    "timestamp": "2026-12-22T16:30:00.000Z"
  }
}
```

**Gagal:**
```json
{
  "success": false,
  "error": {
    "code": "MATERIAL_BALANCE_EXCEEDED",
    "message": "Selisih bahan mentah (7.000 kg) melebihi batas toleransi (2.000 kg). Wajib ajukan Flag Selisih dengan foto bukti.",
    "details": {
      "total_raw_terhitung": 93.0,
      "selisih_raw": 7.0,
      "batas_toleransi_raw": 2.0
    }
  }
}
```

### 1.3 Daftar Kode Error Bisnis

| Kode Error | HTTP Status | Arti |
| :--- | :---: | :--- |
| `VALIDATION_ERROR` | `400` | Validasi Zod gagal (tipe salah, field wajib kosong, angka negatif). |
| `MISSING_EVIDENCE` | `400` | `FLAG_SELISIH` diajukan tanpa alasan (`catatan`) atau tanpa `foto_bukti`. |
| `UNAUTHORIZED` | `401` | Token tidak ada, format salah, atau kredensial login tidak valid. |
| `TOKEN_EXPIRED` | `401` | Access token atau refresh token kedaluwarsa. |
| `TOKEN_REVOKED` | `401` | Refresh token sudah dicabut (logout, rotasi, ganti password, atau akun dinonaktifkan). |
| `FORBIDDEN_ROLE` | `403` | Role pengguna tidak diizinkan mengakses endpoint atau aksi ini. |
| `NOT_FOUND` | `404` | Resource (`batch`, `item`, `user`, `qr_token`, `batch_no`) tidak ditemukan. |
| `DUPLICATE_KEY` | `409` | Konflik nilai unik (`username`, `kode_part`, `batch_no`). |
| `INVALID_TRANSITION` | `409` | Perpindahan status tidak sesuai *state machine*. |
| `DISCREPANCY_OPEN` | `409` | Aksi terblokir karena masih ada selisih berstatus `OPEN` yang belum di-resolve `Leader`. |
| `BATCH_LOCKED` | `409` | Batch berstatus `CLOSED` terkunci trigger database (`ERRCODE QCC01`). |
| `IDEMPOTENCY_CONFLICT` | `409` | `Idempotency-Key` sama dipakai ulang dengan payload request yang berbeda. |
| `MATERIAL_BALANCE_EXCEEDED` | `422` | Perhitungan material balance di luar toleransi (atau `selisih_raw < 0` anomali). |
| `RATE_LIMITED` | `429` | Melebihi batas request per jendela waktu. |
| `LOG_IMMUTABLE` | `500` | Pelanggaran trigger append-only `movement_logs` (`ERRCODE QCC02`). |
| `INTERNAL_ERROR` | `500` | Kesalahan server tidak terduga. |

### 1.4 Aturan Akses Ringkas
* **Publik (tanpa JWT):** `GET /api/health`, `GET /api/app/version`, `POST /api/auth/login`, `POST /api/auth/refresh`.
* **Terproteksi (wajib JWT):** Seluruh endpoint lainnya. Middleware auth **wajib** memverifikasi signature JWT, lalu mengecek **`users.is_active = true`** dan kecocokan **`users.token_version === jwt.tv`** di database (bila nonaktif atau versi tidak cocok → `401 TOKEN_REVOKED`).
* **Batasan visibilitas data per role:**
  * `leader`: akses penuh seluruh batch, dashboard, laporan, approval, master CRUD.
  * `pengirim`: akses penuh batch yang dibuatnya (`created_by = me`) serta master read-only.
  * `penerima`: akses batch operasional yang relevan untuk proses penerimaan/konversi/kirim balik serta master read-only.

---

## 2. Utilitas & Kontrol Versi Aplikasi

### 2.1 `GET /api/health`
Keep-alive & health check (memverifikasi koneksi Pooler DB dengan `SELECT 1`).
* **Role:** Publik
* **Response `200`:**
```json
{
  "success": true,
  "data": { "status": "ok", "database": "connected" },
  "meta": { "timestamp": "2026-12-22T16:30:00.000Z" }
}
```

### 2.2 `GET /api/app/version` (FR-13)
Mengecek versi terbaru Android `.apk` yang aktif di tabel `app_versions`.
* **Role:** Publik
* **Query:** `platform=android` (opsional, default `android`)
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "platform": "android",
    "version_name": "1.0.0",
    "version_code": 1,
    "min_version_code": 1,
    "download_url": "https://github.com/<ORG>/<REPO>/releases/download/v1.0.0/qcc-ims-v1.0.0.apk",
    "release_notes": "Rilis awal MVP Sistem Inventori Siklus Tertutup QCC."
  }
}
```
* **Logika klien Android:** Jika `appVersionCode < min_version_code` → tampilkan layar **Force Update** (blokir akses aplikasi). Jika `min_version_code <= appVersionCode < version_code` → tampilkan banner *soft update*.
* **Perilaku `download_url`:**
  * Jika di DB berupa URL HTTPS publik *read-only* (mis. GitHub Releases atau bucket publik terpisah `app-releases`), API mengembalikan URL tersebut apa adanya.
  * Jika di DB berupa path bucket **privat** (format `private://<bucket>/<path>`, **bukan** bucket `bukti-selisih`), API **wajib** menukarnya menjadi **Signed Download URL segar** (mis. TTL `1800` detik) sebelum dikirim ke klien.

---

## 3. Autentikasi (FR-01)

### 3.1 `POST /api/auth/login`
* **Role:** Publik (rate limit lebih ketat, mis. 10 req/menit/IP)
* **Request Body:**
```json
{
  "username": "pengirim_qcc",
  "password": "PasswordKuat123!"
}
```
* **Response `200`:** Mengembalikan pasangan `access_token` (berisi klaim `sub`, `role`, `tv` = `users.token_version`) dan `refresh_token` baru. Server menyimpan **hash SHA-256** `refresh_token` di tabel `refresh_tokens`.
* **Error:** `401 UNAUTHORIZED` (user tidak ada / nonaktif / password salah), `429 RATE_LIMITED`.

### 3.2 `POST /api/auth/refresh`
Memutar (*rotate*) `refresh_token` dan memvalidasi status pencabutan server-side di tabel `refresh_tokens`.
* **Role:** Publik (memvalidasi signature, masa berlaku, hash di `refresh_tokens`, `revoked_at IS NULL`, `users.is_active = true`, serta kecocokan `users.token_version`).
* **Request Body:**
```json
{
  "refresh_token": "eyJhbGciOi..."
}
```
* **Alur Transaksi:**
  1. `SELECT ... FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE`.
  2. Jika baris sudah `revoked_at IS NOT NULL` (indikasi *reuse*) → cabut seluruh refresh token aktif milik `user_id` tersebut & kembalikan `401 TOKEN_REVOKED`.
  3. Jika valid & user aktif → set `revoked_at = NOW()` pada token lama, sisipkan baris token baru (`replaced_by_id`), lalu kembalikan pasangan `access_token` + `refresh_token` baru.
* **Error:** `401 TOKEN_EXPIRED`, `401 TOKEN_REVOKED`, atau `401 UNAUTHORIZED`.

### 3.3 `POST /api/auth/logout`
* **Role:** Semua (`pengirim`, `penerima`, `leader`)
* **Request Body (opsional untuk pencabutan perangkat saat ini):**
```json
{
  "refresh_token": "eyJhbGciOi...",
  "all_devices": false
}
```
* **Logika server-side:**
  * Mencabut baris hash `refresh_token` di tabel `refresh_tokens` (`revoked_at = NOW()`).
  * Jika `all_devices: true`, menaikkan `users.token_version` sekaligus mencabut seluruh baris `refresh_tokens` aktif milik user tersebut (sehingga seluruh access & refresh token lama langsung tidak berlaku).
* **Response `200`:**
```json
{
  "success": true,
  "data": { "logged_out": true }
}
```
* **Catatan:** Klien wajib menghapus `access_token` & `refresh_token` dari Android Keystore (`flutter_secure_storage`).

### 3.4 `GET /api/auth/me`
* **Role:** Semua
* **Response `200`:** Profil pengguna aktif tanpa `password_hash`.

---

## 4. Master Users (FR-01, RBAC)

### 4.1 `GET /api/users`
* **Role:** `leader` (penuh); `pengirim` / `penerima` (403 `FORBIDDEN_ROLE` atau read daftar dasar tanpa data sensitif sesuai kebijakan — sesuai matriks RBAC PRD v1.1: `Read` untuk pengirim/penerima, **tidak boleh mengembalikan `password_hash`**).
* **Query:** `role`, `is_active`, `search`, `page=1`, `limit=20`
* **Response `200`:** Daftar user + metadata pagination.

### 4.2 `POST /api/users`
* **Role:** `leader` (lainnya: `403 FORBIDDEN_ROLE`)
* **Request Body:**
```json
{
  "username": "operator_line_b",
  "password": "PasswordAwalKuat!",
  "name": "Dedi Kurniawan",
  "role": "penerima",
  "lokasi": "Line Die Casting B"
}
```
* **Response `201`:** Data user baru (tanpa `password_hash`).
* **Error:** `409 DUPLICATE_KEY` jika `username` sudah ada.

### 4.3 `PATCH /api/users/:id`
* **Role:** `leader`
* **Request Body (parsial):**
```json
{
  "name": "Dedi Kurniawan",
  "role": "penerima",
  "lokasi": "Line Machining B",
  "is_active": true,
  "new_password": "OpsionalPasswordBaru123!"
}
```
* **Response `200`:** Data user terbarui.
* **Pencabutan sesi otomatis:** Jika `is_active` diubah ke `false`, `role` berubah, atau `new_password` diisi, server **wajib** menaikkan `users.token_version` dan mencabut seluruh `refresh_tokens` aktif milik user tersebut dalam transaksi yang sama.

---

## 5. Master Items (FR-02)

### 5.1 `GET /api/items`
* **Role:** Semua (`pengirim`, `penerima`, `leader`)
* **Query:** `tipe=RAW|FG`, `is_active=true|false`, `search`, `page=1`, `limit=50`
* **Response `200`:**
```json
{
  "success": true,
  "data": [
    {
      "id": "22222222-2222-4222-8222-222222222211",
      "kode_part": "FG-BRK-001",
      "nama_item": "Bracket Engine Cover",
      "tipe": "FG",
      "satuan": "pcs",
      "rasio_konversi": 0.5,
      "tolerance_loss_pct": 2.0,
      "is_active": true
    }
  ],
  "meta": { "page": 1, "limit": 50, "total": 5 }
}
```

### 5.2 `GET /api/items/:id`
* **Role:** Semua
* **Response `200`:** Detail item. `404 NOT_FOUND` bila tidak ditemukan.

### 5.3 `POST /api/items`
* **Role:** `leader`
* **Request Body:**
```json
{
  "kode_part": "FG-CVR-004",
  "nama_item": "Cover Timing Chain",
  "tipe": "FG",
  "satuan": "pcs",
  "rasio_konversi": 0.65,
  "tolerance_loss_pct": 2.5
}
```
* **Validasi Zod:** `kode_part` unik & tidak kosong, `tipe` ∈ `['RAW','FG']`, `rasio_konversi > 0`, `0 <= tolerance_loss_pct <= 100`.
* **Response `201`:** Item baru. `409 DUPLICATE_KEY` jika `kode_part` bentrok.

### 5.4 `PATCH /api/items/:id`
* **Role:** `leader`
* **Request Body (parsial):** `nama_item`, `satuan`, `rasio_konversi`, `tolerance_loss_pct`, `is_active`.
* **Response `200`:** Item terbarui.

---

## 6. Batch Management & Label QR (FR-03)

### 6.1 `POST /api/batches`
Membuat batch baru (Phase 1), menghasilkan `batch_no` (`QCC-YYYY-NNN`), `qr_token` (UUID), serta menulis log `DIKIRIM` dalam satu transaksi DB.
* **Role:** `pengirim` (lainnya: `403 FORBIDDEN_ROLE`)
* **Header:** `Idempotency-Key: <uuid>` (wajib)
* **Request Body:**
```json
{
  "item_raw_id": "22222222-2222-4222-8222-222222222201",
  "item_fg_id": "22222222-2222-4222-8222-222222222211",
  "qty_kirim": 100.0,
  "due_at": "2026-12-24T17:00:00+07:00",
  "catatan": "Pengiriman shift pagi ke Line A"
}
```
* **Validasi backend:** `item_raw_id` wajib bertipe `RAW` aktif, `item_fg_id` wajib bertipe `FG` aktif, `item_raw_id !== item_fg_id`, `qty_kirim > 0`.
* **Idempotency Replay:** Disimpan di tabel `idempotency_keys` (`request_hash` SHA-256 payload kanonis + snapshot `response_status`/`response_body`) dalam transaksi yang sama. Jika `Idempotency-Key` sudah tersimpan (atau tertangkap `23505` saat race), API **tidak** mengembalikan `409 DUPLICATE_KEY` atau `500` — bandingkan `request_hash`: bila identik, kembalikan replay snapshot respons sukses asli (`HTTP 201` + header `Idempotency-Replayed: true` + `meta.replayed: true`) walau status batch sudah berubah; bila berbeda, kembalikan `409 IDEMPOTENCY_CONFLICT`.
* **Catatan timestamp:** `sent_at` adalah timestamp operasional resmi pengiriman batch (dipakai untuk `lead_time_jam`, `elapsed_jam`, filter `from`/`to`, dan urutan default), sedangkan `created_at` hanya metadata audit baris database.
* **Response `201`:**
```json
{
  "success": true,
  "data": {
    "id": "33333333-3333-4333-8333-333333333399",
    "batch_no": "QCC-2026-008",
    "qr_token": "8f2f5f2e-6a2c-4f88-9b7a-123456789abc",
    "status": "DIKIRIM",
    "discrepancy_status": "NONE",
    "qty_kirim": 100.0,
    "due_at": "2026-12-24T10:00:00.000Z",
    "qr_pdf_url": "/api/batches/33333333-3333-4333-8333-333333333399/qr-pdf"
  }
}
```

### 6.2 `GET /api/batches`
Mengambil daftar batch dari view `v_qcc_batch_summary`.
* **Role:** Semua (tersaring sesuai scope role: `pengirim` melihat batch sendiri; `penerima` melihat batch operasional; `leader` melihat semua).
* **Query:** `status`, `discrepancy_status`, `overdue=true|false`, `from`, `to` (ISO date terhadap **`sent_at`**), `search` (`batch_no` / `kode_part`), `page=1`, `limit=20`, `sort=sent_at_desc|due_at_asc`.
* **Response `200`:** Array objek ringkasan batch + `meta` pagination.

### 6.3 `GET /api/batches/:id`
Detail lengkap 1 batch (dari `v_qcc_batch_summary`) beserta kronologi `movement_logs` terurut terbaru/kronologis.
* **Role:** Semua (sesuai visibilitas batch).
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "batch": {
      "id": "33333333-3333-4333-8333-333333333304",
      "batch_no": "QCC-2026-004",
      "qr_token": "44444444-4444-4444-8444-444444444404",
      "status": "DITERIMA",
      "discrepancy_status": "OPEN",
      "discrepancy_stage": "KONVERSI",
      "total_raw_terhitung": 93.0,
      "selisih_raw": 7.0,
      "batas_toleransi_raw": 2.0,
      "yield_pct": 96.59,
      "is_overdue": false
    },
    "logs": [
      {
        "id": "55555555-5555-4555-8555-555555555515",
        "tahap": "FLAG_SELISIH",
        "qty_input": 170.0,
        "qty_ng": 6.0,
        "qty_sisa": 5.0,
        "catatan": "Susut melebihi toleransi: selisih 7 kg (batas 2 kg).",
        "foto_bukti": "seed/QCC-2026-004/flag-konversi-sample.jpg",
        "waktu_scan": "2026-12-22T12:30:00.000Z"
      }
    ]
  }
}
```

### 6.4 `GET /api/batches/:id/qr-pdf`
Menghasilkan file PDF label QR siap cetak.
* **Role:** `pengirim`, `leader`
* **Query:** `layout=label_50x50|a4_grid` (default `label_50x50`)
* **Response `200`:** `Content-Type: application/pdf`, `Content-Disposition: inline; filename="QR-QCC-2026-008.pdf"`.
* **Aturan isi QR:** QR **hanya** mengkodekan `qr_token` (UUID). `batch_no` dicetak sebagai teks di bawah QR untuk fallback manual.

---

## 7. Scan Lookup (FR-04, FR-08)

### 7.1 `GET /api/scan/lookup`
Mencari batch berdasarkan hasil scan kamera (`qr_token`) maupun input manual cadangan (`batch_no`).
* **Role:** Semua (`pengirim`, `penerima`, `leader`)
* **Query:** Salah satu wajib:
  * `?qr_token=<uuid>` (jalur utama scan QR)
  * `?batch_no=QCC-2026-001` (jalur fallback teks jika stiker rusak)
* **Response `200`:** Data batch ringkas (`v_qcc_batch_summary`) + `allowed_next_actions` sesuai role & status saat ini (mis. `["RECEIVE", "FLAG_SELISIH"]`).
* **Error:** `400 VALIDATION_ERROR` (parameter kosong/invalid), `404 NOT_FOUND`.

---

## 8. Transisi Status Operasional (FR-04, FR-06, FR-07, FR-08)

Semua endpoint pada bagian ini berjalan dalam **1 transaksi DB** dengan `SELECT ... FOR UPDATE` dan wajib menyertakan header `Idempotency-Key`.

> **Aturan Idempotency Replay:** Sebelum insert/update (serta bila tertangkap `23505` pada `uq_idempotency_keys_scope` / `uq_movement_logs_idempotency_key` saat concurrent retry), API membaca tabel `idempotency_keys` dan mencocokkan `request_hash` (SHA-256 payload kanonis). Bila identik, API **me-replay snapshot respons sukses asli** (`response_status` + `response_body` + header `Idempotency-Replayed: true` + `meta.replayed: true`) — akurat walau status batch sudah berubah di kemudian hari — dan **bukan** error `409 DUPLICATE_KEY` atau `500`. Bila `request_hash` berbeda, kembalikan `409 IDEMPOTENCY_CONFLICT`.

### 8.1 `POST /api/batches/:id/receive` (Phase 2 — Terima Bahan)
* **Role:** `penerima` (lainnya: `403 FORBIDDEN_ROLE`)
* **Syarat status:** `status = 'DIKIRIM'` dan `discrepancy_status <> 'OPEN'`
* **Request Body:**
```json
{
  "qty_diterima": 100.0,
  "catatan": "Berat fisik sesuai surat jalan"
}
```
* **Logika:**
  * Jika `qty_diterima === qty_kirim` → ubah `status = 'DITERIMA'`, catat `received_by`, `received_at`, insert log `DITERIMA`.
  * Jika `qty_diterima !== qty_kirim` → tolak dengan `422` (atau `409`) kode `INVALID_TRANSITION` / arahkan UI ke endpoint `POST /api/batches/:id/discrepancy` (`stage: "PENERIMAAN"`) wajib foto & alasan.
* **Response `200`:** Data batch terbarui.

### 8.2 `POST /api/batches/:id/convert` (Phase 3 — Input Hasil Produksi & Material Balance)
* **Role:** `penerima`
* **Syarat status:** `status = 'DITERIMA'` dan `discrepancy_status <> 'OPEN'`
* **Request Body:**
```json
{
  "qty_jadi": 180,
  "qty_ng": 6,
  "qty_sisa": 5.0,
  "catatan": "Produksi shift 1 selesai"
}
```
* **Validasi Backend (*Material Balance*):**
  * `total_raw_terhitung = ((qty_jadi + qty_ng) * rasio_konversi) + qty_sisa`
  * `selisih_raw = qty_diterima - total_raw_terhitung`
  * `batas_toleransi_raw = qty_diterima * (tolerance_loss_pct / 100)`
  * Jika **`selisih_raw >= 0 AND selisih_raw <= batas_toleransi_raw`** → ubah `status = 'SELESAI_PROSES'`, catat `processed_by`, `processed_at`, insert log `SELESAI_PROSES` + `payload_diff`.
  * Jika **`selisih_raw < 0` atau `selisih_raw > batas_toleransi_raw`** → **rollback**, kembalikan `422 MATERIAL_BALANCE_EXCEEDED` beserta rincian angka agar UI mengarahkan operator ke `Flag Selisih`. (Nilai negatif `< 0` **dilarang** lolos sebagai `<=` karena berarti output melebihi bahan diterima.)
* **Response `200`:** Batch terbarui beserta ringkasan `material_balance`.

### 8.3 `POST /api/batches/:id/return` (Phase 4a — Kirim Balik Barang Jadi)
* **Role:** `penerima`
* **Syarat status:** `status = 'SELESAI_PROSES'` dan `discrepancy_status <> 'OPEN'`
* **Request Body:**
```json
{
  "catatan": "Polybox berisi 180 pcs FG dikirim ke gudang utama"
}
```
* **Logika:** Set `status = 'DIKIRIM_BALIK'`, `returned_by`, `returned_at`, insert log `DIKIRIM_BALIK`.
* **Response `200`:** Batch terbarui.

### 8.4 `POST /api/batches/:id/close` (Phase 4b — Terima Balik & Kunci Batch)
* **Role:** `pengirim`
* **Syarat status:** `status = 'DIKIRIM_BALIK'` dan `discrepancy_status <> 'OPEN'`
* **Request Body:**
```json
{
  "qty_terima_balik": 180,
  "catatan": "Jumlah fisik sesuai hasil produksi"
}
```
* **Logika:**
  * Jika `qty_terima_balik === qty_jadi` → set `status = 'CLOSED'`, `qty_terima_balik`, `closed_by`, `closed_at`, insert log `CLOSED`. Setelah commit, trigger `fn_lock_closed_batch()` otomatis mengunci baris ini.
  * Jika `qty_terima_balik !== qty_jadi` → arahkan UI ke `POST /api/batches/:id/discrepancy` (`stage: "TERIMA_BALIK"`).
* **Error:** `409 DISCREPANCY_OPEN`, `409 INVALID_TRANSITION`, `409 BATCH_LOCKED`.

---

## 9. Storage Signed URL (`bukti-selisih`)

### 9.1 `POST /api/storage/upload-url`
Meminta Signed Upload URL berumur pendek (default 300 detik) untuk upload foto langsung dari Android ke bucket privat `bukti-selisih`.
* **Role:** `pengirim`, `penerima`, `leader`
* **Request Body:**
```json
{
  "batch_id": "33333333-3333-4333-8333-333333333304",
  "stage": "KONVERSI",
  "content_type": "image/jpeg",
  "file_size_bytes": 342100
}
```
* **Validasi Zod:** `content_type` ∈ `['image/jpeg', 'image/png', 'image/webp']`, `0 < file_size_bytes <= 5242880` (5 MB).
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "bucket": "bukti-selisih",
    "object_path": "batches/33333333-3333-4333-8333-333333333304/konversi-1766421000-a1b2c3.jpg",
    "signed_upload_url": "https://<PROJECT_REF>.supabase.co/storage/v1/object/upload/sign/bukti-selisih/...",
    "token": "<upload_token>",
    "expires_in": 300
  }
}
```

### 9.2 `GET /api/storage/download-url`
Meminta Signed Download URL berumur pendek (default 900 detik) untuk menampilkan foto bukti selisih.
* **Role:** `leader` (semua bukti), `pengirim` / `penerima` (bukti batch terkait saja).
* **Query:** `?path=batches/.../konversi-xxx.jpg`
* **Validasi keamanan:** Cegah *path traversal* (`..`), pastikan path tercatat di `movement_logs.foto_bukti` milik batch yang boleh diakses user.
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "signed_url": "https://<PROJECT_REF>.supabase.co/storage/v1/object/sign/bukti-selisih/...",
    "expires_in": 900
  }
}
```

---

## 10. Discrepancy & Approval Leader (FR-05, FR-09)

### 10.1 `POST /api/batches/:id/discrepancy` (`FLAG_SELISIH`)
Melaporkan selisih kuantitas (Phase 2/4) atau pelanggaran material balance (Phase 3). Wajib alasan dan path foto bukti yang sudah diunggah ke `bukti-selisih`.
* **Role:** `penerima` (tahap `PENERIMAAN`, `KONVERSI`), `pengirim` (tahap `TERIMA_BALIK`).
* **Header:** `Idempotency-Key: <uuid>` (wajib)
* **Request Body:**
```json
{
  "stage": "KONVERSI",
  "qty_input": 170,
  "qty_ng": 6,
  "qty_sisa": 5.0,
  "catatan": "Ditemukan kerak aluminium berlebih di tungku saat pouring sehingga susut 7 kg.",
  "foto_bukti": "batches/33333333-3333-4333-8333-333333333304/konversi-1766421000-a1b2c3.jpg"
}
```
* **Logika (dalam 1 transaksi DB + `FOR UPDATE`):**
  * Verifikasi `status` sesuai `stage` (`PENERIMAAN` → `DIKIRIM`; `KONVERSI` → `DITERIMA`; `TERIMA_BALIK` → `DIKIRIM_BALIK`).
  * **`job_batches.status` TETAP tertahan** pada fase tersebut (contoh: saat `KONVERSI` memicu `FLAG_SELISIH`, `status` tetap `DITERIMA` dan `processed_at` tetap `NULL` — **tidak** maju ke `SELESAI_PROSES`), sementara `discrepancy_status` menjadi `'OPEN'` dan `discrepancy_stage = stage`.
  * Angka kandidat terlaporkan boleh disimpan sementara pada `job_batches` (agar `v_qcc_batch_summary` langsung menampilkan selisih di Dashboard Leader, selaras dengan `seed.sql` Batch `QCC-2026-004`) sekaligus direkam pada `movement_logs` (`qty_input`, `qty_ng`, `qty_sisa`, `payload_diff`).
  * Insert log `FLAG_SELISIH` lengkap `catatan`, `foto_bukti`, dan `payload_diff`.
* **Error:** `400 MISSING_EVIDENCE` (alasan/foto kosong), `403 FORBIDDEN_ROLE`, `409 BATCH_LOCKED`, `409 INVALID_TRANSITION`.

### 10.2 `POST /api/batches/:id/approve` (Approval Resolusi / Koreksi Leader)
Digunakan `Leader` untuk:
1. Menyelesaikan batch dengan `discrepancy_status = 'OPEN'` (menetapkan angka yang disetujui + opsi lanjutkan status ke fase berikutnya), **ATAU**
2. Melakukan koreksi pada batch yang sudah `CLOSED` (mengaktifkan `SET LOCAL app.allow_leader_adjustment = 'true';`).
* **Role:** `leader` (lainnya: `403 FORBIDDEN_ROLE`)
* **Header:** `Idempotency-Key: <uuid>` (wajib)
* **Request Body:**
```json
{
  "action": "RESOLVE_AND_ADVANCE",
  "target_status": "SELESAI_PROSES",
  "adjustments": {
    "qty_diterima": 100.0,
    "qty_jadi": 170,
    "qty_ng": 6,
    "qty_sisa": 5.0
  },
  "catatan": "Diverifikasi langsung bersama kepala line; selisih kerak 7 kg disetujui untuk dicatat sebagai loss aktual."
}
```
*(Pilihan `action` & perilaku status batch:*
* *`RESOLVE_AND_ADVANCE` (**default UI Leader**): set `discrepancy_status = 'RESOLVED'`, terapkan `adjustments`, dan **otomatis memajukan `status` 1 tahap** sesuai `discrepancy_stage` (`PENERIMAAN` → `DITERIMA`, `KONVERSI` → `SELESAI_PROSES`, `TERIMA_BALIK` → `CLOSED`) lengkap dengan timestamp & aktor fase tersebut.*
* *`RESOLVE_ONLY`: set `discrepancy_status = 'RESOLVED'` tanpa memajukan `status`; angka kandidat disesuaikan/dibersihkan sehingga **operator wajib submit ulang** pada tahap tersebut.*
* *`CLOSED_ADJUSTMENT`: khusus koreksi batch berstatus `CLOSED` menggunakan `SET LOCAL app.allow_leader_adjustment = 'true'`; `status` tetap `CLOSED`.)*
* **Alur Transaksi Wajib (bila batch `CLOSED`):**
  ```sql
  BEGIN;
  SELECT * FROM job_batches WHERE id = $1 FOR UPDATE;
  SET LOCAL app.allow_leader_adjustment = 'true';
  UPDATE job_batches SET ... WHERE id = $1;
  INSERT INTO movement_logs (tahap, user_id, approved_by, catatan, payload_diff, ...)
    VALUES ('APPROVAL_KOREKSI', ...);
  COMMIT;
  ```
* **Response `200`:** Batch terbarui + log `APPROVAL_KOREKSI` yang baru dibuat (termasuk `payload_diff.before` dan `payload_diff.after`).

---

## 11. Dashboard KPI QCC & Notifikasi Internal (FR-10, FR-12)

### 11.1 `GET /api/dashboard/summary`
* **Role:** `leader` (full), `pengirim` / `penerima` (ringkasan terbatas sesuai scope).
* **Query:** `from` (ISO date terhadap `sent_at`), `to` (ISO date terhadap `sent_at`) — default 30 hari terakhir.
* **Aturan Agregasi KPI:** `avg_yield_pct` **wajib mengecualikan** batch dengan `discrepancy_status = 'OPEN'` (`WHERE discrepancy_status <> 'OPEN' AND yield_pct IS NOT NULL`) agar angka kandidat yang belum diverifikasi `Leader` tidak membiaskan KPI QCC.
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "periode": { "from": "2026-11-22", "to": "2026-12-22" },
    "counts_by_status": {
      "DIKIRIM": 1,
      "DITERIMA": 2,
      "SELESAI_PROSES": 2,
      "DIKIRIM_BALIK": 1,
      "CLOSED": 1
    },
    "total_batches": 7,
    "overdue_count": 1,
    "open_discrepancy_count": 1,
    "avg_lead_time_jam": 24.0,
    "avg_yield_pct": 97.28,
    "discrepancy_rate_pct": 14.29,
    "overdue_batches": [
      {
        "id": "33333333-3333-4333-8333-333333333305",
        "batch_no": "QCC-2026-005",
        "status": "DITERIMA",
        "due_at": "2026-12-22T02:30:00.000Z",
        "elapsed_jam": 80.0
      }
    ]
  }
}
```

### 11.2 `GET /api/dashboard/alerts`
Endpoint ringan untuk badge notifikasi internal `Leader` (FR-12).
* **Role:** `leader`
* **Response `200`:**
```json
{
  "success": true,
  "data": {
    "open_discrepancy_count": 1,
    "overdue_count": 1,
    "total_badge": 2
  }
}
```

---

## 12. Ekspor Laporan QCC (FR-11)

### 12.1 `GET /api/reports/export`
* **Role:** `leader` (lainnya: `403 FORBIDDEN_ROLE`)
* **Query:**
  * `format=xlsx|pdf` (wajib)
  * `from=YYYY-MM-DD` (opsional)
  * `to=YYYY-MM-DD` (opsional)
  * `status` (opsional)
* **Response `200`:**
  * Untuk `xlsx`: `Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `Content-Disposition: attachment; filename="laporan-qcc-2026-12-22.xlsx"`
  * Untuk `pdf`: `Content-Type: application/pdf`, `Content-Disposition: attachment; filename="laporan-qcc-2026-12-22.pdf"`
* **Isi laporan:** Ringkasan KPI periode, tabel detail batch (dari `v_qcc_batch_summary`), daftar `FLAG_SELISIH` & `APPROVAL_KOREKSI`, serta catatan jumlah batch `overdue`.
