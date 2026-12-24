import { Hono } from 'hono';
import { LOGO_PNG_BASE64 } from '../assets/logo-base64.js';

export const landingRoutes = new Hono();

const LOGO_BYTES = Uint8Array.from(Buffer.from(LOGO_PNG_BASE64, 'base64'));

const LANDING_HTML = `<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>QCC IMS — Pelacak Inventori Siklus Tertutup</title>
  <meta name="description" content="Aplikasi mobile pelacakan inventori siklus tertutup dari bahan baku hingga barang jadi dengan QR Code, validasi material balance, dan audit trail." />
  <link rel="icon" type="image/png" href="/logo.png" />
  <link rel="apple-touch-icon" href="/logo.png" />
  <style>
    :root {
      --page: #FFFFFF;
      --surface: #F5F2EA;
      --cream: #FFF4DE;
      --card: #FFFFFF;
      --dark: #2D3F0E;
      --ink: #1C260B;
      --moss: #396000;
      --sage: #457A4C;
      --lime: #8CB31D;
      --amber: #FF671A;
      --danger: #EC5F4A;
      --muted: #66705A;
      --border: #EAE4D6;
      --sage-soft: #E6F1E7;
      --lime-soft: #EFF5DC;
      --amber-soft: #FFEAD9;
      --danger-soft: #FDE7E3;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html { scroll-behavior: smooth; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
      background: var(--page);
      color: var(--ink);
      line-height: 1.55;
      -webkit-font-smoothing: antialiased;
      overflow-x: hidden;
    }
    .wrap { max-width: 1060px; margin: 0 auto; padding: 0 20px; }

    /* Top Nav — Centered Floating Pill */
    header {
      position: sticky; top: 0; z-index: 30;
      background: rgba(255, 255, 255, 0.92);
      backdrop-filter: blur(12px);
    }
    .nav {
      display: flex; align-items: center; justify-content: space-between;
      height: 74px; gap: 16px;
    }
    .brand {
      display: flex; align-items: center; gap: 10px;
      font-weight: 800; font-size: 17px; color: var(--ink); text-decoration: none;
    }
    .brand-logo {
      width: 34px; height: 34px; border-radius: 10px;
      background: var(--cream); border: 1px solid var(--border);
      object-fit: contain; padding: 3px;
    }
    .nav-pill {
      display: flex; align-items: center; gap: 4px;
      background: #F4F2EC; padding: 5px; border-radius: 999px;
      border: 1px solid #EBE7DC;
    }
    .nav-pill a {
      text-decoration: none; font-size: 13px; font-weight: 600;
      color: var(--muted); padding: 7px 15px; border-radius: 999px;
      transition: background .15s, color .15s;
    }
    .nav-pill a.active, .nav-pill a:hover {
      background: #fff; color: var(--ink);
      box-shadow: 0 2px 6px rgba(0,0,0,.05);
    }
    .nav-actions { display: flex; align-items: center; gap: 8px; }
    .btn {
      display: inline-flex; align-items: center; justify-content: center; gap: 7px;
      padding: 10px 18px; border-radius: 999px; font-size: 13px; font-weight: 700;
      text-decoration: none; transition: transform .15s ease;
    }
    .btn:hover { transform: translateY(-1px); }
    .btn-dark { background: var(--ink); color: #fff; box-shadow: 0 8px 20px rgba(28, 38, 11, .16); }
    .btn-outline { background: #fff; color: var(--ink); border: 1.5px solid var(--amber); }
    .btn-plain { background: transparent; color: var(--ink); padding: 10px 14px; }

    /* Centered Editorial Hero */
    .hero { text-align: center; padding: 34px 0 0; position: relative; }
    .eyebrow {
      display: inline-block; font-size: 12.5px; font-weight: 700;
      color: var(--sage); margin-bottom: 12px;
    }
    h1 {
      font-size: clamp(32px, 5vw, 50px);
      line-height: 1.12; font-weight: 800; letter-spacing: -0.025em;
      max-width: 720px; margin: 0 auto 14px;
    }
    .accent-grad {
      background: linear-gradient(90deg, var(--amber), var(--moss));
      -webkit-background-clip: text; background-clip: text; color: transparent;
    }
    .hero-sub {
      font-size: 14.5px; color: var(--muted); max-width: 520px;
      margin: 0 auto 24px;
    }
    .hero-cta {
      display: flex; justify-content: center; align-items: center; gap: 10px;
      margin-bottom: 34px; flex-wrap: wrap;
    }

    /* Hero Stage — Centered Phone (Exact Flutter Home UI) + Floating Tilted Cards */
    .stage {
      position: relative; max-width: 840px; margin: 0 auto;
      padding-top: 12px; height: 410px; overflow: visible;
      display: flex; justify-content: center;
    }
    .stage-glow {
      position: absolute; top: 36px; width: 440px; height: 440px; border-radius: 50%;
      background: radial-gradient(circle, rgba(255, 244, 222, .95) 0%, rgba(239, 245, 220, .5) 45%, rgba(255,255,255,0) 72%);
      z-index: 0; pointer-events: none;
    }
    .phone-frame {
      position: relative; z-index: 2;
      width: 306px; height: 480px;
      background: #14190C; border-radius: 44px; padding: 10px;
      box-shadow: 0 28px 60px rgba(28, 38, 11, .18);
    }
    .phone-screen {
      width: 100%; height: 100%; border-radius: 35px;
      background: var(--cream);
      padding: 11px 14px 16px; overflow: hidden;
      text-align: left;
    }
    .status-bar {
      width: 100%; display: flex; align-items: center; justify-content: space-between;
      font-size: 10.5px; font-weight: 700; color: var(--dark); margin-bottom: 11px;
    }
    .island { width: 82px; height: 20px; background: #14190C; border-radius: 999px; }

    /* Authentic Flutter BatchListScreen (Home Mode) inside Phone */
    .fl-head {
      display: flex; align-items: center; justify-content: space-between;
      margin-bottom: 11px;
    }
    .fl-greet { font-size: 15px; font-weight: 800; color: var(--dark); line-height: 1.15; }
    .fl-loc {
      font-size: 9.5px; color: var(--muted); display: flex; align-items: center; gap: 3px;
      margin-top: 2px;
    }
    .fl-loc i { color: var(--sage); font-style: normal; font-weight: 900; }
    .fl-head-r { display: flex; align-items: center; gap: 6px; }
    .fl-bell {
      width: 26px; height: 26px; border-radius: 50%; background: #fff;
      display: grid; place-items: center; position: relative;
      box-shadow: 0 2px 6px rgba(0,0,0,.05);
    }
    .fl-bell-dot {
      position: absolute; top: 3px; right: 3px; width: 7px; height: 7px;
      border-radius: 50%; background: var(--danger); border: 1.5px solid #fff;
    }
    .fl-avatar {
      width: 28px; height: 28px; border-radius: 50%;
      background: var(--sage-soft); color: var(--sage);
      display: grid; place-items: center; font-size: 10px; font-weight: 800;
    }

    /* 3x2 Bento Menu Cepat (dari batch_list_screen.dart) */
    .fl-bento {
      display: grid; grid-template-columns: repeat(3, 1fr); gap: 7px;
      margin-bottom: 10px;
    }
    .fl-tile {
      background: #fff; border-radius: 14px; padding: 8px 4px;
      text-align: center; box-shadow: 0 2px 6px rgba(45,63,14,.04);
    }
    .fl-ic {
      width: 26px; height: 26px; border-radius: 9px; margin: 0 auto 4px;
      display: grid; place-items: center; font-size: 11px; font-weight: 800;
    }
    .fl-lbl { font-size: 9px; font-weight: 700; color: var(--dark); }

    /* Date Card + Summary Card (dari batch_list_screen.dart) */
    .fl-date-row {
      display: grid; grid-template-columns: 76px 1fr; gap: 8px;
      margin-bottom: 10px;
    }
    .fl-date {
      background: linear-gradient(155deg, var(--sage), var(--moss));
      color: #fff; border-radius: 16px; padding: 9px 6px; text-align: center;
    }
    .fl-date small { font-size: 8.5px; opacity: .88; display: block; }
    .fl-date strong { font-size: 20px; line-height: 1.1; display: block; }
    .fl-sum {
      background: #fff; border-radius: 16px; padding: 10px 11px;
      box-shadow: 0 2px 6px rgba(45,63,14,.04);
      display: flex; flex-direction: column; justify-content: center;
    }
    .fl-sum b { font-size: 11px; color: var(--dark); margin-bottom: 3px; }
    .fl-sum span { font-size: 9.5px; color: var(--muted); }
    .fl-sum-pills { display: flex; gap: 5px; margin-top: 6px; }
    .fl-sp {
      font-size: 8.5px; font-weight: 800; padding: 2px 7px; border-radius: 99px;
      background: var(--sage-soft); color: var(--sage);
    }
    .fl-sp.warn { background: var(--amber-soft); color: var(--amber); }

    /* Batch Card Preview inside Phone */
    .fl-sec-lbl {
      display: flex; justify-content: space-between; align-items: center;
      font-size: 10.5px; font-weight: 800; color: var(--dark); margin-bottom: 6px;
    }
    .fl-sec-lbl span { font-size: 9px; color: var(--sage); font-weight: 700; }
    .fl-batch {
      background: #fff; border-radius: 16px; padding: 10px;
      box-shadow: 0 3px 10px rgba(45,63,14,.05);
    }
    .fl-b-top { display: flex; justify-content: space-between; align-items: center; }
    .fl-b-no { font-size: 11.5px; font-weight: 800; color: var(--dark); }
    .fl-b-st {
      font-size: 8.5px; font-weight: 800; padding: 2px 7px; border-radius: 99px;
      background: var(--sage-soft); color: var(--sage);
    }
    .fl-b-sub { font-size: 9.5px; color: var(--muted); margin: 2px 0 6px; }
    .fl-b-orig {
      background: var(--cream); border-radius: 9px; padding: 5px 8px;
      font-size: 8.8px; font-weight: 700; color: var(--dark);
    }

    /* Floating Tilted Cards (Left & Right) */
    .float-card {
      position: absolute; z-index: 4;
      background: rgba(255, 255, 255, .97);
      border: 1px solid var(--border);
      border-radius: 20px; padding: 13px 15px;
      box-shadow: 0 18px 38px rgba(28, 38, 11, .11);
      text-align: left;
    }
    .float-left { left: 26px; top: 168px; width: 252px; transform: rotate(-5deg); }
    .float-right { right: 20px; top: 92px; width: 252px; transform: rotate(5deg); }
    .fc-row { display: flex; align-items: center; gap: 10px; }
    .fc-ic {
      width: 34px; height: 34px; border-radius: 11px; flex-shrink: 0;
      display: grid; place-items: center; font-weight: 800; font-size: 13px;
    }
    .fc-title { font-size: 12.5px; font-weight: 800; color: var(--ink); }
    .fc-sub { font-size: 10.5px; color: var(--muted); }
    .fc-pill {
      display: inline-block; font-size: 9.5px; font-weight: 800;
      padding: 2px 7px; border-radius: 999px; margin-left: 4px;
      background: var(--sage-soft); color: var(--sage);
    }
    .fc-mini-nav {
      display: flex; justify-content: space-between; margin-top: 10px;
      background: var(--dark); color: rgba(255,255,255,.7);
      padding: 6px 10px; border-radius: 999px;
      font-size: 9.5px; font-weight: 700;
    }
    .fc-mini-nav .on {
      background: #fff; color: var(--dark); padding: 1px 8px; border-radius: 99px;
    }
    .fc-meta-bar {
      display: flex; justify-content: space-between; align-items: center;
      margin-top: 10px; padding-top: 8px; border-top: 1px solid var(--border);
      font-size: 10px; color: var(--muted);
    }
    .fc-meta-bar b { color: var(--sage); }

    .dot-badge {
      position: absolute; z-index: 3; width: 34px; height: 34px; border-radius: 50%;
      background: #fff; border: 1px solid var(--border);
      box-shadow: 0 8px 18px rgba(0,0,0,.07);
      display: grid; place-items: center;
    }
    .dot-badge.b1 { left: 116px; top: 24px; }
    .dot-badge.b2 { right: 108px; top: 266px; }

    /* Soft Rounded Container Sections */
    .panel {
      position: relative; z-index: 5;
      background: var(--surface); border-radius: 30px;
      padding: 34px 28px 28px;
      border: 1px solid #ECE7DA;
    }
    .panel-head {
      display: flex; justify-content: space-between; align-items: flex-end;
      gap: 16px; margin-bottom: 22px; flex-wrap: wrap;
    }
    .panel-head h2 { font-size: 24px; font-weight: 800; letter-spacing: -0.02em; }
    .panel-head p { font-size: 13px; color: var(--muted); }

    .grid-3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 16px; }
    .bento-card {
      background: var(--card); border-radius: 22px; padding: 22px 20px;
      border: 1px solid #EFECE3;
      display: flex; flex-direction: column; justify-content: space-between;
      min-height: 248px; overflow: hidden;
    }
    .bento-card h3 { font-size: 16px; font-weight: 800; margin-bottom: 6px; }
    .bento-card p { font-size: 13px; color: var(--muted); }

    .vis-box {
      margin-top: 16px; display: flex; justify-content: center; align-items: center;
      min-height: 110px; position: relative;
    }
    .shield {
      width: 92px; height: 102px; border-radius: 20px 20px 46px 46px;
      background: linear-gradient(155deg, var(--sage-soft), #fff);
      border: 3px solid var(--sage);
      display: grid; place-items: center;
      box-shadow: 0 12px 24px rgba(69, 122, 76, .16);
    }
    .shield-in {
      width: 46px; height: 46px; border-radius: 50%;
      background: linear-gradient(135deg, var(--amber), var(--lime));
      display: grid; place-items: center; color: #fff; font-weight: 900; font-size: 16px;
    }
    .loc-pill {
      background: #fff; border: 1px solid var(--border); border-radius: 16px;
      padding: 11px 14px; width: 100%;
      box-shadow: 0 10px 22px rgba(28, 38, 11, .07);
      display: flex; align-items: center; gap: 10px; margin-bottom: 14px;
    }
    .loc-dot {
      width: 28px; height: 28px; border-radius: 50%;
      background: var(--lime-soft); color: var(--moss);
      display: grid; place-items: center; font-weight: 900; font-size: 12px;
    }
    .gauge {
      width: 176px; height: 92px; border-radius: 176px 176px 0 0;
      background: linear-gradient(180deg, var(--lime-soft) 0%, #fff 100%);
      border: 2px solid var(--sage); border-bottom: 0;
      position: relative; display: flex; align-items: flex-end; justify-content: center;
      padding-bottom: 10px;
    }
    .gauge-needle {
      position: absolute; bottom: 10px; left: 50%;
      width: 4px; height: 54px; border-radius: 4px;
      background: var(--amber); transform-origin: bottom center;
      transform: translateX(-50%) rotate(34deg);
    }
    .gauge-label { font-size: 11px; font-weight: 800; color: var(--dark); position: relative; z-index: 2; }

    /* Middle Pill Strip Section */
    .strip-sec { text-align: center; padding: 64px 0; }
    .chip-rows { display: flex; flex-direction: column; gap: 10px; align-items: center; margin-bottom: 30px; }
    .chip-row { display: flex; flex-wrap: wrap; justify-content: center; gap: 10px; }
    .chip {
      display: inline-flex; align-items: center; gap: 8px;
      background: #fff; border: 1px solid var(--border);
      padding: 9px 16px; border-radius: 999px; font-size: 13px; font-weight: 700;
      box-shadow: 0 4px 12px rgba(28, 38, 11, .04);
    }
    .chip i { width: 10px; height: 10px; border-radius: 50%; display: inline-block; }
    .strip-sec h2 {
      font-size: clamp(24px, 3.4vw, 34px); font-weight: 800; letter-spacing: -0.02em;
      margin: 8px 0 12px;
    }
    .strip-sec p { font-size: 14px; color: var(--muted); max-width: 500px; margin: 0 auto 22px; }

    /* Bottom 3x2 Why Choose Panel */
    .why-card { min-height: 230px; }
    .hub-vis { display: flex; align-items: center; justify-content: center; gap: 14px; margin-bottom: 16px; }
    .hub-node {
      width: 32px; height: 32px; border-radius: 50%;
      background: var(--surface); border: 1px solid var(--border);
      display: grid; place-items: center; font-size: 11px; font-weight: 800; color: var(--sage);
    }
    .hub-core {
      width: 56px; height: 56px; border-radius: 16px;
      background: linear-gradient(135deg, var(--sage), var(--moss));
      color: #fff; display: grid; place-items: center; font-weight: 900; font-size: 14px;
      box-shadow: 0 12px 24px rgba(57, 96, 0, .24);
    }
    .roles-row { display: flex; justify-content: center; gap: 10px; margin-top: 16px; }
    .role-badge {
      padding: 8px 12px; border-radius: 999px; font-size: 11.5px; font-weight: 800;
      background: var(--surface); border: 1px solid var(--border);
    }
    .pin-bar {
      display: inline-flex; gap: 8px; padding: 10px 14px; border-radius: 14px;
      background: var(--surface); border: 1px solid var(--border);
      margin-bottom: 14px; font-weight: 900; letter-spacing: 3px; color: var(--sage);
    }
    .alert-mini {
      background: var(--cream); border: 1px solid var(--border);
      border-radius: 14px; padding: 10px 12px; margin-top: 14px;
      display: flex; align-items: center; gap: 10px; text-align: left;
    }
    .alert-av {
      width: 32px; height: 32px; border-radius: 50%; flex-shrink: 0;
      background: var(--danger-soft); color: var(--danger);
      display: grid; place-items: center; font-weight: 900; font-size: 13px;
    }

    footer {
      margin-top: 52px; padding: 26px 0 38px;
      border-top: 1px solid var(--border);
      display: flex; flex-wrap: wrap; justify-content: space-between; gap: 12px;
      font-size: 13px; color: var(--muted);
    }

    @media (max-width: 900px) {
      .nav-pill, .nav-actions .btn-outline { display: none; }
      .stage { height: auto; padding-bottom: 24px; flex-direction: column; align-items: center; gap: 14px; }
      .phone-frame { height: 430px; }
      .float-card { position: static; transform: none; width: 100%; max-width: 320px; }
      .dot-badge { display: none; }
      .grid-3 { grid-template-columns: 1fr; }
      .panel { padding: 24px 18px; border-radius: 24px; }
    }
  </style>
</head>
<body>
  <header>
    <div class="wrap nav">
      <a class="brand" href="/">
        <img class="brand-logo" src="/logo.png" alt="Logo QCC IMS" width="34" height="34" />
        <span>QCC IMS</span>
      </a>
      <nav class="nav-pill">
        <a class="active" href="#">Beranda</a>
        <a href="#fitur">Fitur</a>
        <a href="#alur">Alur</a>
        <a href="#keunggulan">Keunggulan</a>
      </nav>
      <div class="nav-actions">
        <a class="btn btn-outline" href="#alur">Alur 5 Tahap</a>
        <a class="btn btn-dark" href="#fitur">Jelajahi</a>
      </div>
    </div>
  </header>

  <main class="wrap">
    <!-- Hero -->
    <section class="hero">
      <span class="eyebrow">Pelacak Inventori Siklus Tertutup • Android</span>
      <h1>Kendalikan Setiap <span class="accent-grad">Batch</span><br/>Dari Bahan Baku ke Barang Jadi</h1>
      <p class="hero-sub">
        Pantau pengiriman bahan mentah, hasil konversi produksi, validasi <i>material balance</i>, hingga serah terima barang jadi dengan saling scan QR secara cepat dan akurat.
      </p>
      <div class="hero-cta">
        <a class="btn btn-dark" href="#fitur">Jelajahi Fitur</a>
        <a class="btn btn-plain" href="#alur">Lihat Alur 5 Tahap &rarr;</a>
      </div>

      <!-- Centered Smartphone Frame (Isi Asli Beranda Flutter batch_list_screen.dart) + Floating Tilted Cards -->
      <div class="stage" aria-label="Cuplikan tampilan aplikasi Flutter QCC IMS">
        <div class="stage-glow"></div>
        <div class="dot-badge b1" title="Scan QR">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#457A4C" stroke-width="2.2"><rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v7h-3M14 20h3"/></svg>
        </div>
        <div class="dot-badge b2" title="Terkunci Aman">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#FF671A" stroke-width="2.2"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/></svg>
        </div>

        <!-- Floating Left Card: Floating Pill Bottom Nav + Scan QR -->
        <div class="float-card float-left">
          <div class="fc-row">
            <div class="fc-ic" style="background:var(--sage-soft);color:var(--sage);">QR</div>
            <div>
              <div class="fc-title">Scan QR Batch <span class="fc-pill">Cepat</span></div>
              <div class="fc-sub">Saling scan atau ketik nomor batch</div>
            </div>
          </div>
          <div class="fc-mini-nav">
            <span class="on">Home</span>
            <span>Daftar</span>
            <span>Scan</span>
            <span>Profil</span>
          </div>
        </div>

        <!-- Center Smartphone Mockup: Tampilan Asli Beranda Flutter -->
        <div class="phone-frame">
          <div class="phone-screen">
            <div class="status-bar">
              <span>9:41</span>
              <div class="island"></div>
              <span>5G 100%</span>
            </div>

            <!-- Header Greeting (batch_list_screen.dart) -->
            <div class="fl-head">
              <div>
                <div class="fl-greet">Halo, Budi</div>
                <div class="fl-loc"><i>●</i> Gudang Bahan Baku Utama</div>
              </div>
              <div class="fl-head-r">
                <div class="fl-bell">
                  <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="#2D3F0E" stroke-width="2.2"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 0 1-3.46 0"/></svg>
                  <span class="fl-bell-dot"></span>
                </div>
                <div class="fl-avatar">BS</div>
              </div>
            </div>

            <!-- 3x2 Bento Menu Cepat (batch_list_screen.dart) -->
            <div class="fl-bento">
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--sage-soft);color:var(--sage);">+</div>
                <div class="fl-lbl">Kirim</div>
              </div>
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--lime-soft);color:var(--moss);">QR</div>
                <div class="fl-lbl">Scan QR</div>
              </div>
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--surface);color:var(--dark);">≡</div>
                <div class="fl-lbl">Daftar</div>
              </div>
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--sage-soft);color:var(--sage);">✓</div>
                <div class="fl-lbl">Aktif</div>
              </div>
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--amber-soft);color:var(--amber);">⏱</div>
                <div class="fl-lbl">Overdue</div>
              </div>
              <div class="fl-tile">
                <div class="fl-ic" style="background:var(--danger-soft);color:var(--danger);">!</div>
                <div class="fl-lbl">Selisih</div>
              </div>
            </div>

            <!-- Kartu Tanggal + Ringkasan Aktif -->
            <div class="fl-date-row">
              <div class="fl-date">
                <small>Kamis</small>
                <strong>24</strong>
                <small>Des</small>
              </div>
              <div class="fl-sum">
                <b>Ringkasan Hari Ini</b>
                <span>3 batch aktif berjalan</span>
                <div class="fl-sum-pills">
                  <span class="fl-sp">2 Normal</span>
                  <span class="fl-sp warn">1 Overdue</span>
                </div>
              </div>
            </div>

            <!-- Daftar Batch Terbaru -->
            <div class="fl-sec-lbl">
              Butuh Aksi
              <span>Lihat Semua &gt;</span>
            </div>
            <div class="fl-batch">
              <div class="fl-b-top">
                <span class="fl-b-no">QCC-2026-001</span>
                <span class="fl-b-st">Diterima</span>
              </div>
              <div class="fl-b-sub">RAW Ingot ADC12 → FG Housing • 200 kg</div>
              <div class="fl-b-orig">Dari: Budi Santoso • Gudang Bahan Baku</div>
            </div>
          </div>
        </div>

        <!-- Floating Right Card: Asal & Penanggung Jawab (batch_action_screen.dart) -->
        <div class="float-card float-right">
          <div class="fc-row">
            <div class="fc-ic" style="background:var(--lime-soft);color:var(--moss);">✓</div>
            <div>
              <div class="fc-title">Asal &amp; Penanggung Jawab</div>
              <div class="fc-sub">Budi (Gudang) → Agus (Line A)</div>
            </div>
          </div>
          <div class="fc-meta-bar">
            <span>Yield OK <b>94.4%</b></span>
            <span><b>Audit Aktif</b></span>
          </div>
        </div>
      </div>
    </section>

    <!-- Panel 1: 3-Column Feature Showcase -->
    <section id="fitur" class="panel">
      <div class="panel-head">
        <h2>Semua yang Anda butuhkan</h2>
        <p>Transparan, cepat, dan terkunci dari hulu ke hilir</p>
      </div>
      <div class="grid-3">
        <div class="bento-card">
          <div>
            <h3>Audit Trail Permanen</h3>
            <p>Setiap serah terima, selisih, dan persetujuan tercatat permanen lengkap dengan waktu, pelaku, dan foto bukti.</p>
          </div>
          <div class="vis-box">
            <div class="shield">
              <div class="shield-in">✓</div>
            </div>
          </div>
        </div>

        <div class="bento-card">
          <div class="loc-pill">
            <div class="loc-dot">●</div>
            <div>
              <div class="fc-title">Dari: Gudang Utama</div>
              <div class="fc-sub">Ke: Line Produksi A • 200 kg</div>
            </div>
          </div>
          <div>
            <h3>Asal &amp; Tujuan Jelas</h3>
            <p>Ketahui siapa peminta, pengirim, dan penerima beserta lokasinya langsung di setiap kartu batch.</p>
          </div>
        </div>

        <div class="bento-card">
          <div>
            <h3>Material Balance Otomatis</h3>
            <p>Hitung pemakaian bahan mentah terhadap hasil OK, NG, dan sisa secara instan sesuai batas toleransi.</p>
          </div>
          <div class="vis-box">
            <div class="gauge">
              <div class="gauge-needle"></div>
              <span class="gauge-label">Toleransi ≤ 2.0%</span>
            </div>
          </div>
        </div>
      </div>
    </section>

    <!-- Middle Pill Strip Section: 5-Stage Closed Loop -->
    <section id="alur" class="strip-sec">
      <div class="chip-rows">
        <div class="chip-row">
          <span class="chip"><i style="background:var(--lime)"></i>Request Bahan</span>
          <span class="chip"><i style="background:var(--sage)"></i>Dikirim</span>
          <span class="chip"><i style="background:var(--moss)"></i>Diterima</span>
          <span class="chip"><i style="background:var(--amber)"></i>Konversi Produksi</span>
          <span class="chip"><i style="background:var(--dark)"></i>Kirim Balik</span>
        </div>
        <div class="chip-row">
          <span class="chip"><i style="background:var(--sage)"></i>Selesai (CLOSED)</span>
          <span class="chip"><i style="background:var(--danger)"></i>Flag Selisih</span>
          <span class="chip"><i style="background:var(--amber)"></i>Approval Leader</span>
          <span class="chip"><i style="background:var(--moss)"></i>Label QR 50×50 mm</span>
          <span class="chip"><i style="background:var(--lime)"></i>Draf Offline</span>
        </div>
      </div>

      <span class="eyebrow">Siklus Tertutup</span>
      <h2>5 Tahap Terintegrasi dalam Satu Alur</h2>
      <p>Mulai dari permintaan bahan, saling scan penerimaan, input konversi, kirim balik barang jadi, hingga penutupan batch terkunci.</p>
      <a class="btn btn-dark" href="#keunggulan">Lihat Keunggulan Utama</a>
    </section>

    <!-- Panel 2: 3x2 Why Choose QCC IMS -->
    <section id="keunggulan" class="panel">
      <div class="panel-head">
        <div>
          <h2>Mengapa Memilih QCC IMS?</h2>
          <p style="margin-top:6px;max-width:620px;">Dirancang khusus untuk kecepatan kerja lapangan dengan kontrol selisih ketat dan tampilan ringan tanpa menu yang membingungkan.</p>
        </div>
      </div>

      <div class="grid-3">
        <div class="bento-card why-card">
          <div class="hub-vis">
            <span class="hub-node">QR</span>
            <span class="hub-core">IMS</span>
            <span class="hub-node">✓</span>
          </div>
          <div>
            <h3>Saling Scan QR Handshake</h3>
            <p>Pengirim dan penerima cukup memindai QR di layar atau label 50×50 mm untuk serah terima instan tanpa input berulang.</p>
          </div>
        </div>

        <div class="bento-card why-card">
          <div>
            <h3>Flag Selisih Wajib Foto</h3>
            <p>Anomali kuantitas mewajibkan alasan dan foto bukti terkompresi di penyimpanan privat serta menahan penutupan sampai disetujui Leader.</p>
          </div>
          <div class="vis-box" style="min-height:70px;">
            <span class="chip" style="background:var(--danger-soft);border-color:transparent;color:var(--danger);">● Bukti Foto Terverifikasi</span>
          </div>
        </div>

        <div class="bento-card why-card">
          <div class="hub-vis">
            <span class="hub-node">Bln</span>
            <span class="hub-core" style="background:linear-gradient(135deg,var(--amber),#FF8E3C);border-radius:50%;">4D</span>
            <span class="hub-node">Item</span>
          </div>
          <div>
            <h3>Tracking 4 Dimensi Cepat</h3>
            <p>Telusuri seluruh riwayat batch berdasarkan nama barang/pelaku, bulan, jenis item, dan tahapan proses di satu layar Daftar.</p>
          </div>
        </div>

        <div class="bento-card why-card">
          <div>
            <h3>Tiga Peran Terpisah Tegas</h3>
            <p>Hak akses Pengirim, Penerima, dan Leader dipisahkan otomatis di level server agar setiap aksi sesuai tanggung jawab.</p>
          </div>
          <div class="roles-row">
            <span class="role-badge">Pengirim</span>
            <span class="role-badge">Penerima</span>
            <span class="role-badge">Leader</span>
          </div>
        </div>

        <div class="bento-card why-card">
          <div style="text-align:center;">
            <div class="pin-bar">● ● ● ●</div>
          </div>
          <div>
            <h3>Keamanan Berlapis &amp; RLS</h3>
            <p>Tanpa kunci rahasia di aplikasi Android, sesi terenkripsi di perangkat, serta proteksi Row Level Security penuh pada basis data.</p>
          </div>
        </div>

        <div class="bento-card why-card">
          <div>
            <h3>Peringatan Overdue &amp; Ekspor</h3>
            <p>Pantau batch melewati SLA secara langsung dari dasbor Leader lengkap dengan ekspor laporan XLSX dan PDF.</p>
          </div>
          <div class="alert-mini">
            <div class="alert-av">!</div>
            <div>
              <div class="fc-title">Alert Overdue Aktif</div>
              <div class="fc-sub">Pantau &amp; tindak lanjuti langsung</div>
            </div>
          </div>
        </div>
      </div>
    </section>
  </main>

  <footer class="wrap">
    <span><b>QCC IMS</b> — Closed-Loop Inventory Management System</span>
    <span>Aplikasi Pelacakan Inventori Siklus Tertutup</span>
  </footer>
</body>
</html>`;

landingRoutes.get('/', (c) => {
  c.header('Cache-Control', 'public, max-age=300, stale-while-revalidate=600');
  return c.html(LANDING_HTML, 200);
});

landingRoutes.get('/logo.png', () => {
  return new Response(LOGO_BYTES, {
    status: 200,
    headers: {
      'Content-Type': 'image/png',
      'Cache-Control': 'public, max-age=86400, immutable',
    },
  });
});

landingRoutes.get('/favicon.ico', () => {
  return new Response(LOGO_BYTES, {
    status: 200,
    headers: {
      'Content-Type': 'image/png',
      'Cache-Control': 'public, max-age=86400, immutable',
    },
  });
});
