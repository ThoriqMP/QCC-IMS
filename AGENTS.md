# AGENTS.md — Aturan Main AI Coding Agent

Proyek: **Sistem Inventori, QC Finish Good, QA Labeling & Surat Jalan (`QCC-IMS` v2.0)** — **PT Progress Diecast ↔ PT Tri Karya Harmegi (*Takagi*)**  
Dokumen acuan utama aktif: `docs/PRD_v2.0_QCC_IMS.md` *(PRD v1.1 tetap disimpan sebagai arsip modul dormant `ENABLE_LEGACY_RAW_FG`)*

> [!IMPORTANT]
> 1. Sebelum menulis atau mengubah kode di `api/` maupun `mobile/`, AI coding agent **WAJIB** membaca `docs/PRD_v2.0_QCC_IMS.md`, spesifikasi di `docs/`, dan `database/schema.sql`.
> 2. **Aturan Hidden / Dormant Feature (`ENABLE_LEGACY_RAW_FG=false`):** DILARANG menghapus (`DROP TABLE`/`DROP VIEW`) tabel, endpoint, maupun kode v1.0.0 (`items`, `job_batches`, `movement_logs`, `v_qcc_batch_summary`). Pertahankan utuh di balik feature flag `ENABLE_LEGACY_RAW_FG=false`.
> 3. **Kewajiban Log Perubahan Ter-gitignore:** Setiap perubahan kode, migrasi DB, konfigurasi, atau keputusan bisnis **WAJIB** langsung dicatat di `docs/CHANGELOG_PERUBAHAN.md`. Folder `docs/` (termasuk `docs/references/` dan `docs/CHANGELOG_PERUBAHAN.md`) **ter-gitignore** dan **DILARANG KERAS** di-stage/push ke GitHub (`git add -f docs/` dilarang).

---

## 1. Ringkasan Arsitektur & Tech Stack Final (Dikunci)

| Lapisan | Teknologi Final | Lokasi Folder | Catatan |
| :--- | :--- | :--- | :--- |
| **Client** | **Flutter (Android `.apk`)** | `mobile/` | Distribusi internal/*sideload*, **tanpa Google Play Store**. |
| **Backend API** | **Hono (TypeScript) + Zod** di **Vercel Serverless API-Only** | `api/` | Tanpa UI web; melayani JSON, PDF label QR, dan export XLSX/PDF. |
| **Database** | **Supabase PostgreSQL 15+** | `database/` | Akses **server-side only** via **Transaction Pooler** (SSL, port `6543`). |
| **File Storage** | **Supabase Storage** bucket privat **`bukti-selisih`** | Server-signed | Upload/download langsung dari Android via **Signed URL** berumur pendek. |

**Sumber Kebenaran (*Source of Truth*):**
* Spesifikasi API: `docs/API_SPEC.md`
* Aturan Bisnis & *Material Balance*: `docs/BUSINESS_RULES.md`
* Spesifikasi Layar & UX Flutter: `docs/UI_SPEC.md`
* Setup Cloud & Deploy: `docs/SETUP_DEPLOY.md`
* Rencana Pengujian & UAT: `docs/TEST_PLAN.md`
* Milestone Pengerjaan: `docs/TASKS.md`
* Skema DB: `database/schema.sql` dan `database/seed.sql`

---

## 2. Aturan Keamanan Kritis (*Zero Secret in APK*)

1. **DILARANG KERAS** menyimpan atau menyematkan hal berikut di dalam `mobile/` (kode Dart, aset, config Android, `--dart-define`, atau file `.apk`):
   * `SUPABASE_SERVICE_ROLE_KEY`
   * Connection string PostgreSQL (`DATABASE_URL` / `DIRECT_URL`)
   * `JWT_ACCESS_SECRET` atau `JWT_REFRESH_SECRET`
   * `SUPABASE_URL` / `anon key` untuk akses langsung tabel database
2. `mobile/` **HANYA** boleh mengetahui **`API_BASE_URL`** (HTTPS) yang mengarah ke Vercel Serverless API.
3. **RLS Terkunci:** Semua tabel (`users`, `refresh_tokens`, `idempotency_keys`, `items`, `job_batches`, `movement_logs`, `app_versions`) mengaktifkan Row Level Security (RLS) **tanpa policy publik**. Jangan pernah menambahkan policy publik (`USING (true)`) agar data tidak bisa diakses lewat *anon key*.
4. **Password Hashing:** Gunakan **Argon2id** (prioritas) atau **bcrypt** (cost >= 10). Jangan pernah menyimpan password plaintext atau hash lemah (MD5/SHA1/SHA256 biasa).
5. **Token di Android:** Access Token (pendek, mis. 15 menit) dan Refresh Token (mis. 7 hari) wajib disimpan di *secure storage* (`flutter_secure_storage` / Android Keystore), bukan di `SharedPreferences` biasa.
6. **Upload Bukti Selisih:** Tidak boleh mengirim file gambar besar melalui body Vercel Serverless Function. Gunakan alur `POST /api/storage/upload-url` → upload langsung ke bucket privat `bukti-selisih` → simpan **path objek** (bukan URL publik permanen) di `movement_logs.foto_bukti`.
7. **QR Code Minimalis:** Payload QR **HANYA** berisi `qr_token` (UUID acak). Jangan pernah menaruh SKU, kuantitas, nama vendor, atau token auth di dalam QR Code.

---

## 3. Aturan Database & Transaksi (WAJIB)

1. **Wajib Transaction Pooler di `api/`:**
   * Koneksi runtime di Vercel **wajib** memakai URL Supabase **Transaction Pooler** (port `6543`, SSL aktif) dan **menonaktifkan prepared statements** (`prepare: false` bila memakai `postgres.js`, atau konfigurasi setara pada mode transaksi PgBouncer).
   * Tutup/lepaskan client pool dengan aman sesuai pola *serverless* agar koneksi tidak bocor (*connection exhaustion*).
2. **Wajib Transaksi + Row-Level Locking (`SELECT ... FOR UPDATE`):**
   * Setiap endpoint yang mengubah `job_batches` (`receive`, `convert`, `return`, `close`, `discrepancy`, `approve`) **wajib** dijalankan dalam **satu transaksi database** (`BEGIN ... COMMIT` / `ROLLBACK` pada error) dengan pola:
     1. `BEGIN`
     2. `SELECT * FROM job_batches WHERE id = $1 FOR UPDATE` (mencegah *race condition* & *double scan*)
     3. Validasi status saat ini, `discrepancy_status`, *role*, dan *material balance*
     4. `UPDATE job_batches ...`
     5. `INSERT INTO movement_logs ...`
     6. `COMMIT`
3. **Aturan Khusus Koreksi `Leader` pada Batch `CLOSED`:**
   * Trigger `fn_lock_closed_batch()` akan menolak (`BATCH_LOCKED`) setiap `UPDATE` pada baris `job_batches` dengan status `CLOSED` (dan melarang `DELETE` pada batch `CLOSED`).
   * **Hanya** endpoint approval milik role `leader` yang boleh mengoreksi batch `CLOSED`, dan **wajib** mengikuti urutan exact berikut dalam **satu transaksi**:
     ```sql
     BEGIN;
     SET LOCAL app.allow_leader_adjustment = 'true';
     UPDATE job_batches SET ... WHERE id = $1;
     INSERT INTO movement_logs (batch_id, tahap, user_id, approved_by, catatan, payload_diff, ...)
       VALUES ($1, 'APPROVAL_KOREKSI', $leader_id, $leader_id, $catatan, $diff_jsonb, ...);
     COMMIT;
     ```
   * **DILARANG** memakai `SET app.allow_leader_adjustment = 'true'` (level sesi/global). **Wajib `SET LOCAL`** agar otomatis hilang saat transaksi berakhir (sangat penting pada Transaction Pooler PgBouncer!).
   * **DILARANG** menonaktifkan trigger (`DISABLE TRIGGER`) atau mengubah trigger dari kode aplikasi.
4. **Audit Trail Append-Only:**
   * `movement_logs` bersifat *immutable*. **DILARANG** menulis perintah `UPDATE` atau `DELETE` terhadap tabel `movement_logs` di kode aplikasi maupun migrasi.
5. **Idempotency & Replay:**
   * Semua endpoint mutasi (`POST /api/batches`, `receive`, `convert`, `return`, `close`, `discrepancy`, `approve`) **wajib** mendukung header `Idempotency-Key` dan menyimpan `request_hash` (SHA-256 payload kanonis) beserta snapshot `response_status` & `response_body` di tabel `idempotency_keys` (dalam transaksi yang sama) agar replay tetap akurat walau status batch sudah berubah.
   * Retry dengan `Idempotency-Key` yang sudah tersimpan dan `request_hash` identik **WAJIB mengembalikan replay snapshot respons sukses sebelumnya** (`HTTP 200/201` + header `Idempotency-Replayed: true`), **bukan** error `409 DUPLICATE_KEY` atau `500` dari `23505`. Hanya bila `request_hash` berbeda barulah dikembalikan `409 IDEMPOTENCY_CONFLICT`.
6. **Mapping Error Trigger Postgres ke HTTP:**
   * Tangkap `ERRCODE = 'QCC01'` (`BATCH_LOCKED`) → HTTP `409 Conflict`
   * Tangkap `ERRCODE = 'QCC02'` (`LOG_IMMUTABLE`) → HTTP `500 Internal Server Error` (atau `403` jika diperlukan kebijakan audit)
   * Tangkap `ERRCODE = '23505'` (unique violation) → cek apakah berasal dari `uq_*_idempotency_key` (lakukan replay check) sebelum memetakan sisanya ke HTTP `409 Conflict` (`DUPLICATE_KEY`)
   * Tangkap `ERRCODE = '23514'` (check constraint violation) → HTTP `400 Bad Request`

---

## 4. Validasi Data & Kontrak API

1. **Wajib Validasi Zod di `api/`:** Setiap `params`, `query`, `headers` (termasuk `Idempotency-Key` opsional/wajib sesuai spec), dan JSON `body` wajib diparsing menggunakan skema **Zod** sebelum menyentuh database.
2. **Jangan Percaya Kalkulasi Klien:** Kalkulasi *material balance* di Flutter hanya untuk umpan balik UI cepat. **Validasi resmi wajib dijalankan ulang di backend** berdasarkan nilai `rasio_konversi` dan `tolerance_loss_pct` terbaru di tabel `items` (dalam transaksi DB).
3. **RBAC & Auth Middleware Tegas:** Semua endpoint terproteksi wajib memverifikasi JWT signature, mengecek **`users.is_active = true`** dan kecocokan **`users.token_version === jwt.tv`** di database (agar logout *all devices* / penonaktifan akun langsung memblokir access token lama dengan `401 TOKEN_REVOKED`), lalu memeriksa `role`; akses lintas role wajib mengembalikan **HTTP `403 Forbidden`** dengan kode `FORBIDDEN_ROLE`.
4. **Format Respons Konsisten:** Ikuti amplop JSON (`success`, `data`, `error`, `meta`) dan daftar kode error bisnis pada `docs/API_SPEC.md`.
5. **Angka & Kuantitas:** Gunakan numerik presisi aman (hindari *floating-point drift* pada perbandingan toleransi; bulatkan 3 desimal konsisten dengan `NUMERIC(14,3)` di PostgreSQL). Kuantitas tidak boleh negatif (`>= 0`, dan `qty_kirim > 0`).

---

## 5. Konvensi Penamaan & Struktur Kode

| Konteks | Konvensi | Contoh |
| :--- | :--- | :--- |
| **Database (tabel, kolom, index, fungsi)** | `snake_case` | `job_batches`, `qty_terima_balik`, `fn_lock_closed_batch`, `idx_job_batches_due_at` |
| **SQL Constraints** | Prefix jelas (`pk_`, `fk_`, `uq_`, `chk_`) | `chk_closed_requires_timestamps`, `chk_distinct_raw_fg` |
| **API Routes** | `kebab-case`, jamak untuk resource | `/api/batches/:id/qr-pdf`, `/api/storage/upload-url`, `/api/app/version` |
| **TypeScript (`api/`)** | File `kebab-case.ts`; variabel/fungsi `camelCase`; tipe/schema `PascalCase`; konstanta `UPPER_SNAKE_CASE` | `batch-service.ts`, `approveBatch()`, `ApproveBatchSchema` |
| **Flutter / Dart (`mobile/`)** | File `snake_case.dart`; kelas `PascalCase`; variabel/method `camelCase` | `scan_qr_screen.dart`, `BatchRepository`, `submitReceive()` |
| **Kode Error Bisnis** | `UPPER_SNAKE_CASE` | `BATCH_LOCKED`, `DISCREPANCY_OPEN`, `MATERIAL_BALANCE_EXCEEDED` |
| **Bahasa** | Penjelasan bisnis, UI copy, komentar domain, dan pesan error user dalam **Bahasa Indonesia**; identifier teknis mengikuti pola repositori | `"Batch sudah berstatus CLOSED dan terkunci"` |
| **Git Commit** | Conventional Commits | `feat(api): add material balance validation`, `fix(mobile): compress flag photo` |

---

## 6. Protokol Sebelum Menandai Tugas Selesai

Sebelum mengakhiri tugas implementasi atau membuat PR, agent **WAJIB** menjalankan pengecekan yang berlaku dan melaporkan hasilnya secara jujur (tidak mengklaim lulus tanpa benar-benar dijalankan):

### Untuk perubahan di `api/` (Node.js / TypeScript)
* Lint (mis. `npm run lint` / `pnpm lint`)
* Typecheck (`npm run typecheck` / `tsc --noEmit`)
* Unit & integration test (`npm test`)
* Pastikan tidak ada secret ter-commit dan `.env.example` diperbarui bila ada env var baru.

### Untuk perubahan di `mobile/` (Flutter / Dart)
* Format check (`dart format --output=none --set-exit-if-changed .`)
* Static analysis (`flutter analyze`)
* Automated test (`flutter test`)
* Pastikan tidak ada hardcoded secret, key Supabase, atau URL DB di seluruh folder `mobile/`.

### Untuk perubahan di `database/`
* Pastikan skrip SQL idempotent bila relevan (`CREATE OR REPLACE`, `IF NOT EXISTS`).
* Perbarui `docs/API_SPEC.md`, `docs/BUSINESS_RULES.md`, atau `docs/TEST_PLAN.md` bila aturan bisnis atau kolom berubah.
* Uji eksekusi `schema.sql` dan `seed.sql` pada instance PostgreSQL 15+ lokal/staging, termasuk verifikasi trigger `fn_lock_closed_batch()`, `fn_prevent_log_mutation()`, dan RLS terkunci.

---

## 7. Batasan Ruang Lingkup MVP (Jangan Over-Engineer)

Jangan menambahkan fitur di luar PRD v1.1 tanpa persetujuan eksplisit:
* Tidak ada ERP penuh, akuntansi, HPP, atau pajak.
* Tidak ada integrasi RFID, sensor IoT, atau timbangan digital.
* Tidak ada *partial return* multi-surat jalan (Fase 2).
* Tidak ada publikasi Google Play Store.
* Tidak ada halaman web admin terpisah (Vercel hanya API-Only).
