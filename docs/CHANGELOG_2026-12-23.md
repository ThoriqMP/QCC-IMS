# Dokumentasi Perubahan & Pembuatan File — 23 Desember 2026

Proyek: **Sistem Inventori Siklus Tertutup QCC (*Closed-Loop Raw-to-FG Tracker*)** — **PT Progress Diecast**  
Tanggal Pencatatan: **22–23 Desember 2026 (WIB)**  
Cakupan: **Fase 0 (Fondasi & Spesifikasi)**, **Fase 2 (Backend API Vercel/Hono)**, dan **Fase 3 (Aplikasi Android Flutter)**

---

## 1. Ringkasan Statistik

| Kategori | Jumlah File | Keterangan |
| :--- | :---: | :--- |
| **Root & Konfigurasi** | 3 | `.gitignore`, `.env.example`, `AGENTS.md` |
| **Database (`database/`)** | 2 | `schema.sql`, `seed.sql` |
| **Dokumentasi (`docs/`)** | 8 | 1 file dipindahkan (`PRD v1.1`) + 6 spesifikasi teknis + dokumen changelog ini |
| **Backend API (`api/`)** | 38 | Konfigurasi, entry Vercel, core libs, middlewares, 9 modul route, script hash, 4 suite test (`package-lock.json` ikut tercatat) |
| **Mobile Flutter (`mobile/`)** | 29 | Konfigurasi Flutter/Android/Gradle, 18 file Dart (`lib/`), 3 file tes (`test/`) |
| **Total** | **80** | *(Tidak termasuk direktori `api/node_modules/` dan `.git/`)* |

### Status Verifikasi per 23 Desember 2026
* **Backend API (`api/`):**
  * `npm --prefix api run typecheck` (`tsc --noEmit`) — **LULUS (0 error)**
  * `npm --prefix api run lint` (`eslint src api scripts tests`) — **LULUS (0 error, 0 warning)**
  * `npm --prefix api test` (`vitest run`) — **LULUS (4 file uji, 19/19 tes lulus)**
* **Mobile Flutter (`mobile/`):**
  * Audit keamanan *Zero Secret in APK* (`Select-String`) — **LULUS (0 secret ditemukan)**
  * `dart format`, `flutter analyze`, `flutter test` — **Belum dijalankan** (Flutter/Dart SDK belum terpasang di mesin ini)

---

## 2. File yang Dipindahkan & Diubah (*Moved / Modified*)

| File | Aksi | Ringkasan Perubahan |
| :--- | :---: | :--- |
| `docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md` | Dipindahkan | Dipindahkan dari root (`prd_sistem_inventori_qcc_pt_progress_diecast_v1_1.md`) ke folder `docs/` dan dirapikan penamaannya. |
| `AGENTS.md` | Dibuat & Direvisi | Ditambahkan aturan RLS 7 tabel (`refresh_tokens`, `idempotency_keys`), `prepare: false` pada Transaction Pooler port `6543`, validasi middleware auth `is_active` & `token_version`, idempotency replay snapshot, dan mapping trigger `QCC01`/`QCC02`. |
| `database/schema.sql` | Dibuat & Direvisi | Penambahan kolom `users.token_version`, tabel `refresh_tokens` & `idempotency_keys` (RLS aktif tanpa policy publik), kode error kustom trigger `QCC01`/`QCC02`, kolom `is_within_tolerance` pada `v_qcc_batch_summary`, serta komentar kontrak `sent_at` vs `created_at` dan `download_url`. |
| `database/seed.sql` | Dibuat & Direvisi | Penyelarasan `created_at`/`updated_at` terhadap `sent_at`, penguatan `ON CONFLICT DO NOTHING`, dan catatan aman terhadap trigger append-only `QCC02`. |
| `docs/API_SPEC.md` | Dibuat & Direvisi | Penambahan `TOKEN_REVOKED`, rotasi/pencabutan `refresh_tokens`, cek `is_active` & `token_version` di middleware auth, replay snapshot `idempotency_keys`, syarat `selisih_raw >= 0 AND <= batas`, penahanan `status` saat `FLAG_SELISIH`, perilaku `APPROVAL_KOREKSI`, pengecualian `OPEN` pada `avg_yield_pct`, dan opsi `private://` pada `GET /api/app/version`. |
| `docs/BUSINESS_RULES.md` | Dibuat & Direvisi | Penegasan syarat ganda material balance, penahanan status `FLAG_SELISIH`, mode `RESOLVE_AND_ADVANCE` vs `RESOLVE_ONLY`, `QCC01`/`QCC02`, idempotency replay snapshot, pemisahan `sent_at` vs `created_at`, dan pengecualian `OPEN` pada KPI `yield_pct`. |
| `docs/SETUP_DEPLOY.md` | Dibuat & Direvisi | Pembaruan jumlah tabel (7 tabel + RLS), penegasan `prepare: false` di port `6543`, dan 2 opsi hosting `app_versions.download_url` (publik vs `private://` Signed URL). |
| `docs/TEST_PLAN.md` | Dibuat & Direvisi | Penambahan `TC-01.4b`, `TC-01.4c`, `TC-13.3`, update `TC-01.8`, `TC-03.4`, `TC-06.3/06.4`, `TC-09.1–09.3` (`QCC01`/`QCC02`), dan `TC-10.5` (KPI `avg_yield_pct` kecualikan `OPEN`). |
| `docs/TASKS.md` | Dibuat & Diperbarui | Pembaruan progres checkbox untuk Fase 0, Fase 2 (`api/`), dan Fase 3 (`mobile/`). |

---

## 3. File Baru — Root & Konfigurasi

| Path File | Tujuan |
| :--- | :--- |
| `.gitignore` | Mengabaikan file `.env`, keystore/sertifikat, `node_modules/`, build Flutter/Android, `.vercel/`, dan file ekspor. |
| `.env.example` | Template variabel environment untuk `api/` (Vercel Serverless + Supabase Pooler) dan `mobile/` (`API_BASE_URL` saja). |
| `AGENTS.md` | Aturan main arsitektur, keamanan (*Zero Secret in APK*), transaksi DB, dan protokol kualitas untuk AI coding agent. |

---

## 4. File Baru — Database (`database/`)

| Path File | Tujuan |
| :--- | :--- |
| `database/schema.sql` | Skema PostgreSQL 15+ lengkap: 7 tabel (`users`, `refresh_tokens`, `idempotency_keys`, `items`, `job_batches`, `movement_logs`, `app_versions`), view `v_qcc_batch_summary` (`security_invoker = true`), trigger `fn_set_updated_at()`, `fn_lock_closed_batch()` (`QCC01`), `fn_prevent_log_mutation()` (`QCC02`), dan RLS terkunci tanpa policy publik. |
| `database/seed.sql` | Data uji idempotent: 3 akun (placeholder hash), item `RAW`/`FG`, 7 `job_batches` lintas semua fase (termasuk tepat toleransi, `OPEN`, `RESOLVED`, `overdue`, `CLOSED`), `movement_logs`, dan baris awal `app_versions` (`1.0.0`). |

---

## 5. File Baru — Dokumentasi Teknis (`docs/`)

| Path File | Tujuan |
| :--- | :--- |
| `docs/API_SPEC.md` | Kontrak REST API lengkap (endpoint, role, header, payload, respons, dan kode error bisnis). |
| `docs/BUSINESS_RULES.md` | State machine, rumus & contoh material balance, perilaku trigger/constraint, idempotency, dan format label QR 50×50 mm. |
| `docs/UI_SPEC.md` | Peta layar dan perilaku UX Flutter Android per role beserta state Bahasa Indonesia dan draf offline. |
| `docs/SETUP_DEPLOY.md` | Panduan setup Supabase, Transaction Pooler, bucket privat `bukti-selisih`, keep-alive free tier, deploy Vercel, dan rilis `.apk`. |
| `docs/TEST_PLAN.md` | Checklist pengujian otomatis & UAT bernomor untuk seluruh `FR-01` s.d. `FR-13`. |
| `docs/TASKS.md` | Pelacakan milestone pengerjaan bertahap dari Fase 0 hingga Pilot Run v1.0.0. |
| `docs/CHANGELOG_2026-12-23.md` | Dokumen ringkasan inventaris file yang dibuat dan diubah per 23 Desember 2026 ini. |

---

## 6. File Baru — Backend API (`api/`)

### Konfigurasi, Entry & Script
| Path File | Tujuan |
| :--- | :--- |
| `api/package.json` | Manifest dependensi & script (`dev`, `typecheck`, `lint`, `test`, `hash-password`). |
| `api/package-lock.json` | Lockfile dependensi npm hasil instalasi. |
| `api/tsconfig.json` | Konfigurasi TypeScript strict mode (`noEmit`, `noUncheckedIndexedAccess`). |
| `api/vercel.json` | Konfigurasi rewrite seluruh request ke Serverless Function `/api/index`. |
| `api/eslint.config.mjs` | Konfigurasi ESLint flat config untuk TypeScript. |
| `api/vitest.config.ts` | Konfigurasi runner unit & integration test Vitest. |
| `api/api/index.ts` | Entry point Vercel Serverless (`handle(app)` dari `hono/vercel`). |
| `api/src/app.ts` | Perakitan aplikasi Hono, CORS, security headers, rate limiter, mount route, dan global error handler. |
| `api/src/dev.ts` | Entry server lokal (`@hono/node-server`) untuk pengembangan. |
| `api/scripts/hash-password.ts` | CLI utilitas generator hash bcrypt (cost ≥ 10) untuk mengganti placeholder `seed.sql`. |

### Core Infrastructure, Libraries & Middlewares (`api/src/`)
| Path File | Tujuan |
| :--- | :--- |
| `api/src/config/env.ts` | Validasi variabel environment berbasis Zod. |
| `api/src/types/domain.ts` | Definisi tipe domain (`UserRole`, `BatchStatus`, `BatchSummaryRow`, `AuthUser`, dll.). |
| `api/src/db/client.ts` | Koneksi PostgreSQL `postgres.js` via Transaction Pooler (`prepare: false`, SSL `require`). |
| `api/src/db/transaction.ts` | Helper `withTransaction()` dan `enableLeaderAdjustmentInTx()` (`SET LOCAL app.allow_leader_adjustment = 'true'`). |
| `api/src/lib/errors.ts` | Kelas `AppError` & mapper error Postgres (`QCC01`, `QCC02`, `23505`, `23514`, `23503`, `22P02`). |
| `api/src/lib/response.ts` | Helper amplop respons JSON konsisten (`ok`, `fail`, `buildSuccessBody`). |
| `api/src/lib/crypto.ts` | Hashing `bcryptjs`, SHA-256 JSON kanonis (`computeRequestHash`), dan sign/verify JWT (`jose`). |
| `api/src/lib/idempotency.ts` | Eksekutor idempotency dengan penyimpanan & replay snapshot `idempotency_keys` + penanganan race `23505`. |
| `api/src/lib/material-balance.ts` | Evaluasi material balance presisi 3 desimal berbasis skala milis (`selisih >= 0 AND <= batas`). |
| `api/src/lib/supabase.ts` | Client server-side Supabase Storage (Signed Upload/Download URL, sanitasi path, resolver `private://` APK). |
| `api/src/lib/qr-pdf.ts` | Generator PDF label QR (`label_50x50` & `a4_grid`, isi QR hanya `qr_token`, teks fallback `batch_no`). |
| `api/src/lib/report-export.ts` | Generator laporan QCC format Excel (`.xlsx` via `exceljs`) dan ringkasan PDF (`.pdf` via `pdfkit`). |
| `api/src/middleware/auth.ts` | Middleware JWT + cek `users.is_active` & `token_version === jwt.tv` di DB + RBAC `requireRole()`. |
| `api/src/middleware/rate-limit.ts` | Rate limiter jendela geser dasar untuk endpoint global dan login. |
| `api/src/middleware/validate.ts` | Helper parsing & validasi Zod untuk body JSON, query, dan UUID param. |

### Routes (`api/src/routes/`) & Automated Tests (`api/tests/`)
| Path File | Tujuan |
| :--- | :--- |
| `api/src/routes/health.ts` | `GET /api/health` (keep-alive DB `SELECT 1`) dan `GET /api/app/version`. |
| `api/src/routes/auth.ts` | `POST /api/auth/login`, `/refresh` (rotasi & reuse detection), `/logout` (single/all devices), `GET /api/auth/me`. |
| `api/src/routes/users.ts` | `GET`, `POST`, `PATCH /api/users` (pencabutan sesi otomatis saat nonaktif/ganti role/password). |
| `api/src/routes/items.ts` | `GET`, `GET /:id`, `POST`, `PATCH /api/items`. |
| `api/src/routes/storage.ts` | `POST /api/storage/upload-url` dan `GET /api/storage/download-url` (bucket privat `bukti-selisih`). |
| `api/src/routes/scan.ts` | `GET /api/scan/lookup` (mendukung `qr_token` maupun fallback `batch_no`) + kalkulasi `allowed_next_actions`. |
| `api/src/routes/batches.ts` | Seluruh siklus batch (`POST/GET /batches`, `GET /:id`, `qr-pdf`, `receive`, `convert`, `return`, `close`, `discrepancy`, `approve`). |
| `api/src/routes/dashboard.ts` | `GET /api/dashboard/summary` (KPI `avg_yield_pct` kecualikan `OPEN`) dan `GET /api/dashboard/alerts`. |
| `api/src/routes/reports.ts` | `GET /api/reports/export` (`.xlsx` & `.pdf` khusus `leader`). |
| `api/tests/material-balance.test.ts` | Unit test material balance (normal, batas tepat `<=`, lewat batas, anomali negatif, bebas drift desimal). |
| `api/tests/errors.test.ts` | Unit test pemetaan `ERRCODE` PostgreSQL (`QCC01`, `QCC02`, `23505`, `23514`). |
| `api/tests/idempotency.test.ts` | Unit test hash SHA-256 kanonis lintas urutan key JSON. |
| `api/tests/api.integration.test.ts` | Integration test Hono `app.request()` mencakup health, `private://` APK, token revocation, RBAC 403, `MISSING_EVIDENCE`, idempotency replay/conflict, `CLOSED_ADJUSTMENT` (`SET LOCAL`), dan KPI Dashboard. |

---

## 7. File Baru — Aplikasi Android Flutter (`mobile/`)

### Konfigurasi Flutter & Android
| Path File | Tujuan |
| :--- | :--- |
| `mobile/pubspec.yaml` | Manifest paket Flutter Android (`version: 1.0.0+1`). |
| `mobile/analysis_options.yaml` | Aturan static analysis `flutter_lints`. |
| `mobile/android/settings.gradle` | Konfigurasi plugin Gradle Flutter/Android. |
| `mobile/android/build.gradle` | Konfigurasi root build Gradle Android. |
| `mobile/android/gradle.properties` | Properti memori & AndroidX Gradle. |
| `mobile/android/app/build.gradle` | Konfigurasi modul aplikasi Android (`com.progressdiecast.qccims`, `minSdk = 23`). |
| `mobile/android/app/src/main/AndroidManifest.xml` | Izin `INTERNET`, `CAMERA`, dan `usesCleartextTraffic="false"` (HTTPS only). |
| `mobile/android/app/src/main/kotlin/com/progressdiecast/qccims/MainActivity.kt` | Entry `FlutterActivity` Android. |

### Source Code Dart (`mobile/lib/`) & Tes (`mobile/test/`)
| Path File | Tujuan |
| :--- | :--- |
| `mobile/lib/main.dart` | Entry aplikasi, tema Material 3 kontras tinggi, dan bootstrap cek versi + sesi. |
| `mobile/lib/config/app_config.dart` | Konfigurasi build-time `API_BASE_URL` saja (Zero Secret in APK) & `appVersionCode`. |
| `mobile/lib/models/models.dart` | Model data JSON (`UserModel`, `AppVersionModel`, `ItemModel`, `BatchModel`, `MovementLogModel`, `DashboardSummaryModel`, `OfflineDraftModel`). |
| `mobile/lib/utils/material_balance.dart` | Kalkulator material balance real-time sisi klien. |
| `mobile/lib/services/session_store.dart` | Penyimpanan aman token JWT & profil user di Android Keystore (`flutter_secure_storage`). |
| `mobile/lib/services/draft_store.dart` | Penyimpanan draf lokal offline dengan `Idempotency-Key` persisten. |
| `mobile/lib/services/api_client.dart` | HTTP client dengan auto-refresh JWT pada `401`, header `Idempotency-Key`, dan parser error Bahasa Indonesia. |
| `mobile/lib/services/photo_service.dart` | Pengambilan foto kamera/galeri, kompresi (~200–500 KB), dan upload langsung via Signed Upload URL. |
| `mobile/lib/screens/force_update_screen.dart` | Layar Force Update penuh saat `version_code < min_version_code`. |
| `mobile/lib/screens/login_screen.dart` | Layar masuk dengan validasi Bahasa Indonesia dan tombol anti *double-submit*. |
| `mobile/lib/screens/home_shell.dart` | Navigasi ramping maks. 3 tab per role + banner soft update & peringatan offline. |
| `mobile/lib/screens/batch_list_screen.dart` | Daftar batch dengan filter cepat (`Semua`, `Aktif`, `OPEN`, `Overdue`, `Closed`) dan tombol `+ Buat Batch`. |
| `mobile/lib/screens/create_batch_screen.dart` | Form 1 halaman buat batch + langsung bagikan/cetak PDF label QR (`50×50 mm` / `A4 grid`). |
| `mobile/lib/screens/qr_scanner_screen.dart` | Scanner QR native (`mobile_scanner`) dengan tombol Flash/Torch + input fallback manual `batch_no`. |
| `mobile/lib/screens/batch_action_screen.dart` | Layar aksi cerdas terpadu (Terima, Konversi, Kirim Balik, Terima Balik/Close, Flag Selisih inline wajib foto, Approval/Koreksi Leader, preview foto Signed URL, dan Audit Trail). |
| `mobile/lib/screens/leader_dashboard_screen.dart` | Dashboard KPI Leader, filter periode, daftar Alert Overdue, dan 1-tap Export `.xlsx`/`.pdf` via Share Intent. |
| `mobile/lib/screens/master_data_screen.dart` | Pengelolaan ringkas Master Item (`RAW`/`FG`) dan Master User untuk `leader`. |
| `mobile/lib/screens/profile_screen.dart` | Informasi profil, daftar draf offline dengan tombol `Kirim Ulang`, dan logout (1 perangkat / semua perangkat). |
| `mobile/test/material_balance_test.dart` | Unit test kalkulator material balance Flutter. |
| `mobile/test/version_check_test.dart` | Unit test logika Force Update vs Soft Update. |
| `mobile/test/login_screen_widget_test.dart` | Widget test form login dan pesan validasi Bahasa Indonesia. |
