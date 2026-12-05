# WebRTC Send & Receive Integration Implementation Plan

## 1. Audit of Existing Web Send/Receive Flow

Based on complete inspection of the working web client (`frontend/src`) and backend (`backend/src`), here is the exact audit and contract that the Flutter native Android app must reproduce:

### Key Files & Functions
- **Backend Signaling & Rooms**:
  - [`backend/src/services/socket.service.ts`](file:///d:/Codes/Project-DropLink/backend/src/services/socket.service.ts): Handles Socket.IO namespace `/socket`, rooms `transfer:<cleanShareId>`, `verify-share-id`, WebRTC signaling relays (`webrtc-offer`, `webrtc-answer`, `webrtc-ice-candidate`, `pairing-required`, `pairing-verified`, `webrtc-connection-state`).
  - [`backend/src/modules/transfer/controllers/transfer.controller.ts`](file:///d:/Codes/Project-DropLink/backend/src/modules/transfer/controllers/transfer.controller.ts): `initiateP2P` (POST `/api/v1/transfers/initiate-p2p`), `verifyShareId` (GET `/api/v1/transfers/verify/:shareId`).
  - [`backend/src/modules/webrtc/webrtc.controller.ts`](file:///d:/Codes/Project-DropLink/backend/src/modules/webrtc/webrtc.controller.ts): `getIceConfig` (GET `/api/v1/webrtc/config`).
- **Web Frontend Send**:
  - [`frontend/src/app/send/page.tsx`](file:///d:/Codes/Project-DropLink/frontend/src/app/send/page.tsx): `handleGenerateShare` (calls `POST /transfers/initiate-p2p`), connects to `/socket`, emits `join-transfer-room`, listens for `pairing-required`, auto-verifies, listens for `webrtc-offer`, sets remote desc, creates answer, emits `webrtc-answer`, listens for `ondatachannel`, streams file.
  - [`frontend/src/utils/webrtc.ts`](file:///d:/Codes/Project-DropLink/frontend/src/utils/webrtc.ts): `WebRTCPeerManager`, `sendFile` (header JSON -> 16KB binary chunks -> EOF JSON).
- **Web Frontend Receive**:
  - [`frontend/src/app/receive/page.tsx`](file:///d:/Codes/Project-DropLink/frontend/src/app/receive/page.tsx): Normalizes code/URL, verifies via `/transfers/verify/:shareId` and `verify-share-id` socket ack, emits `join-transfer-room`, emits `pairing-required`, creates DataChannel `'fileTransfer'`, creates offer, emits `webrtc-offer`, receives chunks, reassembles file on EOF.

### Exact API Routes
1. **ICE Servers & Cloudflare TURN**:
   - `GET https://droplink-backend-dzt2.onrender.com/api/v1/webrtc/config`
   - Returns:
     ```json
     {
       "success": true,
       "data": {
         "iceServers": [
           { "urls": ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302", ...] },
           { "urls": ["stun:stun.cloudflare.com:3478"] },
           {
             "urls": ["turn:turn.cloudflare.com:3478?transport=udp", "turn:turn.cloudflare.com:3478?transport=tcp", ...],
             "username": "<temp_username>",
             "credential": "<temp_credential>"
           }
         ],
         "isTurnOnlyMode": false
       }
     }
     ```
2. **Session Creation / Share ID Generation**:
   - `POST https://droplink-backend-dzt2.onrender.com/api/v1/transfers/initiate-p2p`
   - Body:
     ```json
     {
       "originalName": "sample.pdf",
       "size": 123456,
       "mimeType": "application/pdf",
       "senderName": "Android Device",
       "receiverLimitEnabled": true,
       "receiverLimit": 1,
       "maxDownloads": 1,
       "autoVerify": true,
       "transferType": "single"
     }
     ```
   - Returns:
     ```json
     {
       "success": true,
       "data": {
         "token": "...",
         "shareId": "U43-X2Q-LGV",
         "shareUrl": "https://droplink-indol.vercel.app/t/...",
         ...
       }
     }
     ```
   - Clean Share ID: Stripped alphanumeric: `U43X2QLGV`. Room Key: `transfer:U43X2QLGV`.

3. **HTTP Verify Share ID**:
   - `GET https://droplink-backend-dzt2.onrender.com/api/v1/transfers/verify/:shareId`
   - Returns `{ "success": true, "data": { "valid": true, "mode": "p2p" } }` when sender socket is in room.

### Exact Socket.IO Configuration & Events
- **Socket URL**: `https://droplink-backend-dzt2.onrender.com/socket` (Namespace: `/socket`, Transports: `['websocket', 'polling']`).
- **Events**:
  - `join-transfer-room`: `{ "roomKey": "transfer:<cleanShareId>" }`
  - `leave-transfer-room`: `{ "roomKey": "transfer:<cleanShareId>" }`
  - `verify-share-id`: `{ "shareId": "<cleanShareId>" }` with ack callback `({ valid, mode, message }) => void`
  - `pairing-required`: Receiver sends `{ "roomKey": "...", "verificationCode": "1234", "receiverName": "..." }`. Relayed to Sender as `{ "senderSocketId": "...", "verificationCode": "1234", "receiverName": "..." }`.
  - `pairing-verified`: Sender sends `{ "roomKey": "...", "targetSocketId": "<receiverSocketId>" }`. Relayed to Receiver as `{ "senderSocketId": "..." }`.
  - `webrtc-offer`: Receiver sends `{ "roomKey": "...", "targetSocketId": "<senderSocketId>", "offer": { "type": "offer", "sdp": "..." }, "receiverName": "..." }`. Relayed to Sender as `{ "senderSocketId": "...", "offer": { ... }, "receiverName": "..." }`.
  - `webrtc-answer`: Sender sends `{ "roomKey": "...", "targetSocketId": "<receiverSocketId>", "answer": { "type": "answer", "sdp": "..." } }`. Relayed to Receiver as `{ "senderSocketId": "...", "answer": { ... } }`.
  - `webrtc-ice-candidate`: `{ "roomKey": "...", "targetSocketId": "...", "candidate": { "candidate": "...", "sdpMid": "...", "sdpMLineIndex": 0 } }`.

### Exact WebRTC DataChannel Protocol
- **Channel Label**: `'fileTransfer'`
- **Message 1 (Header JSON string)**:
  `{"type": "header", "fileId": "file_0_17270...", "fileName": "photo.jpg", "mimeType": "image/jpeg", "size": 123456}`
- **Messages 2..N (Binary ArrayBuffer / Uint8List)**:
  - Chunk size: `16384` bytes (16 KB)
- **Message N+1 (EOF JSON string)**:
  `{"type": "eof", "fileId": "file_0_17270..."}`

---

## 2. User Review Required

> [!IMPORTANT]
> **Android App Link Verification (`assetlinks.json`)**:
> Android requires the web domain `https://droplink-indol.vercel.app/.well-known/assetlinks.json` to verify the Android App Link for package `com.example.mobile_app`.
> While the native Android intent-filter and Flutter deep link handling will be fully implemented and handle URL opening, official Android App Links domain verification requires publishing `assetlinks.json` on the Vercel web domain. We will document the exact `assetlinks.json` required.

---

## 3. Proposed Changes

### Core Services & Dependencies
- Add `qr_flutter: ^4.1.0` and `app_links: ^6.3.2` to `mobile_app/pubspec.yaml`.
- Update `mobile_app/lib/core/config/api_config.dart` to add `initiateP2pEndpoint = '/api/v1/transfers/initiate-p2p'`.
- Enhance `mobile_app/lib/core/network/api_service.dart` with `initiateP2PTransfer(...)` to invoke the real backend session creation and obtain backend-generated Share ID.
- Enhance `mobile_app/lib/services/webrtc_service.dart` to manage full DataChannel streaming (send file chunks with header/chunk/eof protocol, calculate speed & ETA, receive chunks and write to disk, backpressure handling).
- Enhance `mobile_app/lib/core/network/socket_service.dart` with pairing verification events, typed callbacks, and lifecycle listeners matching the web app.

### Send Screen & Send Session Screen
- **Send Screen (`mobile_app/lib/screens/send/send_screen.dart`)**:
  - Implements image 1 style:
    - Top branding with DropLink logo + back chevron below logo
    - Sender device banner with edit dialog
    - File selection drop area (supports up to 2GB)
    - File category pills (Documents, Images, Videos, Music, Apps)
    - Selected files list with thumbnail/icon, name, size, delete button, and "Clear All"
    - Max Receivers stepper ([- 1 +])
    - Auto-Verify toggle switch
    - "Create Transfer Session" button calling backend `initiateP2PTransfer`
  - When session is created, transitions to the **Send Session Screen**.
- **Send Session Screen (`mobile_app/lib/screens/send/send_session_screen.dart`)** [NEW]:
  - Implements image 2 style:
    - Top header: "Send Session" & description
    - WebRTC Direct Transfer Status banner (blue wifi icon with live real state)
    - Shared Files card with "[Ready to Stream]" badge, file info, trash button
    - Max Receivers Limit ("1 User(s)") & Auto-Verify ("ON (Automatic)")
    - 9-Digit Share ID box (e.g., `XWG  H88  A4G`) with copy icon
    - Direct Share Link box (`https://droplink-indol.vercel.app/receive?code=<SHARE_ID>`) with [Copy] button
    - Real QR Code generated using `qr_flutter` encoding `https://droplink-indol.vercel.app/receive?code=<SHARE_ID>`
    - "+ Send Another File" button (returns to Send Files)
    - Back chevron: gracefully returns to Send Files with cleanup

### Receive Screen & Receive Progress Screen
- **Receive Screen (`mobile_app/lib/screens/receive/receive_screen.dart`)**:
  - Implements image 3 style:
    - Top branding + back chevron
    - Receiver device banner with edit dialog
    - Share ID or transfer link text input:
      - Normalizes both plain Share ID (`XWGH88A4G` / `XWG-H88-A4G`) and URL (`https://droplink-indol.vercel.app/receive?code=XWGH88A4G`)
      - Clear (X) button
    - "Connect to Transfer" button (with download icon and arrow)
    - "Need a Share ID?" helper card
  - When connection is established, transitions to **Connected / Transfer Progress View**.
- **Connected / Transfer Progress View (`mobile_app/lib/screens/receive/receive_transfer_view.dart` or integrated in `receive_screen.dart`)**:
  - Implements image 4 style:
    - Green wifi icon
    - "Connected!" & "Waiting for files from the sender..."
    - Transfer Progress Card:
      - File icon, filename ("Practical 10.docx.pdf")
      - "Receiving via WebRTC P2P...", percentage ("8%")
      - Smooth progress bar
      - Transferred / Total (e.g., "16 KB / 202.4 KB"), Speed (e.g., "483 B/s"), ETA ("ETA: 6m 36s")
      - "Cancel Transfer" button (red square icon)
    - "+ Receive Another File" button
    - Automatically saves file bytes to `LocalStorageService.saveReceivedFile`, updates local history, and displays completed state!

### Android App Link & Deep Link
- Update `mobile_app/android/app/src/main/AndroidManifest.xml` with intent-filter for `https://droplink-indol.vercel.app/receive`.
- Add deep-link listener service in Flutter (`mobile_app/lib/services/deep_link_service.dart`) to extract `code` query parameter and navigate to Receive Screen with prefilled code.

---

## 4. Verification Plan

### Automated Tests
1. **Unit tests (`mobile_app/test/webrtc_protocol_test.dart`)**:
   - Share ID normalization (`XWG-H88-A4G` -> `XWGH88A4G`, `https://.../receive?code=XWGH88A4G` -> `XWGH88A4G`).
   - Web receive URL generation (`https://droplink-indol.vercel.app/receive?code=XWGH88A4G`).
   - QR code payload string matching exact web URL.
   - ICE server config parsing from backend JSON.
   - Speed, ETA, and progress calculation helpers.
   - Local history model and persistence.
2. **Flutter static analysis & tests**:
   - `flutter analyze`
   - `flutter test`

### Manual Verification
1. **Send Session creation**: Select file in Android app, tap "Create Transfer Session", confirm real 9-digit Share ID is generated from backend, QR code renders, and direct link matches `https://droplink-indol.vercel.app/receive?code=<SHARE_ID>`.
2. **Web Sender -> Android Receiver**:
   - Start transfer on web: `https://droplink-indol.vercel.app/send`
   - Enter Share ID into Android app -> Connect to Transfer.
   - Confirm WebRTC connection established, file transferred chunk-by-chunk, saved locally in `DropLink/Sender-Receiver/`, and appears in Saved history tab!
3. **Android Sender -> Web Receiver**:
   - Create session on Android app.
   - Open link on web browser (`/receive?code=...`).
   - Transfer file, confirm web client downloads it!
4. **Android Sender -> Android Receiver**:
   - Transfer file between two instances or test device / emulator.
5. **Deep Link / QR test**:
   - Trigger `am start -a android.intent.action.VIEW -d "https://droplink-indol.vercel.app/receive?code=TEST12345" com.example.mobile_app`
   - Confirm app opens directly to Receive Screen with `TEST12345` pre-filled.
