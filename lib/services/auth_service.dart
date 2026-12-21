import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../utils/discovery_logic.dart';
import '../utils/ennvo_formatters.dart';
import 'account_switcher_service.dart';
import 'app_prefs_service.dart';
import 'chat_service.dart';
import 'feed_service.dart';
import 'in_app_notification_service.dart';
import 'reels_service.dart';
import 'search_service.dart';
import 'user_service.dart';

class GoogleSignInPendingOnboarding {
  final String uid;
  final String email;
  final String displayName;
  final String? photoUrl;

  const GoogleSignInPendingOnboarding({
    required this.uid,
    required this.email,
    required this.displayName,
    this.photoUrl,
  });
}

class GoogleAuthOutcome {
  final EnnvoUser? user;
  final GoogleSignInPendingOnboarding? pendingOnboarding;

  const GoogleAuthOutcome({this.user, this.pendingOnboarding});
}

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String _cachedUserKey = 'ennvo_last_active_user_v1';
  static const String _rememberIdentifierKey = 'ennvo_remember_login_v1';

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: ['email', 'profile']);

  Future<void> _clearAllCachesOnAccountBoundary() async {
    ChatService.instance.clearSessionMemory();
    SearchService.instance.clearSessionMemory();
    UserService.instance.clearSessionMemory();
    ReelsService.instance.clearSessionMemory();
    AppPrefsService.instance.clearSession();
    InAppNotificationService.instance.stop();
    await FeedService.instance.clearSessionMemory();
  }

  Future<User?> ensureFirebaseAuthSession() async {
    final current = _auth.currentUser;
    if (current != null) return current;
    try {
      final cred = await _auth.signInAnonymously().timeout(const Duration(seconds: 5));
      return cred.user;
    } catch (_) {
      return _auth.currentUser;
    }
  }

  Future<EnnvoUser?> getCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final user = EnnvoUser.fromJsonString(prefs.getString(_cachedUserKey));
    if (user != null) {
      UserService.instance.publishUser(user);
      AppPrefsService.instance.loadForUser(user);
    }
    return user;
  }

  Future<void> saveCachedUser(EnnvoUser user) async {
    UserService.instance.publishUser(user);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedUserKey, user.toJsonString());
    if (!user.isDemo) {
      await AccountSwitcherService.instance.registerUser(user);
    }
  }

  Future<EnnvoUser> switchAccount(EnnvoUser target) async {
    await _clearAllCachesOnAccountBoundary();
    var resolved = target;
    if (!target.isDemo) {
      await ensureFirebaseAuthSession();
      try {
        final fresh = await UserService.instance
            .fetchUser(target.uid)
            .timeout(const Duration(seconds: 3));
        if (fresh != null) {
          resolved = fresh;
        }
      } catch (_) {}
    }
    await saveCachedUser(resolved);
    await AppPrefsService.instance.loadForUser(resolved);
    return resolved;
  }

  Future<String?> getRememberedIdentifier() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_rememberIdentifierKey);
  }

  Future<void> saveRememberedIdentifier(String identifier) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_rememberIdentifierKey, identifier.trim());
  }

  Future<bool> isUsernameUnique(String username) async {
    final snap = await _db
        .collection('users')
        .where('username', isEqualTo: username.trim().toLowerCase())
        .limit(1)
        .get();
    return snap.docs.isEmpty;
  }

  Future<EnnvoUser> signInWithEmailOrUsername({
    required String identifier,
    required String password,
    bool rememberMe = true,
  }) async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      throw Exception('Please enter your email or username');
    }
    if (password.isEmpty) {
      throw Exception('Please enter your password');
    }

    String targetEmail = trimmed;
    EnnvoUser? foundDoc;

    if (!trimmed.contains('@')) {
      final cleanUser = trimmed.toLowerCase().replaceAll('@', '');
      final q = await _db
          .collection('users')
          .where('username', isEqualTo: cleanUser)
          .limit(1)
          .get();
      if (q.docs.isEmpty) {
        throw Exception('No account found with username @$cleanUser');
      }
      foundDoc = EnnvoUser.fromDoc(q.docs.first);
      targetEmail = foundDoc.email.isNotEmpty
          ? foundDoc.email
          : '$cleanUser@ennvo.app';
    }

    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: targetEmail,
        password: password,
      );
      final uid = cred.user!.uid;
      final userRef = _db.collection('users').doc(uid);
      final docSnap = await userRef.get();

      EnnvoUser user;
      if (docSnap.exists) {
        user = EnnvoUser.fromDoc(docSnap);
        final updates = <String, dynamic>{};
        if (!user.hasPassword) updates['hasPassword'] = true;
        if (user.isDeactivated) {
          updates['deactivated'] = false;
          updates['isDeactivated'] = false;
          updates['isOnline'] = true;
          user = user.copyWith(isDeactivated: false, isOnline: true);
        }
        if (updates.isNotEmpty) {
          await userRef.set(updates, SetOptions(merge: true));
        }
      } else if (foundDoc != null) {
        user = foundDoc;
      } else {
        final fallbackUsername = sanitizeUsername(targetEmail, fallbackSeed: uid);
        user = EnnvoUser(
          uid: uid,
          name: cred.user?.displayName ?? fallbackUsername,
          username: fallbackUsername,
          email: targetEmail,
          avatar: cred.user?.photoURL ??
              'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(fallbackUsername)}',
        );
        await userRef.set({
          ...user.toCacheMap(),
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await _clearAllCachesOnAccountBoundary();
      await saveCachedUser(user);
      unawaited(AppPrefsService.instance.loadForUser(user));
      if (rememberMe) {
        unawaited(saveRememberedIdentifier(trimmed));
      }
      return user;
    } on FirebaseAuthException catch (e) {
      if (foundDoc == null && trimmed.contains('@')) {
        try {
          final q = await _db
              .collection('users')
              .where('email', isEqualTo: trimmed.toLowerCase())
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 3));
          if (q.docs.isNotEmpty) {
            foundDoc = EnnvoUser.fromDoc(q.docs.first);
          }
        } catch (_) {}
      }
      if (foundDoc != null && (!foundDoc.hasPassword || foundDoc.authProvider == 'google')) {
        throw Exception('This account was created with Google. Please tap "Continue with Google".');
      }
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        throw Exception('Incorrect password. Tap "Forgot Password?" below to reset it.');
      }
      if (e.code == 'user-not-found') {
        throw Exception('No account found with this email or username.');
      }
      if (e.code == 'too-many-requests') {
        throw Exception('Too many login attempts. Please wait a moment.');
      }
      throw Exception(e.message ?? 'Login failed');
    }
  }

  Future<EnnvoUser> signUp({
    required String name,
    required String email,
    required String password,
    required String location,
    String? username,
    String? avatarUrl,
    String? bannerUrl,
    double? lat,
    double? lng,
  }) async {
    final cleanName = name.trim();
    final rawContact = email.trim();
    if (cleanName.isEmpty) throw Exception('Please enter your full name');
    if (rawContact.isEmpty) {
      throw Exception('Please enter your email address or phone number');
    }

    final isPhoneOnly = !rawContact.contains('@') && RegExp(r'^\+?[0-9\s\-]{7,15}$').hasMatch(rawContact);
    final digits = rawContact.replaceAll(RegExp(r'[^0-9]'), '');
    final authEmail = isPhoneOnly ? 'phone_$digits@ennvo.app' : rawContact;
    if (!authEmail.contains('@')) {
      throw Exception('Please enter a valid email address or phone number');
    }
    if (password.length < 6) {
      throw Exception('Password must be at least 6 characters');
    }

    var generatedUsername = (username != null && username.trim().isNotEmpty)
        ? sanitizeUsername(username)
        : sanitizeUsername(authEmail);
    if (username != null &&
        username.trim().isNotEmpty &&
        isReservedUsername(generatedUsername)) {
      throw Exception('Username @$generatedUsername is reserved and cannot be used');
    }
    if (isReservedUsername(generatedUsername)) {
      generatedUsername = '${generatedUsername}_${DateTime.now().millisecondsSinceEpoch.toString().substring(9)}';
    }
    final unique = await isUsernameUnique(generatedUsername);
    if (!unique) {
      generatedUsername = '${generatedUsername}_${DateTime.now().millisecondsSinceEpoch.toString().substring(9)}';
    }

    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: authEmail,
        password: password,
      );
      final uid = cred.user!.uid;
      final resolved = resolveLocationMeta(location, lat: lat, lng: lng);
      final finalAvatar = (avatarUrl != null && avatarUrl.trim().isNotEmpty)
          ? avatarUrl.trim()
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(cleanName)}';
      final finalBanner = (bannerUrl ?? '').trim();

      final user = EnnvoUser(
        uid: uid,
        name: cleanName,
        username: generatedUsername,
        email: authEmail,
        avatar: finalAvatar,
        banner: finalBanner,
        location: resolved.location,
        locationCity: resolved.city,
        locationCountry: resolved.country,
        locationLat: resolved.lat,
        locationLng: resolved.lng,
        hasPassword: true,
        authProvider: 'password',
      );

      await _db.collection('users').doc(uid).set({
        ...user.toCacheMap(),
        if (isPhoneOnly) 'phone': rawContact,
        'gender': 'male',
        'dob': '',
        'locationUpdatedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      await _clearAllCachesOnAccountBoundary();
      await saveCachedUser(user);
      await AppPrefsService.instance.loadForUser(user);
      return user;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        throw Exception('This email or phone is already registered. Please log in instead.');
      }
      throw Exception(e.message ?? 'Account creation failed');
    }
  }

  Future<GoogleAuthOutcome?> signInWithGoogle() async {
    final googleAccount = await _googleSignIn.signIn();
    if (googleAccount == null) return null;

    final googleAuth = await googleAccount.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCred = await _auth.signInWithCredential(credential);
    final fbUser = userCred.user;
    if (fbUser == null) return null;

    final docRef = _db.collection('users').doc(fbUser.uid);
    final docSnap = await docRef.get();
    final hasPass = fbUser.providerData.any((p) => p.providerId == 'password');

    if (docSnap.exists) {
      var existing = EnnvoUser.fromDoc(docSnap);
      final updates = <String, dynamic>{
        'hasPassword': existing.hasPassword || hasPass,
        'authProvider': (existing.hasPassword || hasPass) ? 'both' : 'google',
      };
      if (existing.isDeactivated) {
        updates['deactivated'] = false;
        updates['isDeactivated'] = false;
        updates['isOnline'] = true;
        existing = existing.copyWith(isDeactivated: false, isOnline: true);
      }
      await docRef.set(updates, SetOptions(merge: true));
      await _clearAllCachesOnAccountBoundary();
      await saveCachedUser(existing);
      await AppPrefsService.instance.loadForUser(existing);
      return GoogleAuthOutcome(user: existing);
    }

    if (fbUser.email != null && fbUser.email!.isNotEmpty) {
      final emailSnap = await _db
          .collection('users')
          .where('email', isEqualTo: fbUser.email!.toLowerCase())
          .limit(1)
          .get();
      if (emailSnap.docs.isNotEmpty) {
        var existing = EnnvoUser.fromDoc(emailSnap.docs.first);
        if (existing.isDeactivated) {
          await emailSnap.docs.first.reference.set({
            'deactivated': false,
            'isDeactivated': false,
            'isOnline': true,
          }, SetOptions(merge: true));
          existing = existing.copyWith(isDeactivated: false, isOnline: true);
        }
        await _clearAllCachesOnAccountBoundary();
        await saveCachedUser(existing);
        await AppPrefsService.instance.loadForUser(existing);
        return GoogleAuthOutcome(user: existing);
      }
    }

    return GoogleAuthOutcome(
      pendingOnboarding: GoogleSignInPendingOnboarding(
        uid: fbUser.uid,
        email: fbUser.email ?? '',
        displayName: fbUser.displayName ?? 'Ennvo User',
        photoUrl: fbUser.photoURL,
      ),
    );
  }

  Future<EnnvoUser> completeGoogleOnboarding({
    required GoogleSignInPendingOnboarding pending,
    required String username,
    required String location,
    double? lat,
    double? lng,
  }) async {
    final cleanUsername = username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
    if (cleanUsername.length < 3) {
      throw Exception('Username must be at least 3 characters');
    }
    if (isReservedUsername(cleanUsername)) {
      throw Exception('Username @$cleanUsername is reserved and cannot be used');
    }
    final unique = await isUsernameUnique(cleanUsername);
    if (!unique) {
      throw Exception('Username @$cleanUsername is already taken');
    }

    final resolved = resolveLocationMeta(location, lat: lat, lng: lng);
    final user = EnnvoUser(
      uid: pending.uid,
      name: pending.displayName.isNotEmpty ? pending.displayName : cleanUsername,
      username: cleanUsername,
      email: pending.email,
      avatar: pending.photoUrl ??
          'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(cleanUsername)}',
      location: resolved.location,
      locationCity: resolved.city,
      locationCountry: resolved.country,
      locationLat: resolved.lat,
      locationLng: resolved.lng,
      hasPassword: false,
      authProvider: 'google',
    );

    await _db.collection('users').doc(pending.uid).set({
      ...user.toCacheMap(),
      'locationUpdatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _clearAllCachesOnAccountBoundary();
    await saveCachedUser(user);
    await AppPrefsService.instance.loadForUser(user);
    return user;
  }

  Future<String> sendPasswordReset(String identifier) async {
    var email = identifier.trim();
    if (email.isEmpty) throw Exception('Please enter your email or username');
    if (!email.contains('@')) {
      final cleanUser = email.toLowerCase().replaceAll('@', '');
      final q = await _db
          .collection('users')
          .where('username', isEqualTo: cleanUser)
          .limit(1)
          .get();
      if (q.docs.isEmpty) {
        throw Exception('No account found with username @$cleanUser');
      }
      final u = EnnvoUser.fromDoc(q.docs.first);
      if (!u.email.contains('@')) {
        throw Exception('No email address linked to @$cleanUser');
      }
      email = u.email;
    }
    await _auth.sendPasswordResetEmail(email: email);
    return email;
  }

  EnnvoUser buildDemoUser() {
    return const EnnvoUser(
      uid: 'demo-user-alex',
      name: 'Alex Morgan',
      username: 'alexmorgan',
      email: 'alex@ennvo.app',
      avatar: 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop',
      bio: 'Exploring Ennvo Android Reels',
      location: 'Dhaka, Bangladesh',
      locationCity: 'Dhaka',
      locationCountry: 'Bangladesh',
      locationLat: 23.8103,
      locationLng: 90.4125,
      isVerified: true,
      followersCount: 1240,
      followingCount: 186,
      postsCount: 24,
      isDemo: true,
    );
  }

  Future<void> signOut() async {
    await _clearAllCachesOnAccountBoundary();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cachedUserKey);
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    await _auth.signOut();
  }
}
