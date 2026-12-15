import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'models/ennvo_user.dart';
import 'screens/auth/auth_screen.dart';
import 'screens/shell/app_shell.dart';
import 'services/auth_service.dart';
import 'theme/ennvo_theme.dart';
import 'utils/discovery_logic.dart';

const String _kWelcomeSeenKey = 'ennvo_welcome_seen_v1';

final RouteObserver<PageRoute<dynamic>> ennvoRouteObserver = RouteObserver<PageRoute<dynamic>>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(ennvoSystemOverlayStyle(isDarkSurface: false));

  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    debugPrint('[Ennvo] Firebase init notice: $e');
  }

  final prefs = await SharedPreferences.getInstance();
  final cachedUser = await AuthService.instance.getCachedUser();
  final isDark = prefs.getBool('ennvo_dark_mode') ?? false;
  final navStyle = prefs.getString('ennvo_nav_style') ?? 'classic';
  final dataSaver = prefs.getBool('ennvo_data_saver') ?? false;
  final welcomeSeen = prefs.getBool(_kWelcomeSeenKey) ?? false;
  final showWelcomeSplash = shouldShowWelcomeSplash(welcomeSeen: welcomeSeen);
  if (showWelcomeSplash) {
    await prefs.setBool(_kWelcomeSeenKey, true);
  }

  runApp(
    EnnvoAndroidApp(
      initialUser: cachedUser,
      initialThemeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      initialNavStyle: navStyle,
      initialDataSaver: dataSaver,
      initialShowSplash: showWelcomeSplash,
    ),
  );
}

class EnnvoAndroidApp extends StatefulWidget {
  final EnnvoUser? initialUser;
  final ThemeMode initialThemeMode;
  final String initialNavStyle;
  final bool initialDataSaver;
  final bool initialShowSplash;

  const EnnvoAndroidApp({
    super.key,
    this.initialUser,
    this.initialThemeMode = ThemeMode.light,
    this.initialNavStyle = 'classic',
    this.initialDataSaver = false,
    this.initialShowSplash = false,
  });

  @override
  State<EnnvoAndroidApp> createState() => _EnnvoAndroidAppState();
}

class _EnnvoAndroidAppState extends State<EnnvoAndroidApp> {
  EnnvoUser? _currentUser;
  late ThemeMode _themeMode;
  late String _navStyle;
  late bool _dataSaver;
  late bool _showSplash;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.initialUser;
    _themeMode = widget.initialThemeMode;
    _navStyle = widget.initialNavStyle;
    _dataSaver = widget.initialDataSaver;
    _showSplash = widget.initialShowSplash;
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
            currentUser: _currentUser!,
            themeMode: _themeMode,
            navStyle: _navStyle,
            dataSaver: _dataSaver,
            onThemeModeChanged: _setThemeMode,
            onNavStyleChanged: _setNavStyle,
            onDataSaverChanged: _setDataSaver,
            onSignedOut: () => setState(() => _currentUser = null),
            onRequestAccount: _requireAuthFromDemo,
          );

    return MaterialApp(
      title: 'Ennvo',
      debugShowCheckedModeBanner: false,
      theme: EnnvoTheme.light(),
      darkTheme: EnnvoTheme.dark(),
      themeMode: _themeMode,
      navigatorObservers: [ennvoRouteObserver],
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: ennvoSystemOverlayStyle(isDarkSurface: _themeMode == ThemeMode.dark),
        child: Stack(
          fit: StackFit.expand,
          children: [
            mainContent,
            if (_showSplash)
              _EnnvoIntroSplash(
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

class _EnnvoIntroSplash extends StatefulWidget {
  final VoidCallback onCompleted;

  const _EnnvoIntroSplash({required this.onCompleted});

  @override
  State<_EnnvoIntroSplash> createState() => _EnnvoIntroSplashState();
}

class _EnnvoIntroSplashState extends State<_EnnvoIntroSplash> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _textOpacity;
  late Animation<double> _textScale;
  late Animation<Offset> _textSlide;
  late Animation<double> _screenFade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    );
    _textOpacity = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.08, 0.52, curve: Curves.easeOut),
    );
    _textScale = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.08, 0.62, curve: Curves.easeOutCubic)),
    );
    _textSlide = Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.08, 0.56, curve: Curves.easeOutCubic)),
    );
    _screenFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.76, 1.0, curve: Curves.easeInOut)),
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
      builder: (_, __) {
        return Opacity(
          opacity: _screenFade.value,
          child: Material(
            color: Colors.black,
            child: Center(
              child: SlideTransition(
                position: _textSlide,
                child: ScaleTransition(
                  scale: _textScale,
                  child: FadeTransition(
                    opacity: _textOpacity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Welcome to',
                          style: TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            letterSpacing: 2.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            colors: [Colors.white, Color(0xFF60A5FA), Color(0xFF38BDF8)],
                          ).createShader(bounds),
                          child: const Text(
                            'Ennvo',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 40,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.8,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
