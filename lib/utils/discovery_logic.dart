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
