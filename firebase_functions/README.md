# Ennvo Firebase Cloud Functions (Pure Firebase FCM Push)

Zero external Vercel push endpoints and zero sticky background Android services.
All real-time pushes trigger directly inside Firebase (`ennvo-6c01c`) whenever a new document is created in:
- `conversations/{conversationId}/messages/{messageId}`
- `calls/{callId}`
- `notifications/{userId}/items/{itemId}`

## Deploy Once from Local Machine / CI
```bash
cd firebase_functions
npm install
npx firebase-tools login
npx firebase-tools use ennvo-6c01c
npx firebase-tools deploy --only functions
```

## One-Click Deploy via GitHub Actions (No Local CLI Needed)
1. Enable Firebase **Blaze** plan on project `ennvo-6c01c` (free tier includes 2M Cloud Function invocations/month).
2. In Firebase Console → **Project Settings → Service accounts → Generate new private key**, download the JSON key.
3. In GitHub repo → **Settings → Secrets and variables → Actions**, create a secret named `FIREBASE_SERVICE_ACCOUNT` and paste that JSON.
4. Go to **Actions → Deploy Firebase Cloud Functions → Run workflow**.

