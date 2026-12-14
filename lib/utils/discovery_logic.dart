import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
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
/// Demo users can browse Reels, Feed, Search, and view Comments,
/// while Profile, Messages, Create, and write interactions require an account.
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

/// Shows the black "Welcome to Ennvo" intro only on the user's very first open.
bool shouldShowWelcomeSplash({required bool welcomeSeen}) => !welcomeSeen;

/// Splits reel caption text into normal runs and `#hashtag` runs for crisp styling.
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

