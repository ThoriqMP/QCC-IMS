# TASKS.md — Milestone Pengerjaan Bertahap

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Acuan: `docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md`, `AGENTS.md`, dan seluruh dokumen spesifikasi di `docs/`.

---

## Fase 0 — Fondasi Repositori & Konfirmasi Bisnis *(Saat Ini)*
- [x] Buat struktur folder (`docs/`, `database/`, `api/`, `mobile/`) dan pindahkan PRD v1.1 ke `docs/`.
- [x] Inisialisasi Git dan buat `.gitignore` (Node/Vercel/Flutter/env).
- [x] Tulis `AGENTS.md` dan `.env.example`.
- [x] Tulis `database/schema.sql` dan `database/seed.sql`.
- [x] Tulis spesifikasi teknis: `API_SPEC.md`, `BUSINESS_RULES.md`, `UI_SPEC.md`, `SETUP_DEPLOY.md`, `TEST_PLAN.md`, `TASKS.md`.
- [ ] **Review & konfirmasi 5 poin terbuka PRD v1.1** bersama PT Progress Diecast (arah internal/eksternal, *partial return*, saldo polybox/pallet, satuan & toleransi per SKU, SLA `due_at`).
- [ ] Kunci PRD ke v1.2 bila ada perubahan dari hasil konfirmasi klien.

---

## Fase 1 — Setup Cloud Supabase & Uji Skema Database
- [ ] Buat proyek Supabase (region Singapore `ap-southeast-1`).
- [ ] Jalankan `database/schema.sql` di SQL Editor; verifikasi 7 tabel (5 inti PRD + `refresh_tokens` + `idempotency_keys`), 1 view, trigger (`QCC01`/`QCC02`), dan RLS terkunci tanpa policy publik.
- [ ] Jalankan `database/seed.sql` di environment dev/staging dan verifikasi `v_qcc_batch_summary` (`TC-10.1` s.d. `TC-10.4`).
- [ ] Uji manual trigger `fn_lock_closed_batch()` (`TC-09.1`, `TC-09.2`) dan `fn_prevent_log_mutation()` (`TC-09.3`).
- [ ] Uji akses `anon key` ditolak RLS (`TC-01.8`).
- [ ] Buat bucket privat Supabase Storage **`bukti-selisih`** (limit 5 MB, MIME jpeg/png/webp, tanpa policy publik).
- [ ] Catat URL **Transaction Pooler** (port `6543`) dan `SUPABASE_SERVICE_ROLE_KEY`.

---

## Fase 2 — Backend API (`api/` — Vercel Serverless Hono + TypeScript + Zod)
- [x] Inisialisasi proyek Node.js/TypeScript + **Hono** + **Zod** + konfigurasi Vercel API-Only (`vercel.json`, ESLint, `tsc --noEmit`, Vitest).
- [x] Setup koneksi PostgreSQL Transaction Pooler (port `6543`, `prepare: false` pada `postgres.js`, SSL) + helper transaksi (`withTransaction`, `SELECT ... FOR UPDATE`, `SET LOCAL app.allow_leader_adjustment = 'true'`).
- [x] Setup Supabase server client (hanya untuk Signed Upload/Download URL bucket `bukti-selisih` dan opsi `private://` pada `app_versions`).
- [x] Middleware global: CORS, security headers, rate limit, request validation Zod, idempotency replay middleware (`idempotency_keys` + SHA-256 `request_hash` + snapshot response), error mapper (`QCC01` → `409 BATCH_LOCKED`, `QCC02` → `500 LOG_IMMUTABLE`, `23505` → cek idempotency replay dulu baru `409 DUPLICATE_KEY`, `23514` → `400`).
- [x] Endpoint publik: `GET /api/health` (dengan `SELECT 1`) & `GET /api/app/version` (tukar `private://` ke Signed URL bila memakai bucket privat).
- [x] Modul Autentikasi (`FR-01`): `login`, `refresh` (rotasi & reuse detection di `refresh_tokens`), `logout` (pencabutan server-side + `all_devices` via `token_version`), `me` (Argon2id/bcrypt + JWT + middleware auth cek `users.is_active` & `token_version` + RBAC).
- [x] Buat script CLI utilitas untuk generate hash password menggantikan placeholder di `seed.sql`.
- [x] Modul Master Data (`FR-02`): CRUD `users` & `items` (role `leader` untuk tulis, lainnya read-only).
- [x] Modul Batch & QR PDF (`FR-03`): `POST /api/batches` (idempotent + `QCC-YYYY-NNN`), `GET /api/batches`, `GET /api/batches/:id`, `GET /api/batches/:id/qr-pdf` (`label_50x50` & `a4_grid`, isi QR hanya `qr_token`).
- [x] Modul Scan Lookup (`FR-04`, `FR-08`): `GET /api/scan/lookup` (dukungan `qr_token` & fallback `batch_no`).
- [x] Modul Transisi Operasional (`FR-04`, `FR-06`, `FR-07`, `FR-08`):
  - [x] `POST /api/batches/:id/receive`
  - [x] `POST /api/batches/:id/convert` (validasi material balance presisi desimal aman)
  - [x] `POST /api/batches/:id/return`
  - [x] `POST /api/batches/:id/close`
- [x] Modul Storage Signed URL: `POST /api/storage/upload-url` & `GET /api/storage/download-url`.
- [x] Modul Discrepancy & Approval (`FR-05`, `FR-09`): `POST /api/batches/:id/discrepancy` & `POST /api/batches/:id/approve` (support `OPEN` resolve & `CLOSED` adjustment via `SET LOCAL`).
- [x] Modul Dashboard & Alerts (`FR-10`, `FR-12`): `GET /api/dashboard/summary` & `GET /api/dashboard/alerts`.
- [x] Modul Export Laporan (`FR-11`): `GET /api/reports/export` (`.xlsx` via `exceljs` & `.pdf` via `pdfkit`).
- [x] Tulis automated unit & integration test (19 kasus uji lulus; uji live terhadap PostgreSQL/Supabase nyata tetap dijalankan pada Fase 1/4).
- [ ] Deploy staging/production ke Vercel + smoke test terhadap Supabase nyata.
- [ ] Konfigurasi *scheduled ping* keep-alive ke `GET /api/health` (cron 2–3 hari sekali).

---

## Fase 3 — Aplikasi Android Flutter (`mobile/` — Distribusi `.apk`)
- [x] Inisialisasi struktur proyek Flutter Android (`pubspec.yaml`, `analysis_options.yaml`, `AndroidManifest.xml`, Gradle) + paket inti (`http`, `flutter_secure_storage`, `mobile_scanner`, `image_picker`, `flutter_image_compress`, `share_plus`, `url_launcher`, `shared_preferences`, `uuid`).
- [x] Konfigurasi `--dart-define=API_BASE_URL=...` (terverifikasi nol secret Supabase/JWT/DB di seluruh `mobile/`).
- [x] Implementasi Splash / Version Check & layar **Force Update** / banner soft update (`FR-13`).
- [x] Implementasi layar **Login** & manajemen sesi secure storage (`FR-01`).
- [x] Implementasi Shell & navigasi ramping maks. 3 tab sesuai role (`pengirim`, `penerima`, `leader`).
- [x] Implementasi layar **Buat Batch**, unduh & share/print **PDF Label QR 50×50 mm & A4** (`FR-03`).
- [x] Implementasi **Scanner QR Native** (flash/torch + haptic + fallback input manual `batch_no` di layar yang sama) (`FR-04`, `FR-08`).
- [x] Implementasi **Unified Smart Batch Action Screen**: Konfirmasi Terima, Input Konversi (+ kalkulator *material balance* real-time), Kirim Balik, Terima Balik & Close, **Flag Selisih inline** wajib alasan + foto terkompresi (~200–500 KB via Signed URL), serta Approval/Koreksi Leader + preview foto & timeline Audit Trail (`FR-04` s.d. `FR-09`).
- [x] Implementasi **Dashboard Leader**, alert **Overdue**, & **Export/Share Intent** (`.xlsx` & `.pdf`) (`FR-10`, `FR-11`, `FR-12`).
- [x] Implementasi layar **Master Item & Master User** (`FR-02`).
- [x] Implementasi draf lokal offline, retry dengan `Idempotency-Key` persisten, *disable button* saat submit, serta seluruh empty/loading/error state Bahasa Indonesia.
- [x] Jalankan `flutter pub get`, `dart format`, `flutter analyze` (0 error/0 warning), dan `flutter test` (6/6 lulus).

---

## Fase 4 — Pengujian End-to-End, Hardening & UAT
- [ ] Audit statis keamanan: pastikan tidak ada secret di `mobile/` maupun histori Git.
- [ ] Jalankan seluruh checklist `docs/TEST_PLAN.md` (`FR-01` s.d. `FR-13`).
- [ ] Uji performa scan QR & transisi pada koneksi 4G standar (target < ~1,5 detik).
- [ ] Uji cetak fisik label QR 50×50 mm dan scan ulang setelah kondisi pabrik (debu/oli/cahaya redup).
- [ ] UAT bersama perwakilan `pengirim`, `penerima`, dan `leader` PT Progress Diecast; catat dan perbaiki temuan *blocker*.

---

## Fase 5 — Rilis `.apk` v1.0.0 & Pilot Run QCC
- [ ] Siapkan proyek Supabase produksi (bersih tanpa data batch uji) & update Environment Variables produksi di Vercel.
- [ ] Buat release keystore Android & cadangkan di tempat aman di luar repositori.
- [ ] Build `.apk` rilis v1.0.0 (`--release --dart-define=API_BASE_URL=...`).
- [ ] Publikasikan `.apk` ke GitHub Releases / Supabase Storage bucket rilis terpisah & isi baris `app_versions` (`version_code = 1`, `min_version_code = 1`).
- [ ] Distribusikan `.apk` ke perangkat tim pilot QCC & jalankan *pilot run* paralel 1–2 minggu untuk mengumpulkan data **Before vs. After**.
