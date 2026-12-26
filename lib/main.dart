import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'models/ennvo_user.dart';
import 'screens/auth/auth_screen.dart';
import 'screens/shell/app_shell.dart';
import 'services/auth_service.dart';
import 'services/ennvo_security_service.dart';
import 'services/photo_lab_service.dart';
import 'services/local_push_notification_service.dart';
import 'services/push_gateway_service.dart';
import 'theme/ennvo_theme.dart';
import 'utils/discovery_logic.dart';
import 'widgets/ennvo_icons.dart';

const String _kWelcomeSeenKey = 'ennvo_welcome_seen_v1';
const String _kLastTabIndexKey = 'ennvo_last_tab_index_v1';

final RouteObserver<PageRoute<dynamic>> ennvoRouteObserver = RouteObserver<PageRoute<dynamic>>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  EnnvoSecurityService.installCrashShield();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(ennvoSystemOverlayStyle(isDarkSurface: true));

  // Balanced memory footprint for crisp fast scrolling without eviction stutter
  PaintingBinding.instance.imageCache.maximumSize = 140;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 96 << 20;

  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    FirebaseMessaging.onBackgroundMessage(ennvoFirebaseMessagingBackgroundHandler);
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    debugPrint('[Ennvo] Firebase init notice: $e');
  }

  final prefs = await SharedPreferences.getInstance();
  unawaited(LocalPushNotificationService.instance.init());
  final cachedUser = await AuthService.instance.getCachedUser();
  if (cachedUser != null && !cachedUser.isDemo) {
    unawaited(AuthService.instance.ensureFirebaseAuthSession());
    unawaited(PhotoLabService.instance.syncAffinityFromCloud(cachedUser.uid));
  }
  final isDark = prefs.getBool('ennvo_dark_mode') ?? false;
  final navStyle = prefs.getString('ennvo_nav_style') ?? 'classic';
  final dataSaver = prefs.getBool('ennvo_data_saver') ?? false;
  final lastTab = (prefs.getInt(_kLastTabIndexKey) ?? 0).clamp(0, 3);
  final welcomeSeen = prefs.getBool(_kWelcomeSeenKey) ?? false;
  final isFirstLaunch = shouldShowWelcomeSplash(welcomeSeen: welcomeSeen);
  if (isFirstLaunch) {
    await prefs.setBool(_kWelcomeSeenKey, true);
  }

  runApp(
    EnnvoAndroidApp(
      initialUser: cachedUser,
      initialThemeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      initialNavStyle: navStyle,
      initialDataSaver: dataSaver,
      initialTabIndex: lastTab,
      isFirstLaunch: isFirstLaunch,
    ),
  );
}

class EnnvoAndroidApp extends StatefulWidget {
  final EnnvoUser? initialUser;
  final ThemeMode initialThemeMode;
  final String initialNavStyle;
  final bool initialDataSaver;
  final int initialTabIndex;
  final bool isFirstLaunch;

  const EnnvoAndroidApp({
    super.key,
    this.initialUser,
    this.initialThemeMode = ThemeMode.light,
    this.initialNavStyle = 'classic',
    this.initialDataSaver = false,
    this.initialTabIndex = 0,
    this.isFirstLaunch = false,
  });

  @override
  State<EnnvoAndroidApp> createState() => _EnnvoAndroidAppState();
}

class _EnnvoAndroidAppState extends State<EnnvoAndroidApp> {
  EnnvoUser? _currentUser;
  late ThemeMode _themeMode;
  late String _navStyle;
  late bool _dataSaver;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.initialUser;
    _themeMode = widget.initialThemeMode;
    _navStyle = widget.initialNavStyle;
    _dataSaver = widget.initialDataSaver;
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ennvo_dark_mode', mode == ThemeMode.dark);
  }

  Future<void> _setNavStyle(String style) async {
    setState(() => _navStyle = style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ennvo_nav_style', style);
  }

  Future<void> _setDataSaver(bool enabled) async {
    setState(() => _dataSaver = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ennvo_data_saver', enabled);
  }

  void _requireAuthFromDemo() {
    AuthService.instance.signOut();
    setState(() => _currentUser = null);
  }

  @override
  Widget build(BuildContext context) {
    final Widget mainContent = _currentUser == null
        ? AuthScreen(
            onAuthenticated: (user) => setState(() => _currentUser = user),
          )
        : EnnvoAppShell(
            key: ValueKey(_currentUser!.uid),
            currentUser: _currentUser!,
            themeMode: _themeMode,
            navStyle: _navStyle,
            dataSaver: _dataSaver,
            initialTabIndex: widget.initialTabIndex,
            onThemeModeChanged: _setThemeMode,
            onNavStyleChanged: _setNavStyle,
            onDataSaverChanged: _setDataSaver,
            onSignedOut: () => setState(() => _currentUser = null),
            onRequestAccount: _requireAuthFromDemo,
            onAccountSwitched: (user) => setState(() => _currentUser = user),
          );

    return MaterialApp(
      title: 'Ennvo',
      debugShowCheckedModeBanner: false,
      theme: EnnvoTheme.light(),
      darkTheme: EnnvoTheme.dark(),
      themeMode: _themeMode,
      navigatorObservers: [ennvoRouteObserver],
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: ennvoSystemOverlayStyle(isDarkSurface: _showSplash || _themeMode == ThemeMode.dark),
        child: Stack(
          fit: StackFit.expand,
          children: [
            mainContent,
            if (_showSplash)
              _EnnvoSymbolLaunchSplash(
                showWelcomeCaption: widget.isFirstLaunch,
                onCompleted: () {
                  if (mounted) setState(() => _showSplash = false);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _EnnvoSymbolLaunchSplash extends StatefulWidget {
  final bool showWelcomeCaption;
  final VoidCallback onCompleted;

  const _EnnvoSymbolLaunchSplash({
    required this.showWelcomeCaption,
    required this.onCompleted,
  });

  @override
  State<_EnnvoSymbolLaunchSplash> createState() => _EnnvoSymbolLaunchSplashState();
}

class _EnnvoSymbolLaunchSplashState extends State<_EnnvoSymbolLaunchSplash>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _screenFade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    _screenFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.66, 1.0, curve: Curves.easeOut)),
    );

    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onCompleted();
      }
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        return Opacity(
          opacity: _screenFade.value,
          child: child,
        );
      },
      child: Material(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EnnvoSymbolMark(size: 84, color: Colors.white),
              const SizedBox(height: 12),
              const Text(
                'Ennvo',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              if (widget.showWelcomeCaption) ...[
                const SizedBox(height: 6),
                const Text(
                  'Welcome to Ennvo',
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
