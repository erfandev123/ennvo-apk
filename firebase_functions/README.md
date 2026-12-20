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
