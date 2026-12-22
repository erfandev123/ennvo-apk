import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ennvo_app/models/photo_lab_item.dart';
import 'package:ennvo_app/models/song_track.dart';
import 'package:ennvo_app/models/chat_models.dart';
import 'package:ennvo_app/models/ennvo_user.dart';
import 'package:ennvo_app/models/reel_post.dart';
import 'package:ennvo_app/models/story_item.dart';
import 'package:ennvo_app/utils/discovery_logic.dart';
import 'package:ennvo_app/utils/ennvo_formatters.dart';
import 'package:ennvo_app/services/drafts_and_songs_service.dart';
import 'package:ennvo_app/services/media_upload_service.dart';
import 'package:ennvo_app/services/reels_service.dart';
import 'package:ennvo_app/services/sticker_service.dart';

void main() {
  test('formatCompactCount formats thousands and millions cleanly', () {
    expect(formatCompactCount(-5), '0');
    expect(formatCompactCount(420), '420');
    expect(formatCompactCount(1450), '1.4K');
    expect(formatCompactCount(12500), '12K');
    expect(formatCompactCount(2500000), '2.5M');
  });

  test('sanitizeUsername strips invalid characters and preserves short fallback', () {
    expect(sanitizeUsername('Alex.Morgan@gmail.com'), 'alexmorgan');
    expect(sanitizeUsername('  Erfan_123 '), 'erfan_123');
    expect(sanitizeUsername('!', fallbackSeed: 'abc99'), 'user_abc99');
  });

  test('resolveLocationMeta matches preset Bangladesh & global cities', () {
    final loc = resolveLocationMeta('Dhaka, Bangladesh');
    expect(loc.city, 'Dhaka');
    expect(loc.country, 'Bangladesh');
    expect(loc.lat, closeTo(23.81, 0.05));
  });

  test('applyOptimisticToggle updates active boolean and clamps non-negative count', () {
    final liked = applyOptimisticToggle(currentActive: false, currentCount: 9);
    expect(liked.active, true);
    expect(liked.count, 10);

    final unliked = applyOptimisticToggle(currentActive: true, currentCount: 0);
    expect(unliked.active, false);
    expect(unliked.count, 0);
  });

  test('rankReelsFeed deduplicates, filters private & not-interested, and prioritizes promoted', () {
    final list = [
      const ReelPost(
        id: 'r1',
        authorId: 'u1',
        authorName: 'A',
        authorAvatar: '',
        text: 'Normal reel #music',
        media: ['https://example.com/1.mp4'],
        likesCount: 500,
      ),
      const ReelPost(
        id: 'r1',
        authorId: 'u1',
        authorName: 'A',
        authorAvatar: '',
        text: 'Duplicate',
        media: ['https://example.com/1.mp4'],
      ),
      const ReelPost(
        id: 'r2',
        authorId: 'u2',
        authorName: 'B',
        authorAvatar: '',
        text: 'Promoted reel',
        media: ['https://example.com/2.mp4'],
        isPromoted: true,
      ),
      const ReelPost(
        id: 'r3',
        authorId: 'u3',
        authorName: 'C',
        authorAvatar: '',
        text: 'Hidden private',
        media: ['https://example.com/3.mp4'],
        privacy: 'private',
      ),
      const ReelPost(
        id: 'r4',
        authorId: 'u4',
        authorName: 'D',
        authorAvatar: '',
        text: 'Muted reel',
        media: ['https://example.com/4.mp4'],
      ),
    ];

    final ranked = rankReelsFeed(
      list,
      seenIds: const {},
      notInterestedIds: const {'r4'},
    );

    expect(ranked.map((r) => r.id).toList(), ['r2', 'r1']);
  });

  test('haversineDistanceKm & rankNearbyUsers sort closest friends first within radius', () {
    const meLat = 23.8103; // Dhaka
    const meLng = 90.4125;
    final users = [
      const EnnvoUser(
        uid: 'me',
        name: 'Me',
        username: 'me',
        email: '',
        avatar: '',
        locationLat: meLat,
        locationLng: meLng,
      ),
      const EnnvoUser(
        uid: 'u-sylhet',
        name: 'Zara',
        username: 'zara',
        email: '',
        avatar: '',
        locationCity: 'Sylhet',
        locationLat: 24.8949,
        locationLng: 91.8687,
      ),
      const EnnvoUser(
        uid: 'u-cumilla',
        name: 'Rafi',
        username: 'rafi',
        email: '',
        avatar: '',
        locationCity: 'Cumilla',
        locationLat: 23.4607,
        locationLng: 91.1809,
      ),
    ];

    final allNearby = rankNearbyUsers(
      users: users,
      currentUid: 'me',
      myLat: meLat,
      myLng: meLng,
    );
    expect(allNearby.map((m) => m.user.uid).toList(), ['u-cumilla', 'u-sylhet']);

    final within100Km = rankNearbyUsers(
      users: users,
      currentUid: 'me',
      myLat: meLat,
      myLng: meLng,
      maxRadiusKm: 100.0,
    );
    expect(within100Km.map((m) => m.user.uid).toList(), ['u-cumilla']);
    expect(formatDistanceLabel(0.4), '< 1 km away');
    expect(formatDistanceLabel(4.25), '4.3 km away');
  });

  test('filterUsersByQuery & StoryItem expiry & ChatConversation display helpers work accurately', () {
    final users = [
      const EnnvoUser(uid: '1', name: 'Maya Lin', username: 'mayalin', email: '', avatar: '', location: 'Dhaka'),
      const EnnvoUser(uid: '2', name: 'Rafiul Islam', username: 'rafiul', email: '', avatar: '', location: 'Sylhet'),
    ];
    expect(filterUsersByQuery(users, 'maya').length, 1);
    expect(filterUsersByQuery(users, 'maya', excludeUid: '1').length, 0);

    final freshStory = StoryItem(
      id: 's1',
      authorId: '1',
      authorName: 'Maya',
      authorAvatar: '',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    );
    final oldStory = StoryItem(
      id: 's2',
      authorId: '1',
      authorName: 'Maya',
      authorAvatar: '',
      createdAt: DateTime.now().subtract(const Duration(hours: 25)),
    );
    expect(freshStory.isExpired, false);
    expect(oldStory.isExpired, true);

    const conv = ChatConversation(
      id: 'c1',
      participantIds: ['u1', 'u2'],
      participantNames: {'u1': 'Me', 'u2': 'Maya Lin'},
      unreadCount: {'u1': 3},
    );
    expect(conv.otherParticipantId('u1'), 'u2');
    expect(conv.displayTitle('u1'), 'Maya Lin');
    expect(conv.unreadFor('u1'), 3);
  });

  test('isDemoSectionAllowed restricts Demo users to Reels, Feed, Search, and read-only views', () {
    const demoUser = EnnvoUser(
      uid: 'demo-user-alex',
      name: 'Alex',
      username: 'alex',
      email: '',
      avatar: '',
      isDemo: true,
    );
    const realUser = EnnvoUser(
      uid: 'real-u1',
      name: 'Erfan',
      username: 'erfan',
      email: 'erfan@ennvo.app',
      avatar: '',
    );

    expect(isDemoSectionAllowed(demoUser, 'reels'), true);
    expect(isDemoSectionAllowed(demoUser, 'feed'), true);
    expect(isDemoSectionAllowed(demoUser, 'search'), true);
    expect(isDemoSectionAllowed(demoUser, 'profile'), false);
    expect(isDemoSectionAllowed(demoUser, 'messages'), false);
    expect(isDemoSectionAllowed(demoUser, 'create'), false);

    expect(isDemoSectionAllowed(realUser, 'profile'), true);
    expect(isDemoSectionAllowed(realUser, 'messages'), true);
    expect(isDemoSectionAllowed(realUser, 'create'), true);
  });

  test('validateSignUpStep enforces step-by-step name, contact, and matching passwords', () {
    expect(
      validateSignUpStep(step: 0, firstName: '', lastName: 'Dev', username: 'erfan'),
      isNotNull,
    );
    expect(
      validateSignUpStep(step: 0, firstName: 'Erfan', lastName: 'Dev', username: 'erfan_1'),
      isNull,
    );

    expect(validateSignUpStep(step: 1, contact: 'not_valid'), isNotNull);
    expect(validateSignUpStep(step: 1, contact: '+8801711223344'), isNull);
    expect(validateSignUpStep(step: 1, contact: 'erfan@gmail.com'), isNull);

    expect(
      validateSignUpStep(
        step: 2,
        password: 'secret1',
        confirmPassword: 'secret2',
        acceptTerms: true,
      ),
      'Passwords do not match',
    );
    expect(
      validateSignUpStep(
        step: 2,
        password: 'secret1',
        confirmPassword: 'secret1',
        acceptTerms: true,
      ),
      isNull,
    );
  });

  test('shouldShowWelcomeSplash only runs on first launch', () {
    expect(shouldShowWelcomeSplash(welcomeSeen: false), true);
    expect(shouldShowWelcomeSplash(welcomeSeen: true), false);
  });

  test('splitCaptionTokens highlights #hashtags separately from regular text', () {
    final tokens = splitCaptionTokens('Morning vibes #ennvo #music Dhaka');
    expect(tokens.where((t) => t.isHashtag).map((t) => t.text).toList(), ['#ennvo', '#music']);
    expect(tokens.map((t) => t.text).join(), 'Morning vibes #ennvo #music Dhaka');
  });

  test('orderShareFriends prioritizes recent Messages peers and excludes self', () {
    const friends = [
      EnnvoUser(uid: 'me', name: 'Me', username: 'me', email: '', avatar: ''),
      EnnvoUser(uid: 'u1', name: 'Maya', username: 'maya', email: '', avatar: ''),
      EnnvoUser(uid: 'u2', name: 'Rafi', username: 'rafi', email: '', avatar: ''),
      EnnvoUser(uid: 'u3', name: 'Sara', username: 'sara', email: '', avatar: ''),
    ];

    final ordered = orderShareFriends(friends, ['u3', 'u2'], excludeUid: 'me');
    expect(ordered.map((u) => u.uid).toList(), ['u3', 'u2', 'u1']);
  });

  test('filterVisibleCommentReplies shows only creator replies inline unless expanded', () {
    const replies = [
      ReelComment(id: 'c1', authorId: 'other1', authorName: 'A', authorAvatar: '', text: 'Nice'),
      ReelComment(id: 'c2', authorId: 'creator1', authorName: 'Host', authorAvatar: '', text: 'Thank you!'),
      ReelComment(id: 'c3', authorId: 'other2', authorName: 'B', authorAvatar: '', text: 'Agree'),
    ];

    final collapsed = filterVisibleCommentReplies(
      replies: replies,
      creatorId: 'creator1',
      expanded: false,
    );
    expect(collapsed.visible.map((c) => c.id).toList(), ['c2']);
    expect(collapsed.hiddenCount, 2);

    final expanded = filterVisibleCommentReplies(
      replies: replies,
      creatorId: 'creator1',
      expanded: true,
    );
    expect(expanded.visible.length, 3);
    expect(expanded.hiddenCount, 0);
  });

  test('shouldScrollMarqueeText, buildAutoUsername, and formatReverseGeocodedLocation behave cleanly', () {
    expect(shouldScrollMarqueeText(textWidth: 140, maxWidth: 160), false);
    expect(shouldScrollMarqueeText(textWidth: 210, maxWidth: 160), true);

    expect(buildAutoUsername('Rita', 'Akter'), 'ritaakter');
    expect(buildAutoUsername('Md. Rafiul', 'Islam 99'), 'mdrafiulislam99');

    expect(
      formatReverseGeocodedLocation(
        villageOrArea: 'Dhanmondi',
        districtOrCity: 'Dhaka',
        country: 'Bangladesh',
      ),
      'Dhanmondi, Dhaka, Bangladesh',
    );
    expect(
      formatReverseGeocodedLocation(
        villageOrArea: 'Dhaka',
        districtOrCity: 'Dhaka',
        country: 'Bangladesh',
      ),
      'Dhaka, Bangladesh',
    );
  });

  test('resolveBackNavigationAction handles comments, non-home tabs, and double-back exit', () {
    expect(
      resolveBackNavigationAction(
        currentTabIndex: 0,
        reelsCommentsOpen: true,
        nowMs: 1000,
      ),
      BackNavigationAction.closeComments,
    );
    expect(
      resolveBackNavigationAction(
        currentTabIndex: 1,
        reelsCommentsOpen: false,
        nowMs: 1000,
      ),
      BackNavigationAction.goHome,
    );
    expect(
      resolveBackNavigationAction(
        currentTabIndex: 0,
        reelsCommentsOpen: false,
        nowMs: 5000,
        lastBackPressMs: null,
      ),
      BackNavigationAction.warnExit,
    );
    expect(
      resolveBackNavigationAction(
        currentTabIndex: 0,
        reelsCommentsOpen: false,
        nowMs: 6200,
        lastBackPressMs: 5000,
      ),
      BackNavigationAction.exitApp,
    );
  });

  test('EnnvoSongItem & EnnvoDraftItem serialize cleanly and normalize song keys', () {
    const song = EnnvoSongItem(
      id: 'itunes-101',
      title: '  Sunset Beats ',
      artist: 'Lofi Chill ',
      coverUrl: 'https://example.com/art.jpg',
      previewUrl: 'https://example.com/preview.m4a',
      durationLabel: '0:30',
    );
    expect(song.normalizedKey, 'sunset beats__lofi chill');

    final decodedSong = EnnvoSongItem.fromMap(song.toMap());
    expect(decodedSong.id, 'itunes-101');
    expect(decodedSong.previewUrl, 'https://example.com/preview.m4a');

    final now = DateTime.fromMillisecondsSinceEpoch(1760000000000);
    final draft = EnnvoDraftItem(
      id: 'draft-1',
      kind: 'story',
      mediaMode: 'text',
      title: 'Good morning Dhaka!',
      photoDataUris: const ['data:image/jpeg;base64,abc'],
      bgColor: '#2563EB',
      songTitle: 'Blue Sky',
      songArtist: 'Ennvo',
      songUrl: 'https://example.com/song.m4a',
      location: 'Dhaka, Bangladesh',
      mentions: const ['rafi', 'maya'],
      privacy: 'friends',
      allowComments: false,
      allowReposts: false,
      hideLikeCount: true,
      updatedAt: now,
    );
    final roundTrip = EnnvoDraftItem.fromMap(draft.toMap());
    expect(roundTrip.id, 'draft-1');
    expect(roundTrip.kind, 'story');
    expect(roundTrip.mediaMode, 'text');
    expect(roundTrip.title, 'Good morning Dhaka!');
    expect(roundTrip.photoDataUris, ['data:image/jpeg;base64,abc']);
    expect(roundTrip.songUrl, 'https://example.com/song.m4a');
    expect(roundTrip.mentions, ['rafi', 'maya']);
    expect(roundTrip.privacy, 'friends');
    expect(roundTrip.allowComments, false);
    expect(roundTrip.allowReposts, false);
    expect(roundTrip.hideLikeCount, true);
    expect(roundTrip.updatedAt, now);
  });

  test('ReelPost, StoryItem, and EnnvoUser preserve v2.2.0 formatting, songUrl, and presence fields', () {
    final post = ReelPost.fromMap({
      'id': 'p-220',
      'authorId': 'u1',
      'authorName': 'Erfan',
      'text': 'Big statement!',
      'type': 'post',
      'bgColor': '#0F172A',
      'songTitle': 'Skyline',
      'songArtist': 'Metro',
      'songUrl': 'https://example.com/sky.m4a',
      'allowReposts': false,
      'bigTextBold': true,
      'bigTextItalic': true,
      'bigTextAlign': 'left',
      'bigTextScale': 1.25,
    });
    expect(post.allowReposts, false);
    expect(post.songUrl, 'https://example.com/sky.m4a');
    expect(post.bigTextBold, true);
    expect(post.bigTextItalic, true);
    expect(post.bigTextAlign, 'left');
    expect(post.bigTextScale, 1.25);

    final cached = ReelPost.fromMap(post.toCacheMap());
    expect(cached.allowReposts, false);
    expect(cached.bigTextBold, true);
    expect(cached.bigTextItalic, true);
    expect(cached.bigTextAlign, 'left');
    expect(cached.bigTextScale, 1.25);

    final story = StoryItem.fromMap({
      'id': 'st-1',
      'authorId': 'u1',
      'authorName': 'Erfan',
      'mediaType': 'text',
      'text': 'On air now',
      'songTitle': 'Dhaka Rain',
      'songArtist': 'City Ambient',
      'songUrl': 'https://example.com/rain.m4a',
    });
    expect(story.songTitle, 'Dhaka Rain');
    expect(story.songUrl, 'https://example.com/rain.m4a');

    final user = EnnvoUser.fromMap({
      'uid': 'u1',
      'name': 'Erfan',
      'username': 'erfan',
      'privacyMode': 'private',
      'statusNote': 'Shipping v2.2.0',
    });
    expect(user.privacyMode, 'private');
    expect(user.statusNote, 'Shipping v2.2.0');
    final updatedUser = user.copyWith(privacyMode: 'public', statusNote: 'Online');
    expect(updatedUser.privacyMode, 'public');
    expect(updatedUser.statusNote, 'Online');
  });

  test('rankReelsFeed prioritizes user mood categories and suppresses Not Interested creators/categories', () {
    const musicReel = ReelPost(
      id: 'm1',
      authorId: 'a_music',
      authorName: 'Zara',
      authorAvatar: '',
      text: 'Acoustic guitar night #music',
      media: ['https://example.com/m1.mp4'],
      category: 'Music',
      likesCount: 50,
    );
    const comedyReel = ReelPost(
      id: 'c1',
      authorId: 'a_comedy',
      authorName: 'Hasan',
      authorAvatar: '',
      text: 'Street prank #comedy',
      media: ['https://example.com/c1.mp4'],
      category: 'Comedy',
      likesCount: 250,
    );
    const techReel = ReelPost(
      id: 't1',
      authorId: 'a_tech',
      authorName: 'Rafi',
      authorAvatar: '',
      text: 'Flutter UI deep dive #tech',
      media: ['https://example.com/t1.mp4'],
      category: 'Tech',
      likesCount: 90,
    );

    final moodRanked = rankReelsFeed(
      const [comedyReel, techReel, musicReel],
      seenIds: const {},
      notInterestedIds: const {},
      moodWeights: const {'music': 4.5, 'comedy': -1.0},
      suppressedAuthors: const {'a_comedy'},
    );
    expect(moodRanked.first.id, 'm1');
    expect(moodRanked.last.id, 'c1');

    final updatedMood = applyMoodSignalUpdate(
      const {'music': 5.5},
      reel: musicReel,
      delta: 1.5,
    );
    expect(updatedMood['music'], 6.0);
    expect(updatedMood['author:a_music'], greaterThan(1.0));
  });

  test('formatActivityBody produces accurate Web Ennvo wording across all notification types', () {
    expect(formatActivityBody(type: 'like', targetType: 'reel'), 'liked your reel');
    expect(formatActivityBody(type: 'like', targetType: 'video'), 'liked your video');
    expect(formatActivityBody(type: 'comment_reply'), 'replied to your comment');
    expect(formatActivityBody(type: 'comment_mention'), 'mentioned you in a comment');
    expect(formatActivityBody(type: 'reel_mention'), 'mentioned you in a reel');
    expect(formatActivityBody(type: 'repost_like'), 'liked your repost');
    expect(formatActivityBody(type: 'repost_reply'), 'replied to your repost');
    expect(formatActivityBody(type: 'comment_like'), 'liked your comment');
    expect(formatActivityBody(type: 'story_like'), 'liked your story');
    expect(formatActivityBody(type: 'story_reply'), 'replied to your story');
    expect(formatActivityBody(type: 'save', targetType: 'reel'), 'saved your reel');
    expect(formatActivityBody(type: 'follow'), 'started following you');
  });

  test('matchStickersForInput suggests relevant live stickers by keyword & title', () {
    final catalog = EnnvoStickerService.builtInStickers;
    final fireMatches = matchStickersForInput('that is fire', catalog);
    expect(fireMatches.any((s) => s.id == 'stk-fire'), true);

    final hiMatches = matchStickersForInput('hello', catalog);
    expect(hiMatches.any((s) => s.id == 'stk-hi'), true);

    expect(matchStickersForInput('', catalog), isEmpty);
  });

  test('EnnvoUser parses CEO, Creator, Verified badges, highlights, and blocked users', () {
    final ceo = EnnvoUser.fromMap({
      'uid': 'u-ceo',
      'name': 'Erfan',
      'username': 'erfan',
      'role': 'ceo',
      'highlights': ['https://cdn.example.com/h1.jpg'],
      'blockedUserIds': ['bad-u1'],
    });
    expect(ceo.isCeo, true);
    expect(ceo.isVerified, true);
    expect(ceo.highlights, ['https://cdn.example.com/h1.jpg']);
    expect(ceo.blockedUserIds, ['bad-u1']);

    final creator = EnnvoUser.fromMap({
      'uid': 'u-cr',
      'name': 'Maya',
      'username': 'maya',
      'role': 'creator',
      'isVerified': true,
    });
    expect(creator.isCreator, true);
    expect(creator.isVerified, true);
    expect(creator.isCeo, false);

    final ordinaryEnnvo = EnnvoUser.fromMap({
      'uid': 'u-ord',
      'name': 'User',
      'username': 'ennvo',
    });
    expect(ordinaryEnnvo.isCeo, false);
    expect(ordinaryEnnvo.isVerified, false);

    final explicitlyDemotedErfan = EnnvoUser.fromMap({
      'uid': 'u-e2',
      'name': 'Erfan',
      'username': 'erfan',
      'isCeo': false,
    });
    expect(explicitlyDemotedErfan.isCeo, false);
  });

  test('isReservedUsername and canClaimUsername protect official handles', () {
    expect(isReservedUsername('ennvo'), true);
    expect(isReservedUsername('erfan'), true);
    expect(isReservedUsername('admin'), true);
    expect(isReservedUsername('support'), true);
    expect(isReservedUsername('ennvoofficial'), true);
    expect(isReservedUsername('rafi_dev'), false);

    expect(canClaimUsername('ennvo'), false);
    expect(canClaimUsername('ennvo', isCeo: true), true);
    expect(canClaimUsername('support', existingUsername: 'support'), true);
    expect(canClaimUsername('maya_bd'), true);
    expect(validateSignUpStep(step: 0, firstName: 'Fake', lastName: 'Account', username: 'ennvo'), isNotNull);
  });

  test('detectImageMimeType identifies PNG, WebP, GIF, and JPEG magic bytes accurately', () {
    expect(detectImageMimeType(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D])), 'image/png');
    expect(
      detectImageMimeType(Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
      'image/webp',
    );
    expect(detectImageMimeType(Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39])), 'image/gif');
    expect(detectImageMimeType(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
  });

  test('computeReelGlassBottomInsets keeps Glass Nav reel overlay compactly positioned above nav pill', () {
    final glassInsets = computeReelGlassBottomInsets(
      hasFloatingGlassNav: true,
      showExternalCommentBar: false,
      sysBottom: 24.0,
    );
    expect(glassInsets.timelineBottom, 100.0);
    expect(glassInsets.bottomClearance, 116.0);

    final externalInsets = computeReelGlassBottomInsets(
      hasFloatingGlassNav: false,
      showExternalCommentBar: true,
      sysBottom: 16.0,
    );
    expect(externalInsets.timelineBottom, 70.0);
    expect(externalInsets.bottomClearance, 78.0);

    final defaultInsets = computeReelGlassBottomInsets(
      hasFloatingGlassNav: false,
      showExternalCommentBar: false,
      sysBottom: 24.0,
    );
    expect(defaultInsets.timelineBottom, 0.0);
    expect(defaultInsets.bottomClearance, 10.0);
  });

  test('splitRichTextTokens & extractMentionHandles identify #hashtags and @mentions', () {
    final tokens = splitRichTextTokens('Shoutout to @Maya_Lin and @rafi.dev for #ennvo #flutter!');
    expect(tokens.where((t) => t.isMention).map((t) => t.text).toList(), ['@Maya_Lin', '@rafi.dev']);
    expect(tokens.where((t) => t.isHashtag).map((t) => t.text).toList(), ['#ennvo', '#flutter']);
    expect(tokens.map((t) => t.text).join(), 'Shoutout to @Maya_Lin and @rafi.dev for #ennvo #flutter!');

    expect(
      extractMentionHandles('Hi @Maya_Lin, cc @maya_lin & @Rafi.Dev!'),
      ['maya_lin', 'rafi.dev'],
    );
    expect(extractMentionHandles(''), isEmpty);
  });

  test('filterVisibleRepostReplies collapses replies by default and reveals all when expanded', () {
    const replies = [
      ReelRepostReply(id: 'rr1', authorId: 'u1', authorName: 'Maya', authorAvatar: '', text: 'Love this!'),
      ReelRepostReply(id: 'rr2', authorId: 'u2', authorName: 'Rafi', authorAvatar: '', text: 'Same here!'),
    ];

    final collapsed = filterVisibleRepostReplies(replies: replies, expanded: false);
    expect(collapsed.visible, isEmpty);
    expect(collapsed.hiddenCount, 2);

    final expanded = filterVisibleRepostReplies(replies: replies, expanded: true);
    expect(expanded.visible.map((r) => r.id).toList(), ['rr1', 'rr2']);
    expect(expanded.hiddenCount, 0);
  });

  test('computeProfileTotalLikes sums non-negative likes across profile posts', () {
    const posts = [
      ReelPost(id: 'p1', authorId: 'u1', authorName: 'Me', authorAvatar: '', text: 'A', media: [], likesCount: 120),
      ReelPost(id: 'p2', authorId: 'u1', authorName: 'Me', authorAvatar: '', text: 'B', media: [], likesCount: 30),
      ReelPost(id: 'p3', authorId: 'u1', authorName: 'Me', authorAvatar: '', text: 'C', media: [], likesCount: -5),
    ];
    expect(computeProfileTotalLikes(posts), 150);
    expect(computeProfileTotalLikes(const []), 0);
  });

  test('orderCommentsWithHighlight moves deep-linked target comment to the top', () {
    const comments = [
      ReelComment(id: 'c1', authorId: 'u1', authorName: 'A', authorAvatar: '', text: 'First'),
      ReelComment(id: 'c2', authorId: 'u2', authorName: 'B', authorAvatar: '', text: 'Second'),
      ReelComment(id: 'c3', authorId: 'u3', authorName: 'C', authorAvatar: '', text: 'Target'),
    ];

    final reordered = orderCommentsWithHighlight(comments, highlightId: 'c3');
    expect(reordered.map((c) => c.id).toList(), ['c3', 'c1', 'c2']);

    final untouched = orderCommentsWithHighlight(comments, highlightId: 'missing');
    expect(untouched.map((c) => c.id).toList(), ['c1', 'c2', 'c3']);
  });

  test('resolveProfileRelationshipLabel distinguishes Friends, Following, Follow Back, and Follow', () {
    expect(resolveProfileRelationshipLabel(isFollowing: true, followsMe: true), 'Friends');
    expect(resolveProfileRelationshipLabel(isFollowing: true, followsMe: false), 'Following');
    expect(resolveProfileRelationshipLabel(isFollowing: false, followsMe: true), 'Follow Back');
    expect(resolveProfileRelationshipLabel(isFollowing: false, followsMe: false), 'Follow');
  });

  test('rankSearchDiscoveryResults ranks YouTube/Pinterest matches by relevance and popularity', () {
    const posts = [
      ReelPost(
        id: 'p1',
        authorId: 'u1',
        authorName: 'Nadia',
        authorUsername: 'nadiacreates',
        authorAvatar: '',
        text: 'Evening skyline in Dhaka #travel',
        media: ['https://example.com/p1.jpg'],
        likesCount: 80,
        viewsCount: 900,
      ),
      ReelPost(
        id: 'p2',
        authorId: 'u2',
        authorName: 'Erfan',
        authorUsername: 'erfan',
        authorAvatar: '',
        text: 'Acoustic sunset #music',
        media: ['https://example.com/p2.mp4'],
        songTitle: 'Sunset Beats',
        likesCount: 240,
        viewsCount: 2500,
        isPromoted: true,
      ),
    ];

    final emptyRanked = rankSearchDiscoveryResults(posts, '');
    expect(emptyRanked.first.id, 'p2');

    final dhakaMatch = rankSearchDiscoveryResults(posts, 'dhaka');
    expect(dhakaMatch.map((p) => p.id).toList(), ['p1']);

    final songMatch = rankSearchDiscoveryResults(posts, 'Sunset Beats');
    expect(songMatch.map((p) => p.id).toList(), ['p2']);
  });

  test('clampNormalizedCropRect constrains crop bounds and preserves minimum size & aspect', () {
    final clamped = clampNormalizedCropRect(
      const Rect.fromLTRB(-0.2, -0.1, 1.4, 1.3),
      aspectRatio: 1.0,
      minSize: 0.16,
    );
    expect(clamped.left, greaterThanOrEqualTo(0.0));
    expect(clamped.top, greaterThanOrEqualTo(0.0));
    expect(clamped.right, lessThanOrEqualTo(1.0));
    expect(clamped.bottom, lessThanOrEqualTo(1.0));
    expect(clamped.width, closeTo(clamped.height, 0.001));

    final tiny = clampNormalizedCropRect(const Rect.fromLTRB(0.5, 0.5, 0.51, 0.51), minSize: 0.16);
    expect(tiny.width, greaterThanOrEqualTo(0.16));
    expect(tiny.height, greaterThanOrEqualTo(0.16));
  });

  test('findSimilarDiscoveryPosts ranks shared tags, category, author, and song first and excludes target', () {
    const target = ReelPost(
      id: 'target-1',
      authorId: 'u-erfan',
      authorName: 'Erfan',
      authorAvatar: '',
      text: 'Night drive through Dhaka #music #night',
      type: 'reel',
      category: 'Music',
      songTitle: 'Neon Skyline',
      media: ['https://example.com/t.mp4'],
    );
    const strongMatch = ReelPost(
      id: 'sim-1',
      authorId: 'u-erfan',
      authorName: 'Erfan',
      authorAvatar: '',
      text: 'Late studio beat #music #night',
      type: 'reel',
      category: 'Music',
      songTitle: 'Neon Skyline',
      media: ['https://example.com/s1.mp4'],
      likesCount: 20,
    );
    const categoryMatch = ReelPost(
      id: 'sim-2',
      authorId: 'u-other',
      authorName: 'Maya',
      authorAvatar: '',
      text: 'Acoustic guitar afternoon',
      type: 'post',
      category: 'Music',
      media: ['https://example.com/s2.jpg'],
      likesCount: 100,
    );
    const unrelated = ReelPost(
      id: 'sim-3',
      authorId: 'u-cook',
      authorName: 'Chef',
      authorAvatar: '',
      text: 'Crispy biryani recipe #food',
      type: 'post',
      category: 'Food',
      media: ['https://example.com/s3.jpg'],
      likesCount: 50,
    );

    final results = findSimilarDiscoveryPosts(
      target,
      const [target, unrelated, categoryMatch, strongMatch],
      limit: 3,
    );
    expect(results.any((p) => p.id == 'target-1'), false);
    expect(results.map((p) => p.id).toList(), ['sim-1', 'sim-2', 'sim-3']);
  });

  test('SavedAccountEntry encode, decode, upsert, and remove work reliably and ignore demo accounts', () {
    const demo = EnnvoUser(
      uid: 'demo-u',
      name: 'Demo',
      username: 'demo',
      email: '',
      avatar: '',
      isDemo: true,
    );
    const acc1 = EnnvoUser(
      uid: 'u1',
      name: 'Erfan',
      username: 'erfan',
      email: 'erfan@ennvo.app',
      avatar: '',
    );
    const acc2 = EnnvoUser(
      uid: 'u2',
      name: 'Maya',
      username: 'maya',
      email: 'maya@ennvo.app',
      avatar: '',
    );

    var list = <SavedAccountEntry>[];
    list = upsertSavedAccount(list, demo, nowMs: 1000);
    expect(list, isEmpty);

    list = upsertSavedAccount(list, acc1, nowMs: 1000);
    list = upsertSavedAccount(list, acc2, nowMs: 2000);
    expect(list.map((e) => e.user.uid).toList(), ['u2', 'u1']);

    // Re-upserting acc1 with newer timestamp moves it to top without duplicating
    list = upsertSavedAccount(list, acc1.copyWith(name: 'Erfan CEO'), nowMs: 3000);
    expect(list.length, 2);
    expect(list.first.user.uid, 'u1');
    expect(list.first.user.name, 'Erfan CEO');

    final decoded = decodeSavedAccounts(encodeSavedAccounts(list));
    expect(decoded.map((e) => e.user.uid).toList(), ['u1', 'u2']);
    expect(decoded.first.user.name, 'Erfan CEO');

    final afterRemove = removeSavedAccount(decoded, 'u1');
    expect(afterRemove.map((e) => e.user.uid).toList(), ['u2']);
  });

  test('formatActivityBody handles post targets cleanly', () {
    expect(formatActivityBody(type: 'like', targetType: 'post'), 'liked your post');
    expect(formatActivityBody(type: 'comment', targetType: 'post'), 'commented on your post');
    expect(formatActivityBody(type: 'repost', targetType: 'post'), 'reposted your post');
    expect(formatActivityBody(type: 'save', targetType: 'post'), 'saved your post');
    expect(formatActivityBody(type: 'mention', targetType: 'post'), 'mentioned you in a post');
  });

  test('formatChatReceiptStatus distinguishes Sending, Failed, Sent, Delivered, and Seen', () {
    expect(
      formatChatReceiptStatus(
        const ChatMessage(id: 'local_1', senderId: 'u1', content: 'Hi', status: 'sending'),
        peerId: 'u2',
      ),
      'Sending',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(id: 'm1', senderId: 'u1', content: 'Hi', status: 'failed'),
        peerId: 'u2',
      ),
      'Failed',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(id: 'm2', senderId: 'u1', content: 'Hi', status: 'sent'),
        peerId: 'u2',
      ),
      'Sent',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(
          id: 'm3',
          senderId: 'u1',
          content: 'Hi',
          status: 'sent',
          deliveredTo: ['u2'],
        ),
        peerId: 'u2',
      ),
      'Delivered',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(
          id: 'm4',
          senderId: 'u1',
          content: 'Hi',
          status: 'sent',
          deliveredTo: ['u2'],
          seenBy: ['u2'],
        ),
        peerId: 'u2',
      ),
      'Seen',
    );
  });

  test('formatReelCaptionPreview truncates cleanly on word boundary and expands fully', () {
    final shortCap = formatReelCaptionPreview('Morning walk in Dhaka');
    expect(shortCap.text, 'Morning walk in Dhaka');
    expect(shortCap.truncated, false);

    const longRaw =
        'Golden hour skyline view across the bridge in Dhaka with ambient synth waves #dhaka #ennvo';
    final collapsed = formatReelCaptionPreview(longRaw, expanded: false, maxChars: 48);
    expect(collapsed.truncated, true);
    expect(collapsed.text.length <= 48, true);
    expect(collapsed.text.endsWith(' '), false);

    final expanded = formatReelCaptionPreview(longRaw, expanded: true, maxChars: 48);
    expect(expanded.truncated, true);
    expect(expanded.text, longRaw);
  });

  test('ChatConversation.isPeerTyping and ChatMessage.fromMap handle typingBy, deliveredTo, and seenBy', () {
    final conv = ChatConversation.fromMap({
      'id': 'c-typing',
      'participantIds': ['me', 'peer'],
      'typingBy': {
        'me': 50000,
        'peer': 48500,
      },
    });
    expect(conv.isPeerTyping('me', nowMs: 50000, maxAgeMs: 6000), true);
    expect(conv.isPeerTyping('me', nowMs: 60000, maxAgeMs: 6000), false);
    expect(conv.isPeerTyping('peer', nowMs: 50000, maxAgeMs: 6000), true);

    final parsedMsg = ChatMessage.fromMap({
      'id': 'msg-9',
      'senderId': 'me',
      'content': 'Check this out',
      'deliveredTo': ['peer'],
      'seenBy': ['peer'],
      'status': 'sent',
    });
    expect(parsedMsg.deliveredTo, ['peer']);
    expect(parsedMsg.seenBy, ['peer']);
    expect(formatChatReceiptStatus(parsedMsg, peerId: 'peer'), 'Seen');
  });

  test('hasEmptyBodyChecksumBug detects AWS SDK v3 empty CRC32 presigned R2 URLs', () {
    expect(
      EnnvoMediaUploadService.hasEmptyBodyChecksumBug(
        'https://example.r2.cloudflarestorage.com/reels/1.mp4?x-amz-checksum-crc32=AAAAAA%3D%3D&x-amz-sdk-checksum-algorithm=CRC32',
      ),
      true,
    );
    expect(
      EnnvoMediaUploadService.hasEmptyBodyChecksumBug(
        'https://example.r2.cloudflarestorage.com/reels/1.mp4?X-Amz-Checksum-Crc32=AAAAAA==',
      ),
      true,
    );
    expect(
      EnnvoMediaUploadService.hasEmptyBodyChecksumBug(
        'https://example.r2.cloudflarestorage.com/reels/1.mp4?X-Amz-Signature=abc123',
      ),
      false,
    );
  });

  test('deduplicateFriendsByUid strips self and merges duplicates preferring avatar and online state', () {
    final result = deduplicateFriendsByUid(
      const [
        EnnvoUser(uid: 'me', name: 'Me', username: 'me', email: '', avatar: ''),
        EnnvoUser(uid: 'U1', name: 'Maya', username: 'maya', email: '', avatar: ''),
        EnnvoUser(uid: ' u1 ', name: 'Maya', username: 'maya', email: '', avatar: 'https://cdn/maya.jpg', isOnline: true),
        EnnvoUser(uid: 'u2', name: 'Rafi', username: 'rafi', email: '', avatar: ''),
      ],
      excludeUid: 'ME',
    );
    expect(result.length, 2);
    final maya = result.firstWhere((u) => u.uid.trim().toLowerCase() == 'u1');
    expect(maya.avatar, 'https://cdn/maya.jpg');
    expect(maya.isOnline, true);
  });

  test('areMessagesInSameGroup groups consecutive same-sender messages within 3 minutes', () {
    final base = DateTime(2026, 12, 18, 10, 0, 0);
    final m1 = ChatMessage(id: '1', senderId: 'u1', content: 'Hey', createdAt: base);
    final m2 = ChatMessage(
      id: '2',
      senderId: 'u1',
      content: 'How are you?',
      createdAt: base.add(const Duration(seconds: 45)),
    );
    final m3 = ChatMessage(
      id: '3',
      senderId: 'u1',
      content: 'Later message',
      createdAt: base.add(const Duration(minutes: 6)),
    );
    final m4 = ChatMessage(
      id: '4',
      senderId: 'u2',
      content: 'Hi!',
      createdAt: base.add(const Duration(seconds: 50)),
    );

    expect(areMessagesInSameGroup(m1, m2), true);
    expect(areMessagesInSameGroup(m2, m3), false);
    expect(areMessagesInSameGroup(m2, m4), false);
    expect(areMessagesInSameGroup(null, m1), false);
  });

  test('buildSanitizedR2Key and extractSongsFromPosts produce valid keys and real deduplicated songs', () {
    final key = buildSanitizedR2Key('reels/videos/', 'My Clip (4K)!.mp4');
    expect(key.startsWith('reels/videos/'), true);
    expect(key.endsWith('My_Clip__4K__.mp4'), true);

    const posts = [
      ReelPost(
        id: 'r1',
        authorId: 'u1',
        authorName: 'Erfan',
        authorAvatar: 'https://cdn/av1.jpg',
        text: 'Night Ride',
        media: ['https://cdn/r1.mp4'],
        songTitle: 'Dhaka Nights',
        songArtist: 'Erfan',
        songUrl: '',
      ),
      ReelPost(
        id: 'r2',
        authorId: 'u2',
        authorName: 'Maya',
        authorAvatar: 'https://cdn/av2.jpg',
        text: 'Night Ride Cover',
        media: ['https://cdn/r2.mp4'],
        songTitle: 'dhaka nights',
        songArtist: 'erfan',
        songUrl: 'https://cdn/dhaka.m4a',
      ),
    ];
    final songs = extractSongsFromPosts(posts);
    expect(songs.length, 1);
    expect(songs.first.previewUrl, 'https://cdn/dhaka.m4a');
  });

  test('shouldShowReelTimeline hides scrub bar for videos <= 60s and shows above 60s', () {
    expect(shouldShowReelTimeline(Duration.zero), false);
    expect(shouldShowReelTimeline(const Duration(seconds: 45)), false);
    expect(shouldShowReelTimeline(const Duration(seconds: 60)), false);
    expect(shouldShowReelTimeline(const Duration(seconds: 61)), true);
    expect(shouldShowReelTimeline(const Duration(minutes: 2)), true);
  });

  test('autoCategorizeContent detects Tech, Music, Food, Gaming, and Lifestyle cleanly', () {
    expect(autoCategorizeContent(text: 'Live coding a Flutter app #code'), 'Tech');
    expect(autoCategorizeContent(text: 'Acoustic guitar cover tonight'), 'Music');
    expect(autoCategorizeContent(text: 'Hot biryani recipe from Dhaka'), 'Food');
    expect(autoCategorizeContent(text: 'Ranked clutch win in Valorant #gaming'), 'Gaming');
    expect(autoCategorizeContent(text: 'Just vibes', currentCategory: 'Travel'), 'Travel');
  });

  test('block, private profile, messaging, and commenting policy helpers enforce privacy accurately', () {
    const viewer = EnnvoUser(
      uid: 'u1',
      name: 'Erfan',
      username: 'erfan',
      email: 'e@ennvo.app',
      avatar: '',
      blockedUserIds: ['blocked1'],
    );
    const blockedTarget = EnnvoUser(
      uid: 'blocked1',
      name: 'Blocked',
      username: 'blocked',
      email: '',
      avatar: '',
    );
    const privateTarget = EnnvoUser(
      uid: 'u2',
      name: 'Maya',
      username: 'maya',
      email: '',
      avatar: '',
      isPrivate: true,
    );
    const deactivatedTarget = EnnvoUser(
      uid: 'u3',
      name: 'Ghost',
      username: 'ghost',
      email: '',
      avatar: '',
      isDeactivated: true,
    );

    expect(isUserBlockedBetween(viewer, blockedTarget), true);
    expect(isUserBlockedBetween(blockedTarget, viewer), true);
    expect(isUserBlockedBetween(viewer, privateTarget), false);

    expect(canViewPrivateAccount(viewer: viewer, target: privateTarget, isFollowing: false), false);
    expect(canViewPrivateAccount(viewer: viewer, target: privateTarget, isFollowing: true), true);
    expect(canViewPrivateAccount(viewer: privateTarget, target: privateTarget, isFollowing: false), true);
    expect(canViewPrivateAccount(viewer: viewer, target: deactivatedTarget, isFollowing: true), false);

    expect(
      canMessageWithPolicy(
        sender: viewer,
        recipient: privateTarget,
        recipientMessagePolicy: 'Followers',
        senderFollowsRecipient: false,
        recipientFollowsSender: false,
      ),
      false,
    );
    expect(
      canMessageWithPolicy(
        sender: viewer,
        recipient: privateTarget,
        recipientMessagePolicy: 'Followers',
        senderFollowsRecipient: false,
        recipientFollowsSender: true,
      ),
      true,
    );
    expect(
      canCommentWithPolicy(
        viewer: viewer,
        author: privateTarget,
        authorCommentPolicy: 'Nobody',
        viewerFollowsAuthor: false,
      ),
      false,
    );
    expect(
      canCommentWithPolicy(
        viewer: privateTarget,
        author: privateTarget,
        authorCommentPolicy: 'Nobody',
        viewerFollowsAuthor: false,
      ),
      true,
    );
  });

  test('rankFeedPosts filters blocked/unfollowed-private/sensitive posts and prioritizes followed friends', () {
    const me = EnnvoUser(
      uid: 'me',
      name: 'Me',
      username: 'me',
      email: 'me@ennvo.app',
      avatar: '',
      blockedUserIds: ['u_blocked'],
    );
    const friendPost = ReelPost(
      id: 'fp1',
      authorId: 'u_friend',
      authorName: 'Friend',
      authorAvatar: '',
      text: 'Weekend coffee ☕',
      media: const [],
      category: 'Food',
    );
    const strangerPost = ReelPost(
      id: 'sp1',
      authorId: 'u_stranger',
      authorName: 'Stranger',
      authorAvatar: '',
      text: 'Random clip',
      media: const [],
      likesCount: 40,
    );
    const blockedPost = ReelPost(
      id: 'bp1',
      authorId: 'u_blocked',
      authorName: 'Bad',
      authorAvatar: '',
      text: 'Should be hidden',
      media: const [],
    );
    const sensitivePost = ReelPost(
      id: 'sen1',
      authorId: 'u_stranger',
      authorName: 'Stranger',
      authorAvatar: '',
      text: 'NSFW explicit leak #nsfw',
      media: const [],
    );

    final ranked = rankFeedPosts(
      posts: const [strangerPost, blockedPost, sensitivePost, friendPost],
      viewer: me,
      followingIds: const {'u_friend'},
      moodWeights: const {'food': 3.0},
      filterSensitive: true,
    );
    expect(ranked.map((p) => p.id).toList(), ['fp1', 'sp1']);
  });

  test('pinch zoom clamping, CallSession Web<->APK normalization, and API endpoint resolution work cleanly', () {
    expect(clampPinchZoomScale(0.5), 1.0);
    expect(clampPinchZoomScale(2.4), 2.4);
    expect(clampPinchZoomScale(5.0), 3.2);
    expect(
      clampPinchPanOffset(pan: const Offset(500, -500), scale: 2.0, viewport: const Size(390, 844)),
      const Offset(195, -422),
    );
    expect(
      clampPinchPanOffset(pan: const Offset(50, 50), scale: 1.0, viewport: const Size(390, 844)),
      Offset.zero,
    );

    expect(normalizeCrossPlatformCallStatus('connected'), 'accepted');
    expect(normalizeCrossPlatformCallStatus('declined'), 'rejected');
    expect(normalizeCrossPlatformCallStatus('accepted'), 'accepted');
    expect(normalizeCrossPlatformCallStatus('rejected'), 'rejected');

    final webCall = CallSession.fromMap({
      'id': 'call-1',
      'callerId': 'u1',
      'callerName': 'Alex',
      'receiverId': 'u2',
      'type': 'video',
      'status': 'connected',
    });
    expect(webCall.recipientId, 'u2');
    expect(webCall.isVideo, true);
    expect(webCall.isConnected, true);
    expect(webCall.toMap()['receiverId'], 'u2');
    expect(webCall.toMap()['type'], 'video');

    expect(
      resolveEnnvoApiEndpoint('https://ennvo.vercel.app/', '/api/r2-presign'),
      'https://ennvo.vercel.app/api/r2-presign',
    );
    expect(
      resolveEnnvoApiEndpoint('', 'api/upload-r2'),
      'https://ennvo.vercel.app/api/upload-r2',
    );
  });

  test('isPureActivityNotificationType strictly excludes messages and calls from Activity', () {
    expect(isPureActivityNotificationType('like'), true);
    expect(isPureActivityNotificationType('comment'), true);
    expect(isPureActivityNotificationType('reply'), true);
    expect(isPureActivityNotificationType('repost'), true);
    expect(isPureActivityNotificationType('follow'), true);
    expect(isPureActivityNotificationType('mention'), true);
    expect(isPureActivityNotificationType('story_like'), true);

    expect(isPureActivityNotificationType('message'), false);
    expect(isPureActivityNotificationType('CHAT'), false);
    expect(isPureActivityNotificationType('dm'), false);
    expect(isPureActivityNotificationType('call'), false);
    expect(isPureActivityNotificationType('missed_call'), false);
    expect(isPureActivityNotificationType('video_call'), false);
    expect(isPureActivityNotificationType('audio_call'), false);
    expect(isPureActivityNotificationType(''), false);
    expect(isPureActivityNotificationType(null), false);
  });

  test('deduplicateMemberUids always includes self once and strips duplicates/empties', () {
    expect(
      deduplicateMemberUids('u1', ['u2', 'u1', ' ', 'u3', 'u2']),
      ['u1', 'u2', 'u3'],
    );
  });

  test('mergeIncomingCallSnapshots preserves both receiverId and recipientId queries and filters blocked/expired calls', () {
    final now = DateTime(2026, 5, 1, 12, 0, 0);
    final callFromReceiver = CallSession(
      id: 'c1',
      callerId: 'u_caller',
      callerName: 'Caller',
      callerAvatar: '',
      recipientId: 'me',
      conversationId: 'conv1',
      isVideo: true,
      status: 'ringing',
      createdAt: now.subtract(const Duration(seconds: 12)),
    );
    final blockedCall = CallSession(
      id: 'c2',
      callerId: 'u_blocked',
      callerName: 'Blocked',
      callerAvatar: '',
      recipientId: 'me',
      conversationId: 'conv2',
      isVideo: false,
      status: 'ringing',
      createdAt: now.subtract(const Duration(seconds: 3)),
    );
    final staleCall = CallSession(
      id: 'c3',
      callerId: 'u_old',
      callerName: 'Old',
      callerAvatar: '',
      recipientId: 'me',
      conversationId: 'conv3',
      isVideo: false,
      status: 'ringing',
      createdAt: now.subtract(const Duration(seconds: 120)),
    );

    final picked = mergeIncomingCallSnapshots(
      {'c1': callFromReceiver},
      {'c2': blockedCall, 'c3': staleCall},
      now: now,
      blockedCallerIds: const {'u_blocked'},
    );
    expect(picked?.id, 'c1');
  });

  test('classifyChatContacts separates genuine Friends from Creators and hides blocked, deactivated, and demo accounts', () {
    const me = EnnvoUser(
      uid: 'u_me',
      name: 'Me',
      username: 'me',
      email: 'me@ennvo.app',
      avatar: '',
      blockedUserIds: ['u_blocked_by_me'],
    );
    const friend = EnnvoUser(uid: 'u_friend', name: 'Friend One', username: 'friend1', email: '', avatar: '');
    const peer = EnnvoUser(uid: 'u_peer', name: 'Chat Peer', username: 'peer1', email: '', avatar: '');
    const stranger = EnnvoUser(uid: 'u_creator', name: 'Random Creator', username: 'creator', email: '', avatar: '');
    const demoUser = EnnvoUser(uid: 'demo-creator-maya', name: 'Maya Demo', username: 'maya', email: '', avatar: '', isDemo: true);
    const blockedByMe = EnnvoUser(uid: 'u_blocked_by_me', name: 'Blocked', username: 'blk', email: '', avatar: '');
    const blockedMe = EnnvoUser(
      uid: 'u_blocked_me',
      name: 'Blocked Me',
      username: 'blkme',
      email: '',
      avatar: '',
      blockedUserIds: ['u_me'],
    );
    const deactivated = EnnvoUser(
      uid: 'u_gone',
      name: 'Gone',
      username: 'gone',
      email: '',
      avatar: '',
      isDeactivated: true,
    );

    final res = classifyChatContacts(
      currentUser: me,
      candidates: const [me, friend, peer, stranger, demoUser, blockedByMe, blockedMe, deactivated],
      friendIdsLower: const {'u_friend'},
      conversationPeerIdsLower: const {'u_peer'},
    );
    expect(res.friends.map((u) => u.uid).toList(), ['u_friend', 'u_peer']);
    expect(res.creators.map((u) => u.uid).toList(), ['u_creator']);
  });

  test('canMessageWithPolicy and canCommentWithPolicy normalize Web nobody/followers and APK Nobody/Followers', () {
    const sender = EnnvoUser(uid: 's1', name: 'S', username: 's', email: '', avatar: '');
    const recipient = EnnvoUser(uid: 'r1', name: 'R', username: 'r', email: '', avatar: '');

    expect(
      canMessageWithPolicy(
        sender: sender,
        recipient: recipient,
        recipientMessagePolicy: 'nobody',
        senderFollowsRecipient: true,
        recipientFollowsSender: true,
      ),
      false,
    );
    expect(
      canMessageWithPolicy(
        sender: sender,
        recipient: recipient,
        recipientMessagePolicy: 'followers',
        senderFollowsRecipient: false,
        recipientFollowsSender: false,
      ),
      false,
    );
    expect(
      canMessageWithPolicy(
        sender: sender,
        recipient: recipient,
        recipientMessagePolicy: 'friends',
        senderFollowsRecipient: true,
        recipientFollowsSender: false,
      ),
      true,
    );
    expect(
      canCommentWithPolicy(
        viewer: sender,
        author: recipient,
        authorCommentPolicy: 'no_one',
        viewerFollowsAuthor: true,
      ),
      false,
    );
  });

  test('formatFriendlyFirestoreError translates permission, network, timeout, and blocked errors', () {
    expect(
      formatFriendlyFirestoreError(Exception('cloud_firestore/permission-denied')).toLowerCase(),
      contains('permission'),
    );
    expect(
      formatFriendlyFirestoreError(Exception('unavailable: socket closed')).toLowerCase(),
      contains('internet'),
    );
    expect(
      formatFriendlyFirestoreError(Exception('TimeoutException after 8s')).toLowerCase(),
      contains('timed out'),
    );
    expect(
      formatFriendlyFirestoreError(Exception('Account is blocked')).toLowerCase(),
      contains('blocked'),
    );
  });

  test('resolveNotificationDisplayMode strictly separates foreground in-app banners from background push', () {
    final fg = resolveNotificationDisplayMode(
      isAppInForeground: true,
      notifInAppEnabled: true,
      isActiveConversation: false,
      kindEnabled: true,
    );
    expect(fg.showInAppBanner, true);
    expect(fg.showSystemPush, false);

    final fgDisabledInApp = resolveNotificationDisplayMode(
      isAppInForeground: true,
      notifInAppEnabled: false,
      isActiveConversation: false,
      kindEnabled: true,
    );
    expect(fgDisabledInApp.showInAppBanner, false);
    expect(fgDisabledInApp.showSystemPush, false);

    final bg = resolveNotificationDisplayMode(
      isAppInForeground: false,
      notifInAppEnabled: true,
      isActiveConversation: false,
      kindEnabled: true,
    );
    expect(bg.showInAppBanner, false);
    expect(bg.showSystemPush, true);

    final activeChat = resolveNotificationDisplayMode(
      isAppInForeground: true,
      notifInAppEnabled: true,
      isActiveConversation: true,
      kindEnabled: true,
    );
    expect(activeChat.showInAppBanner, false);
    expect(activeChat.showSystemPush, false);
  });

  test('shouldShowStoryCommentsOnScreen allows only the story owner', () {
    expect(shouldShowStoryCommentsOnScreen(storyAuthorId: 'u_owner', viewerUid: 'u_owner'), true);
    expect(shouldShowStoryCommentsOnScreen(storyAuthorId: 'u_owner', viewerUid: 'u_other'), false);
    expect(shouldShowStoryCommentsOnScreen(storyAuthorId: '', viewerUid: 'u_owner'), false);
    expect(shouldShowStoryCommentsOnScreen(storyAuthorId: 'u_owner', viewerUid: ''), false);
  });

  test('resolveConversationRowState bolds unseen rows and positions time LEFT of unread counter', () {
    final unseen = resolveConversationRowState(unreadCount: 3);
    expect(unseen.isBold, true);
    expect(unseen.showCounter, true);
    expect(unseen.timeLeftOfCounter, true);

    final seen = resolveConversationRowState(unreadCount: 0);
    expect(seen.isBold, false);
    expect(seen.showCounter, false);
    expect(seen.timeLeftOfCounter, false);
  });

  test('encodeActivityNotificationPayload and decodeActivityNotificationPayload round-trip safely', () {
    final encoded = encodeActivityNotificationPayload(
      type: 'comment_reply',
      targetType: 'reel',
      postId: 'post_123',
      actorId: 'u_maya',
      actorName: 'Maya | Lin',
      actorAvatar: 'https://cdn.example.com/a.jpg',
      commentId: 'c_9',
      parentId: 'c_1',
      postMedia: 'https://cdn.example.com/thumb.jpg',
    );
    expect(encoded.startsWith('act:'), true);
    final decoded = decodeActivityNotificationPayload(encoded);
    expect(decoded['type'], 'comment_reply');
    expect(decoded['targetType'], 'reel');
    expect(decoded['postId'], 'post_123');
    expect(decoded['actorId'], 'u_maya');
    expect(decoded['actorName'], 'Maya | Lin');
    expect(decoded['commentId'], 'c_9');
    expect(decoded['parentId'], 'c_1');
    expect(decoded['postMedia'], 'https://cdn.example.com/thumb.jpg');

    final legacy = decodeActivityNotificationPayload('legacy_post_77');
    expect(legacy['postId'], 'legacy_post_77');
  });

  test('StoryItem preserves viewsCount across fromMap and toCacheMap', () {
    final story = StoryItem.fromMap({
      'id': 'st_views',
      'authorId': 'u1',
      'authorName': 'Erfan',
      'viewsCount': 42,
    });
    expect(story.viewsCount, 42);
    expect(StoryItem.fromMap(story.toCacheMap()).viewsCount, 42);
    expect(
      StoryItem.fromMap({
        'id': 'st_neg',
        'authorId': 'u1',
        'authorName': 'Erfan',
        'viewsCount': -3,
      }).viewsCount,
      0,
    );
  });

  test('sortChatMessagesAscending keeps local null createdAt pending writes at bottom', () {
    final t1 = DateTime(2026, 12, 20, 10, 0, 0);
    final t2 = DateTime(2026, 12, 20, 10, 2, 0);
    final msgs = [
      const ChatMessage(id: 'local_pending', senderId: 'me', content: 'Just sent', status: 'sending'),
      ChatMessage(id: 'm2', senderId: 'peer', content: 'Second', createdAt: t2),
      ChatMessage(id: 'm1', senderId: 'me', content: 'First', createdAt: t1),
    ];
    final sorted = sortChatMessagesAscending(msgs);
    expect(sorted.map((m) => m.id).toList(), ['m1', 'm2', 'local_pending']);
  });

  test('reconcileOptimisticMessages matches by id, clientMessageId, and content sig without duplicates', () {
    final remote = [
      const ChatMessage(
        id: 'fs_1',
        clientMessageId: 'cid_1',
        senderId: 'me',
        content: 'Hey there',
        status: 'sent',
      ),
      const ChatMessage(
        id: 'fs_2',
        senderId: 'me',
        content: 'Photo caption',
        type: 'image',
        mediaUrl: 'https://cdn.example.com/1.jpg',
        status: 'sent',
      ),
    ];
    final optimistic = [
      const ChatMessage(
        id: 'local_1',
        clientMessageId: 'cid_1',
        senderId: 'me',
        content: 'Hey there',
        status: 'sending',
      ),
      const ChatMessage(
        id: 'local_2',
        senderId: 'me',
        content: 'Photo caption',
        type: 'image',
        mediaUrl: 'https://cdn.example.com/1.jpg',
        status: 'sending',
      ),
      const ChatMessage(
        id: 'local_3',
        clientMessageId: 'cid_3',
        senderId: 'me',
        content: 'Still uploading',
        status: 'sending',
      ),
      const ChatMessage(
        id: 'local_4',
        senderId: 'me',
        content: 'Hey there',
        status: 'failed',
      ),
    ];
    final reconciled = reconcileOptimisticMessages(remote: remote, optimistic: optimistic);
    expect(reconciled.map((m) => m.id).toList(), ['fs_1', 'fs_2', 'local_3', 'local_4']);
  });

  test('encodeSongNotificationPayload and decodeSongNotificationPayload round-trip safely', () {
    final encoded = encodeSongNotificationPayload(
      songId: 'song_42|abc',
      commentId: 'c_99',
    );
    expect(encoded.startsWith('song:'), true);
    final decoded = decodeSongNotificationPayload(encoded);
    expect(decoded['songId'], 'song_42|abc');
    expect(decoded['commentId'], 'c_99');

    expect(formatActivityBody(type: 'song_like'), 'liked your song');
    expect(formatActivityBody(type: 'song_comment'), 'commented on your song');
    expect(isPureActivityNotificationType('song_like'), true);
    expect(isPureActivityNotificationType('song_comment'), true);
  });

  test('canRemixSong enforces allowRemix toggle for others while always allowing owner', () {
    expect(canRemixSong(allowRemix: true, ownerId: 'u_owner', viewerId: 'u_other'), true);
    expect(canRemixSong(allowRemix: false, ownerId: 'u_owner', viewerId: 'u_other'), false);
    expect(canRemixSong(allowRemix: false, ownerId: 'u_owner', viewerId: 'u_owner'), true);
  });

  test('filterAndSortSongLabTracks supports trending, for_you, following, my_songs, and search', () {
    const tFollowed = EnnvoSongTrack(
      id: 's_follow',
      title: 'Dhaka Rain',
      artist: 'Maya',
      authorId: 'u_friend',
      authorName: 'Maya',
      category: 'Chill',
      likesCount: 25,
      usesCount: 5,
    );
    const tViral = EnnvoSongTrack(
      id: 's_viral',
      title: 'Neon Drive',
      artist: 'Rafi',
      authorId: 'u_other',
      authorName: 'Rafi',
      category: 'Electronic',
      likesCount: 90,
      usesCount: 40,
    );
    const tMine = EnnvoSongTrack(
      id: 's_mine',
      title: 'Midnight Code',
      artist: 'Erfan',
      authorId: 'u_me',
      authorName: 'Erfan',
      category: 'Original',
      likesCount: 10,
      usesCount: 2,
    );
    final all = [tFollowed, tMine, tViral];

    final trending = filterAndSortSongLabTracks(
      tracks: all,
      tab: 'trending',
      viewerId: 'u_me',
    );
    expect(trending.first.id, 's_viral');

    final following = filterAndSortSongLabTracks(
      tracks: all,
      tab: 'following',
      viewerId: 'u_me',
      followingIds: const {'u_friend'},
    );
    expect(following.map((s) => s.id).toSet(), {'s_follow', 's_mine'});

    final mySongs = filterAndSortSongLabTracks(
      tracks: all,
      tab: 'my_songs',
      viewerId: 'u_me',
    );
    expect(mySongs.map((s) => s.id).toList(), ['s_mine']);

    final searched = filterAndSortSongLabTracks(
      tracks: all,
      tab: 'trending',
      viewerId: 'u_me',
      query: 'dhaka',
    );
    expect(searched.map((s) => s.id).toList(), ['s_follow']);
  });

  test('ReelPost and StoryItem preserve allowRemix across serialization and caching', () {
    final reel = ReelPost.fromMap({
      'id': 'r_remix',
      'authorId': 'u1',
      'authorName': 'Erfan',
      'text': 'Original riff',
      'allowRemix': false,
    });
    expect(reel.allowRemix, false);
    expect(ReelPost.fromMap(reel.toCacheMap()).allowRemix, false);
    expect(
      ReelPost.fromMap({'id': 'r_default', 'authorId': 'u1', 'authorName': 'Erfan'}).allowRemix,
      true,
    );

    final story = StoryItem.fromMap({
      'id': 's_remix',
      'authorId': 'u1',
      'authorName': 'Erfan',
      'allowRemix': false,
    });
    expect(story.allowRemix, false);
    expect(StoryItem.fromMap(story.toCacheMap()).allowRemix, false);
  });

  test('formatChatReceiptStatus never sticks legacy local_ Firestore doc IDs on Sending', () {
    expect(
      formatChatReceiptStatus(
        const ChatMessage(id: 'local_173456789', senderId: 'u1', content: 'Hi', status: 'sent'),
        peerId: 'u2',
      ),
      'Sent',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(
          id: 'local_173456789',
          senderId: 'u1',
          content: 'Hi',
          status: 'sent',
          seenBy: ['u2'],
        ),
        peerId: 'u2',
      ),
      'Seen',
    );
    expect(
      formatChatReceiptStatus(
        const ChatMessage(
          id: 'msg_173456789_ab',
          senderId: 'u1',
          content: 'Hi',
          status: 'sending',
        ),
        peerId: 'u2',
      ),
      'Sending',
    );
  });

  test('shouldRefreshTypingHeartbeat triggers initial and periodic updates cleanly', () {
    expect(shouldRefreshTypingHeartbeat(lastSentMs: 0, nowMs: 1000), true);
    expect(shouldRefreshTypingHeartbeat(lastSentMs: 1000, nowMs: 2500), false);
    expect(shouldRefreshTypingHeartbeat(lastSentMs: 1000, nowMs: 4500), true);
    expect(shouldRefreshTypingHeartbeat(lastSentMs: 1000, nowMs: 7000, intervalMs: 5000), true);
  });

  test('ChatMessage.fromMap falls back to clientCreatedAtMs when serverTimestamp is pending', () {
    final msg = ChatMessage.fromMap({
      'id': 'msg_pending_1',
      'senderId': 'u1',
      'content': 'Ultra fast!',
      'status': 'sent',
      'clientCreatedAtMs': 1766000000000,
    });
    expect(msg.createdAt?.millisecondsSinceEpoch, 1766000000000);
  });

  test('ChatMessage.waveform clamps values to 0.1..1.0, caps at 36 bars, and round-trips cache', () {
    final raw = <double>[
      -0.5,
      0.0,
      0.42,
      1.8,
      for (var i = 0; i < 40; i++) 0.55,
    ];
    final parsed = ChatMessage.fromMap({
      'id': 'msg_wave_1',
      'senderId': 'u1',
      'type': 'audio',
      'content': 'Voice message',
      'waveform': raw,
      'status': 'sent',
    });
    expect(parsed.waveform.length, 36);
    expect(parsed.waveform[0], 0.1);
    expect(parsed.waveform[1], 0.1);
    expect(parsed.waveform[2], closeTo(0.42, 0.0001));
    expect(parsed.waveform[3], 1.0);

    final cached = ChatMessage.fromMap(parsed.toCacheMap());
    expect(cached.waveform.length, 36);
    expect(cached.waveform[2], closeTo(0.42, 0.0001));
    expect(cached.waveform[3], 1.0);
  });

  test('formatSongDuration formats real song lengths accurately', () {
    expect(formatSongDuration(0), '0:00');
    expect(formatSongDuration(45), '0:45');
    expect(formatSongDuration(163), '2:43');
  });

  test('PhotoLabItem cleans third-party text and clamps aspect ratio', () {
    expect(
      PhotoLabItem.cleanEnnvoText('Morning coffee on Pinterest https://example.com'),
      'Morning coffee on',
    );
    const tall = PhotoLabItem(
      id: 'pl1',
      title: 'Test',
      imageUrl: 'https://example.com/a.jpg',
      width: 100,
      height: 1000,
    );
    expect(tall.aspectRatio, 0.56);
    final roundTrip = PhotoLabItem.fromMap(tall.toMap());
    expect(roundTrip.id, 'pl1');
    expect(roundTrip.imageUrl, 'https://example.com/a.jpg');
  });

  test('PhotoLabItem.extractRelatedKeywords strips ornaments and stopwords', () {
    const item = PhotoLabItem(
      id: 'rel1',
      title: '⁞ 𝜗ৎ ⁞ Golden Sunset Beach #aesthetic #fyp',
      category: 'Explore',
      imageUrl: 'https://example.com/sunset.jpg',
      durationMs: 30000,
    );
    expect(PhotoLabItem.extractRelatedKeywords(item), 'golden sunset beach');
    expect(item.formattedDuration, '0:30');
    final sug = PhotoLabSuggestion.fromJson({
      'text': 'aesthetic wallpaper',
      'label': 'Wallpaper',
      'image': 'https://i.pinimg.com/60x60/a.jpg',
    });
    expect(sug.text, 'aesthetic wallpaper');
    expect(sug.label, 'Wallpaper');
    expect(sug.imageUrl, 'https://i.pinimg.com/60x60/a.jpg');
  });
}
