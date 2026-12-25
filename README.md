# DropLink

> Fast, private, cross-platform peer-to-peer file sharing for **Web** and **Android** — powered by **WebRTC**, **Socket.IO**, **Dual-DB Failover (Supabase PostgreSQL + MongoDB)**, **DropLink AI (Gemini)**, and a **Live Admin Control Portal**.

[![Live Web App](https://img.shields.io/badge/Web-droplink--indol.vercel.app-2563EB?style=for-the-badge)](https://droplink-indol.vercel.app)
[![Backend API](https://img.shields.io/badge/API-Render%20Node.js-0F172A?style=for-the-badge)](https://droplink-backend-dzt2.onrender.com/health)
[![Platform](https://img.shields.io/badge/Platform-Next.js%20%7C%20Flutter%20%7C%20Express-10B981?style=for-the-badge)](#architecture)

---

## ✨ Key Capabilities

### 1. Direct P2P Send & Receive
- **WebRTC DataChannels**: Files stream directly device-to-device (Phone ↔ PC ↔ Phone) without storing payloads on a central file server.
- **Instant Pairing**: Generates a 9-character **Share ID**, scannable **QR Code**, and universal web/app link (`https://droplink-indol.vercel.app/receive?code=...`).
- **Auto-Verify & Receiver Limits**: Configurable maximum receivers and instant auto-verification or 4-digit PIN security.
- **Google Drive Cloud Fallback**: Seamless encrypted cloud upload fallback when strict corporate NATs block peer links.

### 2. Bulk Transfer Mode (Classroom & Group Collection)
- **One Host, Many Participants**: A host opens a session with a 9-digit Bulk Code (`https://droplink-indol.vercel.app/bulk?code=...`), and participants connect from browser or Android without accounts.
- **Live Presence & Deduplication**: Tracks active connected participants by socket, prunes stale peers automatically, and prevents duplicate submissions.
- **Organized Downloads**: Web hosts download all collected files as a structured ZIP; Android hosts auto-save into `Downloads/DropLink/Bulk/<code-date>/<participant>/`.

### 3. Android Mobile App (`mobile_app`)
- **Native File Browser & Share Sheet**: Pick Documents, Images (grid view), Videos, Music, Installed Apps (with real app icons), or Installer Packages (`.apk`, `.msi`, `.exe`), or share directly into DropLink from Android Gallery / File Manager.
- **Android App Links**: Captures `https://droplink-indol.vercel.app/receive?code=...` and `/bulk?code=...` links directly into the app when installed, with browser fallback otherwise.
- **Instant Device Storage + File Opener**: Received files export directly into `Downloads/DropLink` via Android `MediaStore` + immediate `MediaScannerConnection` indexing and open cleanly via `FileProvider`.

### 4. DropLink AI Assistant & Admin Portal (`/admin`)
- **DropLink AI (`POST /api/v1/ai/chat`)**: Google Gemini assistant integrated into both the Web and Android apps for instant transfer troubleshooting and onboarding help.
- **Admin Control Portal (`/admin` & `/admin/login`)**:
  - **Authentication**: Email + Password, Email OTP (Gmail SMTP), Authenticator App (RFC 6238 TOTP), and Forgot Password OTP recovery, secured with JWT.
  - **Dashboard Controls**: Toggle DropLink AI globally across Web & Android, view AI request telemetry, and enable Global or Per-Module **Maintenance Mode** (`Send`, `Receive`, `Bulk`) in real time via Socket.IO.
  - **Role-Based Team Management**: `MAIN_ADMIN` can invite secondary admins (`ADMIN`, `MANAGER`, `VIEWER`) via Gmail SMTP links (`/admin/accept-invite`), ban/unban, or remove accounts; secondary admins can step down with self-deletion; all actions write to `admin_audit_logs`.

### 5. Dual-Database High Availability (`Supabase + MongoDB`)
- Primary relational storage runs on **Supabase PostgreSQL** via **Prisma ORM**.
- Automatic dual-write & failover layer (`src/config/dualDb.ts`) mirrors collections (`senders`, `transfers`, `bulk_sessions`, `bulk_participants`, `admin_users`, `admin_invites`, `admin_otps`, `admin_audit_logs`, `system_settings`) in **MongoDB Atlas** via **Mongoose** so DropLink continues operating seamlessly even if Supabase pauses.

---

## 🏗️ Architecture

```text
┌────────────────────────────┐        HTTPS / Socket.IO        ┌─────────────────────────────────┐
│   Web App (Next.js 16)     │ ◄──────────────────────────────► │   Backend API (Render / Node)   │
│   droplink-indol.vercel.app│                                  │   Express 5 + Socket.IO + TS    │
└─────────────┬──────────────┘                                  └───────┬─────────────────┬───────┘
              │                                                         │                 │
              │ WebRTC DataChannel (STUN + Cloudflare/Metered TURN)     │ Dual-DB         │ Gemini AI /
              ▼                                                         ▼ Sync            ▼ Gmail SMTP
┌────────────────────────────┐                             ┌────────────────────┐  ┌────────────────┐
│ Android App (Flutter +     │                             │ Supabase (Prisma)  │  │ Google Gemini  │
│ Native Kotlin MediaStore)  │                             │ + MongoDB Atlas    │  │ + SMTP Relay   │
└────────────────────────────┘                             └────────────────────┘  └────────────────┘
```

---

## 📂 Repository Structure

```text
Project-DropLink/
├── backend/                  # Express 5 + Socket.IO + Prisma + Mongoose API server
│   ├── prisma/               # PostgreSQL schema & migrations
│   └── src/
│       ├── config/           # Env validation, CORS, Dual-DB failover, Prisma & Mongo connectors
│       ├── middleware/       # Auth, maintenance guard, rate limiting, helmet security
│       ├── models/           # Mongoose models mirroring Supabase tables
│       └── modules/          # transfer, bulk, upload, download, webrtc, ai, admin, system, cleanup
├── frontend/                 # Next.js 16 (App Router, Tailwind CSS v4, PWA)
│   ├── public/               # Logos, favicons, Digital Asset Links (.well-known)
│   └── src/
│       ├── app/              # /, /send, /receive, /bulk, /about, /privacy, /admin/*
│       ├── components/       # Navbar, Hero, Send/Receive/Bulk cards, AiChatbot, MaintenanceNotice
│       └── hooks/            # useSystemStatus, usePWA
├── mobile_app/               # Flutter Android client + Kotlin MethodChannel bridge
│   ├── android/              # MainActivity.kt (MediaStore, FileProvider, App Links, Icons)
│   └── lib/                  # Screens, WebRTC/Socket/LocalStorage services, widgets
├── coturn/                   # Self-hosted TURN server configuration scripts
└── docs/                     # Supplemental architecture documentation
```

---

## ⚙️ Local Development Setup

### 1. Backend (`backend/`)
```bash
cd backend
cp .env.example .env
# Configure MONGODB_URI, DATABASE_URL, DIRECT_URL, JWT_SECRET,
# GOOGLE_GENERATIVE_AI, Cloudflare/Metered TURN keys, and Gmail SMTP keys
npm install
npx prisma generate
npx prisma db push
npm run dev
```

Run backend verification:
```bash
npm run lint
npm test
npm run build
```

### 2. Frontend (`frontend/`)
```bash
cd frontend
npm install
# Optional: set NEXT_PUBLIC_API_URL in .env.local for local backend testing
npm run dev
```

Run frontend verification:
```bash
npm run lint
npm run build
```

### 3. Mobile App (`mobile_app/`)
```bash
cd mobile_app
flutter pub get
flutter analyze
flutter test
flutter run
```

---

## 🔒 Environment Variables (Production Checklist)

Ensure the following keys are configured on your Render backend service:
- **Databases**: `DATABASE_URL`, `DIRECT_URL`, `MONGODB_URI`
- **Security & Admin**: `JWT_SECRET`, `MAIN_ADMIN_EMAIL`, `MAIN_ADMIN_TEMP_PASSWORD`
- **Gmail SMTP (OTP & Admin Invites)**: `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS` (Google App Password), `SMTP_FROM`
- **WebRTC TURN**: `TURN_PROVIDER`, `CLOUDFLARE_TURN_KEY_ID`, `CLOUDFLARE_TURN_API_TOKEN`
- **AI**: `GOOGLE_GENERATIVE_AI`, `GOOGLE_GENERATIVE_AI_MODEL`
- **Cloud Fallback**: `STORAGE_PROVIDER`, `GOOGLE_DRIVE_CLIENT_ID`, `GOOGLE_DRIVE_CLIENT_SECRET`, `GOOGLE_DRIVE_REFRESH_TOKEN`, `GOOGLE_DRIVE_FOLDER_ID`

---

## 👨‍💻 Developer

**Om Deshmukh** (`@omdeshmukh00`) — Creator & Full-Stack Developer

- **GitHub**: [github.com/omdeshmukh00](https://github.com/omdeshmukh00)
- **Instagram**: [instagram.com/omdeshmukh00](http://instagram.com/omdeshmukh00)
- **LinkedIn**: [linkedin.com/in/omdeshmukh00](https://www.linkedin.com/in/omdeshmukh00/)

---

## 📄 License

Developed as a personal/academic full-stack project by **Om Deshmukh**. All rights reserved.
