# SETUP_DEPLOY.md — Panduan Setup Cloud, Build & Rilis

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Stack: **Supabase (PostgreSQL 15+ & Storage)** + **Vercel Serverless API-Only (Hono/TS)** + **Flutter Android `.apk`**

---

## 1. Prasyarat (*Prerequisites*)

* Akun **Supabase** (Free Tier cukup untuk dev/pilot; pertimbangkan Pro untuk operasional harian penuh).
* Akun **Vercel** (terhubung dengan repositori Git).
* **Node.js 20 LTS+** dan `pnpm`/`npm` (untuk pengembangan `api/` nanti).
* **Flutter SDK** (stable channel) + **Android SDK** & JDK 17 (untuk build `.apk` di `mobile/` nanti).
* **Git** dan (opsional) **Supabase CLI** / `psql`.

---

## 2. Setup Supabase (Database & Storage)

### 2.1 Buat Proyek Supabase
1. Login ke Dashboard Supabase → **New Project**.
2. Pilih region terdekat dari pabrik/Indonesia, misalnya **Southeast Asia (Singapore / `ap-southeast-1`)**.
3. Simpan **Database Password** secara aman (jangan pernah commit ke Git).

### 2.2 Jalankan Skema Database (`database/schema.sql`)
1. Buka **SQL Editor** → **New Query**.
2. Salin seluruh isi `database/schema.sql` lalu klik **Run**.
3. Verifikasi di **Table Editor / Database**:
   * 7 tabel terbentuk: `users`, `refresh_tokens` (pencabutan token), `idempotency_keys` (snapshot replay idempotency), `items`, `job_batches`, `movement_logs`, `app_versions`.
   * 1 view terbentuk: `v_qcc_batch_summary`.
   * Seluruh 7 tabel memiliki status **RLS Enabled** (gembok aktif) **tanpa policy publik**.
   * Trigger terpasang:
     * `trg_01_job_batches_lock_closed` & `trg_02_job_batches_set_updated_at` pada `job_batches`.
     * `trg_movement_logs_prevent_mutation` pada `movement_logs`.
     * `trg_users_set_updated_at` dan `trg_items_set_updated_at`.

### 2.3 Isi Data Awal (`database/seed.sql`) & Ganti Password Hash Placeholder
> [!WARNING]
> Nilai `password_hash` di `database/seed.sql` adalah **placeholder non-valid** sehingga akun tidak bisa login sebelum diganti dengan hash Argon2id atau bcrypt yang asli.

1. Jalankan `database/seed.sql` di **SQL Editor** untuk mengisi akun, master item, batch uji di tiap fase, dan versi awal `app_versions`.
2. Setelah proyek `api/` tersedia (atau menggunakan Node.js lokal), buat hash kuat untuk tiap akun uji (contoh memakai `bcryptjs` cost 10):
   ```powershell
   node -e "import('bcryptjs').then(async b => console.log(await b.hash('GANTI_PASSWORD_KUAT', 10)))"
   ```
3. Perbarui kolom `password_hash` di tabel `users` via SQL Editor untuk `pengirim_qcc`, `penerima_qcc`, dan `leader_qcc`.
4. **Opsional produksi:** Hapus atau nonaktifkan batch uji `QCC-2026-001` s.d. `007` sebelum *go-live* (catatan: karena `movement_logs` bersifat append-only dan batch `CLOSED` terkunci trigger, untuk lingkungan produksi **lebih disarankan menggunakan proyek Supabase terpisah** yang hanya menjalankan `schema.sql`, akun nyata, master item aktual, dan 1 baris `app_versions`).

### 2.4 Ambil Connection String **Transaction Pooler**
1. Buka tombol **Connect** di header proyek Supabase.
2. Pilih mode **Transaction Pooler** (port **`6543`**, hostname `*.pooler.supabase.com`).
3. Tambahkan parameter query SSL & mode transaksi:
   ```text
   postgresql://postgres.<PROJECT_REF>:<DB_PASSWORD>@aws-0-<REGION>.pooler.supabase.com:6543/postgres?sslmode=require&pgbouncer=true
   ```
4. Simpan nilai ini sebagai **`DATABASE_URL`** di Environment Variables Vercel.
5. Gunakan **Session Pooler / Direct Connection** (port `5432`) **hanya** untuk menjalankan migrasi/script CLI lokal (`DIRECT_URL`).

> [!IMPORTANT]
> Saat memakai Transaction Pooler (port `6543`, PgBouncer mode transaksi), **wajib** menonaktifkan *prepared statements* pada driver Postgres — contoh pada `postgres.js`: `prepare: false`. Hal ini mencegah error `42P05` serta memastikan `SET LOCAL app.allow_leader_adjustment = 'true'` tetap terisolasi per transaksi.

### 2.5 Buat Storage Bucket Privat **`bukti-selisih`**
1. Buka **Storage** → **New bucket**.
2. Isi **Name:** `bukti-selisih`.
3. **Public bucket:** **OFF (Privat)**.
4. Aktifkan batasan tambahan (bila tersedia di UI/API):
   * **File size limit:** `5 MB` (`5242880` bytes).
   * **Allowed MIME types:** `image/jpeg`, `image/png`, `image/webp`.
5. **Jangan** membuat *Storage Policy* publik untuk `anon` / `authenticated` — seluruh upload & download wajib memakai Signed URL yang dibuat server via `SUPABASE_SERVICE_ROLE_KEY`.

### 2.6 Catatan *Keep-Alive* (Supabase Free Tier)
Proyek Supabase *free tier* akan masuk mode **pause** secara otomatis jika tidak ada aktivitas selama ~7 hari berturut-turut. Agar demo/presentasi QCC dan *pilot run* tidak terganggu:
* **Opsi A (Direkomendasikan saat Pilot):** Jadwalkan **GitHub Actions Cron** atau **Vercel Cron** setiap 2–3 hari sekali untuk memanggil `GET https://<DOMAIN_API>/api/health` dengan header `Authorization: Bearer <CRON_SECRET>`. Endpoint `/api/health` menjalankan query ringan `SELECT 1;` ke Postgres.
* **Opsi B (Operasional Harian Penuh):** Upgrade proyek Supabase ke paket **Pro** agar tidak pernah *pause* serta mendapat *automated daily backup*.

---

## 3. Deploy Backend API-Only di Vercel (`api/`)

### 3.1 Konfigurasi Proyek Vercel
1. Hubungkan repositori Git ke Vercel → **Add New Project**.
2. Set **Root Directory** ke **`api`**.
3. Pastikan konfigurasi build/output sesuai template **Hono on Vercel** (`vercel.json` / entry serverless function).

### 3.2 Checklist Environment Variables di Vercel
Salin daftar kunci dari `.env.example` (**Bagian A**) ke **Project Settings → Environment Variables** (untuk *Production* dan *Preview*):

| Variabel | Wajib | Keterangan |
| :--- | :---: | :--- |
| `NODE_ENV` | Ya | `production` |
| `APP_TIMEZONE` | Ya | `Asia/Jakarta` |
| `DATABASE_URL` | Ya | URL **Transaction Pooler** (port `6543`, `?sslmode=require&pgbouncer=true`) |
| `SUPABASE_URL` | Ya | `https://<PROJECT_REF>.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Ya | **Rahasia server-side!** Jangan pernah dipakai di `mobile/` |
| `SUPABASE_STORAGE_BUCKET` | Ya | `bukti-selisih` |
| `JWT_ACCESS_SECRET` | Ya | Min. 32 byte acak kuat |
| `JWT_REFRESH_SECRET` | Ya | Min. 32 byte acak kuat (berbeda dari access secret) |
| `JWT_ACCESS_EXPIRES_IN` | Ya | `15m` |
| `JWT_REFRESH_EXPIRES_IN` | Ya | `7d` |
| `CORS_ALLOWED_ORIGINS` | Ya | Origin yang diizinkan |
| `RATE_LIMIT_WINDOW_MS` | Ya | `60000` |
| `RATE_LIMIT_MAX_REQUESTS` | Ya | `60` |
| `RATE_LIMIT_LOGIN_MAX_REQUESTS` | Ya | `10` |
| `CRON_SECRET` | Opsional | Melindungi cron keep-alive |
| `BATCH_NO_PREFIX` | Ya | `QCC` |
| `DEFAULT_SLA_HOURS` | Ya | `48` |

### 3.3 Smoke Test Pasca Deploy
Setelah deploy berhasil, verifikasi endpoint publik:
1. `GET https://<DOMAIN_API>/api/health` → HTTP `200`, `database: "connected"`.
2. `GET https://<DOMAIN_API>/api/app/version?platform=android` → HTTP `200`, `version_name: "1.0.0"`, `version_code: 1`.
3. `GET https://<DOMAIN_API>/api/batches` (tanpa token) → HTTP `401 UNAUTHORIZED`.

---

## 4. Build & Rilis Android `.apk` (`mobile/`, Tanpa Play Store)

### 4.1 Siapkan Keystore Signing (1× Saja)
1. Buat upload/release keystore lokal (simpan di luar repositori & **cadangkan** dengan aman; jika hilang, update `.apk` tidak bisa menimpa instalasi lama di HP pengguna):
   ```powershell
   keytool -genkey -v -keystore qcc-ims-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias qcc-ims
   ```
2. Konfigurasi `mobile/android/key.properties` (sudah diabaikan oleh `.gitignore`).

### 4.2 Naikkan Versi Aplikasi
Setiap rilis baru, perbarui:
* `mobile/pubspec.yaml` → `version: 1.0.1+2` (`version_name` = `1.0.1`, `version_code` = `2`).

### 4.3 Build Release `.apk`
Jalankan dari folder `mobile/` dengan **HANYA** menyuntikkan `API_BASE_URL`:
```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://<DOMAIN_API>
```
*(Opsional untuk ukuran file lebih kecil: tambahkan `--split-per-abi` untuk menghasilkan `app-arm64-v8a-release.apk`.)*

### 4.4 Publikasi File `.apk` & Kontrak `app_versions.download_url`
Pilih salah satu lokasi hosting distribusi internal yang stabil (**jangan** campur dengan bucket privat `bukti-selisih`):
1. **Opsi A — Rilis Publik Read-Only (Default / Direkomendasikan):** Upload file `.apk` sebagai release asset **GitHub Releases** (mis. `.../releases/download/v1.0.0/qcc-ims-v1.0.0.apk`) atau bucket publik terpisah `app-releases` di Supabase Storage. Simpan URL HTTPS langsung pada `app_versions.download_url`; `GET /api/app/version` mengembalikannya apa adanya.
2. **Opsi B — Bucket Privat Supabase Storage (`app-releases`):** Jika `.apk` tidak boleh diakses publik tanpa lewat API, buat bucket **privat** `app-releases`, lalu simpan path objek berformat **`private://app-releases/qcc-ims-v1.0.0.apk`** di kolom `app_versions.download_url`. Endpoint `GET /api/app/version` **wajib** mendeteksi prefix `private://` dan menukarnya menjadi **Signed Download URL segar** (mis. TTL `1800` detik) sebelum dikirim ke Android.

### 4.5 Perbarui Tabel `app_versions`
Nonaktifkan versi lama dan aktifkan versi baru dalam 1 transaksi (ingat unique index `uq_app_versions_active_platform`):
```sql
BEGIN;
UPDATE public.app_versions SET is_active = false WHERE platform = 'android' AND is_active = true;
INSERT INTO public.app_versions (
    platform, version_name, version_code, min_version_code,
    download_url, release_notes, is_active
) VALUES (
    'android',
    '1.0.1',
    2,
    1, -- Ubah ke 2 jika ingin memaksa semua user update (Force Update)!
    'https://github.com/<ORG>/<REPO>/releases/download/v1.0.1/qcc-ims-v1.0.1.apk',
    'Perbaikan stabilitas scanner QR dan optimasi kompresi foto.',
    true
);
COMMIT;
```

---

## 5. Troubleshooting Umum

| Gejala | Kemungkinan Penyebab | Solusi |
| :--- | :--- | :--- |
| API gagal konek DB / *Max client connections* | Memakai Direct URL (5432) di Vercel | Ganti ke **Transaction Pooler** (port `6543`, `?sslmode=require&pgbouncer=true`) dan matikan prepared statements. |
| Error `42P05` (*prepared statement already exists*) | Driver Postgres mengaktifkan prepared statements di mode transaksi PgBouncer | Set `prepare: false` pada konfigurasi koneksi driver. |
| `GET /api/health` timeout tiba-tiba | Proyek Supabase free tier *paused* | Restore proyek di Dashboard Supabase & aktifkan cron keep-alive. |
| Upload foto bukti gagal HTTP 403 / 413 | Ukuran file > 5 MB, MIME bukan jpeg/png/webp, atau Signed URL kedaluwarsa | Pastikan kompresi klien ~200–500 KB, format JPEG, dan minta ulang Upload URL bila TTL 300s habis. |
| Login berhasil lalu request lain 401 | Access token 15m kedaluwarsa / clock skew | Pastikan interceptor Flutter memanggil `POST /api/auth/refresh` otomatis. |
| Android gagal install update `.apk` | Keystore signing berbeda dari versi lama | Gunakan keystore yang sama; jika terpaksa ganti, minta pengguna uninstall versi lama terlebih dahulu. |
