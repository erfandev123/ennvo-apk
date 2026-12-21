'use strict';

const admin = require('firebase-admin');
const crypto = require('crypto');

const MAX_TITLE_LEN = 120;
const MAX_BODY_LEN = 260;
const MAX_TOKENS = 20;
const ALLOWED_TYPES = new Set(['message', 'call', 'activity', 'song']);

function initFirebaseAdmin() {
  if (admin.apps.length > 0) return admin.app();
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw || !raw.trim()) {
    throw new Error('Missing FIREBASE_SERVICE_ACCOUNT environment variable');
  }
  const parsed = JSON.parse(raw);
  if (parsed.private_key && typeof parsed.private_key === 'string') {
    parsed.private_key = parsed.private_key.replace(/\\n/g, '\n');
  }
  return admin.initializeApp({
    credential: admin.credential.cert(parsed),
  });
}

function timingSafeEqualStr(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const bufA = Buffer.from(a);
  const bufB = Buffer.from(b);
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function cleanString(value, maxLen) {
  if (typeof value !== 'string') return '';
  return value.trim().slice(0, maxLen);
}

function safeHttpsUrl(value) {
  const s = cleanString(value, 600);
  if (!s) return '';
  try {
    const u = new URL(s);
    if (u.protocol === 'https:' || u.protocol === 'http:') return u.toString();
  } catch (_) {}
  return '';
}

function setCorsHeaders(req, res) {
  const allowedOrigin = (process.env.ALLOWED_ORIGIN || '').trim();
  const reqOrigin = typeof req.headers.origin === 'string' ? req.headers.origin : '';
  if (allowedOrigin && reqOrigin && reqOrigin === allowedOrigin) {
    res.setHeader('Access-Control-Allow-Origin', allowedOrigin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Ennvo-Push-Secret');
}

async function authorizeRequest(req) {
  const secret = (process.env.ENNVO_PUSH_SECRET || '').trim();
  const suppliedSecret = typeof req.headers['x-ennvo-push-secret'] === 'string'
    ? req.headers['x-ennvo-push-secret'].trim()
    : '';
  if (secret && suppliedSecret && timingSafeEqualStr(secret, suppliedSecret)) {
    return { ok: true, mode: 'secret', uid: null };
  }

  const authHeader = typeof req.headers.authorization === 'string'
    ? req.headers.authorization.trim()
    : '';
  if (authHeader.toLowerCase().startsWith('bearer ')) {
    const idToken = authHeader.slice(7).trim();
    if (idToken) {
      const decoded = await admin.auth().verifyIdToken(idToken);
      if (decoded && decoded.uid) {
        return { ok: true, mode: 'firebase_id_token', uid: decoded.uid };
      }
    }
  }
  return { ok: false, mode: 'unauthorized', uid: null };
}

function parseJsonBody(req) {
  if (!req.body) return {};
  if (typeof req.body === 'object') return req.body;
  try {
    return JSON.parse(req.body);
  } catch (_) {
    return null;
  }
}

async function loadRecipientTokens(db, recipientUid) {
  const snap = await db.collection('users').doc(recipientUid).get();
  if (!snap.exists) return [];
  const data = snap.data() || {};
  const set = new Set();
  if (typeof data.fcmToken === 'string' && data.fcmToken.trim()) {
    set.add(data.fcmToken.trim());
  }
  if (Array.isArray(data.fcmTokens)) {
    for (const t of data.fcmTokens) {
      if (typeof t === 'string' && t.trim()) set.add(t.trim());
    }
  }
  return Array.from(set).slice(0, MAX_TOKENS);
}

module.exports = async function handler(req, res) {
  setCorsHeaders(req, res);

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    initFirebaseAdmin();
  } catch (err) {
    console.error('[Ennvo Push] Init error:', err.message);
    return res.status(500).json({ error: 'Push server is not configured yet' });
  }

  let auth;
  try {
    auth = await authorizeRequest(req);
  } catch (_) {
    return res.status(401).json({ error: 'Invalid authentication token' });
  }
  if (!auth.ok) {
    return res.status(401).json({ error: 'Authentication required' });
  }

  const body = parseJsonBody(req);
  if (body === null) {
    return res.status(400).json({ error: 'Invalid JSON body' });
  }

  const recipientUid = cleanString(body.recipientUid, 128);
  const type = cleanString(body.type, 24).toLowerCase();
  if (!recipientUid || !/^[A-Za-z0-9_-]{3,128}$/.test(recipientUid)) {
    return res.status(400).json({ error: 'Invalid recipientUid' });
  }
  if (!ALLOWED_TYPES.has(type)) {
    return res.status(400).json({ error: 'Invalid notification type' });
  }
  if (auth.uid && auth.uid === recipientUid && body.allowSelf !== true) {
    return res.status(200).json({ ok: true, skipped: 'self' });
  }

  const db = admin.firestore();
  const tokens = await loadRecipientTokens(db, recipientUid);
  if (tokens.length === 0) {
    return res.status(200).json({ ok: true, sent: 0, reason: 'no_tokens' });
  }

  const title = cleanString(body.title, MAX_TITLE_LEN) || 'Ennvo';
  const messageBody = cleanString(body.body, MAX_BODY_LEN) || (type === 'call' ? 'Incoming call...' : '');
  const avatar = safeHttpsUrl(body.avatar);
  const channelId = type === 'call'
    ? 'ennvo_calls_v3'
    : (type === 'message' ? 'ennvo_messages_v3' : 'ennvo_activity_v3');

  const dataPayload = {
    type,
    title,
    body: messageBody,
    avatar,
    convId: cleanString(body.convId || body.conversationId, 160),
    senderId: cleanString(auth.uid || body.senderId, 128),
    actorId: cleanString(auth.uid || body.actorId, 128),
    callId: cleanString(body.callId, 160),
    callerId: cleanString(auth.uid || body.callerId, 128),
    callType: cleanString(body.callType, 16).toLowerCase() === 'video' ? 'video' : 'audio',
    postId: cleanString(body.postId, 160),
    songId: cleanString(body.songId, 160),
    commentId: cleanString(body.commentId, 160),
    parentId: cleanString(body.parentId, 160),
    activityType: cleanString(body.activityType, 48),
    targetType: cleanString(body.targetType, 48),
    postMedia: safeHttpsUrl(body.postMedia),
  };

  // Pure data-only high-priority Android message so Ennvo's background isolate
  // renders circular PFP + Ennvo icon + Quick Reply / Accept-Decline actions even when closed!
  const response = await admin.messaging().sendEachForMulticast({
    tokens,
    data: dataPayload,
    android: {
      priority: 'high',
      ttl: type === 'call' ? 45 * 1000 : 24 * 60 * 60 * 1000,
    },
    apns: {
      headers: {
        'apns-priority': '10',
      },
      payload: {
        aps: {
          alert: { title, body: messageBody },
          sound: 'default',
          'content-available': 1,
        },
      },
    },
  });

  // Automatically remove stale/uninstalled tokens
  const staleTokens = [];
  response.responses.forEach((r, idx) => {
    if (!r.success && r.error) {
      const code = r.error.code || '';
      if (
        code === 'messaging/invalid-registration-token' ||
        code === 'messaging/registration-token-not-registered'
      ) {
        staleTokens.push(tokens[idx]);
      }
    }
  });
  if (staleTokens.length > 0) {
    await db.collection('users').doc(recipientUid).set({
      fcmTokens: admin.firestore.FieldValue.arrayRemove(...staleTokens),
    }, { merge: true }).catch(() => {});
  }

  return res.status(200).json({
    ok: true,
    channelId,
    sent: response.successCount,
    failed: response.failureCount,
    cleaned: staleTokens.length,
  });
};
