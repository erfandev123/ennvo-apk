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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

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

  runApp(
    EnnvoAndroidApp(
      initialUser: cachedUser,
      initialThemeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      initialNavStyle: navStyle,
      initialDataSaver: dataSaver,
    ),
  );
}

class EnnvoAndroidApp extends StatefulWidget {
  final EnnvoUser? initialUser;
  final ThemeMode initialThemeMode;
  final String initialNavStyle;
  final bool initialDataSaver;

  const EnnvoAndroidApp({
    super.key,
    this.initialUser,
    this.initialThemeMode = ThemeMode.light,
    this.initialNavStyle = 'classic',
    this.initialDataSaver = false,
  });

  @override
  State<EnnvoAndroidApp> createState() => _EnnvoAndroidAppState();
}

class _EnnvoAndroidAppState extends State<EnnvoAndroidApp> {
  EnnvoUser? _currentUser;
  late ThemeMode _themeMode;
  late String _navStyle;
  late bool _dataSaver;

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

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ennvo',
      debugShowCheckedModeBanner: false,
      theme: EnnvoTheme.light(),
      darkTheme: EnnvoTheme.dark(),
      themeMode: _themeMode,
      home: _currentUser == null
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
            ),
    );
  }
}
