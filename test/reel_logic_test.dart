import 'package:flutter_test/flutter_test.dart';
import 'package:ennvo_app/models/chat_models.dart';
import 'package:ennvo_app/models/ennvo_user.dart';
import 'package:ennvo_app/models/reel_post.dart';
import 'package:ennvo_app/models/story_item.dart';
import 'package:ennvo_app/utils/discovery_logic.dart';
import 'package:ennvo_app/utils/ennvo_formatters.dart';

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
}
