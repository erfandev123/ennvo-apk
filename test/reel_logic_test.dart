import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ennvo_app/models/chat_models.dart';
import 'package:ennvo_app/models/ennvo_user.dart';
import 'package:ennvo_app/models/reel_post.dart';
import 'package:ennvo_app/models/story_item.dart';
import 'package:ennvo_app/utils/discovery_logic.dart';
import 'package:ennvo_app/utils/ennvo_formatters.dart';
import 'package:ennvo_app/services/drafts_and_songs_service.dart';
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
    expect(glassInsets.timelineBottom, 104.0);
    expect(glassInsets.bottomClearance, 112.0);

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

  test('buildSanitizedR2Key produces strict single-slash R2 keys for nested prefixes and messy filenames', () {
    final key = buildSanitizedR2Key(
      'reels/videos',
      'My 4K Clip (final)!.mp4',
      timestampMs: 1730000000000,
    );
    expect(key, 'reels_videos/1730000000000_My_4K_Clip_final_.mp4');
    expect(RegExp(r'^[A-Za-z0-9_-]+\/[A-Za-z0-9._-]+$').hasMatch(key), true);

    final fallbackKey = buildSanitizedR2Key('///', '///', timestampMs: 12345);
    expect(fallbackKey, 'media/12345_upload.bin');
  });

  test('computeChatGroupLayout groups adjacent same-sender messages within window and splits calls or gaps', () {
    final t0 = DateTime(2026, 1, 1, 10, 0, 0);
    final msgs = [
      ChatMessage(id: '1', senderId: 'u1', content: 'Hey', createdAt: t0),
      ChatMessage(id: '2', senderId: 'u1', content: 'How are you?', createdAt: t0.add(const Duration(seconds: 40))),
      ChatMessage(id: '3', senderId: 'u1', content: 'Later!', createdAt: t0.add(const Duration(minutes: 10))),
      ChatMessage(id: '4', senderId: 'u2', content: 'Good!', createdAt: t0.add(const Duration(minutes: 10, seconds: 15))),
      ChatMessage(id: '5', senderId: 'u2', type: 'call', content: 'Audio call', createdAt: t0.add(const Duration(minutes: 10, seconds: 30))),
    ];
    final layout = computeChatGroupLayout(msgs, maxGapMinutes: 3);
    expect(layout.length, 5);
    expect(layout[0], (isFirstInGroup: true, isLastInGroup: false));
    expect(layout[1], (isFirstInGroup: false, isLastInGroup: true));
    expect(layout[2], (isFirstInGroup: true, isLastInGroup: true));
    expect(layout[3], (isFirstInGroup: true, isLastInGroup: true));
    expect(layout[4], (isFirstInGroup: true, isLastInGroup: true));
  });

  test('mergeUniqueFriends deduplicates by UID, excludes self, and upgrades richer profile fields', () {
    const basicMaya = EnnvoUser(
      uid: 'u-maya',
      name: 'Ennvo User',
      username: '',
      email: '',
      avatar: '',
    );
    const richMaya = EnnvoUser(
      uid: 'u-maya',
      name: 'Maya Lin',
      username: 'mayalin',
      email: '',
      avatar: 'https://example.com/maya.jpg',
      isOnline: true,
    );
    const me = EnnvoUser(uid: 'u-me', name: 'Me', username: 'me', email: '', avatar: '');
    const rafi = EnnvoUser(uid: 'u-rafi', name: 'Rafi', username: 'rafi', email: '', avatar: '');

    final merged = mergeUniqueFriends(
      [
        [me, basicMaya],
        [richMaya, rafi, basicMaya],
      ],
      excludeUid: 'u-me',
    );
    expect(merged.map((u) => u.uid).toList(), ['u-maya', 'u-rafi']);
    expect(merged.first.name, 'Maya Lin');
    expect(merged.first.avatar, 'https://example.com/maya.jpg');
    expect(merged.first.isOnline, true);
  });

  test('extractSongsFromPosts extracts unique real songs and ignores Original audio', () {
    const posts = [
      ReelPost(
        id: 'p1',
        authorId: 'u1',
        authorName: 'Erfan',
        authorAvatar: '',
        text: 'Clip 1',
        media: ['https://example.com/1.mp4'],
        songTitle: 'Original audio',
      ),
      ReelPost(
        id: 'p2',
        authorId: 'u2',
        authorName: 'Maya',
        authorAvatar: '',
        text: 'Clip 2',
        media: ['https://example.com/2.mp4'],
        songTitle: 'Dhaka Sunset',
        songArtist: 'LoFi Lab',
      ),
      ReelPost(
        id: 'p3',
        authorId: 'u3',
        authorName: 'Rafi',
        authorAvatar: '',
        text: 'Clip 3',
        media: ['https://example.com/3.jpg'],
        songTitle: 'Dhaka Sunset',
        songArtist: 'LoFi Lab',
        songUrl: 'https://example.com/sunset.mp3',
      ),
    ];

    final songs = extractSongsFromPosts(posts);
    expect(songs.length, 1);
    expect(songs.first.title, 'Dhaka Sunset');
    expect(songs.first.previewUrl, 'https://example.com/sunset.mp3');
  });
}
