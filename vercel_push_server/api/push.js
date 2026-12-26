/**
 * Ennvo push gateway (Vercel serverless function, zero SDK dependencies).
 *
 * Uses plain HTTPS + Node's built-in node:crypto to sign Google OAuth JWTs
 * and call FCM HTTP v1 directly. This avoids firebase-admin v14 ESM/CJS
 * bundling crashes on Vercel serverless runtimes and keeps cold starts fast.
 *
 * Compatible with both Web Ennvo (`targetUserId`) and Ennvo Android APK
 * (`recipientUid`) across message, call, activity, and song notifications,
 * including closed-app high-priority data-only Android pushes.
 *
 * GET  /api/push -> { ok, configured, tokenOk, version } health check
 * POST /api/push -> dispatches FCM HTTP v1 data-only push notifications
 */
import crypto from 'node:crypto';

const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'ennvo-6c01c';
const WEB_API_KEY =
  process.env.FIREBASE_WEB_API_KEY || 'AIzaSyDhDRjiwHb5aeC8YJ6-JQDmxlSAVKZQzd0';
const FIRESTORE = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;

const ALLOWED_TYPES = new Set(['message', 'call', 'activity', 'song']);
const MAX_TITLE_LEN = 120;
const MAX_BODY_LEN = 260;
const MAX_TOKENS = 20;

const serviceAccount = () => {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw || !String(raw).trim()) return null;
  const sa = JSON.parse(raw);
  if (sa.private_key && typeof sa.private_key === 'string') {
    sa.private_key = sa.private_key.replace(/\\n/g, '\n');
  }
  return sa;
};

/* Google access token: service account JWT -> OAuth (cached in memory) */
let cachedToken = { value: null, exp: 0 };

async function getAccessToken() {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken.value && cachedToken.exp - 60 > now) return cachedToken.value;
  const sa = serviceAccount();
  if (!sa) {
    throw Object.assign(new Error('FIREBASE_SERVICE_ACCOUNT is not set'), {
      status: 503,
    });
  }
  const header = Buffer.from(JSON.stringify({ alg: 'RS256', typ: 'JWT' })).toString(
    'base64url'
  );
  const claim = Buffer.from(
    JSON.stringify({
      iss: sa.client_email,
      scope:
        'https://www.googleapis.com/auth/firebase.messaging https://www.googleapis.com/auth/datastore',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    })
  ).toString('base64url');
  const signature = crypto
    .createSign('RSA-SHA256')
    .update(`${header}.${claim}`)
    .sign(sa.private_key, 'base64url');

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claim}.${signature}`,
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.access_token) {
    throw Object.assign(
      new Error(data.error_description || data.error || 'token exchange failed'),
      { status: 500 }
    );
  }
  cachedToken = { value: data.access_token, exp: now + (data.expires_in || 3600) };
  return cachedToken.value;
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

function safeHttpUrl(value) {
  const s = cleanString(value, 600);
  if (!s) return '';
  try {
    const u = new URL(s);
    if (u.protocol === 'https:' || u.protocol === 'http:') return u.toString();
  } catch {
    // Ignore invalid URLs
  }
  return '';
}

function parseJsonBody(req) {
  if (!req.body) return {};
  if (typeof req.body === 'object') return req.body;
  try {
    return JSON.parse(req.body);
  } catch {
    return null;
  }
}

function setCorsHeaders(req, res) {
  const configured = (process.env.ALLOWED_ORIGIN || '').trim();
  const reqOrigin = typeof req.headers.origin === 'string' ? req.headers.origin : '';
  if (configured && reqOrigin) {
    const allowList = configured
      .split(',')
      .map((o) => o.trim())
      .filter(Boolean);
    if (allowList.includes(reqOrigin)) {
      res.setHeader('Access-Control-Allow-Origin', reqOrigin);
      res.setHeader('Vary', 'Origin');
    }
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Authorization, X-Ennvo-Push-Secret'
  );
}

/* Verify caller via optional timing-safe secret OR Firebase ID token */
async function authorizeRequest(req) {
  const secret = (process.env.ENNVO_PUSH_SECRET || '').trim();
  const suppliedSecret =
    typeof req.headers['x-ennvo-push-secret'] === 'string'
      ? req.headers['x-ennvo-push-secret'].trim()
      : '';
  if (secret && suppliedSecret && timingSafeEqualStr(secret, suppliedSecret)) {
    return { ok: true, mode: 'secret', uid: null };
  }

  const authHeader = String(req.headers.authorization || '').trim();
  if (authHeader.toLowerCase().startsWith('bearer ')) {
    const idToken = authHeader.slice(7).trim();
    if (idToken) {
      const res = await fetch(
        `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${WEB_API_KEY}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ idToken }),
        }
      );
      const data = await res.json().catch(() => ({}));
      const uid = data && data.users && data.users[0] && data.users[0].localId;
      if (!uid) {
        throw Object.assign(new Error('Invalid auth token'), { status: 401 });
      }
      return { ok: true, mode: 'firebase_id_token', uid };
    }
  }

  return { ok: false, mode: 'unauthorized', uid: null };
}

/* Firestore REST helpers */
async function readDoc(path) {
  const token = await getAccessToken();
  const res = await fetch(`${FIRESTORE}/${path}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!res.ok) return null;
  return res.json();
}

const toArray = (field) =>
  (field && field.arrayValue && Array.isArray(field.arrayValue.values)
    ? field.arrayValue.values
    : []
  )
    .map((v) => v.stringValue)
    .filter(Boolean);

const toStr = (field) => (field && field.stringValue) || '';

function isMutedForUser(mutedByField, userId) {
  if (!mutedByField || !userId) return false;
  // Web Ennvo stores mutedBy as a map: { [uid]: true }
  const mapFields = mutedByField.mapValue && mutedByField.mapValue.fields;
  if (mapFields && mapFields[userId] && mapFields[userId].booleanValue === true) {
    return true;
  }
  // Ennvo APK stores mutedBy as an array: [uid, ...]
  if (mutedByField.arrayValue) {
    return toArray(mutedByField).includes(userId);
  }
  return false;
}

/* Safely remove dead/unregistered FCM tokens with a single read-modify-write */
async function removeDeadTokens(userId, deadTokens) {
  if (!deadTokens.length) return;
  try {
    const deadSet = new Set(deadTokens);
    const accessToken = await getAccessToken();
    const doc = await readDoc(`users/${encodeURIComponent(userId)}`);
    if (!doc || !doc.fields) return;

    const currentArr = toArray(doc.fields.fcmTokens);
    const restArr = currentArr.filter((t) => !deadSet.has(t));
    const currentSingle = toStr(doc.fields.fcmToken).trim();
    const clearSingle = currentSingle && deadSet.has(currentSingle);

    if (restArr.length === currentArr.length && !clearSingle) return;

    const updatePaths = [];
    const fields = {};
    if (restArr.length !== currentArr.length) {
      updatePaths.push('updateMask.fieldPaths=fcmTokens');
      fields.fcmTokens = {
        arrayValue: { values: restArr.map((t) => ({ stringValue: t })) },
      };
    }
    if (clearSingle) {
      updatePaths.push('updateMask.fieldPaths=fcmToken');
      fields.fcmToken = { stringValue: restArr[restArr.length - 1] || '' };
    }
    if (!updatePaths.length) return;

    const url = `${FIRESTORE}/users/${encodeURIComponent(userId)}?${updatePaths.join('&')}`;
    await fetch(url, {
      method: 'PATCH',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ fields }),
    });
  } catch (err) {
    console.warn('[push] token cleanup warning:', err?.message || err);
  }
}

export default async function handler(req, res) {
  setCorsHeaders(req, res);

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  if (req.method === 'GET') {
    let configured = false;
    let tokenOk = false;
    try {
      configured = !!serviceAccount();
      if (configured) {
        await getAccessToken();
        tokenOk = true;
      }
      return res.status(200).json({ ok: true, configured, tokenOk, version: 2 });
    } catch (err) {
      return res.status(200).json({
        ok: true,
        configured,
        tokenOk,
        version: 2,
        detail: String(err?.message || err).slice(0, 160),
      });
    }
  }

  if (req.method !== 'POST') {
    res.setHeader('Allow', 'GET, POST, OPTIONS');
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const auth = await authorizeRequest(req);
    if (!auth.ok) {
      return res.status(401).json({ error: 'Missing or invalid auth token' });
    }

    const body = parseJsonBody(req);
    if (body === null) {
      return res.status(400).json({ error: 'Invalid JSON body' });
    }

    // Accepts both Web Ennvo (`targetUserId`) and Ennvo APK (`recipientUid`)
    const targetUserId = cleanString(body.recipientUid || body.targetUserId, 128);
    const type = cleanString(body.type, 24).toLowerCase();
    if (!targetUserId || !/^[A-Za-z0-9_-]{3,128}$/.test(targetUserId)) {
      return res.status(400).json({ error: 'Valid targetUserId or recipientUid is required' });
    }
    if (!ALLOWED_TYPES.has(type)) {
      return res.status(400).json({ error: 'Unsupported notification type' });
    }
    if (auth.uid && auth.uid === targetUserId && body.allowSelf !== true) {
      return res.status(200).json({ ok: true, success: true, sent: 0, skipped: 'self' });
    }

    const convId = cleanString(body.convId || body.conversationId, 160);
    const callId = cleanString(body.callId, 160);

    if (type === 'call' && !callId) {
      return res.status(400).json({ error: 'callId is required' });
    }
    if (type === 'message' && !convId) {
      return res.status(400).json({ error: 'convId is required' });
    }

    // Parallel Firestore checks for low latency
    const userDocPromise = readDoc(`users/${encodeURIComponent(targetUserId)}`);
    const callDocPromise =
      type === 'call' && callId
        ? readDoc(`calls/${encodeURIComponent(callId)}`)
        : Promise.resolve(null);
    const convDocPromise =
      type === 'message' && convId
        ? readDoc(`conversations/${encodeURIComponent(convId)}`)
        : Promise.resolve(null);

    const [userDoc, callDoc, convDoc] = await Promise.all([
      userDocPromise,
      callDocPromise,
      convDocPromise,
    ]);

    // Call ownership check (fail-open if doc read transiently failed)
    if (type === 'call' && auth.uid) {
      const callerId = toStr(callDoc && callDoc.fields && callDoc.fields.callerId);
      if (callerId && callerId !== auth.uid) {
        return res.status(403).json({ error: 'Not the caller of this call' });
      }
    }

    // Conversation membership + per-conversation mute check
    if (type === 'message') {
      const participants = toArray(
        convDoc && convDoc.fields && convDoc.fields.participantIds
      );
      if (auth.uid && participants.length && !participants.includes(auth.uid)) {
        return res.status(403).json({ error: 'Not a participant of this conversation' });
      }
      if (
        convDoc &&
        convDoc.fields &&
        isMutedForUser(convDoc.fields.mutedBy, targetUserId)
      ) {
        return res.status(200).json({
          ok: true,
          success: true,
          sent: 0,
          reason: 'conversation_muted',
        });
      }
    }

    const fields = (userDoc && userDoc.fields) || {};
    const tokenSet = new Set(toArray(fields.fcmTokens));
    const singleToken = toStr(fields.fcmToken).trim();
    if (singleToken) tokenSet.add(singleToken);
    const tokens = Array.from(tokenSet).slice(0, MAX_TOKENS);

    if (!tokens.length) {
      return res.status(200).json({
        ok: true,
        success: true,
        sent: 0,
        reason: 'no_device_tokens',
      });
    }

    const mode = toStr(fields.notifMode) || 'on';
    if (type !== 'call' && mode === 'off') {
      return res.status(200).json({
        ok: true,
        success: true,
        sent: 0,
        reason: 'notifications_off',
      });
    }

    const isSecret = mode === 'secret' && type !== 'call';
    const rawTitle = cleanString(body.title || body.name, MAX_TITLE_LEN) || 'Ennvo';
    const rawBody =
      cleanString(body.body, MAX_BODY_LEN) ||
      (type === 'call' ? 'Incoming call...' : '');
    const rawAvatar = safeHttpUrl(body.avatar);
    const callType =
      cleanString(body.callType, 16).toLowerCase() === 'video' ? 'video' : 'audio';

    const data = {
      type,
      title: isSecret ? 'Ennvo' : rawTitle,
      body: isSecret ? 'New notification' : rawBody,
      name: isSecret ? 'Ennvo' : cleanString(body.name || rawTitle, MAX_TITLE_LEN),
      avatar: isSecret ? '' : rawAvatar,
      convId,
      senderId: cleanString(auth.uid || body.senderId, 128),
      actorId: cleanString(auth.uid || body.actorId, 128),
      callId,
      callerId: cleanString(auth.uid || body.callerId, 128),
      callType,
      postId: cleanString(body.postId, 160),
      songId: cleanString(body.songId, 160),
      commentId: cleanString(body.commentId, 160),
      parentId: cleanString(body.parentId, 160),
      activityType: cleanString(body.activityType, 48),
      targetType: cleanString(body.targetType, 48),
      postMedia: isSecret ? '' : safeHttpUrl(body.postMedia),
      url: isSecret ? '' : safeHttpUrl(body.url),
    };

    const ttl = type === 'call' ? '45s' : '86400s';
    const accessToken = await getAccessToken();

    // Send high-priority data-only FCM payloads in parallel for instant delivery
    const results = await Promise.allSettled(
      tokens.map(async (token) => {
        const r = await fetch(
          `https://fcm.googleapis.com/v1/projects/${PROJECT_ID}/messages:send`,
          {
            method: 'POST',
            headers: {
              Authorization: `Bearer ${accessToken}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify({
              message: {
                token,
                data,
                notification: {
                  title: data.title,
                  body: data.body,
                },
                android: {
                  priority: 'high',
                  ttl,
                  direct_boot_ok: true,
                  notification: {
                    channel_id:
                      type === 'call'
                        ? 'ennvo_calls_v3'
                        : type === 'message'
                          ? 'ennvo_messages_v3'
                          : 'ennvo_activity_v3',
                    sound: 'default',
                    default_sound: true,
                    default_vibrate_timings: true,
                    notification_priority:
                      type === 'call' ? 'PRIORITY_MAX' : 'PRIORITY_HIGH',
                    visibility: 'PUBLIC',
                  },
                },
                apns: {
                  headers: {
                    'apns-priority': '10',
                  },
                  payload: {
                    aps: {
                      alert: {
                        title: data.title,
                        body: data.body,
                      },
                      sound: 'default',
                      'content-available': 1,
                    },
                  },
                },
              },
            }),
          }
        );
        if (r.ok) return { ok: true, token };
        const errJson = await r.json().catch(() => ({}));
        const errStatus = (errJson && errJson.error && errJson.error.status) || '';
        const errDetails = JSON.stringify((errJson && errJson.error && errJson.error.details) || '');
        const dead =
          errStatus === 'NOT_FOUND' ||
          errStatus === 'UNREGISTERED' ||
          errDetails.includes('UNREGISTERED');
        return { ok: false, token, dead };
      })
    );

    let sent = 0;
    let failed = 0;
    const deadTokens = [];
    for (const item of results) {
      if (item.status === 'fulfilled' && item.value.ok) {
        sent += 1;
      } else {
        failed += 1;
        if (item.status === 'fulfilled' && item.value.dead) {
          deadTokens.push(item.value.token);
        }
      }
    }

    if (deadTokens.length > 0) {
      await removeDeadTokens(targetUserId, deadTokens);
    }

    return res.status(200).json({
      ok: true,
      success: true,
      sent,
      failed,
      cleaned: deadTokens.length,
    });
  } catch (err) {
    console.error('[push] error:', err?.message || err);
    return res
      .status(err?.status || 500)
      .json({ error: String(err?.message || err).slice(0, 200) });
  }
}
