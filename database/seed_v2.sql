-- =============================================================================
-- QCC-IMS v2.0 — Seed Data Realistis (Idempotent)
-- Berdasarkan DOC-01 (37 Part Aktif DATA STOCK HARIAN TRI KARYA) + Akun Uji Coba v2.0
-- Password semua akun uji coba: PasswordUji123!
-- =============================================================================

-- 1. Tambah 3 Akun Uji Coba v2.0 (leader_qcc yang sudah ada tetap dipakai sebagai Leader)
INSERT INTO public.users (username, password_hash, name, role, lokasi, is_active)
SELECT
    v.username,
    COALESCE(
        (SELECT password_hash FROM public.users WHERE username = 'leader_qcc' LIMIT 1),
        '$2b$10$REPLACE_WITH_HASH_PASSWORD_SCRIPT'
    ),
    v.name,
    v.role,
    v.lokasi,
    true
FROM (
    VALUES
        ('qc_shift1', 'Rudi Hartono',   'qc_operator', 'Area QC Finish Good — Shift 1'),
        ('qc_shift2', 'Dedi Kurniawan', 'qc_operator', 'Area QC Finish Good — Shift 2'),
        ('qa_admin',  'Igit Prana',     'qa_admin',    'Area QA Labeling & Surat Jalan')
) AS v(username, name, role, lokasi)
ON CONFLICT (username) DO UPDATE SET
    name = EXCLUDED.name,
    role = EXCLUDED.role,
    lokasi = EXCLUDED.lokasi,
    is_active = true;

-- 2. Master Kategori Defect untuk Analisa Pareto QC
INSERT INTO public.defect_categories (code, name)
VALUES
    ('POROSITY', 'Porosity / Gelembung'),
    ('CRACK',    'Crack / Retak'),
    ('DIMENSI',  'Dimensi NG / Out of Spec'),
    ('SCRATCH',  'Scratch / Baret'),
    ('BURRY',    'Burry / Sisa Flashing'),
    ('DENT',     'Dent / Penyok'),
    ('CORROSION','Karat / Noda Permukaan'),
    ('LAINNYA',  'Defect Lainnya')
ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name, is_active = true;

-- 3. Master 37 Part Finish Good Aktif (DOC-01 s.d. DOC-04)
INSERT INTO public.fg_parts (sort_order, internal_code, part_no, part_name, display_alias, lot_size, target_3d_qty)
VALUES
    ( 1, '153', 'AE160881-0040',  'FRAME END 0040',  'FRAME END 040',           36,  6912),
    ( 2, '307', 'AE160881-0120',  'FRAME END 0120',  'FRAME END 0120',          36,  6912),
    ( 3, '246', 'AE259922-0790',  'HOUSING WB 0790', 'HOUSING, W/ BEARING 0790',40,  3840),
    ( 4, '247', 'AE259922-0660',  'HOUSING WB 0660', 'HOUSING, W/ BEARING 0660',40,  7680),
    ( 5, '249', 'AE059111-9670',  'HOUSING 9670',    'HOUSING 9670',            40,  5400),
    ( 6, '351', 'AE259924-0690',  'HOUSING 0690',    'HOUSING, W/ BEARING 0690',40, 15000),
    ( 7, '373', 'AE159111-0080',  'HOUSING 0080',    'HOUSING 497-New',         48, 18000),
    ( 8, '405', 'TKG-405-4661',   'HOUSING 4661',    NULL,                      40,  4800),
    ( 9,  '72', 'TKG-072-2881',   'HOLDER 2881',     NULL,                      30,  1440),
    (10,  '73', 'TKG-073-2891',   'HOLDER 2891',     NULL,                      30,  1440),
    (11,  '74', 'TKG-074-2901',   'HOLDER 2901',     NULL,                      30,  1080),
    (12,  '75', 'TKG-075-2911',   'HOLDER 2911',     NULL,                      30,  1080),
    (13, '205', 'AE159878-5910',  'HOLDER 5910',     'HOLDER 5910',             48,  4608),
    (14, '206', 'AE159878-5920',  'HOLDER 5920',     'HOLDER 5920',             40,  3840),
    (15, '213', 'TKG-213-5930',   'HOLDER 5930',     NULL,                      48,   432),
    (16, '220', 'TKG-220-5940',   'HOLDER 5940',     NULL,                      40,   360),
    (17, '227', 'TKG-227-6250',   'HOLDER 6250',     NULL,                      60,   720),
    (18, '228', 'TKG-228-6260',   'HOLDER 6260',     NULL,                      80,   480),
    (19, '229', 'TKG-229-6270',   'HOLDER 6270',     NULL,                      60,   720),
    (20, '230', 'TKG-230-6280',   'HOLDER 6280',     NULL,                      80,   480),
    (21, '235', 'TKG-235-6410',   'HOLDER 6410',     NULL,                      20,   180),
    (22, '236', 'TKG-236-6420',   'HOLDER 6420',     NULL,                     100,   900),
    (23, '312', 'TKG-312-6270R',  'HOLDER 6270 R',   NULL,                      60,   720),
    (24, '336', 'TKG-336-9040',   'HOLDER 9040',     NULL,                      60,   720),
    (25, '337', 'TKG-337-9050',   'HOLDER 9050',     NULL,                      40,   720),
    (26, '338', 'AE159878-9060',  'HOLDER 9060',     'HOLDER 9060',             60,  1080),
    (27, '339', 'AE159878-9070',  'HOLDER 9070',     'HOLDER 9070',             40,  1080),
    (28, '399', 'AE159889-1010',  'HOLDER 1010',     'HOLDER, 1W',              40,  2520),
    (29, '403', 'TKG-403-1020',   'HOLDER 1020',     NULL,                      40,  2160),
    (30, '400', 'TKG-400-1030',   'HOLDER 1030',     NULL,                      40,   720),
    (31, '404', 'TKG-404-1040',   'HOLDER 1040',     NULL,                      40,  1080),
    (32,  '50', 'TKG-050-0060',   'HOLDER-0060',     NULL,                      48,   432),
    (34,  '51', 'TKG-051-0071',   'HOLDER-0071',     NULL,                      48,   432),
    (35,  '52', 'TKG-052-0270',   'HOLDER 0270',     NULL,                      32,   480),
    (37,  '53', 'TKG-053-0281',   'HOLDER 0281',     NULL,                      32,   480),
    (38,  '61', 'TKG-061-1920',   'HOLDER 1920',     NULL,                      24,  1800),
    (40,  '63', 'TKG-063-1940',   'HOLDER 1940',     NULL,                      60,  1800)
ON CONFLICT (part_no) DO UPDATE SET
    sort_order    = EXCLUDED.sort_order,
    internal_code = EXCLUDED.internal_code,
    part_name     = EXCLUDED.part_name,
    display_alias = EXCLUDED.display_alias,
    lot_size      = EXCLUDED.lot_size,
    target_3d_qty = EXCLUDED.target_3d_qty,
    is_active     = true;

-- 4. Saldo Awal Buku Stok Harian (Snapshot DOC-01 — 24 Des 2026 Shift 1, idempotent via idempotency_key)
WITH actor AS (
    SELECT id FROM public.users WHERE username = 'leader_qcc' LIMIT 1
),
seed_rows(part_no, before_pcs, after_cek_pcs, pending_pcs, ng_pcs, hatsu_pcs) AS (
    VALUES
        ('AE160881-0040', 3348, 756,   0,  20, 23),
        ('AE160881-0120', 2088,   0,   0,   0, 11),
        ('AE259922-0790',  880,   0,   0,   0, 31),
        ('AE259922-0660', 4200, 360,  18,  51, 48),
        ('AE059111-9670',  680, 160, 136,  20, 83),
        ('AE259924-0690', 3040, 760,   0, 117, 49),
        ('AE159111-0080', 2736, 624, 280, 663, 95),
        ('TKG-072-2881',   360,   0,   0,   0,  7),
        ('TKG-073-2891',     0,   0,   0,   0,  6),
        ('TKG-074-2901',  1380,   0,   0,   0, 14),
        ('TKG-075-2911',   450,   0,   0,   0, 22),
        ('AE159878-5910',    0, 624,   0,  34, 32),
        ('AE159878-5920',    0,   0,   0,  29, 12),
        ('TKG-213-5930',     0,   0,   0,   0, 13),
        ('TKG-220-5940',     0,   0,   0,   0, 27),
        ('TKG-227-6250',  1380,   0,   0,   0,  4),
        ('TKG-228-6260',     0,   0,   0,   0, 43),
        ('TKG-229-6270',   540,   0,   0,   0, 36),
        ('TKG-230-6280',  1760,   0,   0,   0, 27),
        ('TKG-235-6410',    80,   0,   0,   0,  1),
        ('TKG-236-6420',     0,   0,   0,   0, 95),
        ('TKG-336-9040',     0,   0,   0,   0, 25),
        ('TKG-337-9050',   200,   0,   0,   0, 22),
        ('AE159878-9060',  120, 360,   0,  10,  6),
        ('AE159878-9070',  160,   0,   0,   0, 19),
        ('AE159889-1010',  160, 440,   0,  37,  4),
        ('TKG-403-1020',  1200,   0,   0,   0,  0),
        ('TKG-400-1030',  5200,   0,   0,   0, 33),
        ('TKG-404-1040',  1280,   0,   0,   0, 28),
        ('TKG-050-0060',     0,   0,   0,   0,  1),
        ('TKG-051-0071',     0,   0,   0,   0, 32),
        ('TKG-052-0270',     0,   0,   0,   0, 28),
        ('TKG-053-0281',     0,   0,   0,   0, 32)
),
unpivoted AS (
    SELECT part_no, 'BEFORE' AS bucket, before_pcs AS qty FROM seed_rows WHERE before_pcs > 0
    UNION ALL
    SELECT part_no, 'AFTER_CEK', after_cek_pcs FROM seed_rows WHERE after_cek_pcs > 0
    UNION ALL
    SELECT part_no, 'PENDING', pending_pcs FROM seed_rows WHERE pending_pcs > 0
    UNION ALL
    SELECT part_no, 'NG', ng_pcs FROM seed_rows WHERE ng_pcs > 0
    UNION ALL
    SELECT part_no, 'HATSU', hatsu_pcs FROM seed_rows WHERE hatsu_pcs > 0
)
INSERT INTO public.stock_ledger (
    part_id, bucket, qty_pcs_delta, ref_type, idempotency_key, user_id, catatan
)
SELECT
    p.id,
    u.bucket,
    u.qty,
    'OPENING_BALANCE',
    'SEED-DOC01-20261224:' || u.part_no || ':' || u.bucket,
    a.id,
    'Saldo awal snapshot DOC-01 (24 Des 2026 Shift 1)'
FROM unpivoted u
JOIN public.fg_parts p ON p.part_no = u.part_no
CROSS JOIN actor a
ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

-- 5. Update app_versions ke 2.0.0 (version_code = 2, soft update agar v1.0.0 masih bisa cek)
UPDATE public.app_versions
SET version_name = '2.0.0',
    version_code = 2,
    release_notes = 'QCC-IMS v2.0: Buku Stok Harian 5 Bucket, Inspeksi QC FG, QA Labeling QR 50x50 mm & Surat Jalan Reguler/Replacement.'
WHERE platform = 'android' AND is_active = true;
