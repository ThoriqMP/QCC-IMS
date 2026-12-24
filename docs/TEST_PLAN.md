# TEST_PLAN.md — Rencana Pengujian Otomatis & UAT

Proyek: **Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast**  
Acuan: `docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md` (FR-01 s.d. FR-13)

---

## 1. Strategi & Lapisan Pengujian

| Lapisan | Fokus | Alat (Tahap Implementasi) |
| :--- | :--- | :--- |
| **Database & Trigger Test** | Constraint, `fn_lock_closed_batch()`, `fn_prevent_log_mutation()`, `v_qcc_batch_summary`, RLS terkunci | SQL test script / Vitest integration |
| **API Unit & Integration Test** | Validasi Zod, material balance, RBAC (403), transaksi `FOR UPDATE`, concurrency, idempotency, Signed URL | Vitest / Jest + Hono `app.request()` |
| **Flutter Widget / Unit Test** | Kalkulator balance klien, state form, kompresi gambar, parser version check, draf offline | `flutter test` |
| **UAT Lapangan (Android `.apk`)** | Alur ujung-ke-ujung dengan HP Android nyata, kamera QR, kondisi cahaya gudang & sinyal lemah | Checklist bersama perwakilan `pengirim`, `penerima`, `leader` |

---

## 2. Checklist Kasus Uji Bernomor (FR-01 s.d. FR-13)

### 2.1 Keamanan, Autentikasi & RBAC (FR-01)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-01.1` | API | Login dengan kredensial valid (`pengirim`, `penerima`, `leader`) | HTTP `200`, mengembalikan `access_token`, `refresh_token`, dan profil tanpa `password_hash`. | ☐ |
| `TC-01.2` | API | Login dengan password salah atau user `is_active = false` | HTTP `401 UNAUTHORIZED`. | ☐ |
| `TC-01.3` | API | Akses endpoint terproteksi tanpa header `Authorization` | HTTP `401 UNAUTHORIZED`. | ☐ |
| `TC-01.4` | API | Refresh token valid → tukar ke access token baru (rotasi) | HTTP `200`, token baru bekerja; **refresh token lama otomatis dicabut** (dipakai ulang → `401 TOKEN_REVOKED`). | ☐ |
| `TC-01.4b` | API | Logout (`POST /api/auth/logout`) lalu panggil `POST /api/auth/refresh` dengan token lama | HTTP **`401 TOKEN_REVOKED`** (dibuktikan baris `refresh_tokens.revoked_at` terisi). | ☐ |
| `TC-01.4c` | API | `leader` menonaktifkan akun (`is_active = false`) atau mengganti password user | `users.token_version` naik & seluruh `refresh_tokens` aktif dicabut; **baik access token lama maupun refresh token lama** langsung ditolak `401 TOKEN_REVOKED` oleh middleware auth. | ☐ |
| `TC-01.5` | API | **Akses lintas role (RBAC):** `penerima` memanggil `POST /api/batches`, `POST /api/items`, `POST /api/batches/:id/approve`, `GET /api/reports/export` | Semua ditolak HTTP **`403 FORBIDDEN_ROLE`**. | ☐ |
| `TC-01.6` | API | **Akses lintas role (RBAC):** `pengirim` memanggil `POST /api/batches/:id/receive`, `convert`, `return`, `approve`, `export` | Semua ditolak HTTP **`403 FORBIDDEN_ROLE`**. | ☐ |
| `TC-01.7` | API | **Akses lintas role (RBAC):** `leader` memanggil `POST /api/batches` atau `receive`/`convert`/`return`/`close` | Ditolak HTTP **`403 FORBIDDEN_ROLE`** (sesuai matriks RBAC PRD). | ☐ |
| `TC-01.8` | Security/DB | Query langsung tabel Supabase (`users`, `refresh_tokens`, `idempotency_keys`, `items`, `job_batches`, `movement_logs`, `app_versions`) memakai **`anon key`** | Ditolak / 0 baris karena RLS aktif tanpa policy publik. | ☐ |
| `TC-01.9` | Security | Audit statis folder `mobile/` dan dekompilasi ringan build `.apk` | Tidak ditemukan `SUPABASE_SERVICE_ROLE_KEY`, `DATABASE_URL`, atau `JWT_*_SECRET`. | ☐ |

### 2.2 Master Item & Konversi (FR-02)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-02.1` | API | `leader` menambah item `RAW` dan `FG` valid | HTTP `201`, tersimpan di tabel `items`. | ☐ |
| `TC-02.2` | API | Tambah item dengan `kode_part` duplikat | HTTP `409 DUPLICATE_KEY`. | ☐ |
| `TC-02.3` | API | Tambah item dengan `rasio_konversi <= 0` atau `tolerance_loss_pct` di luar `0..100` | HTTP `400 VALIDATION_ERROR` (dan ditolak CHECK DB). | ☐ |
| `TC-02.4` | API | `pengirim`/`penerima` memanggil `GET /api/items` | HTTP `200` (read-only diizinkan). | ☐ |

### 2.3 Buat Batch & Cetak QR (FR-03)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-03.1` | API | `pengirim` membuat batch dengan `item_raw_id` (RAW), `item_fg_id` (FG), `qty_kirim = 100`, `due_at` valid + `Idempotency-Key` | HTTP `201`, `batch_no` unik (`QCC-YYYY-NNN`), `qr_token` UUID, status `DIKIRIM`, 1 log `DIKIRIM` terbuat. | ☐ |
| `TC-03.2` | API | Kirim `qty_kirim <= 0` atau `item_raw_id == item_fg_id` atau tipe terbalik (FG sebagai RAW) | HTTP `400 VALIDATION_ERROR` (`chk_distinct_raw_fg` di DB). | ☐ |
| `TC-03.3` | API/PDF | Unduh `GET /api/batches/:id/qr-pdf?layout=label_50x50` dan `a4_grid` | HTTP `200`, `application/pdf`. Decode QR menghasilkan **hanya UUID `qr_token`**; teks bawah menampilkan `batch_no`. | ☐ |
| `TC-03.4` | API | **Idempotency Replay:** Ulangi `POST /api/batches` (dan `receive`/`convert` bahkan setelah status batch maju ke fase berikutnya) dengan `Idempotency-Key` & payload identik | Tidak membuat baris kedua dan **tidak** mengembalikan `409 DUPLICATE_KEY`/`500` (`23505`); me-replay **snapshot respons asli** dari `idempotency_keys` (`HTTP 201`/`200` + header `Idempotency-Replayed: true`). | ☐ |
| `TC-03.5` | API | Ulangi `POST /api/batches` dengan `Idempotency-Key` sama tetapi `qty_kirim` berbeda | HTTP `409 IDEMPOTENCY_CONFLICT`. | ☐ |

### 2.4 Scan QR Native & Terima Bahan (FR-04)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-04.1` | UAT | Scan QR di cahaya redup memakai tombol Flash/Torch | QR terbaca cepat, detail batch muncul tanpa ketik SKU. | ☐ |
| `TC-04.2` | UAT/API | Label QR rusak → gunakan input manual `batch_no` (`GET /api/scan/lookup?batch_no=QCC-2026-006`) | Mengembalikan detail batch yang sama seperti scan `qr_token`. | ☐ |
| `TC-04.3` | API | `penerima` submit `receive` dengan `qty_diterima = qty_kirim` | HTTP `200`, status berubah ke `DITERIMA`, `received_by`/`received_at` terisi, log `DITERIMA` terbuat. | ☐ |
| `TC-04.4` | API | `penerima` submit `receive` pada batch berstatus selain `DIKIRIM` | HTTP `409 INVALID_TRANSITION`. | ☐ |
| `TC-04.5` | Concurrency | **Double Scan Bersamaan:** 2 request `POST /api/batches/:id/receive` dikirim paralel (`Promise.all`) tanpa `Idempotency-Key` sama | Tepat **1 request `200`**, **1 request `409 INVALID_TRANSITION`**, hanya **1 log `DITERIMA`** di DB (buktikan `SELECT ... FOR UPDATE`). | ☐ |

### 2.5 `Flag Selisih` Wajib Bukti & Signed URL (FR-05)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-05.1` | API | Minta Signed Upload URL (`image/jpeg`, `350 KB`) lalu upload gambar langsung ke `bukti-selisih` | HTTP `200`, file tersimpan di bucket privat; akses tanpa Signed URL ditolak. | ☐ |
| `TC-05.2` | API | Minta Signed Upload URL dengan ukuran `6 MB` atau MIME `application/pdf` | HTTP `400 VALIDATION_ERROR`. | ☐ |
| `TC-05.3` | API | **`FLAG_SELISIH` tanpa `foto_bukti`** | Ditolak HTTP `400 MISSING_EVIDENCE` (Zod). | ☐ |
| `TC-05.4` | API | **`FLAG_SELISIH` tanpa `catatan` (atau hanya spasi)** | Ditolak HTTP `400 MISSING_EVIDENCE` (Zod). | ☐ |
| `TC-05.5` | DB | Insert langsung `movement_logs` bertahap `'FLAG_SELISIH'` tanpa `foto_bukti` atau `catatan` | Ditolak PostgreSQL (`23514`, `chk_movement_logs_flag_requires_evidence`). | ☐ |
| `TC-05.6` | API | `FLAG_SELISIH` lengkap dengan alasan + `foto_bukti` valid | HTTP `200`/`201`, `discrepancy_status = 'OPEN'`, `discrepancy_stage` sesuai tahap, log `FLAG_SELISIH` tercatat. | ☐ |
| `TC-05.7` | UAT | Kompresi foto di HP Android (kamera asli ~3–5 MB) | Ukuran file sebelum upload turun ke kisaran **~200–500 KB** dan tetap terbaca jelas oleh `Leader`. | ☐ |

### 2.6 Input Produksi & Validasi *Material Balance* (FR-06)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-06.1` | API | Input normal di bawah toleransi (`100 kg`, rasio `0.5`, tol `2%`, jadi `190`, ng `4`, sisa `2`) | `total = 99 kg`, `selisih = 1 kg <= 2 kg` → HTTP `200`, status `SELESAI_PROSES`. | ☐ |
| `TC-06.2` | API | **Tepat di batas toleransi (`<=`):** jadi `180`, ng `6`, sisa `5` | `total = 98 kg`, `selisih = 2 kg == 2 kg` → HTTP `200`, status `SELESAI_PROSES`. | ☐ |
| `TC-06.3` | API | **Melewati batas (`>`):** jadi `170`, ng `6`, sisa `5` | `total = 93 kg`, `selisih = 7 kg > 2 kg` → HTTP **`422 MATERIAL_BALANCE_EXCEEDED`**, `status` tetap tertahan `DITERIMA`. | ☐ |
| `TC-06.4` | API | **Anomali negatif (`selisih_raw < 0`):** jadi `200`, ng `6`, sisa `5` | `total = 108 kg`, `selisih = -8 kg` (gagal cek `selisih_raw >= 0`) → HTTP **`422 MATERIAL_BALANCE_EXCEEDED`**, `status` tetap tertahan `DITERIMA`, dan `is_within_tolerance = false` pada `v_qcc_batch_summary`. | ☐ |
| `TC-06.5` | API | Input `qty_jadi`, `qty_ng`, atau `qty_sisa` bernilai negatif | HTTP `400 VALIDATION_ERROR`. | ☐ |

### 2.7 Kirim Balik & Terima Balik *Closed* (FR-07, FR-08)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-07.1` | API | `penerima` memanggil `return` saat status `SELESAI_PROSES` & `discrepancy_status != 'OPEN'` | HTTP `200`, status `DIKIRIM_BALIK`, `returned_at` terisi. | ☐ |
| `TC-07.2` | API | `penerima` memanggil `return` saat `discrepancy_status == 'OPEN'` | HTTP **`409 DISCREPANCY_OPEN`**. | ☐ |
| `TC-08.1` | API | `pengirim` memanggil `close` dengan `qty_terima_balik = qty_jadi` | HTTP `200`, status `CLOSED`, `closed_at` terisi, log `CLOSED` terbuat. | ☐ |
| `TC-08.2` | API | `pengirim` memanggil `close` pada batch `OPEN` | HTTP **`409 DISCREPANCY_OPEN`**. | ☐ |
| `TC-08.3` | API | `pengirim` memanggil `close` dengan `qty_terima_balik != qty_jadi` | Ditolak & diarahkan ke `FLAG_SELISIH` (`TERIMA_BALIK`). | ☐ |

### 2.8 Trigger Penguncian, Audit Trail Append-Only & Approval Leader (FR-09)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-09.1` | DB | **`UPDATE job_batches SET qty_jadi = 999 WHERE status = 'CLOSED'`** tanpa `SET LOCAL app.allow_leader_adjustment = 'true'` | **Ditolak trigger `fn_lock_closed_batch()`** (`ERRCODE QCC01`, `HINT 'BATCH_LOCKED'`). | ☐ |
| `TC-09.2` | DB | `DELETE FROM job_batches WHERE status = 'CLOSED'` (meskipun flag aktif) | **Ditolak trigger `fn_lock_closed_batch()`** (`ERRCODE QCC01`). | ☐ |
| `TC-09.3` | DB | `UPDATE` atau `DELETE` baris apa pun pada `movement_logs` | **Ditolak trigger `fn_prevent_log_mutation()`** (`ERRCODE QCC02`, `HINT 'LOG_IMMUTABLE'`). | ☐ |
| `TC-09.4` | DB | Insert `movement_logs` tahap `APPROVAL_KOREKSI` tanpa `approved_by` atau tanpa `catatan` | Ditolak CHECK constraint (`23514`). | ☐ |
| `TC-09.5` | API | `leader` menyetujui koreksi batch `OPEN` dengan catatan wajib | HTTP `200`, `discrepancy_status = 'RESOLVED'`, log `APPROVAL_KOREKSI` tercatat lengkap `payload_diff`. | ☐ |
| `TC-09.6` | API | `leader` mengoreksi batch `CLOSED` lewat `POST /api/batches/:id/approve` (`CLOSED_ADJUSTMENT`) | HTTP `200`, koreksi berhasil karena `SET LOCAL`, log `APPROVAL_KOREKSI` berisi `before`/`after`. Transaksi berikutnya tanpa `SET LOCAL` kembali **terkunci**. | ☐ |
| `TC-09.7` | API | `leader` melihat foto bukti via `GET /api/storage/download-url?path=...` | Mengembalikan Signed URL berumur pendek; percobaan *path traversal* (`../`) ditolak. | ☐ |

### 2.9 Validasi View `v_qcc_batch_summary`, Dashboard & Alerts (FR-10, FR-12)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-10.1` | DB | Query `v_qcc_batch_summary` untuk `QCC-2026-003` (seed) | `total_raw_terhitung = 98.000`, `selisih_raw = 2.000`, `batas_toleransi_raw = 2.000`, `yield_pct = 96.77`, `lead_time_jam = NULL`, `is_overdue = false`. | ☐ |
| `TC-10.2` | DB | Query `v_qcc_batch_summary` untuk `QCC-2026-004` (seed) | `total_raw_terhitung = 93.000`, `selisih_raw = 7.000`, `discrepancy_status = 'OPEN'`. | ☐ |
| `TC-10.3` | DB | Query `v_qcc_batch_summary` untuk `QCC-2026-005` (seed) | `is_overdue = true`. | ☐ |
| `TC-10.4` | DB | Query `v_qcc_batch_summary` untuk `QCC-2026-001` (seed `CLOSED`) | `total_raw_terhitung = 99.000`, `selisih_raw = 1.000`, `yield_pct = 97.94`, `lead_time_jam = 24.00`, `is_overdue = false`. | ☐ |
| `TC-10.5` | API | `GET /api/dashboard/summary` dengan filter rentang tanggal | KPI cocok dengan agregasi SQL langsung, dan **`avg_yield_pct` mengecualikan batch dengan `discrepancy_status = 'OPEN'`** (seperti `QCC-2026-004`). | ☐ |
| `TC-12.1` | API/UAT | `GET /api/dashboard/alerts` saat ada 1 `OPEN` + 1 `overdue` | `total_badge = 2`, tampil di UI `leader`. | ☐ |

### 2.10 Ekspor Laporan, Force Update & Ketahanan Jaringan (FR-11, FR-13)
| ID | Jenis | Skenario Uji | Ekspektasi Hasil | Status |
| :--- | :---: | :--- | :--- | :---: |
| `TC-11.1` | API/UAT | `leader` export `.xlsx` dan `.pdf` lalu bagikan via Android Share Intent (WhatsApp/Drive) | File terbuka normal tanpa korup; kolom KPI & detail batch sesuai filter. | ☐ |
| `TC-13.1` | UAT | Ubah `min_version_code = 2` saat `.apk` terpasang `version_code = 1` | Muncul layar **Force Update** yang memblokir akses dan menampilkan `release_notes` + tombol unduh. | ☐ |
| `TC-13.2` | UAT | Ubah `version_code = 2`, `min_version_code = 1` saat terpasang `1` | Muncul banner *soft update*; user tetap bisa memakai aplikasi. | ☐ |
| `TC-13.3` | API | `app_versions.download_url` berformat `private://app-releases/qcc-ims-v1.0.1.apk` | `GET /api/app/version` mengembalikan **Signed Download URL segar** (bukan path mentah `private://...`). | ☐ |
| `TC-NET.1` | UAT | Matikan jaringan saat submit konversi/flag → nyalakan jaringan → tekan `Kirim Ulang` | Draf lokal tersimpan, pengiriman ulang memakai `Idempotency-Key` sama tanpa membuat duplikasi. | ☐ |
| `TC-NET.2` | UAT | Ketuk tombol submit 3× sangat cepat | Tombol langsung disabled saat ketukan pertama; hanya 1 request diproses. | ☐ |

---

## 3. Kriteria Lulus Rilis MVP (*Exit Criteria*)

* 100% kasus uji **Must** (`FR-01` s.d. `FR-10`, `FR-13`) berstatus **PASS**.
* Tidak ada temuan keamanan kritis (zero secret di `.apk`, RLS terkunci, RBAC 403 terverifikasi).
* Seluruh trigger database (`fn_lock_closed_batch`, `fn_prevent_log_mutation`) terbukti aktif pada database target.
* Performa scan & transisi status rata-rata < ~1,5 detik pada koneksi 4G standar.
* Ditandatangani perwakilan: Tim QCC PT Progress Diecast (`leader`), Gudang Asal (`pengirim`), Line/Vendor (`penerima`), dan Pengembang.
