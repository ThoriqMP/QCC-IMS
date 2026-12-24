-- =============================================================================
-- database/seed.sql
-- Data Uji Realistis — Sistem Inventori Siklus Tertutup QCC (PT Progress Diecast)
-- =============================================================================
-- PERINGATAN KEAMANAN:
--   Nilai `password_hash` di bawah adalah PLACEHOLDER NON-VALID (sengaja bukan
--   hash password aktif) agar tidak ada kredensial lemah/plaintext yang masuk
--   ke repositori Git. Saat setup environment dev/staging, WAJIB ganti nilai
--   tersebut menggunakan script generator hash Argon2id atau bcrypt (cost >= 10)
--   sebelum login di aplikasi!
--
--   Contoh (di Node.js nanti setelah tahap api/ siap):
--     node -e "import('bcryptjs').then(async b => console.log(await b.hash('GANTI_PASSWORD_KUAT', 10)))"
--
-- Bersifat idempotent: aman dijalankan ulang (`ON CONFLICT DO NOTHING` — tidak
-- memicu UPDATE pada `movement_logs` sehingga aman terhadap trigger QCC02).
-- =============================================================================

BEGIN;

-- =============================================================================
-- 1. MASTER PENGGUNA (`users`) — 3 Role MVP
-- =============================================================================
INSERT INTO public.users (id, username, password_hash, name, role, lokasi, is_active)
VALUES
    (
        '11111111-1111-4111-8111-111111111101',
        'pengirim_qcc',
        '$2b$10$PLACEHOLDER_REPLACE_WITH_REAL_HASH_PENGIRIM_00000000000',
        'Budi Santoso',
        'pengirim',
        'Gudang Bahan Baku Utama',
        true
    ),
    (
        '11111111-1111-4111-8111-111111111102',
        'penerima_qcc',
        '$2b$10$PLACEHOLDER_REPLACE_WITH_REAL_HASH_PENERIMA_00000000000',
        'Agus Prasetyo',
        'penerima',
        'Line Die Casting / Machining A',
        true
    ),
    (
        '11111111-1111-4111-8111-111111111103',
        'leader_qcc',
        '$2b$10$PLACEHOLDER_REPLACE_WITH_REAL_HASH_LEADER_0000000000000',
        'Siti Rahmawati',
        'leader',
        'Supervisor Tim QCC',
        true
    )
ON CONFLICT (username) DO NOTHING;

-- =============================================================================
-- 2. MASTER ITEM (`items`) — RAW & FG
-- CATATAN:
--   - `FG-BRK-001` menggunakan rasio 0.5000 kg/pcs dan toleransi 2.00%
--     agar selaras dengan contoh perhitungan material balance di PRD v1.1.
--   - Nilai rasio & toleransi di bawah bersifat DATA UJI (perlu konfirmasi final
--     tim teknik PT Progress Diecast sebelum go-live).
-- =============================================================================
INSERT INTO public.items (id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, is_active)
VALUES
    -- Bahan Mentah (RAW)
    (
        '22222222-2222-4222-8222-222222222201',
        'RAW-ALU-ADC12',
        'Aluminium Ingot ADC12',
        'RAW',
        'kg',
        1.0000,
        0.00,
        true
    ),
    (
        '22222222-2222-4222-8222-222222222202',
        'RAW-ALU-HD2',
        'Aluminium Alloy HD-2',
        'RAW',
        'kg',
        1.0000,
        0.00,
        true
    ),

    -- Barang Jadi (FG)
    (
        '22222222-2222-4222-8222-222222222211',
        'FG-BRK-001',
        'Bracket Engine Cover',
        'FG',
        'pcs',
        0.5000,
        2.00,
        true
    ),
    (
        '22222222-2222-4222-8222-222222222212',
        'FG-HSG-002',
        'Housing Oil Pump',
        'FG',
        'pcs',
        0.8500,
        2.50,
        true
    ),
    (
        '22222222-2222-4222-8222-222222222213',
        'FG-CVR-003',
        'Cover Gear Box',
        'FG',
        'pcs',
        1.2000,
        3.00,
        true
    )
ON CONFLICT (kode_part) DO NOTHING;

-- =============================================================================
-- 3. DATA `job_batches` DI SETIAP FASE SIKLUS
-- Daftar skenario:
--   QCC-2026-001 : CLOSED (normal, selesai tepat waktu, terkunci trigger)
--   QCC-2026-002 : DIKIRIM_BALIK (siap di-scan terima balik oleh pengirim)
--   QCC-2026-003 : SELESAI_PROSES (tepat batas toleransi PRD: 98/100 kg, selisih 2 kg)
--   QCC-2026-004 : DITERIMA (discrepancy OPEN tahap KONVERSI: 93/100 kg, selisih 7 kg)
--   QCC-2026-005 : DITERIMA (OVERDUE — melewati due_at)
--   QCC-2026-006 : DIKIRIM (baru dibuat, belum diterima)
--   QCC-2026-007 : SELESAI_PROSES (discrepancy RESOLVED oleh Leader)
-- =============================================================================
INSERT INTO public.job_batches (
    id, batch_no, qr_token, item_raw_id, item_fg_id,
    qty_kirim, qty_diterima, qty_jadi, qty_ng, qty_sisa, qty_terima_balik,
    status, discrepancy_status, discrepancy_stage,
    created_by, sent_at,
    received_by, received_at,
    processed_by, processed_at,
    returned_by, returned_at,
    closed_by, closed_at,
    due_at, catatan, created_at, updated_at
)
VALUES
    -- Batch 1 (CLOSED — Normal — siklus lengkap)
    -- Total RAW terhitung: ((190 + 4) * 0.5) + 2 = 99.000 kg -> selisih 1.000 kg <= 2.000 kg (OK)
    (
        '33333333-3333-4333-8333-333333333301',
        'QCC-2026-001',
        '44444444-4444-4444-8444-444444444401',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222211',
        100.000, 100.000, 190.000, 4.000, 2.000, 190.000,
        'CLOSED', 'NONE', NULL,
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '72 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '70 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '54 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '50 hours',
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '48 hours',
        NOW() - INTERVAL '24 hours',
        'Siklus normal tanpa kendala.',
        NOW() - INTERVAL '72 hours', NOW() - INTERVAL '48 hours'
    ),

    -- Batch 2: DIKIRIM_BALIK (Siap terima balik oleh pengirim)
    -- Total RAW terhitung: ((100 + 2) * 0.85) + 1.5 = 88.200 kg -> selisih 1.800 kg <= 2.250 kg (OK)
    (
        '33333333-3333-4333-8333-333333333302',
        'QCC-2026-002',
        '44444444-4444-4444-8444-444444444402',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222212',
        90.000, 90.000, 100.000, 2.000, 1.500, NULL,
        'DIKIRIM_BALIK', 'NONE', NULL,
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '30 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '28 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '6 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '2 hours',
        NULL, NULL,
        NOW() + INTERVAL '18 hours',
        'Barang jadi sedang dikirim kembali ke gudang asal.',
        NOW() - INTERVAL '30 hours', NOW() - INTERVAL '2 hours'
    ),

    -- Batch 3: SELESAI_PROSES (Tepat di batas toleransi sesuai contoh PRD v1.1)
    -- Total RAW terhitung: ((180 + 6) * 0.5) + 5 = 98.000 kg -> selisih 2.000 kg = batas 2.000 kg (LOLOS)
    (
        '33333333-3333-4333-8333-333333333303',
        'QCC-2026-003',
        '44444444-4444-4444-8444-444444444403',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222211',
        100.000, 100.000, 180.000, 6.000, 5.000, NULL,
        'SELESAI_PROSES', 'NONE', NULL,
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '20 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '18 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '3 hours',
        NULL, NULL,
        NULL, NULL,
        NOW() + INTERVAL '28 hours',
        'Uji batas toleransi tepat 2% (sesuai contoh PRD v1.1).',
        NOW() - INTERVAL '20 hours', NOW() - INTERVAL '3 hours'
    ),

    -- Batch 4: DISCREPANCY OPEN (Tahap KONVERSI — status tertahan di DITERIMA)
    -- Total RAW terhitung: ((170 + 6) * 0.5) + 5 = 93.000 kg -> selisih 7.000 kg > batas 2.000 kg (FLAG OPEN)
    (
        '33333333-3333-4333-8333-333333333304',
        'QCC-2026-004',
        '44444444-4444-4444-8444-444444444404',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222211',
        100.000, 100.000, 170.000, 6.000, 5.000, NULL,
        'DITERIMA', 'OPEN', 'KONVERSI',
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '26 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '24 hours',
        NULL, NULL,
        NULL, NULL,
        NULL, NULL,
        NOW() + INTERVAL '22 hours',
        'Menunggu tinjauan Leader atas selisih konversi 7 kg.',
        NOW() - INTERVAL '26 hours', NOW() - INTERVAL '4 hours'
    ),

    -- Batch 5: OVERDUE (Masih DITERIMA tetapi melewati due_at)
    (
        '33333333-3333-4333-8333-333333333305',
        'QCC-2026-005',
        '44444444-4444-4444-8444-444444444405',
        '22222222-2222-4222-8222-222222222202',
        '22222222-2222-4222-8222-222222222213',
        120.000, 120.000, NULL, NULL, NULL, NULL,
        'DITERIMA', 'NONE', NULL,
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '80 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '78 hours',
        NULL, NULL,
        NULL, NULL,
        NULL, NULL,
        NOW() - INTERVAL '14 hours',
        'Tertahan menunggu jadwal mesin die casting #2.',
        NOW() - INTERVAL '80 hours', NOW() - INTERVAL '78 hours'
    ),

    -- Batch 6: DIKIRIM (Baru dibuat oleh pengirim, menunggu scan terima)
    (
        '33333333-3333-4333-8333-333333333306',
        'QCC-2026-006',
        '44444444-4444-4444-8444-444444444406',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222212',
        85.000, NULL, NULL, NULL, NULL, NULL,
        'DIKIRIM', 'NONE', NULL,
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '1 hour',
        NULL, NULL,
        NULL, NULL,
        NULL, NULL,
        NULL, NULL,
        NOW() + INTERVAL '47 hours',
        'Pengiriman shift pagi ke Line A.',
        NOW() - INTERVAL '1 hour', NOW() - INTERVAL '1 hour'
    ),

    -- Batch 7: SELESAI_PROSES dengan discrepancy RESOLVED (pernah selisih saat penerimaan)
    -- Koreksi: terima 78 kg -> jadi 88 pcs, ng 2 pcs, sisa 1.5 kg = ((88 + 2) * 0.85) + 1.5 = 78.000 kg (pas)
    (
        '33333333-3333-4333-8333-333333333307',
        'QCC-2026-007',
        '44444444-4444-4444-8444-444444444407',
        '22222222-2222-4222-8222-222222222201',
        '22222222-2222-4222-8222-222222222212',
        80.000, 78.000, 88.000, 2.000, 1.500, NULL,
        'SELESAI_PROSES', 'RESOLVED', 'PENERIMAAN',
        '11111111-1111-4111-8111-111111111101', NOW() - INTERVAL '40 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '38 hours',
        '11111111-1111-4111-8111-111111111102', NOW() - INTERVAL '12 hours',
        NULL, NULL,
        NULL, NULL,
        NOW() + INTERVAL '8 hours',
        'Selisih penerimaan awal 2 kg sudah disetujui dan dikoreksi Leader.',
        NOW() - INTERVAL '40 hours', NOW() - INTERVAL '12 hours'
    )
ON CONFLICT DO NOTHING;

-- =============================================================================
-- 4. AUDIT TRAIL `movement_logs`
-- Menggunakan ID deterministik & `ON CONFLICT (id) DO NOTHING` agar idempotent
-- (tidak pernah menjalankan UPDATE sehingga aman dari trigger append-only QCC02).
-- =============================================================================
INSERT INTO public.movement_logs (
    id, batch_id, tahap, qty_input, qty_ng, qty_sisa,
    user_id, approved_by, waktu_scan, catatan, foto_bukti, payload_diff
)
VALUES
    -- Batch 1 (QCC-2026-001 — CLOSED)
    ('55555555-5555-4555-8555-555555555501', '33333333-3333-4333-8333-333333333301', 'DIKIRIM',        100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '72 hours', 'Kirim awal 100 kg ADC12.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555502', '33333333-3333-4333-8333-333333333301', 'DITERIMA',       100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '70 hours', 'Berat fisik sesuai surat jalan.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555503', '33333333-3333-4333-8333-333333333301', 'SELESAI_PROSES', 190.000, 4.000, 2.000, '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '54 hours', 'Balance OK (99 kg / 100 kg).', NULL, '{"total_raw_terhitung": 99.0, "selisih_raw": 1.0, "batas_toleransi_raw": 2.0}'::jsonb),
    ('55555555-5555-4555-8555-555555555504', '33333333-3333-4333-8333-333333333301', 'DIKIRIM_BALIK',  190.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '50 hours', 'Dikirim balik 190 pcs OK.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555505', '33333333-3333-4333-8333-333333333301', 'CLOSED',         190.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '48 hours', 'Terima balik cocok, batch ditutup.', NULL, NULL),

    -- Batch 2 (QCC-2026-002 — DIKIRIM_BALIK)
    ('55555555-5555-4555-8555-555555555506', '33333333-3333-4333-8333-333333333302', 'DIKIRIM',         90.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '30 hours', 'Kirim 90 kg ADC12 untuk Housing Oil Pump.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555507', '33333333-3333-4333-8333-333333333302', 'DITERIMA',        90.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '28 hours', 'Diterima lengkap 90 kg.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555508', '33333333-3333-4333-8333-333333333302', 'SELESAI_PROSES', 100.000, 2.000, 1.500, '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '6 hours',  'Balance OK (88.2 kg / 90 kg).', NULL, '{"total_raw_terhitung": 88.2, "selisih_raw": 1.8, "batas_toleransi_raw": 2.25}'::jsonb),
    ('55555555-5555-4555-8555-555555555509', '33333333-3333-4333-8333-333333333302', 'DIKIRIM_BALIK',  100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '2 hours',  'Dalam perjalanan ke gudang asal.', NULL, NULL),

    -- Batch 3 (QCC-2026-003 — SELESAI_PROSES tepat toleransi 2%)
    ('55555555-5555-4555-8555-555555555510', '33333333-3333-4333-8333-333333333303', 'DIKIRIM',        100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '20 hours', 'Kirim 100 kg ADC12.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555511', '33333333-3333-4333-8333-333333333303', 'DITERIMA',       100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '18 hours', 'Berat fisik sesuai 100 kg.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555512', '33333333-3333-4333-8333-333333333303', 'SELESAI_PROSES', 180.000, 6.000, 5.000, '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '3 hours',  'Selisih tepat 2 kg = batas toleransi 2%.', NULL, '{"total_raw_terhitung": 98.0, "selisih_raw": 2.0, "batas_toleransi_raw": 2.0}'::jsonb),

    -- Batch 4 (QCC-2026-004 — FLAG_SELISIH OPEN pada tahap KONVERSI)
    ('55555555-5555-4555-8555-555555555513', '33333333-3333-4333-8333-333333333304', 'DIKIRIM',        100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '26 hours', 'Kirim 100 kg ADC12.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555514', '33333333-3333-4333-8333-333333333304', 'DITERIMA',       100.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '24 hours', 'Diterima sesuai 100 kg.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555515', '33333333-3333-4333-8333-333333333304', 'FLAG_SELISIH',   170.000, 6.000, 5.000, '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '4 hours',  'Susut melebihi toleransi: selisih 7 kg (batas 2 kg), ditemukan kerak berlebih di tungku saat pouring.', 'seed/QCC-2026-004/flag-konversi-sample.jpg', '{"stage": "KONVERSI", "qty_diterima": 100.0, "total_raw_terhitung": 93.0, "selisih_raw": 7.0, "batas_toleransi_raw": 2.0}'::jsonb),

    -- Batch 5 (QCC-2026-005 — OVERDUE)
    ('55555555-5555-4555-8555-555555555516', '33333333-3333-4333-8333-333333333305', 'DIKIRIM',        120.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '80 hours', 'Kirim 120 kg HD-2 untuk Cover Gear Box.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555517', '33333333-3333-4333-8333-333333333305', 'DITERIMA',       120.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '78 hours', 'Diterima 120 kg, antre mesin.', NULL, NULL),

    -- Batch 6 (QCC-2026-006 — DIKIRIM)
    ('55555555-5555-4555-8555-555555555518', '33333333-3333-4333-8333-333333333306', 'DIKIRIM',         85.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '1 hour',   'Kirim 85 kg ADC12 shift pagi.', NULL, NULL),

    -- Batch 7 (QCC-2026-007 — Pernah FLAG_SELISIH lalu APPROVAL_KOREKSI)
    ('55555555-5555-4555-8555-555555555519', '33333333-3333-4333-8333-333333333307', 'DIKIRIM',          80.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111101', NULL, NOW() - INTERVAL '40 hours', 'Kirim 80 kg ADC12.', NULL, NULL),
    ('55555555-5555-4555-8555-555555555520', '33333333-3333-4333-8333-333333333307', 'FLAG_SELISIH',     78.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '38 hours', 'Timbangan penerimaan menunjukkan 78 kg, kurang 2 kg dari label.', 'seed/QCC-2026-007/flag-penerimaan-sample.jpg', '{"stage": "PENERIMAAN", "qty_kirim": 80.0, "qty_diterima": 78.0, "selisih": -2.0}'::jsonb),
    ('55555555-5555-4555-8555-555555555521', '33333333-3333-4333-8333-333333333307', 'APPROVAL_KOREKSI', 78.000, NULL,  NULL,  '11111111-1111-4111-8111-111111111103', '11111111-1111-4111-8111-111111111103', NOW() - INTERVAL '36 hours', 'Dikonfirmasi selisih 2 kg akibat deviasi kalibrasi awal; lanjut proses dengan dasar qty_diterima = 78 kg.', NULL, '{"before": {"qty_diterima": null, "discrepancy_status": "OPEN"}, "after": {"qty_diterima": 78.0, "discrepancy_status": "RESOLVED"}}'::jsonb),
    ('55555555-5555-4555-8555-555555555522', '33333333-3333-4333-8333-333333333307', 'SELESAI_PROSES',   88.000, 2.000, 1.500, '11111111-1111-4111-8111-111111111102', NULL, NOW() - INTERVAL '12 hours', 'Balance pas (78 kg / 78 kg).', NULL, '{"total_raw_terhitung": 78.0, "selisih_raw": 0.0, "batas_toleransi_raw": 1.95}'::jsonb)
ON CONFLICT (id) DO NOTHING;

-- =============================================================================
-- 5. VERSI APLIKASI ANDROID AWAL (`app_versions`)
-- =============================================================================
INSERT INTO public.app_versions (
    id, platform, version_name, version_code, min_version_code,
    download_url, release_notes, is_active
)
VALUES (
    '66666666-6666-4666-8666-666666666601',
    'android',
    '1.0.0',
    1,
    1,
    'https://github.com/<ORG>/<REPO>/releases/download/v1.0.0/qcc-ims-v1.0.0.apk',
    'Rilis awal MVP Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast.',
    true
)
ON CONFLICT DO NOTHING;

COMMIT;
