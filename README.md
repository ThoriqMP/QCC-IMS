# QCC-IMS

**Sistem Inventori Siklus Tertutup QCC (*Closed-Loop Raw-to-FG Tracker*)** — **PT Progress Diecast**

## Arsitektur & Stack
- **Client (`mobile/`):** Flutter Android (`.apk` distribusi internal / sideload)
- **Backend API (`api/`):** Vercel Serverless API-Only menggunakan Hono (TypeScript) + Zod
- **Database & Storage (`database/`):** Supabase PostgreSQL 15+ (Transaction Pooler, RLS terkunci) + Storage bucket privat `bukti-selisih`

## Dokumentasi Utama (`docs/`)
- [PRD v1.1](docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md)
- [Spesifikasi API](docs/API_SPEC.md)
- [Aturan Bisnis & Material Balance](docs/BUSINESS_RULES.md)
- [Spesifikasi UI Flutter](docs/UI_SPEC.md)
- [Panduan Setup & Deploy](docs/SETUP_DEPLOY.md)
- [Rencana Pengujian & UAT](docs/TEST_PLAN.md)
- [Milestone Pengerjaan](docs/TASKS.md)
- [Changelog 23 Desember 2026](docs/CHANGELOG_2026-12-23.md)
