import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../models/song_track.dart';
import '../services/drafts_and_songs_service.dart';
import '../services/reels_service.dart';
import '../services/sticker_service.dart';
import 'ennvo_formatters.dart';

class NearbyUserMatch {
  final EnnvoUser user;
  final double distanceKm;

  const NearbyUserMatch({required this.user, required this.distanceKm});
}

List<NearbyUserMatch> rankNearbyUsers({
  required List<EnnvoUser> users,
  required String currentUid,
  required double myLat,
  required double myLng,
  double? maxRadiusKm,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final results = <NearbyUserMatch>[];

  for (final u in users) {
    if (u.uid == currentUid) continue;
    final lat = u.locationLat;
    final lng = u.locationLng;
    if (lat == null || lng == null) continue;

    if (q.isNotEmpty) {
      final hay = '${u.name} ${u.username} ${u.location} ${u.locationCity}'.toLowerCase();
      if (!hay.contains(q)) continue;
    }

    final dist = haversineDistanceKm(myLat, myLng, lat, lng);
    if (maxRadiusKm != null && dist > maxRadiusKm) continue;
    results.add(NearbyUserMatch(user: u, distanceKm: dist));
  }

  results.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  return results;
}

List<EnnvoUser> filterUsersByQuery(List<EnnvoUser> users, String query, {String? excludeUid}) {
  final q = query.trim().toLowerCase();
  return users.where((u) {
    if (excludeUid != null && u.uid == excludeUid) return false;
    if (q.isEmpty) return true;
    final hay = '${u.name} @${u.username} ${u.bio} ${u.location}'.toLowerCase();
    return hay.contains(q);
  }).toList();
}

List<ReelPost> filterPostsByQuery(List<ReelPost> posts, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return posts;
  return posts.where((p) {
    final hay = '${p.authorName} @${p.authorUsername} ${p.text} ${p.category ?? ''}'.toLowerCase();
    return hay.contains(q);
  }).toList();
}

/// Returns true if a Demo user is allowed read-only access to [section].
bool isDemoSectionAllowed(EnnvoUser user, String section) {
  if (!user.isDemo) return true;
  switch (section.toLowerCase()) {
    case 'reels':
    case 'feed':
    case 'search':
    case 'comments_view':
    case 'story_view':
      return true;
    default:
      return false;
  }
}

/// Validates multi-step Facebook-style sign-up inputs cleanly without UI coupling.
String? validateSignUpStep({
  required int step,
  String firstName = '',
  String lastName = '',
  String username = '',
  String contact = '',
  String password = '',
  String confirmPassword = '',
  bool acceptTerms = true,
}) {
  switch (step) {
    case 0:
      if (firstName.trim().isEmpty) return 'Please enter your first name';
      if (lastName.trim().isEmpty) return 'Please enter your last name';
      final cleanUser = username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
      if (cleanUser.length < 3) return 'Username must be at least 3 characters (letters, numbers, _)';
      if (isReservedUsername(cleanUser)) return '@$cleanUser is a reserved username';
      return null;
    case 1:
      final c = contact.trim();
      if (c.isEmpty) return 'Please enter your email address or phone number';
      final isPhone = RegExp(r'^\+?[0-9\s\-]{7,15}$').hasMatch(c);
      if (!c.contains('@') && !isPhone) {
        return 'Enter a valid email address or phone number';
      }
      return null;
    case 2:
      if (password.length < 6) return 'Password must be at least 6 characters';
      if (password != confirmPassword) return 'Passwords do not match';
      if (!acceptTerms) return 'Please accept the policy and terms to proceed';
      return null;
    default:
      return null;
  }
}

bool shouldShowWelcomeSplash({required bool welcomeSeen}) => !welcomeSeen;

List<({String text, bool isHashtag})> splitCaptionTokens(String text) {
  if (text.isEmpty) return const [];
  final matches = RegExp(r'#[A-Za-z0-9_]+').allMatches(text);
  if (matches.isEmpty) {
    return [(text: text, isHashtag: false)];
  }
  final out = <({String text, bool isHashtag})>[];
  var cursor = 0;
  for (final m in matches) {
    if (m.start > cursor) {
      out.add((text: text.substring(cursor, m.start), isHashtag: false));
    }
    out.add((text: m.group(0)!, isHashtag: true));
    cursor = m.end;
  }
  if (cursor < text.length) {
    out.add((text: text.substring(cursor), isHashtag: false));
  }
  return out;
}

List<({String text, bool isHashtag, bool isMention})> splitRichTextTokens(String text) {
  if (text.isEmpty) return const [];
  final matches = RegExp(r'(#[A-Za-z0-9_]+|@[A-Za-z0-9_.]+)').allMatches(text);
  if (matches.isEmpty) {
    return [(text: text, isHashtag: false, isMention: false)];
  }
  final out = <({String text, bool isHashtag, bool isMention})>[];
  var cursor = 0;
  for (final m in matches) {
    if (m.start > cursor) {
      out.add((text: text.substring(cursor, m.start), isHashtag: false, isMention: false));
    }
    final tok = m.group(0)!;
    out.add((
      text: tok,
      isHashtag: tok.startsWith('#'),
      isMention: tok.startsWith('@'),
    ));
    cursor = m.end;
  }
  if (cursor < text.length) {
    out.add((text: text.substring(cursor), isHashtag: false, isMention: false));
  }
  return out;
}

List<String> extractMentionHandles(String text) {
  if (text.isEmpty) return const [];
  final matches = RegExp(r'@([A-Za-z0-9_.]+)').allMatches(text);
  final seen = <String>{};
  final handles = <String>[];
  for (final m in matches) {
    final handle = (m.group(1) ?? '').trim().toLowerCase();
    if (handle.isNotEmpty && seen.add(handle)) {
      handles.add(handle);
    }
  }
  return handles;
}

List<EnnvoUser> orderShareFriends(
  List<EnnvoUser> friends,
  List<String> recentPeerIds, {
  String excludeUid = '',
}) {
  final seen = <String>{};
  final byId = <String, EnnvoUser>{};
  final rest = <EnnvoUser>[];

  for (final u in friends) {
    if (u.uid.isEmpty || u.uid == excludeUid || !seen.add(u.uid)) continue;
    byId[u.uid] = u;
    rest.add(u);
  }

  final ordered = <EnnvoUser>[];
  final placed = <String>{};
  for (final pid in recentPeerIds) {
    final match = byId[pid];
    if (match != null && placed.add(pid)) {
      ordered.add(match);
    }
  }
  for (final u in rest) {
    if (placed.add(u.uid)) {
      ordered.add(u);
    }
  }
  return ordered;
}

({List<ReelComment> visible, int hiddenCount}) filterVisibleCommentReplies({
  required List<ReelComment> replies,
  required String creatorId,
  required bool expanded,
}) {
  if (expanded) {
    return (visible: replies, hiddenCount: 0);
  }
  final creatorOnly = replies.where((r) => creatorId.isNotEmpty && r.authorId == creatorId).toList();
  return (
    visible: creatorOnly,
    hiddenCount: replies.length - creatorOnly.length,
  );
}

bool shouldScrollMarqueeText({required double textWidth, required double maxWidth}) {
  return textWidth > maxWidth + 2.0;
}

String buildAutoUsername(String firstName, String lastName) {
  final combined = '${firstName.trim()}${lastName.trim()}';
  final cleaned = combined.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  if (cleaned.length < 2) return cleaned;
  return cleaned.length > 18 ? cleaned.substring(0, 18) : cleaned;
}

String formatReverseGeocodedLocation({
  String? villageOrArea,
  String? districtOrCity,
  String? country,
}) {
  final parts = <String>[];
  for (final raw in [villageOrArea, districtOrCity, country]) {
    final clean = (raw ?? '').trim();
    if (clean.isEmpty) continue;
    final duplicate = parts.any((p) => p.toLowerCase() == clean.toLowerCase());
    if (!duplicate) parts.add(clean);
  }
  return parts.isEmpty ? 'Dhaka, Bangladesh' : parts.join(', ');
}

enum BackNavigationAction {
  closeComments,
  goHome,
  warnExit,
  exitApp,
}

BackNavigationAction resolveBackNavigationAction({
  required int currentTabIndex,
  required bool reelsCommentsOpen,
  required int nowMs,
  int? lastBackPressMs,
  int doubleBackWindowMs = 2000,
}) {
  if (currentTabIndex == 0 && reelsCommentsOpen) {
    return BackNavigationAction.closeComments;
  }
  if (currentTabIndex != 0) {
    return BackNavigationAction.goHome;
  }
  if (lastBackPressMs != null && (nowMs - lastBackPressMs) <= doubleBackWindowMs) {
    return BackNavigationAction.exitApp;
  }
  return BackNavigationAction.warnExit;
}

/// Web-parity activity description wording covering every social event.
String formatActivityBody({
  required String type,
  String targetType = '',
  String content = '',
}) {
  final kind = type.trim().toLowerCase();
  final target = targetType.trim().toLowerCase();
  final isStory = target == 'story' || kind.contains('story');
  final isRepost = target == 'repost' || kind.contains('repost');
  final isReel = target == 'reel' || kind.contains('reel');
  final isComment = target == 'comment' || kind.contains('comment');

  switch (kind) {
    case 'like':
      if (isStory) return 'liked your story';
      if (isRepost) return 'liked your repost';
      if (isComment) return 'liked your comment';
      if (isReel) return 'liked your reel';
      if (target == 'post') return 'liked your post';
      return 'liked your video';
    case 'comment':
      if (isStory) return 'replied to your story';
      if (isReel) return 'commented on your reel';
      if (target == 'post') return 'commented on your post';
      return 'commented on your video';
    case 'reply':
      if (isRepost) return 'replied to your repost';
      return 'replied to your comment';
    case 'repost':
      return isReel ? 'reposted your reel' : 'reposted your post';
    case 'favorite':
    case 'save':
      return isReel ? 'saved your reel' : 'saved your post';
    case 'mention':
      if (isComment) return 'mentioned you in a comment';
      if (isReel) return 'mentioned you in a reel';
      return 'mentioned you in a post';
    case 'comment_like':
      return 'liked your comment';
    case 'comment_reply':
      return 'replied to your comment';
    case 'comment_mention':
      return 'mentioned you in a comment';
    case 'reel_mention':
      return 'mentioned you in a reel';
    case 'story_like':
      return 'liked your story';
    case 'story_reply':
      return 'replied to your story';
    case 'repost_like':
      return 'liked your repost';
    case 'repost_reply':
      return 'replied to your repost';
    case 'song_like':
      return 'liked your song';
    case 'song_comment':
      return content.trim().isNotEmpty
          ? 'commented on your song: ${content.trim()}'
          : 'commented on your song';
    case 'follow':
      return 'started following you';
    default:
      return content.trim().isNotEmpty ? content.trim() : 'interacted with your profile';
  }
}

/// Suggests matching live stickers when user types a mood/title word in Chat composer.
List<EnnvoStickerItem> matchStickersForInput(
  String input,
  List<EnnvoStickerItem> catalog, {
  int maxResults = 8,
}) {
  final q = input.trim().toLowerCase();
  if (q.isEmpty || q.length > 36) return const [];
  final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final lastWord = words.last;

  final matches = <EnnvoStickerItem>[];
  for (final s in catalog) {
    final titleLower = s.title.toLowerCase();
    final kwMatch = s.keywords.any((k) => k == lastWord || k.startsWith(lastWord) || lastWord.contains(k));
    final titleMatch = titleLower.contains(q) || titleLower.startsWith(lastWord);
    if (kwMatch || titleMatch) {
      matches.add(s);
      if (matches.length >= maxResults) break;
    }
  }
  return matches;
}

/// Updates Reels Mood & Interest preference map from watch/engagement signals.
Map<String, double> applyMoodSignalUpdate(
  Map<String, double> current, {
  required ReelPost reel,
  required double delta,
}) {
  final next = Map<String, double>.from(current);
  final rawCat = (reel.category ?? '').trim();
  final cat = (rawCat.isNotEmpty ? rawCat : inferReelCategory(reel.category, reel.text)).toLowerCase();
  next[cat] = ((next[cat] ?? 0.0) + delta).clamp(-4.0, 6.0);
  if (reel.authorId.isNotEmpty) {
    final aKey = 'author:${reel.authorId}';
    next[aKey] = ((next[aKey] ?? 0.0) + (delta * 0.75)).clamp(-4.0, 5.0);
  }
  return next;
}

const Set<String> kReservedEnnvoUsernames = {
  'erfan',
  'ennvo',
  'admin',
  'support',
  'official',
  'ennvoofficial',
};

bool isReservedUsername(String username) {
  final clean = username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  return kReservedEnnvoUsernames.contains(clean);
}

bool canClaimUsername(
  String desiredUsername, {
  String? existingUsername,
  bool isCeo = false,
}) {
  final clean = desiredUsername.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  if (clean.length < 3) return false;
  if (isCeo) return true;
  if (existingUsername != null &&
      existingUsername.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '') == clean) {
    return true;
  }
  return !isReservedUsername(clean);
}

String detectImageMimeType(Uint8List bytes, {String? filename}) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38) {
    return 'image/gif';
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'image/jpeg';
  }
  final lower = (filename ?? '').trim().toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}

String encodeImageDataUri(Uint8List bytes, {String? filename}) {
  final mime = detectImageMimeType(bytes, filename: filename);
  return 'data:$mime;base64,${base64Encode(bytes)}';
}

({double timelineBottom, double bottomClearance}) computeReelGlassBottomInsets({
  required bool hasFloatingGlassNav,
  required bool showExternalCommentBar,
  required double sysBottom,
}) {
  if (hasFloatingGlassNav) {
    return (
      timelineBottom: sysBottom + 76.0,
      bottomClearance: sysBottom + 92.0,
    );
  }
  if (showExternalCommentBar) {
    return (
      timelineBottom: sysBottom + 54.0,
      bottomClearance: sysBottom + 62.0,
    );
  }
  return (timelineBottom: 0.0, bottomClearance: 10.0);
}

({List<ReelRepostReply> visible, int hiddenCount}) filterVisibleRepostReplies({
  required List<ReelRepostReply> replies,
  required bool expanded,
}) {
  if (expanded) {
    return (visible: replies, hiddenCount: 0);
  }
  return (visible: const <ReelRepostReply>[], hiddenCount: replies.length);
}

int computeProfileTotalLikes(List<ReelPost> posts) {
  var total = 0;
  for (final p in posts) {
    if (p.likesCount > 0) total += p.likesCount;
  }
  return total;
}

List<ReelComment> orderCommentsWithHighlight(
  List<ReelComment> roots, {
  String? highlightId,
}) {
  final target = (highlightId ?? '').trim();
  if (target.isEmpty || roots.length <= 1) return roots;
  final idx = roots.indexWhere((c) => c.id == target);
  if (idx <= 0) return roots;
  final reordered = List<ReelComment>.from(roots);
  final hit = reordered.removeAt(idx);
  reordered.insert(0, hit);
  return reordered;
}

/// Resolves exact follow button text between two users ('Friends', 'Following', 'Follow Back', 'Follow').
String resolveProfileRelationshipLabel({
  required bool isFollowing,
  required bool followsMe,
}) {
  if (isFollowing && followsMe) return 'Friends';
  if (isFollowing) return 'Following';
  if (followsMe) return 'Follow Back';
  return 'Follow';
}

/// Multi-signal YouTube + Pinterest style search & discovery ranker across
/// creator names, handles, captions, hashtags, categories, songs, and locations.
List<ReelPost> rankSearchDiscoveryResults(List<ReelPost> posts, String query) {
  final rawQ = query.trim().toLowerCase();
  if (rawQ.isEmpty) {
    final ranked = List<ReelPost>.from(posts);
    ranked.sort((a, b) {
      final scoreA = (a.isPromoted ? 400.0 : 0.0) +
          (a.viewsCount * 0.08) +
          (a.likesCount * 1.4) +
          (a.commentsCount * 2.5);
      final scoreB = (b.isPromoted ? 400.0 : 0.0) +
          (b.viewsCount * 0.08) +
          (b.likesCount * 1.4) +
          (b.commentsCount * 2.5);
      return scoreB.compareTo(scoreA);
    });
    return ranked;
  }

  final cleanQ = rawQ.startsWith('#') || rawQ.startsWith('@') ? rawQ.substring(1) : rawQ;
  final tokens = cleanQ.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  final scored = <({ReelPost post, double score})>[];

  for (final p in posts) {
    final textLower = p.text.toLowerCase();
    final authorLower = p.authorName.toLowerCase();
    final handleLower = p.authorUsername.toLowerCase();
    final catLower = (p.category ?? '').toLowerCase();
    final songLower = '${p.songTitle} ${p.songArtist}'.toLowerCase();
    final locLower = (p.location ?? '').toLowerCase();
    final combined = '$textLower $authorLower @$handleLower $catLower $songLower $locLower';

    var matched = false;
    var score = 0.0;

    if (handleLower == cleanQ || authorLower == cleanQ) {
      score += 220;
      matched = true;
    }
    if (textLower.contains(rawQ) || textLower.contains('#$cleanQ')) {
      score += 140;
      matched = true;
    }
    if (catLower.contains(cleanQ)) {
      score += 110;
      matched = true;
    }
    if (songLower.contains(cleanQ)) {
      score += 95;
      matched = true;
    }
    if (locLower.contains(cleanQ)) {
      score += 80;
      matched = true;
    }

    var tokenHits = 0;
    for (final tok in tokens) {
      if (combined.contains(tok)) {
        tokenHits += 1;
        score += 45;
      }
    }
    if (tokens.isNotEmpty && tokenHits == tokens.length) {
      matched = true;
      score += 65;
    }

    if (!matched) continue;
    score += (p.likesCount * 0.4) + (p.viewsCount * 0.02);
    scored.add((post: p, score: score));
  }

  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.map((e) => e.post).toList();
}

/// Clamps normalized [0..1] crop rectangle inside image bounds with minimum size
/// and optional aspect-ratio locking for finger-drag cropper handles.
Rect clampNormalizedCropRect(
  Rect rect, {
  double? aspectRatio,
  double minSize = 0.16,
}) {
  final safeMin = minSize.clamp(0.08, 0.85);
  var left = rect.left.clamp(0.0, 1.0 - safeMin);
  var top = rect.top.clamp(0.0, 1.0 - safeMin);
  var right = rect.right.clamp(left + safeMin, 1.0);
  var bottom = rect.bottom.clamp(top + safeMin, 1.0);

  if (aspectRatio != null && aspectRatio > 0) {
    var w = right - left;
    var h = w / aspectRatio;
    if (h < safeMin) {
      h = safeMin;
      w = h * aspectRatio;
    }
    if (top + h > 1.0) {
      h = 1.0 - top;
      w = h * aspectRatio;
    }
    if (left + w > 1.0) {
      w = 1.0 - left;
      h = w / aspectRatio;
    }
    right = (left + w).clamp(left + safeMin * 0.5, 1.0);
    bottom = (top + h).clamp(top + safeMin * 0.5, 1.0);
  }

  return Rect.fromLTRB(left, top, right, bottom);
}

List<ReelPost> findSimilarDiscoveryPosts(
  ReelPost target,
  List<ReelPost> catalog, {
  int limit = 12,
}) {
  final targetCat = (target.category ?? '').trim().toLowerCase();
  final targetSong = target.songTitle.trim().toLowerCase();
  final targetTags = RegExp(r'#[A-Za-z0-9_]+')
      .allMatches(target.text.toLowerCase())
      .map((m) => m.group(0)!)
      .toSet();
  final targetWords = target.text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.length >= 3 && !w.startsWith('http'))
      .toSet();

  final scored = <({ReelPost post, double score})>[];
  for (final item in catalog) {
    if (item.id == target.id) continue;
    var score = 0.0;
    final itemCat = (item.category ?? '').trim().toLowerCase();
    if (targetCat.isNotEmpty && itemCat == targetCat) {
      score += 42.0;
    }
    if (item.type == target.type) {
      score += 12.0;
    }
    if (item.authorId.isNotEmpty && item.authorId == target.authorId) {
      score += 18.0;
    }
    final itemSong = item.songTitle.trim().toLowerCase();
    if (targetSong.isNotEmpty &&
        targetSong != 'original audio' &&
        itemSong == targetSong) {
      score += 22.0;
    }
    if (targetTags.isNotEmpty) {
      final itemTags = RegExp(r'#[A-Za-z0-9_]+')
          .allMatches(item.text.toLowerCase())
          .map((m) => m.group(0)!)
          .toSet();
      final sharedTags = targetTags.intersection(itemTags).length;
      score += sharedTags * 35.0;
    }
    if (targetWords.isNotEmpty) {
      final itemWords = item.text
          .toLowerCase()
          .split(RegExp(r'[^a-z0-9]+'))
          .where((w) => w.length >= 3)
          .toSet();
      score += targetWords.intersection(itemWords).length * 9.0;
    }
    score += (item.likesCount * 0.15) + (item.viewsCount * 0.005);
    scored.add((post: item, score: score));
  }

  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.take(limit).map((e) => e.post).toList();
}

class SavedAccountEntry {
  final EnnvoUser user;
  final int lastUsedMs;

  const SavedAccountEntry({
    required this.user,
    required this.lastUsedMs,
  });

  Map<String, dynamic> toMap() => {
        'user': user.toCacheMap(),
        'lastUsedMs': lastUsedMs,
      };

  factory SavedAccountEntry.fromMap(Map<String, dynamic> map) {
    final rawUser = map['user'];
    final userMap = rawUser is Map
        ? Map<String, dynamic>.from(rawUser)
        : Map<String, dynamic>.from(map);
    return SavedAccountEntry(
      user: EnnvoUser.fromMap(userMap),
      lastUsedMs: (map['lastUsedMs'] as num?)?.toInt() ?? 0,
    );
  }
}

String encodeSavedAccounts(List<SavedAccountEntry> entries) {
  return jsonEncode(entries.map((e) => e.toMap()).toList());
}

List<SavedAccountEntry> decodeSavedAccounts(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final out = <SavedAccountEntry>[];
    final seen = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      final entry = SavedAccountEntry.fromMap(Map<String, dynamic>.from(item));
      if (entry.user.uid.isEmpty || entry.user.isDemo || !seen.add(entry.user.uid)) {
        continue;
      }
      out.add(entry);
    }
    out.sort((a, b) => b.lastUsedMs.compareTo(a.lastUsedMs));
    return out;
  } catch (_) {
    return const [];
  }
}

List<SavedAccountEntry> upsertSavedAccount(
  List<SavedAccountEntry> entries,
  EnnvoUser user, {
  int? nowMs,
  int maxAccounts = 8,
}) {
  if (user.isDemo || user.uid.trim().isEmpty) return entries;
  final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final filtered = entries.where((e) => e.user.uid != user.uid && !e.user.isDemo).toList();
  filtered.insert(0, SavedAccountEntry(user: user, lastUsedMs: ts));
  filtered.sort((a, b) => b.lastUsedMs.compareTo(a.lastUsedMs));
  if (filtered.length > maxAccounts) {
    return filtered.sublist(0, maxAccounts);
  }
  return filtered;
}

List<SavedAccountEntry> removeSavedAccount(
  List<SavedAccountEntry> entries,
  String uid,
) {
  final target = uid.trim();
  if (target.isEmpty) return entries;
  return entries.where((e) => e.user.uid != target).toList();
}

String formatChatReceiptStatus(ChatMessage message, {String peerId = ''}) {
  if (message.status == 'sending') {
    return 'Sending';
  }
  if (message.status == 'failed') return 'Failed';
  final target = peerId.trim();
  final isSeen = message.status == 'seen' ||
      (target.isEmpty
          ? message.seenBy.isNotEmpty
          : message.seenBy.contains(target));
  if (isSeen) return 'Seen';
  final isDelivered = message.status == 'delivered' ||
      (target.isEmpty
          ? message.deliveredTo.isNotEmpty
          : message.deliveredTo.contains(target));
  if (isDelivered) return 'Delivered';
  return 'Sent';
}

/// Returns true when an active typing signal should be refreshed so it never expires (>6s) mid-sentence.
bool shouldRefreshTypingHeartbeat({
  required int lastSentMs,
  required int nowMs,
  int intervalMs = 3500,
}) {
  if (lastSentMs <= 0) return true;
  return (nowMs - lastSentMs) >= intervalMs;
}

({String text, bool truncated}) formatReelCaptionPreview(
  String raw, {
  bool expanded = false,
  int maxChars = 76,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (text: '', truncated: false);
  final singleLine = trimmed.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (singleLine.length <= maxChars) {
    return (text: expanded ? trimmed : singleLine, truncated: false);
  }
  if (expanded) {
    return (text: trimmed, truncated: true);
  }
  var cut = singleLine.substring(0, maxChars).trimRight();
  final lastSpace = cut.lastIndexOf(' ');
  if (lastSpace > (maxChars * 0.58).floor()) {
    cut = cut.substring(0, lastSpace).trimRight();
  }
  return (text: cut, truncated: true);
}

/// Returns true when two consecutive chat messages belong to the same visual bubble group.
bool areMessagesInSameGroup(
  ChatMessage? a,
  ChatMessage? b, {
  int maxGapSeconds = 180,
}) {
  if (a == null || b == null) return false;
  if (a.senderId.isEmpty || a.senderId != b.senderId) return false;
  final ta = a.createdAt;
  final tb = b.createdAt;
  if (ta == null || tb == null) return true;
  return ta.difference(tb).abs().inSeconds <= maxGapSeconds;
}

/// Deduplicates a list of users strictly by normalized UID while excluding [excludeUid].
List<EnnvoUser> deduplicateFriendsByUid(
  List<EnnvoUser> users, {
  String excludeUid = '',
}) {
  final selfNorm = excludeUid.trim().toLowerCase();
  final byKey = <String, EnnvoUser>{};
  for (final u in users) {
    final key = u.uid.trim().toLowerCase();
    if (key.isEmpty || key == selfNorm) continue;
    final prev = byKey[key];
    if (prev == null ||
        (prev.avatar.isEmpty && u.avatar.isNotEmpty) ||
        (!prev.isOnline && u.isOnline)) {
      byKey[key] = u;
    }
  }
  return byKey.values.toList();
}

/// Builds a sanitized storage key for Cloudflare R2 (`prefix/sanitized_name`).
String buildSanitizedR2Key(String pathPrefix, String filename) {
  final cleanPrefix = pathPrefix
      .trim()
      .replaceAll(RegExp(r'^/+|/+$'), '')
      .replaceAll(RegExp(r'[^a-zA-Z0-9/_-]'), '_');
  final rawName = filename.trim().isEmpty ? 'upload.bin' : filename.trim();
  final cleanName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final stamped = '${DateTime.now().millisecondsSinceEpoch}_$cleanName';
  return cleanPrefix.isEmpty ? stamped : '$cleanPrefix/$stamped';
}

/// Extracts real songs from public reels and posts, deduplicated by normalized title + artist.
List<EnnvoSongItem> extractSongsFromPosts(List<ReelPost> posts) {
  final byKey = <String, EnnvoSongItem>{};
  final order = <String>[];
  for (final p in posts) {
    final title = p.songTitle.trim();
    final url = (p.songUrl ?? '').trim();
    if (title.isEmpty && url.isEmpty) continue;
    final resolvedTitle = title.isNotEmpty ? title : 'Original Audio';
    final resolvedArtist = p.songArtist.trim().isNotEmpty
        ? p.songArtist.trim()
        : (p.authorName.trim().isNotEmpty ? p.authorName.trim() : 'Ennvo Creator');
    final item = EnnvoSongItem(
      id: 'post_${p.id}',
      title: resolvedTitle,
      artist: resolvedArtist,
      coverUrl: (p.thumbnailUrl ?? '').trim().isNotEmpty
          ? p.thumbnailUrl!.trim()
          : p.authorAvatar,
      previewUrl: url,
      durationLabel: '0:30',
    );
    final key = item.normalizedKey;
    final prev = byKey[key];
    if (prev == null) {
      byKey[key] = item;
      order.add(key);
    } else if (prev.previewUrl.isEmpty && item.previewUrl.isNotEmpty) {
      byKey[key] = item;
    }
  }
  return order.map((k) => byKey[k]!).toList();
}

/// Only show the scrubbable timeline on Reels longer than 1 minute (> 60s).
bool shouldShowReelTimeline(Duration? duration) {
  if (duration == null) return false;
  return duration.inSeconds > 60;
}

/// Automatically infers a clean discovery category from caption, hashtags, and song metadata.
String autoCategorizeContent({
  required String text,
  String songTitle = '',
  String? currentCategory,
}) {
  final current = (currentCategory ?? '').trim();
  if (current.isNotEmpty && current.toLowerCase() != 'trending') {
    return current;
  }
  final hay = '${text.toLowerCase()} ${songTitle.toLowerCase()}';
  if (RegExp(r'(#music|song|beat|remix|lofi|acoustic|cover|concert|vocal|dj)').hasMatch(hay) ||
      (songTitle.trim().isNotEmpty && !songTitle.toLowerCase().startsWith('original audio'))) {
    return 'Music';
  }
  if (RegExp(r'(#tech|code|coding|flutter|android|ai|app|dev|software|laptop|phone|gadget)').hasMatch(hay)) {
    return 'Tech';
  }
  if (RegExp(r'(#game|gaming|pubg|valorant|freefire|esports|fps|gamer|stream)').hasMatch(hay)) {
    return 'Gaming';
  }
  if (RegExp(r'(#funny|comedy|meme|joke|prank|laugh|roast|haha)').hasMatch(hay)) {
    return 'Comedy';
  }
  if (RegExp(r'(#food|recipe|cook|biryani|coffee|tea|dinner|lunch|cafe|streetfood)').hasMatch(hay)) {
    return 'Food';
  }
  if (RegExp(r'(#travel|trip|tour|sunset|sky|mountain|beach|dhaka|explore|nature)').hasMatch(hay)) {
    return 'Travel';
  }
  if (RegExp(r'(#fashion|outfit|vlog|lifestyle|morning|fitness|gym|ootd|style)').hasMatch(hay)) {
    return 'Lifestyle';
  }
  return 'Trending';
}

bool isUserBlockedBetween(EnnvoUser viewer, EnnvoUser? target) {
  if (target == null) return false;
  if (viewer.blockedUserIds.contains(target.uid)) return true;
  if (target.blockedUserIds.contains(viewer.uid)) return true;
  return false;
}

bool canViewPrivateAccount({
  required EnnvoUser viewer,
  required EnnvoUser target,
  required bool isFollowing,
}) {
  if (target.uid == viewer.uid) return true;
  if (target.isDeactivated) return false;
  if (isUserBlockedBetween(viewer, target)) return false;
  if (!target.isPrivate) return true;
  return isFollowing;
}

bool canMessageWithPolicy({
  required EnnvoUser sender,
  required EnnvoUser recipient,
  required String recipientMessagePolicy,
  required bool senderFollowsRecipient,
  required bool recipientFollowsSender,
}) {
  if (isUserBlockedBetween(sender, recipient)) return false;
  final policy = recipientMessagePolicy.trim().toLowerCase();
  if (policy == 'nobody' || policy == 'no_one' || policy == 'none') return false;
  if (policy == 'followers' || policy == 'friends') {
    return senderFollowsRecipient || recipientFollowsSender;
  }
  return true;
}

bool canCommentWithPolicy({
  required EnnvoUser viewer,
  required EnnvoUser? author,
  required String authorCommentPolicy,
  required bool viewerFollowsAuthor,
}) {
  if (author != null && author.uid == viewer.uid) return true;
  if (author != null && isUserBlockedBetween(viewer, author)) return false;
  final policy = authorCommentPolicy.trim().toLowerCase();
  if (policy == 'nobody' || policy == 'no_one' || policy == 'none') return false;
  if (policy == 'followers' || policy == 'friends') return viewerFollowsAuthor;
  return true;
}

bool _isSensitiveText(String text) {
  final lower = text.toLowerCase();
  return lower.contains('#nsfw') ||
      lower.contains('#18+') ||
      lower.contains('gore') ||
      lower.contains('explicit');
}

/// Personalized Feed algorithm ranking posts by freshness, relationships,
/// engagement velocity, mood weights, and privacy/block enforcement.
List<ReelPost> rankFeedPosts({
  required List<ReelPost> posts,
  required EnnvoUser viewer,
  Set<String> followingIds = const {},
  Map<String, double> moodWeights = const {},
  Map<String, EnnvoUser> liveUsers = const {},
  bool filterSensitive = true,
}) {
  final now = DateTime.now();
  final scored = <({ReelPost post, double score})>[];

  for (final p in posts) {
    final author = liveUsers[p.authorId];
    if (viewer.blockedUserIds.contains(p.authorId)) continue;
    if (author != null) {
      if (author.isDeactivated) continue;
      if (author.blockedUserIds.contains(viewer.uid)) continue;
      if (author.isPrivate &&
          p.authorId != viewer.uid &&
          !followingIds.contains(p.authorId)) {
        continue;
      }
    }
    if (filterSensitive && _isSensitiveText(p.text)) continue;

    final ageHours = p.createdAt != null
        ? (now.difference(p.createdAt!).inMinutes / 60.0).clamp(0.0, 240.0)
        : 12.0;
    final freshness = 140.0 / (1.0 + (ageHours * 0.25));
    final followBoost = p.authorId == viewer.uid
        ? 45.0
        : (followingIds.contains(p.authorId) ? 55.0 : 0.0);
    final engagement = (p.likesCount * 0.9) +
        (p.commentsCount * 2.2) +
        (p.repostsCount * 2.5) +
        (p.favoritesCount * 1.4);
    final cat = autoCategorizeContent(
      text: p.text,
      songTitle: p.songTitle,
      currentCategory: p.category,
    ).toLowerCase();
    final moodScore = (moodWeights[cat] ?? 0.0) * 14.0 +
        (moodWeights['author:${p.authorId}'] ?? 0.0) * 10.0;

    scored.add((
      post: p,
      score: freshness + followBoost + engagement + moodScore + (p.isPromoted ? 25.0 : 0.0),
    ));
  }

  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.map((e) => e.post).toList();
}

double clampPinchZoomScale(double scale, {double min = 1.0, double max = 3.2}) {
  if (scale.isNaN || scale.isInfinite) return min;
  if (scale < min) return min;
  if (scale > max) return max;
  return scale;
}

Offset clampPinchPanOffset({
  required Offset pan,
  required double scale,
  required Size viewport,
}) {
  if (scale <= 1.01) return Offset.zero;
  final maxX = ((viewport.width * (scale - 1.0)) / 2.0).clamp(0.0, viewport.width);
  final maxY = ((viewport.height * (scale - 1.0)) / 2.0).clamp(0.0, viewport.height);
  return Offset(
    pan.dx.clamp(-maxX, maxX),
    pan.dy.clamp(-maxY, maxY),
  );
}

String normalizeCrossPlatformCallStatus(String? rawStatus) {
  final s = (rawStatus ?? '').trim().toLowerCase();
  switch (s) {
    case 'connected':
    case 'accepted':
      return 'accepted';
    case 'declined':
    case 'rejected':
      return 'rejected';
    case 'ended':
      return 'ended';
    case 'calling':
      return 'calling';
    case 'reconnecting':
      return 'reconnecting';
    default:
      return 'ringing';
  }
}

String resolveEnnvoApiEndpoint(String baseUrl, String path) {
  final rawBase = baseUrl.trim().isEmpty ? 'https://ennvo.vercel.app' : baseUrl.trim();
  final cleanBase = rawBase.replaceAll(RegExp(r'/+$'), '');
  final cleanPath = path.startsWith('/') ? path : '/$path';
  return '$cleanBase$cleanPath';
}

/// Strictly separates Activity alerts (likes, comments, reposts, mentions, follows)
/// from Chat messages and Voice/Video call events so chats/calls never leak into Activity.
bool isPureActivityNotificationType(String? rawType) {
  final t = (rawType ?? '').trim().toLowerCase();
  if (t.isEmpty) return false;
  return t != 'message' &&
      t != 'chat' &&
      t != 'dm' &&
      t != 'call' &&
      t != 'missed_call' &&
      t != 'video_call' &&
      t != 'audio_call';
}

/// Deduplicates group participant UIDs while ensuring [selfUid] is always included once.
List<String> deduplicateMemberUids(String selfUid, Iterable<String> memberUids) {
  final seen = <String>{};
  final out = <String>[];
  final cleanSelf = selfUid.trim();
  if (cleanSelf.isNotEmpty && seen.add(cleanSelf)) {
    out.add(cleanSelf);
  }
  for (final raw in memberUids) {
    final clean = raw.trim();
    if (clean.isNotEmpty && seen.add(clean)) {
      out.add(clean);
    }
  }
  return out;
}

/// Merges two Firestore call queries (`receiverId` and `recipientId`) without either query
/// wiping the other's results, returning the most recent active ringing call within 75s.
CallSession? mergeIncomingCallSnapshots(
  Map<String, CallSession> byReceiverId,
  Map<String, CallSession> byRecipientId, {
  DateTime? now,
  Set<String> blockedCallerIds = const {},
}) {
  final merged = <String, CallSession>{
    ...byReceiverId,
    ...byRecipientId,
  };
  final ref = now ?? DateTime.now();
  final active = merged.values.where((c) {
    if (!c.isRinging) return false;
    if (blockedCallerIds.contains(c.callerId)) return false;
    final ts = c.createdAt;
    if (ts == null) return true;
    return ref.difference(ts).inSeconds.abs() <= 75;
  }).toList()
    ..sort((a, b) {
      final ta = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final tb = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return tb.compareTo(ta);
    });
  return active.isEmpty ? null : active.first;
}

/// Separates genuine Friends (mutual/follow connections & active chat peers) from
/// non-friend directory Creators while hiding blocked, deactivated, hidden, and demo users.
({List<EnnvoUser> friends, List<EnnvoUser> creators}) classifyChatContacts({
  required EnnvoUser currentUser,
  required Iterable<EnnvoUser> candidates,
  required Set<String> friendIdsLower,
  required Set<String> conversationPeerIdsLower,
  Set<String> hiddenIds = const {},
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final selfNorm = currentUser.uid.trim().toLowerCase();
  final deduped = deduplicateFriendsByUid(candidates.toList(), excludeUid: currentUser.uid);

  final friends = <EnnvoUser>[];
  final creators = <EnnvoUser>[];

  for (final u in deduped) {
    final uidNorm = u.uid.trim().toLowerCase();
    if (uidNorm.isEmpty || uidNorm == selfNorm) continue;
    if (!currentUser.isDemo && (u.isDemo || uidNorm.startsWith('demo-'))) continue;
    if (u.isDeactivated || hiddenIds.contains(u.uid) || isUserBlockedBetween(currentUser, u)) {
      continue;
    }

    final isFriend = friendIdsLower.contains(uidNorm) || conversationPeerIdsLower.contains(uidNorm);
    if (q.isNotEmpty) {
      final matches = u.name.toLowerCase().contains(q) || u.username.toLowerCase().contains(q);
      if (!matches) continue;
    } else if (!isFriend && conversationPeerIdsLower.contains(uidNorm)) {
      continue;
    }

    if (isFriend) {
      friends.add(u);
    } else {
      creators.add(u);
    }
  }

  return (friends: friends, creators: creators);
}

String formatFriendlyFirestoreError(
  Object error, {
  String fallback = 'Could not complete action. Please check connection and try again.',
}) {
  final raw = error.toString().toLowerCase();
  if (raw.contains('permission-denied') || raw.contains('permission_denied')) {
    return 'Session permission denied. Please log out and log back in, or check account access.';
  }
  if (raw.contains('unavailable') || raw.contains('network') || raw.contains('socket')) {
    return 'Network unavailable. Please check your internet connection.';
  }
  if (raw.contains('deadline-exceeded') || raw.contains('timeout')) {
    return 'Connection timed out. Please try again.';
  }
  if (raw.contains('blocked')) {
    return 'Action unavailable because one account is blocked.';
  }
  return fallback;
}

/// Decides whether an incoming event should render an in-app banner, a status-bar
/// push notification, or neither (Instagram/TikTok/WhatsApp foreground separation).
({bool showInAppBanner, bool showSystemPush}) resolveNotificationDisplayMode({
  required bool isAppInForeground,
  required bool notifInAppEnabled,
  required bool isActiveConversation,
  required bool kindEnabled,
}) {
  if (!kindEnabled || isActiveConversation) {
    return (showInAppBanner: false, showSystemPush: false);
  }
  if (isAppInForeground) {
    return (showInAppBanner: notifInAppEnabled, showSystemPush: false);
  }
  return (showInAppBanner: false, showSystemPush: true);
}

/// Story comments/replies overlaid on the story screen are visible strictly to the owner.
bool shouldShowStoryCommentsOnScreen({
  required String storyAuthorId,
  required String viewerUid,
}) {
  final author = storyAuthorId.trim();
  final viewer = viewerUid.trim();
  if (author.isEmpty || viewer.isEmpty) return false;
  return author == viewer;
}

/// Computes Messages list right-side time & unread badge ordering:
/// when unread > 0, time sits LEFT of the unread counter and text is bold;
/// when unread == 0 (seen), counter disappears and time moves to the right edge.
({bool isBold, bool showCounter, bool timeLeftOfCounter}) resolveConversationRowState({
  required int unreadCount,
}) {
  final hasUnread = unreadCount > 0;
  return (
    isBold: hasUnread,
    showCounter: hasUnread,
    timeLeftOfCounter: hasUnread,
  );
}

/// Builds a pipe-safe URI-encoded payload string for Activity notifications so tapping
/// navigates straight to the exact reel, post, comment, or profile.
String encodeActivityNotificationPayload({
  required String type,
  String targetType = '',
  String postId = '',
  String actorId = '',
  String actorName = '',
  String actorAvatar = '',
  String commentId = '',
  String parentId = '',
  String postMedia = '',
}) {
  final parts = [
    Uri.encodeComponent(type),
    Uri.encodeComponent(targetType),
    Uri.encodeComponent(postId),
    Uri.encodeComponent(actorId),
    Uri.encodeComponent(actorName),
    Uri.encodeComponent(actorAvatar),
    Uri.encodeComponent(commentId),
    Uri.encodeComponent(parentId),
    Uri.encodeComponent(postMedia),
  ];
  return 'act:${parts.join('|')}';
}

Map<String, String> decodeActivityNotificationPayload(String raw) {
  final stripped = raw.startsWith('act:') ? raw.substring(4) : raw;
  final parts = stripped.split('|');
  String safeGet(int i) {
    if (i >= parts.length) return '';
    try {
      return Uri.decodeComponent(parts[i]);
    } catch (_) {
      return parts[i];
    }
  }

  if (parts.length <= 1) {
    return {
      'type': '',
      'targetType': '',
      'postId': safeGet(0),
      'actorId': '',
      'actorName': '',
      'actorAvatar': '',
      'commentId': '',
      'parentId': '',
      'postMedia': '',
    };
  }
  return {
    'type': safeGet(0),
    'targetType': safeGet(1),
    'postId': safeGet(2),
    'actorId': safeGet(3),
    'actorName': safeGet(4),
    'actorAvatar': safeGet(5),
    'commentId': safeGet(6),
    'parentId': safeGet(7),
    'postMedia': safeGet(8),
  };
}

String encodeSongNotificationPayload({
  required String songId,
  String commentId = '',
}) {
  return 'song:${Uri.encodeComponent(songId.trim())}|${Uri.encodeComponent(commentId.trim())}';
}

Map<String, String> decodeSongNotificationPayload(String raw) {
  final stripped = raw.startsWith('song:') ? raw.substring(5) : raw;
  final parts = stripped.split('|');
  String safeGet(int i) {
    if (i >= parts.length) return '';
    try {
      return Uri.decodeComponent(parts[i]);
    } catch (_) {
      return parts[i];
    }
  }

  return {
    'songId': safeGet(0),
    'commentId': safeGet(1),
  };
}

/// Sorts messages oldest -> newest while keeping null serverTimestamp local pending
/// writes strictly at the end (newest) so sent messages never jump backwards.
List<ChatMessage> sortChatMessagesAscending(List<ChatMessage> messages) {
  final fallbackBase = DateTime.now().millisecondsSinceEpoch;
  final indexed = messages.asMap().entries.toList();
  indexed.sort((a, b) {
    final ta = a.value.createdAt?.millisecondsSinceEpoch ?? (fallbackBase + 100000 + a.key);
    final tb = b.value.createdAt?.millisecondsSinceEpoch ?? (fallbackBase + 100000 + b.key);
    if (ta != tb) return ta.compareTo(tb);
    return a.key.compareTo(b.key);
  });
  return indexed.map((e) => e.value).toList();
}

/// Reconciles optimistic local messages against remote Firestore snapshots using both
/// doc ID / clientMessageId and content signature fallback so sent messages never stall
/// in "Sending" status or appear twice.
List<ChatMessage> reconcileOptimisticMessages({
  required List<ChatMessage> remote,
  required List<ChatMessage> optimistic,
}) {
  if (optimistic.isEmpty) return remote;
  final remoteIds = <String>{};
  final remoteClientIds = <String>{};
  final remoteSigs = <String>{};
  for (final m in remote) {
    if (m.id.isNotEmpty) remoteIds.add(m.id);
    final cid = (m.clientMessageId ?? '').trim();
    if (cid.isNotEmpty) remoteClientIds.add(cid);
    remoteSigs.add('${m.senderId}:${m.type}:${m.content}:${m.mediaUrl ?? ''}');
  }

  final pending = <ChatMessage>[];
  for (final o in optimistic) {
    final oid = o.id.trim();
    final ocid = (o.clientMessageId ?? '').trim();
    final sig = '${o.senderId}:${o.type}:${o.content}:${o.mediaUrl ?? ''}';
    final matched = (oid.isNotEmpty && (remoteIds.contains(oid) || remoteClientIds.contains(oid))) ||
        (ocid.isNotEmpty && (remoteIds.contains(ocid) || remoteClientIds.contains(ocid))) ||
        (o.status != 'failed' && remoteSigs.contains(sig));
    if (!matched) {
      pending.add(o);
    }
  }
  if (pending.isEmpty) return remote;
  return [...remote, ...pending];
}

/// Controls whether a song/video audio track can be remixed/used in Reels/Stories.
/// Creators can restrict remixing (`allowRemix: false`), while always retaining
/// full access to their own original track.
bool canRemixSong({
  required bool allowRemix,
  required String ownerId,
  required String viewerId,
}) {
  if (allowRemix) return true;
  final owner = ownerId.trim();
  final viewer = viewerId.trim();
  if (owner.isNotEmpty && viewer.isNotEmpty && owner == viewer) return true;
  return false;
}

/// Filters and ranks Song Lab tracks by tab (`trending` | `for_you` | `following` | `my_songs`)
/// and live search query.
List<EnnvoSongTrack> filterAndSortSongLabTracks({
  required List<EnnvoSongTrack> tracks,
  required String tab,
  required String viewerId,
  Set<String> followingIds = const {},
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final normalizedTab = tab.trim().toLowerCase();

  var filtered = tracks.where((t) {
    if (normalizedTab == 'following') {
      if (t.authorId.isEmpty || (!followingIds.contains(t.authorId) && t.authorId != viewerId)) {
        return false;
      }
    } else if (normalizedTab == 'my_songs') {
      if (viewerId.isEmpty || t.authorId != viewerId) {
        return false;
      }
    }
    if (q.isNotEmpty) {
      final hay = '${t.title} ${t.artist} ${t.authorName} ${t.category}'.toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }).toList();

  filtered.sort((a, b) {
    if (normalizedTab == 'my_songs') {
      final ta = a.createdAt?.millisecondsSinceEpoch ?? 0;
      final tb = b.createdAt?.millisecondsSinceEpoch ?? 0;
      return tb.compareTo(ta);
    }
    if (normalizedTab == 'for_you') {
      final aFollow = followingIds.contains(a.authorId) ? 180.0 : 0.0;
      final bFollow = followingIds.contains(b.authorId) ? 180.0 : 0.0;
      final sa = aFollow + (a.likesCount * 2.0) + (a.usesCount * 3.2) + (a.commentsCount * 1.5);
      final sb = bFollow + (b.likesCount * 2.0) + (b.usesCount * 3.2) + (b.commentsCount * 1.5);
      return sb.compareTo(sa);
    }
    final sa = (a.usesCount * 3.5) + (a.likesCount * 2.2) + (a.commentsCount * 1.4);
    final sb = (b.usesCount * 3.5) + (b.likesCount * 2.2) + (b.commentsCount * 1.4);
    if (sa != sb) return sb.compareTo(sa);
    final ta = a.createdAt?.millisecondsSinceEpoch ?? 0;
    final tb = b.createdAt?.millisecondsSinceEpoch ?? 0;
    return tb.compareTo(ta);
  });

  return filtered;
}


