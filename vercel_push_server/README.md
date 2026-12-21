# Ennvo Vercel Push Server (Free, Card-less FCM HTTP v1 Relay)

Zero Firebase Blaze card needed! Deploy this folder to Vercel free tier to deliver instant closed-app WhatsApp-style Android push notifications (messages with Quick Reply, calls with Accept/Decline, likes, comments & Song Lab alerts).

## 3-Step Deploy on Vercel
1. Go to **Firebase Console → Project Settings → Service accounts → Generate new private key** and copy the JSON contents.
2. Push or import this `vercel_push_server` folder into a **Vercel** project (root directory: `vercel_push_server`).
3. In Vercel **Project Settings → Environment Variables**, add:
   - `FIREBASE_SERVICE_ACCOUNT` = *(paste the full JSON from Step 1)*
   - `ENNVO_PUSH_SECRET` = *(optional random string for server-to-server calls)*
   - `ALLOWED_ORIGIN` = *(optional, e.g. your web app domain if calling from browser)*

Your endpoint will be live at:
`https://<your-vercel-project>.vercel.app/api/push`

## Wire It Into Ennvo Android APK
Build with `--dart-define=VERCEL_PUSH_URL=https://<your-vercel-project>.vercel.app/api/push` (or share your deployed URL and we'll wire it directly into the release build workflow!).

## Request Format (`POST /api/push`)
- Header: `Authorization: Bearer <Firebase ID Token>` (or `X-Ennvo-Push-Secret: <secret>`)
- JSON body:
  ```json
  {
    "recipientUid": "TARGET_USER_UID",
    "type": "message",
    "title": "Erfan",
    "body": "Hey!",
    "convId": "CONVERSATION_ID"
  }
  ```
  Supported `type` values: `message`, `call`, `activity`, `song`.
