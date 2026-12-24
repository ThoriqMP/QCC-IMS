import { Hono } from 'hono';

export const landingRoutes = new Hono();

const LANDING_HTML = `<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>QCC IMS — Pelacak Inventori Siklus Tertutup</title>
  <meta name="description" content="Aplikasi mobile pelacakan inventori siklus tertutup dari bahan baku hingga barang jadi dengan QR Code, validasi material balance, dan audit trail." />
  <style>
    :root {
      --bg: #FFF4DE;
      --card: #FFFFFF;
      --dark: #2D3F0E;
      --moss: #396000;
      --sage: #457A4C;
      --lime: #8CB31D;
      --amber: #FF671A;
      --danger: #EC5F4A;
      --muted: #5C6B47;
      --border: #EAE0C8;
      --sage-soft: #E5F0E6;
      --lime-soft: #EFF5DC;
      --amber-soft: #FFEAD9;
      --danger-soft: #FDE7E3;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html { scroll-behavior: smooth; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
      background: var(--bg);
      color: var(--dark);
      line-height: 1.55;
      -webkit-font-smoothing: antialiased;
    }
    .wrap { max-width: 1120px; margin: 0 auto; padding: 0 20px; }

    /* Navbar */
    header {
      position: sticky; top: 0; z-index: 20;
      background: rgba(255, 244, 222, 0.9);
      backdrop-filter: blur(10px);
      border-bottom: 1px solid var(--border);
    }
    .nav {
      display: flex; align-items: center; justify-content: space-between;
      height: 64px; gap: 16px;
    }
    .brand {
      display: flex; align-items: center; gap: 10px;
      font-weight: 800; font-size: 18px; color: var(--dark); text-decoration: none;
    }
    .brand-icon {
      width: 36px; height: 36px; border-radius: 11px;
      background: linear-gradient(135deg, var(--moss), var(--sage));
      display: grid; place-items: center; color: #fff; font-weight: 900; font-size: 14px;
      box-shadow: 0 6px 14px rgba(57, 96, 0, .2);
    }
    .nav-links { display: flex; align-items: center; gap: 20px; }
    .nav-links a {
      color: var(--muted); text-decoration: none; font-size: 14px; font-weight: 600;
    }
    .nav-links a:hover { color: var(--dark); }
    .pill-status {
      display: inline-flex; align-items: center; gap: 7px;
      background: var(--card); border: 1px solid var(--border);
      padding: 6px 12px; border-radius: 999px; font-size: 12px; font-weight: 700;
      color: var(--sage); text-decoration: none;
    }
    .dot {
      width: 8px; height: 8px; border-radius: 50%; background: var(--lime);
      box-shadow: 0 0 0 3px var(--lime-soft);
    }

    /* Hero */
    .hero {
      padding: 56px 0 64px;
      display: grid; grid-template-columns: 1.05fr 1fr; gap: 40px; align-items: center;
    }
    .badge {
      display: inline-flex; align-items: center; gap: 8px;
      background: var(--lime-soft); color: var(--moss);
      padding: 6px 14px; border-radius: 999px; font-size: 12.5px; font-weight: 700;
      margin-bottom: 18px;
    }
    h1 {
      font-size: clamp(30px, 4.2vw, 46px);
      line-height: 1.12; font-weight: 900; letter-spacing: -0.02em;
      margin-bottom: 16px;
    }
    h1 span { color: var(--sage); }
    .lead {
      font-size: 16px; color: var(--muted); max-width: 520px; margin-bottom: 26px;
    }
    .cta-row { display: flex; flex-wrap: wrap; gap: 12px; margin-bottom: 28px; }
    .btn {
      display: inline-flex; align-items: center; gap: 8px;
      padding: 13px 22px; border-radius: 16px; font-weight: 700; font-size: 14px;
      text-decoration: none; transition: transform .15s ease;
    }
    .btn:hover { transform: translateY(-1px); }
    .btn-primary { background: var(--dark); color: #fff; }
    .btn-ghost { background: var(--card); color: var(--dark); border: 1px solid var(--border); }
    .mini-stats { display: flex; flex-wrap: wrap; gap: 22px; }
    .mini-stat b { display: block; font-size: 18px; color: var(--dark); }
    .mini-stat span { font-size: 12.5px; color: var(--muted); }

    /* Phone Showcase (Cuplikan langsung dari layar Flutter) */
    .showcase {
      position: relative; display: flex; justify-content: center; align-items: flex-start;
      gap: 18px;
    }
    .phone {
      width: 270px; background: var(--bg);
      border: 7px solid var(--dark); border-radius: 34px;
      padding: 12px 11px 14px;
      box-shadow: 0 22px 48px rgba(45, 63, 14, 0.16);
      flex-shrink: 0;
    }
    .phone.second { margin-top: 34px; }
    .notch {
      width: 78px; height: 14px; background: var(--dark);
      border-radius: 0 0 12px 12px; margin: -12px auto 10px;
    }
    .ph-head {
      display: flex; justify-content: space-between; align-items: center; margin-bottom: 10px;
    }
    .ph-greet { font-size: 14px; font-weight: 800; }
    .ph-loc { font-size: 10px; color: var(--sage); font-weight: 600; }
    .ph-avatar {
      width: 28px; height: 28px; border-radius: 50%;
      background: var(--sage-soft); color: var(--sage);
      display: grid; place-items: center; font-size: 10px; font-weight: 800;
    }
    .bento {
      display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-bottom: 9px;
    }
    .bento-tile {
      background: var(--card); border-radius: 12px; padding: 8px 4px;
      text-align: center; box-shadow: 0 2px 6px rgba(0,0,0,.04);
    }
    .bento-ic {
      width: 24px; height: 24px; border-radius: 8px; margin: 0 auto 4px;
      display: grid; place-items: center; font-size: 11px; font-weight: 800;
    }
    .bento-lbl { font-size: 9px; font-weight: 700; color: var(--dark); }
    .date-row { display: grid; grid-template-columns: 74px 1fr; gap: 7px; margin-bottom: 9px; }
    .date-card {
      background: linear-gradient(155deg, var(--sage), var(--moss));
      color: #fff; border-radius: 14px; padding: 8px; text-align: center;
    }
    .date-card small { font-size: 8.5px; opacity: .85; display: block; }
    .date-card strong { font-size: 20px; line-height: 1.1; display: block; }
    .summary-card {
      background: var(--card); border-radius: 14px; padding: 9px 10px;
      box-shadow: 0 2px 6px rgba(0,0,0,.04);
    }
    .summary-card b { font-size: 10.5px; display: block; margin-bottom: 3px; }
    .summary-card span { font-size: 9.5px; color: var(--muted); }
    .batch-card {
      background: var(--card); border-radius: 16px; padding: 10px;
      box-shadow: 0 3px 10px rgba(0,0,0,.05); margin-bottom: 9px;
    }
    .bc-top { display: flex; justify-content: space-between; align-items: center; }
    .bc-no { font-size: 11.5px; font-weight: 800; }
    .bc-pill {
      font-size: 8.5px; font-weight: 800; padding: 2px 7px; border-radius: 99px;
      background: var(--amber-soft); color: var(--amber);
    }
    .bc-pill.ok { background: var(--sage-soft); color: var(--sage); }
    .bc-item { font-size: 9.5px; color: var(--muted); margin: 3px 0 6px; }
    .bc-origin {
      background: var(--bg); border-radius: 8px; padding: 5px 7px;
      font-size: 9px; font-weight: 600; color: var(--dark); margin-bottom: 6px;
    }
    .bc-meta {
      display: flex; justify-content: space-between; font-size: 9.5px;
      border-top: 1px solid var(--border); padding-top: 6px;
    }
    .pill-nav {
      background: var(--dark); border-radius: 999px; padding: 6px 10px;
      display: flex; justify-content: space-around; color: rgba(255,255,255,.65);
      font-size: 9px; font-weight: 700;
    }
    .pill-nav .active {
      background: var(--card); color: var(--dark);
      padding: 2px 9px; border-radius: 99px;
    }

    /* Phone 2 Detail */
    .hero-circle {
      width: 42px; height: 42px; border-radius: 50%; margin: 2px auto 6px;
      background: var(--sage-soft); color: var(--sage);
      display: grid; place-items: center; font-weight: 900; font-size: 15px;
    }
    .metrics3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin: 9px 0; }
    .m-box {
      background: var(--card); border-radius: 12px; padding: 7px;
      box-shadow: 0 2px 6px rgba(0,0,0,.04);
    }
    .m-box b { display: block; font-size: 12px; color: var(--dark); }
    .m-box b.g { color: var(--sage); }
    .m-box span { font-size: 8.5px; color: var(--muted); }
    .stepper {
      background: var(--card); border-radius: 14px; padding: 9px 8px; margin-bottom: 9px;
      display: flex; justify-content: space-between; align-items: center; gap: 3px;
    }
    .st { text-align: center; flex: 1; }
    .st-dot {
      width: 16px; height: 16px; border-radius: 50%; margin: 0 auto 3px;
      font-size: 8.5px; font-weight: 800; display: grid; place-items: center;
      background: var(--border); color: var(--muted);
    }
    .st.done .st-dot { background: var(--sage); color: #fff; }
    .st.curr .st-dot { background: var(--amber); color: #fff; }
    .st span { font-size: 7.5px; font-weight: 700; color: var(--muted); display: block; }
    .qr-cta {
      background: var(--dark); color: #fff; border-radius: 12px;
      padding: 9px; text-align: center; font-size: 10px; font-weight: 700;
      margin-top: 7px;
    }

    /* Sections */
    section { padding: 48px 0; }
    .sec-title { font-size: 26px; font-weight: 900; margin-bottom: 8px; }
    .sec-sub { color: var(--muted); font-size: 14.5px; margin-bottom: 26px; max-width: 620px; }

    .grid-3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 16px; }
    .card {
      background: var(--card); border: 1px solid var(--border);
      border-radius: 22px; padding: 20px;
      box-shadow: 0 6px 18px rgba(45, 63, 14, 0.04);
    }
    .card-tag {
      display: inline-block; font-size: 11px; font-weight: 800;
      padding: 4px 10px; border-radius: 99px; margin-bottom: 10px;
      background: var(--sage-soft); color: var(--sage);
    }
    .card-tag.lime { background: var(--lime-soft); color: var(--moss); }
    .card-tag.amber { background: var(--amber-soft); color: var(--amber); }
    .card-tag.danger { background: var(--danger-soft); color: var(--danger); }
    .card h3 { font-size: 16px; font-weight: 800; margin-bottom: 6px; }
    .card p { font-size: 13.5px; color: var(--muted); }

    /* Flow bar */
    .flow {
      display: grid; grid-template-columns: repeat(5, 1fr); gap: 10px;
    }
    .flow-step {
      background: var(--card); border: 1px solid var(--border);
      border-radius: 18px; padding: 16px 14px;
    }
    .flow-num {
      width: 28px; height: 28px; border-radius: 10px;
      background: var(--dark); color: #fff; font-weight: 800; font-size: 13px;
      display: grid; place-items: center; margin-bottom: 10px;
    }
    .flow-step b { display: block; font-size: 14px; margin-bottom: 4px; }
    .flow-step span { font-size: 12.5px; color: var(--muted); }

    footer {
      border-top: 1px solid var(--border); padding: 28px 0 40px;
      color: var(--muted); font-size: 13px;
      display: flex; flex-wrap: wrap; justify-content: space-between; gap: 12px;
    }
    footer a { color: var(--sage); text-decoration: none; font-weight: 700; }

    @media (max-width: 960px) {
      .hero { grid-template-columns: 1fr; padding-top: 36px; }
      .showcase { flex-wrap: wrap; }
      .phone.second { margin-top: 0; }
      .grid-3 { grid-template-columns: 1fr; }
      .flow { grid-template-columns: 1fr 1fr; }
      .nav-links { display: none; }
    }
  </style>
</head>
<body>
  <header>
    <div class="wrap nav">
      <a class="brand" href="/">
        <span class="brand-icon">QCC</span>
        <span>QCC IMS</span>
      </a>
      <nav class="nav-links">
        <a href="#alur">Alur Siklus</a>
        <a href="#fitur">Fitur Utama</a>
        <a href="#peran">Peran Pengguna</a>
      </nav>
      <a class="pill-status" href="/api/health">
        <span class="dot"></span> API Online
      </a>
    </div>
  </header>

  <main class="wrap">
    <section class="hero">
      <div>
        <div class="badge">Closed-Loop Inventory Tracker • Android + Serverless API</div>
        <h1>Lacak Bahan Baku hingga Barang Jadi <span>Tanpa Selisih Terlewat</span></h1>
        <p class="lead">
          <b>QCC IMS</b> adalah aplikasi manajemen inventori siklus tertutup berbasis QR Code untuk memantau perpindahan bahan mentah, hasil konversi produksi, validasi <i>material balance</i>, hingga serah terima barang jadi secara transparan dan real-time.
        </p>
        <div class="cta-row">
          <a class="btn btn-primary" href="#fitur">Jelajahi Fitur</a>
          <a class="btn btn-ghost" href="/api/health">Cek Status Server</a>
        </div>
        <div class="mini-stats">
          <div class="mini-stat"><b>5 Tahap</b><span>Siklus Tertutup Terkunci</span></div>
          <div class="mini-stat"><b>QR 50×50 mm</b><span>Saling Scan &amp; Fallback Batch</span></div>
          <div class="mini-stat"><b>Audit Trail</b><span>Append-Only &amp; Foto Bukti</span></div>
        </div>
      </div>

      <!-- Cuplikan Tampilan Aplikasi Mobile (diambil langsung dari desain Flutter) -->
      <div class="showcase" aria-label="Cuplikan Tampilan Aplikasi QCC IMS">
        <div class="phone">
          <div class="notch"></div>
          <div class="ph-head">
            <div>
              <div class="ph-greet">Halo, Operator</div>
              <div class="ph-loc">● Gudang Bahan Baku</div>
            </div>
            <div class="ph-avatar">OP</div>
          </div>

          <div class="bento">
            <div class="bento-tile">
              <div class="bento-ic" style="background:var(--sage-soft);color:var(--sage);">+</div>
              <div class="bento-lbl">Kirim</div>
            </div>
            <div class="bento-tile">
              <div class="bento-ic" style="background:var(--lime-soft);color:var(--moss);">QR</div>
              <div class="bento-lbl">Scan QR</div>
            </div>
            <div class="bento-tile">
              <div class="bento-ic" style="background:var(--amber-soft);color:var(--amber);">!</div>
              <div class="bento-lbl">Selisih</div>
            </div>
          </div>

          <div class="date-row">
            <div class="date-card">
              <small>Hari Ini</small>
              <strong>24</strong>
              <small>Des</small>
            </div>
            <div class="summary-card">
              <b>Batch Aktif</b>
              <span>3 berjalan • 1 perlu aksi</span>
            </div>
          </div>

          <div class="batch-card">
            <div class="bc-top">
              <span class="bc-no">QCC-2026-001</span>
              <span class="bc-pill ok">Diterima</span>
            </div>
            <div class="bc-item">RAW Ingot ADC12 → FG Housing</div>
            <div class="bc-origin">Dari: Gudang Bahan Baku<br/>Ke: Line Produksi A</div>
            <div class="bc-meta">
              <span>Kirim: <b>200 kg</b></span>
              <span>Umur: <b>2.4 jam</b></span>
            </div>
          </div>

          <div class="pill-nav">
            <span class="active">Home</span>
            <span>Daftar</span>
            <span>Scan</span>
            <span>Profil</span>
          </div>
        </div>

        <div class="phone second">
          <div class="notch"></div>
          <div class="hero-circle">✓</div>
          <div style="text-align:center;margin-bottom:8px;">
            <div class="bc-no" style="font-size:13px;">QCC-2026-001</div>
            <div class="bc-item" style="margin:2px 0 0;">RAW Ingot ADC12 → FG Housing</div>
          </div>

          <div class="metrics3">
            <div class="m-box"><b>200</b><span>Kirim (kg)</span></div>
            <div class="m-box"><b class="g">85</b><span>Hasil (pcs)</span></div>
            <div class="m-box"><b>94.4%</b><span>Yield OK</span></div>
          </div>

          <div class="stepper">
            <div class="st done"><div class="st-dot">✓</div><span>Kirim</span></div>
            <div class="st done"><div class="st-dot">✓</div><span>Terima</span></div>
            <div class="st done"><div class="st-dot">✓</div><span>Proses</span></div>
            <div class="st curr"><div class="st-dot">4</div><span>Balik</span></div>
            <div class="st"><div class="st-dot">5</div><span>Tutup</span></div>
          </div>

          <div class="batch-card" style="margin-bottom:0;">
            <div class="bc-no" style="font-size:10.5px;margin-bottom:4px;">Asal &amp; Penanggung Jawab</div>
            <div class="bc-origin" style="margin-bottom:0;">
              Dikirim: Budi • Gudang Utama<br/>
              Diterima: Agus • Line Produksi A
            </div>
            <div class="qr-cta">Tampilkan QR untuk Saling Scan</div>
          </div>
        </div>
      </div>
    </section>

    <section id="alur">
      <h2 class="sec-title">Alur Siklus Tertutup 5 Tahap</h2>
      <p class="sec-sub">Setiap perpindahan tercatat otomatis dengan stempel waktu, pelaku, lokasi, serta verifikasi kuantitas berbasis QR Code.</p>
      <div class="flow">
        <div class="flow-step">
          <div class="flow-num">1</div>
          <b>Request &amp; Kirim</b>
          <span>Permintaan bahan atau pengiriman langsung dari gudang dengan label QR unik.</span>
        </div>
        <div class="flow-step">
          <div class="flow-num">2</div>
          <b>Saling Scan Terima</b>
          <span>Penerima memindai QR untuk konfirmasi kuantitas bahan baku yang diterima.</span>
        </div>
        <div class="flow-step">
          <div class="flow-num">3</div>
          <b>Konversi &amp; Balance</b>
          <span>Input hasil OK, NG, dan sisa bahan dengan cek toleransi susut otomatis.</span>
        </div>
        <div class="flow-step">
          <div class="flow-num">4</div>
          <b>Kirim Balik</b>
          <span>Barang jadi dikirim kembali disertai QR handshake serah terima.</span>
        </div>
        <div class="flow-step">
          <div class="flow-num">5</div>
          <b>Tutup &amp; Terkunci</b>
          <span>Batch berstatus CLOSED terkunci permanen; koreksi hanya via persetujuan Leader.</span>
        </div>
      </div>
    </section>

    <section id="fitur">
      <h2 class="sec-title">Fitur Unggulan QCC IMS</h2>
      <p class="sec-sub">Dirancang ringan dan cepat untuk operasional lantai produksi tanpa antarmuka yang rumit.</p>
      <div class="grid-3">
        <div class="card">
          <span class="card-tag">QR Handshake</span>
          <h3>Saling Scan &amp; Label 50×50 mm</h3>
          <p>QR hanya memuat token acak aman. Dilengkapi cetak/bagikan label PDF dan input manual nomor batch saat stiker rusak.</p>
        </div>
        <div class="card">
          <span class="card-tag lime">Material Balance</span>
          <h3>Kalkulator Toleransi Otomatis</h3>
          <p>Menghitung pemakaian bahan mentah terhadap hasil OK, NG, dan sisa secara langsung di aplikasi dan diverifikasi ulang di server.</p>
        </div>
        <div class="card">
          <span class="card-tag danger">Kontrol Selisih</span>
          <h3>Flag Selisih Wajib Foto Bukti</h3>
          <p>Setiap ketidaksesuaian mewajibkan alasan dan foto terkompresi yang tersimpan privat, serta memblokir penutupan sampai disetujui Leader.</p>
        </div>
        <div class="card">
          <span class="card-tag amber">Tracking 4 Dimensi</span>
          <h3>Cari Cepat Berdasarkan Konteks</h3>
          <p>Telusuri histori batch berdasarkan nama barang, pelaku/lokasi, bulan, jenis item, hingga tahapan proses dalam satu halaman Daftar.</p>
        </div>
        <div class="card">
          <span class="card-tag">Katalog Visual</span>
          <h3>Master Barang dengan Foto</h3>
          <p>Pemilihan bahan baku dan barang jadi menggunakan katalog kartu visual bergambar yang mudah dikenali di lapangan.</p>
        </div>
        <div class="card">
          <span class="card-tag lime">Siap Lapangan</span>
          <h3>Draf Offline &amp; Anti Double-Scan</h3>
          <p>Transaksi tertahan otomatis tersimpan sebagai draf saat sinyal lemah dan aman dikirim ulang berkat kunci idempotency.</p>
        </div>
      </div>
    </section>

    <section id="peran">
      <h2 class="sec-title">Tiga Peran Terintegrasi</h2>
      <p class="sec-sub">Hak akses dipisahkan tegas sesuai tanggung jawab kerja masing-masing.</p>
      <div class="grid-3">
        <div class="card">
          <span class="card-tag">Pengirim</span>
          <h3>Gudang &amp; Distribusi Bahan</h3>
          <p>Memenuhi permintaan bahan, membuat batch pengiriman, mencetak label QR, serta memverifikasi penerimaan balik barang jadi.</p>
        </div>
        <div class="card">
          <span class="card-tag lime">Penerima</span>
          <h3>Operator Proses Produksi</h3>
          <p>Mengajukan request bahan, memindai penerimaan, mencatat hasil konversi OK/NG/sisa, dan menyerahkan balik barang jadi.</p>
        </div>
        <div class="card">
          <span class="card-tag amber">Leader</span>
          <h3>Supervisor &amp; Pengendali Mutu</h3>
          <p>Memantau KPI yield, lead time, peringatan overdue, menyetujui flag selisih, mengelola master item/akun, dan ekspor laporan XLSX/PDF.</p>
        </div>
      </div>
    </section>
  </main>

  <footer class="wrap">
    <span><b>QCC IMS</b> — Closed-Loop Inventory Management System</span>
    <span><a href="/api/health">Health Check</a> &middot; <a href="/api/app/version">Info Versi Aplikasi</a></span>
  </footer>
</body>
</html>`;

landingRoutes.get('/', (c) => {
  c.header('Cache-Control', 'public, max-age=300, stale-while-revalidate=600');
  return c.html(LANDING_HTML, 200);
});
