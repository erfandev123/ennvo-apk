import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../utils/discovery_logic.dart';

class AccountSwitcherService {
  AccountSwitcherService._();
  static final AccountSwitcherService instance = AccountSwitcherService._();

  static const String _storageKey = 'ennvo_saved_accounts_v1';
  final ValueNotifier<int> version = ValueNotifier<int>(0);
  List<SavedAccountEntry>? _cache;

  Future<List<SavedAccountEntry>> loadSavedAccounts() async {
    if (_cache != null) return _cache!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final decoded = decodeSavedAccounts(prefs.getString(_storageKey));
      _cache = decoded;
      return decoded;
    } catch (_) {
      return const [];
    }
  }

  Future<void> registerUser(EnnvoUser user) async {
    if (user.isDemo || user.uid.trim().isEmpty) return;
    final current = await loadSavedAccounts();
    final updated = upsertSavedAccount(current, user);
    _cache = updated;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, encodeSavedAccounts(updated));
    } catch (_) {}
    version.value++;
  }

  Future<void> removeAccount(String uid) async {
    if (uid.trim().isEmpty) return;
    final current = await loadSavedAccounts();
    final updated = removeSavedAccount(current, uid);
    _cache = updated;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, encodeSavedAccounts(updated));
    } catch (_) {}
    version.value++;
  }
}
