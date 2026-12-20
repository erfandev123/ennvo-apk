const admin = require('firebase-admin');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');

admin.initializeApp();
const db = admin.firestore();
const messaging = admin.messaging();

/**
 * Collects unique, non-empty FCM registration tokens for a user document.
 */
function extractTokens(userData) {
  if (!userData || typeof userData !== 'object') return [];
  const set = new Set();
  if (typeof userData.fcmToken === 'string' && userData.fcmToken.trim()) {
    set.add(userData.fcmToken.trim());
  }
  if (Array.isArray(userData.fcmTokens)) {
    for (const tok of userData.fcmTokens) {
      if (typeof tok === 'string' && tok.trim()) {
        set.add(tok.trim());
      }
    }
  }
  return Array.from(set);
}

/**
 * Removes dead/unregistered FCM tokens from users/{uid} after multicast send.
 */
async function cleanupInvalidTokens(uid, tokens, batchResponse) {
  if (!batchResponse || !Array.isArray(batchResponse.responses)) return;
  const stale = [];
  batchResponse.responses.forEach((resp, idx) => {
    if (resp.success || !resp.error) return;
    const code = resp.error.code || '';
    if (
      code === 'messaging/registration-token-not-registered' ||
      code === 'messaging/invalid-registration-token'
    ) {
      stale.push(tokens[idx]);
    }
  });
  if (stale.length === 0) return;
  try {
    await db.collection('users').doc(uid).update({
      fcmTokens: admin.firestore.FieldValue.arrayRemove(...stale),
    });
  } catch (_) {}
}

/**
 * Sends a high-priority data-only FCM multicast message so the Ennvo Android app
 * handles avatar rendering, Reply inline action, Accept/Decline call buttons,
 * and foreground/closed separation seamlessly without persistent background runners.
 */
async function sendHighPriorityDataPush(uid, dataPayload) {
  if (!uid || uid.startsWith('demo-')) return;
  const userSnap = await db.collection('users').doc(uid).get();
  if (!userSnap.exists) return;
  const tokens = extractTokens(userSnap.data());
  if (tokens.length === 0) return;

  const stringData = {};
  for (const [k, v] of Object.entries(dataPayload)) {
    if (v !== undefined && v !== null) {
      stringData[k] = String(v);
    }
  }

  const res = await messaging.sendEachForMulticast({
    tokens,
    data: stringData,
    android: {
      priority: 'high',
      ttl: 3600 * 1000,
    },
    apns: {
      headers: {
        'apns-priority': '10',
      },
      payload: {
        aps: {
          'content-available': 1,
        },
      },
    },
  });

  console.log(
    `[FCM] uid=${uid} type=${stringData.type || 'unknown'} tokens=${tokens.length} ok=${res.successCount} fail=${res.failureCount}`,
  );
  await cleanupInvalidTokens(uid, tokens, res);
}

function formatMessagePreview(msg) {
  const type = String(msg.type || 'text').toLowerCase();
  const content = String(msg.content || msg.text || '').trim();
  if (msg.postId) return type === 'reel' ? 'Sent a reel' : 'Shared a post';
  if (msg.storyReply) return content ? `Replied to story: ${content}` : 'Replied to your story';
  if (type === 'sticker') return 'Sent a sticker';
  if (type === 'gif') return 'Sent a GIF';
  if (type === 'voice' || type === 'audio') return 'Sent a voice message';
  if (type === 'video') return 'Sent a video';
  if (type === 'image' || type === 'album') return 'Sent a photo';
  if (type === 'file') return `Sent file: ${msg.fileName || 'Document'}`;
  return content || 'Sent a new message';
}

function formatActivityText(n) {
  const kind = String(n.type || '').trim().toLowerCase();
  const target = String(n.targetType || '').trim().toLowerCase();
  const isStory = target === 'story' || kind.includes('story');
  const isRepost = target === 'repost' || kind.includes('repost');
  const isReel = target === 'reel' || kind.includes('reel');
  const isSong = target === 'song' || kind.includes('song');
  const isComment = target === 'comment' || kind.includes('comment');

  switch (kind) {
    case 'like':
      if (isSong) return 'liked your song';
      if (isStory) return 'liked your story';
      if (isRepost) return 'liked your repost';
      if (isComment) return 'liked your comment';
      if (isReel) return 'liked your reel';
      if (target === 'post') return 'liked your post';
      return 'liked your video';
    case 'comment':
      if (isSong) return 'commented on your song';
      if (isStory) return 'replied to your story';
      if (isReel) return 'commented on your reel';
      if (target === 'post') return 'commented on your post';
      return 'commented on your video';
    case 'song_like':
      return 'liked your song';
    case 'song_comment':
      return n.content ? `commented on your song: ${n.content}` : 'commented on your song';
    case 'reply':
      return isRepost ? 'replied to your repost' : 'replied to your comment';
    case 'repost':
      return isReel ? 'reposted your reel' : 'reposted your post';
    case 'favorite':
    case 'save':
      return isReel ? 'saved your reel' : 'saved your post';
    case 'mention':
    case 'comment_mention':
      return 'mentioned you in a comment';
    case 'reel_mention':
      return 'mentioned you in a reel';
    case 'comment_like':
      return 'liked your comment';
    case 'comment_reply':
      return 'replied to your comment';
    case 'story_like':
      return 'liked your story';
    case 'story_reply':
      return n.content ? `replied to your story: ${n.content}` : 'replied to your story';
    case 'repost_like':
      return 'liked your repost';
    case 'repost_reply':
      return 'replied to your repost';
    case 'follow':
      return 'started following you';
    default:
      return String(n.content || '').trim() || 'interacted with your profile';
  }
}

/**
 * 1. Real-time Chat Message Push (DM + Group, respects mutedBy)
 */
exports.onChatMessageCreated = onDocumentCreated(
  'conversations/{conversationId}/messages/{messageId}',
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const msg = snap.data();
    const senderId = String(msg.senderId || '').trim();
    if (!senderId || senderId.startsWith('demo-')) return;

    const convId = event.params.conversationId;
    const convSnap = await db.collection('conversations').doc(convId).get();
    if (!convSnap.exists) return;
    const conv = convSnap.data() || {};

    const participants = Array.isArray(conv.participantIds)
      ? conv.participantIds
      : (Array.isArray(conv.participants) ? conv.participants : []);
    const mutedBy = new Set(Array.isArray(conv.mutedBy) ? conv.mutedBy : []);
    const isGroup = conv.isGroup === true;

    const namesMap = conv.participantNames || {};
    const avatarsMap = conv.participantAvatars || {};
    let senderName = String(namesMap[senderId] || '').trim();
    let senderAvatar = String(avatarsMap[senderId] || '').trim();

    if (!senderName || !senderAvatar) {
      const sDoc = await db.collection('users').doc(senderId).get();
      if (sDoc.exists) {
        const sData = sDoc.data() || {};
        if (!senderName) senderName = String(sData.name || 'Ennvo User');
        if (!senderAvatar) senderAvatar = String(sData.avatar || '');
      }
    }

    const body = formatMessagePreview(msg);
    const title = isGroup
      ? `${senderName} in ${conv.groupName || 'Group'}`
      : (senderName || 'Ennvo');
    const avatar = isGroup ? String(conv.groupAvatar || senderAvatar || '') : senderAvatar;

    const targets = participants.filter(
      (uid) => typeof uid === 'string' && uid && uid !== senderId && !mutedBy.has(uid),
    );

    await Promise.all(
      targets.map((uid) =>
        sendHighPriorityDataPush(uid, {
          type: 'message',
          convId,
          conversationId: convId,
          senderId,
          actorId: senderId,
          title,
          body,
          avatar,
          messageType: String(msg.type || 'text'),
        }),
      ),
    );
  },
);

/**
 * 2. Real-time Incoming Voice / Video Call Push
 */
exports.onCallCreated = onDocumentCreated('calls/{callId}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const call = snap.data();
  if (String(call.status || 'ringing').toLowerCase() !== 'ringing') return;

  const recipientId = String(call.receiverId || call.recipientId || call.calleeId || '').trim();
  const callerId = String(call.callerId || '').trim();
  if (!recipientId || !callerId || recipientId === callerId) return;

  const isVideo = call.isVideo === true || String(call.type || '').toLowerCase() === 'video';
  const callerName = String(call.callerName || 'Caller');
  await sendHighPriorityDataPush(recipientId, {
    type: 'call',
    callId: event.params.callId,
    convId: String(call.conversationId || ''),
    callerId,
    actorId: callerId,
    name: callerName,
    title: callerName,
    body: isVideo ? 'Incoming video call...' : 'Incoming voice call...',
    avatar: String(call.callerAvatar || ''),
    callType: isVideo ? 'video' : 'audio',
  });
});

/**
 * 3. Real-time Social Activity & Song Lab Push
 */
exports.onActivityNotificationCreated = onDocumentCreated(
  'notifications/{userId}/items/{itemId}',
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const item = snap.data();
    const recipientId = event.params.userId;
    const actorId = String(item.actorId || '').trim();
    if (!recipientId || !actorId || recipientId === actorId) return;

    const actType = String(item.type || '').toLowerCase();
    const targetType = String(item.targetType || '').toLowerCase();
    const isSong = actType === 'song_like' || actType === 'song_comment' || targetType === 'song';
    const body = formatActivityText(item);

    await sendHighPriorityDataPush(recipientId, {
      type: isSong ? 'song' : 'activity',
      activityType: actType,
      subtype: actType,
      targetType,
      actorId,
      title: String(item.actorName || 'Ennvo'),
      body,
      avatar: String(item.actorAvatar || ''),
      postId: String(item.postId || ''),
      songId: String(item.songId || (isSong ? item.targetId || '' : '')),
      commentId: String(item.commentId || ''),
      parentId: String(item.parentId || ''),
      postMedia: String(item.postMedia || ''),
    });
  },
);
