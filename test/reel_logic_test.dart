import 'package:flutter_test/flutter_test.dart';
import 'package:ennvo_app/models/reel_post.dart';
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
}
