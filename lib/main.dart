import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  final cachedUser = await AuthService.instance.getCachedUser();
  runApp(EnnvoAndroidApp(initialUser: cachedUser));
}

class EnnvoAndroidApp extends StatefulWidget {
  final EnnvoUser? initialUser;

  const EnnvoAndroidApp({super.key, this.initialUser});

  @override
  State<EnnvoAndroidApp> createState() => _EnnvoAndroidAppState();
}

class _EnnvoAndroidAppState extends State<EnnvoAndroidApp> {
  EnnvoUser? _currentUser;
  ThemeMode _themeMode = ThemeMode.light;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.initialUser;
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
              onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
              onSignedOut: () => setState(() => _currentUser = null),
            ),
    );
  }
}
