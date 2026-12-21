import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';

enum _AuthScreenMode { signIn, landing, signUp, forgot, googleSetup, congrats }

class AuthScreen extends StatefulWidget {
  final ValueChanged<EnnvoUser> onAuthenticated;
  final bool allowCancel;

  const AuthScreen({
    super.key,
    required this.onAuthenticated,
    this.allowCancel = false,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with TickerProviderStateMixin {
  final ImagePicker _picker = ImagePicker();

  _AuthScreenMode _mode = _AuthScreenMode.signIn;
  int _signUpStep = 0; // 0: Name+Username, 1: Contact+Location, 2: Passwords, 3: Photo & Preview
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _rememberMe = true;
  bool _agreeTerms = true;
  bool _detectingLocation = false;
  bool _usernameEditedManually = false;
  bool _checkingUsername = false;
  bool? _usernameAvailable;
  String? _suggestedUsername;
  Timer? _usernameDebounce;
  String? _error;
  String? _successMsg;

  // Motion: subtle ambient backdrop + button zoom-expand reveal
  late final AnimationController _ambientCtrl;
  late final AnimationController _expandCtrl;
  Rect? _expandOriginRect;
  bool _isExpandingReveal = false;
  EnnvoUser? _pendingRevealUser;
  Color _expandAccent = EnnvoColors.royalBlue;
  bool _expandToCongrats = false;

  // Keys on primary action buttons so zoom-expand originates from the clicked button
  final GlobalKey _loginBtnKey = GlobalKey();
  final GlobalKey _signUpSubmitKey = GlobalKey();
  final GlobalKey _googleSubmitKey = GlobalKey();
  final GlobalKey _googleBtnKey = GlobalKey();

  // Sign-in + shared controllers
  final TextEditingController _identifierCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  // Multi-step Sign-Up controllers
  final TextEditingController _firstNameCtrl = TextEditingController();
  final TextEditingController _lastNameCtrl = TextEditingController();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _contactCtrl = TextEditingController();
  final TextEditingController _confirmPasswordCtrl = TextEditingController();
  final TextEditingController _locationCtrl = TextEditingController();
  final TextEditingController _googleUsernameCtrl = TextEditingController();

  String _avatarDataUri = '';
  String _bannerDataUri = '';
  double? _lat;
  double? _lng;
  GoogleSignInPendingOnboarding? _pendingGoogle;
  EnnvoUser? _newlyCreatedUser;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat(reverse: true);
    _expandCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _loadRemembered();
  }

  Future<void> _loadRemembered() async {
    final saved = await AuthService.instance.getRememberedIdentifier();
    if (saved != null && saved.isNotEmpty && mounted) {
      _identifierCtrl.text = saved;
    }
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    _ambientCtrl.dispose();
    _expandCtrl.dispose();
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _usernameCtrl.dispose();
    _contactCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _locationCtrl.dispose();
    _googleUsernameCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthScreenMode next) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _mode = next;
      if (next == _AuthScreenMode.signUp) {
        _signUpStep = 0;
      }
      _error = null;
      _successMsg = null;
    });
  }

  void _onNameFieldChanged() {
    if (_usernameEditedManually) return;
    final generated = buildAutoUsername(_firstNameCtrl.text, _lastNameCtrl.text);
    _usernameCtrl.value = TextEditingValue(
      text: generated,
      selection: TextSelection.collapsed(offset: generated.length),
    );
    _scheduleUsernameCheck(generated);
  }

  void _scheduleUsernameCheck(String raw) {
    _usernameDebounce?.cancel();
    final clean = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
    if (clean.length < 3) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = null;
        _suggestedUsername = null;
      });
      return;
    }
    setState(() {
      _checkingUsername = true;
      _suggestedUsername = null;
    });
    _usernameDebounce = Timer(const Duration(milliseconds: 340), () async {
      try {
        final unique = await AuthService.instance.isUsernameUnique(clean);
        String? alt;
        if (!unique) {
          final suffix = (DateTime.now().millisecond % 90 + 10).toString();
          final candidate = '${clean.length > 14 ? clean.substring(0, 14) : clean}$suffix';
          final altOk = await AuthService.instance.isUsernameUnique(candidate);
          alt = altOk ? candidate : '${clean}_env';
        }
        if (!mounted) return;
        final latestClean = _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
        if (latestClean != clean) return;
        setState(() {
          _checkingUsername = false;
          _usernameAvailable = unique;
          _suggestedUsername = alt;
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _checkingUsername = false;
            _usernameAvailable = null;
          });
        }
      }
    });
  }

  Future<void> _detectGpsLocation() async {
    if (_detectingLocation) return;
    setState(() {
      _detectingLocation = true;
      _error = null;
    });
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever || perm == LocationPermission.denied) {
        if (mounted) {
          setState(() => _error = 'Allow location access to auto-fill your village, district, and country.');
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );

      final lat = double.parse(pos.latitude.toStringAsFixed(4));
      final lng = double.parse(pos.longitude.toStringAsFixed(4));
      String? resolvedLabel;

      try {
        final uri = Uri.parse(
          'https://api.bigdatacloud.net/data/reverse-geocode-client'
          '?latitude=${pos.latitude}&longitude=${pos.longitude}&localityLanguage=en',
        );
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
          final locality = (jsonMap['locality'] as String?) ?? '';
          final city = (jsonMap['city'] as String?) ?? (jsonMap['principalSubdivision'] as String?) ?? '';
          final country = (jsonMap['countryName'] as String?) ?? '';
          resolvedLabel = formatReverseGeocodedLocation(
            villageOrArea: locality,
            districtOrCity: city,
            country: country,
          );
        }
      } catch (_) {}

      if (resolvedLabel == null || resolvedLabel.isEmpty) {
        try {
          final nomUri = Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?format=jsonv2'
            '&lat=${pos.latitude}&lon=${pos.longitude}',
          );
          final nomRes = await http
              .get(nomUri, headers: {'User-Agent': 'EnnvoAndroidApp/1.0'})
              .timeout(const Duration(seconds: 6));
          if (nomRes.statusCode == 200) {
            final map = jsonDecode(nomRes.body) as Map<String, dynamic>;
            final addr = (map['address'] as Map<String, dynamic>?) ?? const {};
            resolvedLabel = formatReverseGeocodedLocation(
              villageOrArea: (addr['village'] ?? addr['suburb'] ?? addr['town'])?.toString(),
              districtOrCity: (addr['state_district'] ?? addr['city'] ?? addr['county'])?.toString(),
              country: addr['country']?.toString(),
            );
          }
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _lat = lat;
        _lng = lng;
        if (resolvedLabel != null && resolvedLabel.isNotEmpty) {
          _locationCtrl.text = resolvedLabel;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not detect GPS location. You can type your area manually.');
      }
    } finally {
      if (mounted) setState(() => _detectingLocation = false);
    }
  }

  Future<void> _pickDeviceImage({required bool isBanner}) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: isBanner ? 1200 : 800,
        maxHeight: isBanner ? 720 : 800,
        imageQuality: 82,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final cropped = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        isCircle: !isBanner,
        aspectRatio: isBanner ? 16 / 9 : 1.0,
        title: isBanner ? 'Crop Cover Banner' : 'Crop Profile Photo',
      );
      if (cropped == null || !mounted) return;
      setState(() {
        if (isBanner) {
          _bannerDataUri = cropped;
        } else {
          _avatarDataUri = cropped;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to pick photo from gallery. Please check storage permissions.');
      }
    }
  }

  void _notifyAuthenticated(EnnvoUser user) {
    unawaited(FeedService.instance.loadCachedFeedPosts());
    unawaited(FeedService.instance.refreshFeedPosts());
    unawaited(ReelsService.instance.loadCachedReels());
    widget.onAuthenticated(user);
  }

  Rect _captureButtonRect(GlobalKey key) {
    final screen = MediaQuery.sizeOf(context);
    final ctx = key.currentContext;
    if (ctx != null) {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final offset = box.localToGlobal(Offset.zero);
        return offset & box.size;
      }
    }
    return Rect.fromCenter(
      center: Offset(screen.width / 2, screen.height * 0.62),
      width: screen.width - 48,
      height: 52,
    );
  }

  Future<void> _triggerButtonZoomReveal({
    required GlobalKey buttonKey,
    required EnnvoUser user,
    Color? accent,
    bool showCongratsAfter = false,
  }) async {
    if (!mounted || _isExpandingReveal) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();

    final rect = _captureButtonRect(buttonKey);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Start warming home feeds immediately while the zoom graphic plays
    unawaited(FeedService.instance.loadCachedFeedPosts());
    unawaited(ReelsService.instance.loadCachedReels());

    setState(() {
      _expandOriginRect = rect;
      _expandAccent = accent ?? (isDark ? EnnvoColors.primaryBlue : EnnvoColors.royalBlue);
      _pendingRevealUser = user;
      _expandToCongrats = showCongratsAfter;
      _isExpandingReveal = true;
      _isLoading = false;
    });

    try {
      await _expandCtrl.forward(from: 0.0);
    } catch (_) {}

    if (!mounted) return;
    if (_expandToCongrats) {
      setState(() {
        _newlyCreatedUser = user;
        _mode = _AuthScreenMode.congrats;
        _isExpandingReveal = false;
      });
      _expandCtrl.reset();
    } else {
      _notifyAuthenticated(user);
    }
  }

  Future<void> _handleSignIn() async {
    setState(() {
      _error = null;
      _successMsg = null;
      _isLoading = true;
    });
    try {
      final user = await AuthService.instance.signInWithEmailOrUsername(
        identifier: _identifierCtrl.text,
        password: _passwordCtrl.text,
        rememberMe: _rememberMe,
      );
      if (mounted) {
        await _triggerButtonZoomReveal(buttonKey: _loginBtnKey, user: user);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _nextSignUpStep() async {
    final err = validateSignUpStep(
      step: _signUpStep,
      firstName: _firstNameCtrl.text,
      lastName: _lastNameCtrl.text,
      username: _usernameCtrl.text,
      contact: _contactCtrl.text,
      password: _passwordCtrl.text,
      confirmPassword: _confirmPasswordCtrl.text,
      acceptTerms: _agreeTerms,
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }

    if (_signUpStep == 0) {
      final cleanUser = _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
      setState(() => _checkingUsername = true);
      try {
        final unique = await AuthService.instance.isUsernameUnique(cleanUser);
        if (!mounted) return;
        setState(() {
          _checkingUsername = false;
          _usernameAvailable = unique;
        });
        if (!unique) {
          setState(() => _error = 'Username @$cleanUser is already taken. Please pick another one.');
          return;
        }
      } catch (_) {
        if (mounted) setState(() => _checkingUsername = false);
      }
    }

    setState(() {
      _error = null;
      if (_signUpStep < 3) {
        _signUpStep += 1;
      }
    });
  }

  Future<void> _handleCompleteEmailSignUp() async {
    setState(() {
      _error = null;
      _isLoading = true;
    });
    try {
      final fullName = '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim();
      final user = await AuthService.instance.signUp(
        name: fullName,
        email: _contactCtrl.text.trim(),
        password: _passwordCtrl.text,
        location: _locationCtrl.text.trim().isEmpty ? 'Dhaka, Bangladesh' : _locationCtrl.text.trim(),
        username: _usernameCtrl.text.trim(),
        avatarUrl: _avatarDataUri,
        bannerUrl: _bannerDataUri,
        lat: _lat,
        lng: _lng,
      );
      if (mounted) {
        await _triggerButtonZoomReveal(
          buttonKey: _signUpSubmitKey,
          user: user,
          showCongratsAfter: true,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _error = null;
      _successMsg = null;
      _isLoading = true;
    });
    try {
      final outcome = await AuthService.instance.signInWithGoogle();
      if (!mounted || outcome == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      if (outcome.user != null) {
        await _triggerButtonZoomReveal(
          buttonKey: _googleBtnKey,
          user: outcome.user!,
        );
        return;
      }
      if (outcome.pendingOnboarding != null) {
        final pending = outcome.pendingOnboarding!;
        _googleUsernameCtrl.text = sanitizeUsername(pending.email, fallbackSeed: pending.uid);
        setState(() {
          _pendingGoogle = pending;
          _mode = _AuthScreenMode.googleSetup;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleCompleteGoogleSetup() async {
    final pending = _pendingGoogle;
    if (pending == null) return;
    setState(() {
      _error = null;
      _isLoading = true;
    });
    try {
      final user = await AuthService.instance.completeGoogleOnboarding(
        pending: pending,
        username: _googleUsernameCtrl.text,
        location: _locationCtrl.text.trim().isEmpty ? 'Dhaka, Bangladesh' : _locationCtrl.text.trim(),
        lat: _lat,
        lng: _lng,
      );
      if (mounted) {
        await _triggerButtonZoomReveal(
          buttonKey: _googleSubmitKey,
          user: user,
          showCongratsAfter: true,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  void _handleFacebookSignUpOption() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF475569);

    showModalBottomSheet(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0xFF1877F2),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'f',
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Continue with Facebook',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: textPrimary),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Create your Ennvo account quickly with your Email/Phone or Google account and set up your profile in seconds.',
                style: TextStyle(fontSize: 13.5, color: textMuted, height: 1.45),
              ),
              const SizedBox(height: 18),
              _PillPrimaryButton(
                label: 'Sign Up with Email / Phone',
                isLoading: false,
                onPressed: () {
                  Navigator.of(context).pop();
                  _switchMode(_AuthScreenMode.signUp);
                },
              ),
              const SizedBox(height: 10),
              _PillGoogleButton(
                isLoading: false,
                onPressed: () {
                  Navigator.of(context).pop();
                  _handleGoogleSignIn();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleForgotPassword() async {
    setState(() {
      _error = null;
      _successMsg = null;
      _isLoading = true;
    });
    try {
      final sentEmail = await AuthService.instance.sendPasswordReset(_identifierCtrl.text);
      if (mounted) {
        setState(() => _successMsg = 'A password reset link has been sent to $sentEmail. Check your inbox or spam folder.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _enterDemoMode() {
    final demo = AuthService.instance.buildDemoUser();
    AuthService.instance.saveCachedUser(demo);
    unawaited(_triggerButtonZoomReveal(buttonKey: _loginBtnKey, user: demo));
  }

  void _showPrivacySheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF475569);

    showModalBottomSheet(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Ennvo Privacy & Terms',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: textPrimary),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Your city/area coordinates are stored with your Ennvo profile to power Nearby Friends discovery and local Reels recommendations. You can update or hide your visibility anytime in Settings.',
                style: TextStyle(fontSize: 13.5, color: textMuted, height: 1.45),
              ),
              const SizedBox(height: 16),
              _PillPrimaryButton(
                label: 'Got it',
                isLoading: false,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFFAFAFC);

    if (_mode == _AuthScreenMode.congrats && _newlyCreatedUser != null) {
      return _CongratsWelcomeScreen(
        user: _newlyCreatedUser!,
        onContinue: () => _notifyAuthenticated(_newlyCreatedUser!),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          backgroundColor: canvasBg,
          body: Stack(
            children: [
              // Clean animated ambient motion backdrop (no harsh blue wash)
              Positioned.fill(
                child: RepaintBoundary(
                  child: _AmbientMotionBackdrop(
                    controller: _ambientCtrl,
                    isDark: isDark,
                  ),
                ),
              ),
              // Active auth page content with smooth AnimatedSwitcher transition
              SafeArea(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0, 0.035),
                      end: Offset.zero,
                    ).animate(anim);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: _buildCurrentModeContent(context, isDark),
                ),
              ),
              // Full-screen Button Zoom-Expand Reveal Overlay
              if (_isExpandingReveal && _expandOriginRect != null)
                _ButtonZoomRevealOverlay(
                  animation: _expandCtrl,
                  originRect: _expandOriginRect!,
                  accentColor: _expandAccent,
                  isDark: isDark,
                  user: _pendingRevealUser,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentModeContent(BuildContext context, bool isDark) {
    if (_mode == _AuthScreenMode.landing) {
      return _buildLandingContent(context, isDark);
    }
    if (_mode == _AuthScreenMode.googleSetup && _pendingGoogle != null) {
      return _buildGoogleSetupContent(context, isDark);
    }

    final (kicker, title, subtitle) = switch (_mode) {
      _AuthScreenMode.signIn => ('Ennvo', 'Welcome back', 'Sign in cleanly to jump into your space.'),
      _AuthScreenMode.signUp => ('Step ${_signUpStep + 1} of 4', 'Create your account', 'Set up your profile in a few quick steps.'),
      _AuthScreenMode.forgot => ('Recovery', 'Reset password', 'We will email you a secure reset link.'),
      _ => ('Ennvo', 'Welcome', ''),
    };

    final showBack = _mode != _AuthScreenMode.signIn || widget.allowCancel;

    return LayoutBuilder(
      key: ValueKey('mode_${_mode.name}'),
      builder: (context, constraints) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: math.max(0, constraints.maxHeight - 44)),
          child: Column(
            mainAxisAlignment: _mode == _AuthScreenMode.signIn
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EnnvoCleanAuthHeader(
                kicker: kicker,
                title: title,
                subtitle: subtitle,
                showBack: showBack,
                isDark: isDark,
                showBrandMark: _mode == _AuthScreenMode.signIn,
                onBack: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  if (_mode == _AuthScreenMode.signIn && widget.allowCancel) {
                    Navigator.of(context).pop();
                  } else if (_mode == _AuthScreenMode.signUp) {
                    if (_signUpStep > 0) {
                      setState(() {
                        _error = null;
                        _signUpStep -= 1;
                      });
                    } else {
                      _switchMode(_AuthScreenMode.landing);
                    }
                  } else {
                    _switchMode(_AuthScreenMode.signIn);
                  }
                },
              ),
              const SizedBox(height: 24),
              if (_error != null) _StatusBanner(message: _error!, isError: true, isDark: isDark),
              if (_successMsg != null) _StatusBanner(message: _successMsg!, isError: false, isDark: isDark),
              if (_mode == _AuthScreenMode.signIn) ..._buildSignInContent(isDark),
              if (_mode == _AuthScreenMode.signUp) ..._buildSignUpWizardContent(isDark),
              if (_mode == _AuthScreenMode.forgot) ..._buildForgotContent(isDark),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSignInContent(bool isDark) {
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final dividerCol = isDark ? Colors.white.withValues(alpha: 0.1) : const Color(0xFFE2E8F0);
    final checkboxBorder = isDark ? Colors.white.withValues(alpha: 0.25) : const Color(0xFFCBD5E1);

    return [
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'Email or Username',
        hint: 'you@example.com',
        keyboardType: TextInputType.emailAddress,
        isDark: isDark,
      ),
      const SizedBox(height: 14),
      _PillAuthField(
        controller: _passwordCtrl,
        label: 'Password',
        hint: 'Enter your password',
        obscureText: _obscurePassword,
        isDark: isDark,
        suffix: IconButton(
          icon: EnnvoEyeToggleIcon(
            obscureText: _obscurePassword,
            size: 19,
            color: textMuted,
          ),
          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Checkbox(
              value: _rememberMe,
              activeColor: EnnvoColors.royalBlue,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
              side: BorderSide(color: checkboxBorder),
              onChanged: (v) => setState(() => _rememberMe = v ?? true),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'Remember me',
            style: TextStyle(fontSize: 12.5, color: textMuted),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => _switchMode(_AuthScreenMode.forgot),
            child: const Text(
              'Forgot password?',
              style: TextStyle(
                fontSize: 12.5,
                color: EnnvoColors.royalBlue,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),
      KeyedSubtree(
        key: _loginBtnKey,
        child: _PillPrimaryButton(
          label: 'Log in',
          isLoading: _isLoading,
          onPressed: _handleSignIn,
        ),
      ),
      const SizedBox(height: 12),
      KeyedSubtree(
        key: _googleBtnKey,
        child: _PillGoogleButton(
          isLoading: _isLoading,
          onPressed: _handleGoogleSignIn,
        ),
      ),
      const SizedBox(height: 18),
      Row(
        children: [
          Expanded(child: Divider(color: dividerCol)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'NEW HERE?',
              style: TextStyle(
                fontSize: 10.5,
                color: textMuted.withValues(alpha: 0.78),
                letterSpacing: 1.1,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: Divider(color: dividerCol)),
        ],
      ),
      const SizedBox(height: 16),
      // Prominent Create Account button right on the Login page
      _PillSecondaryButton(
        label: 'Create account',
        icon: Icons.person_add_alt_1_rounded,
        onPressed: _isLoading ? null : () => _switchMode(_AuthScreenMode.landing),
      ),
      const SizedBox(height: 10),
      Center(
        child: TextButton(
          onPressed: _isLoading ? null : _enterDemoMode,
          child: Text(
            'Explore Demo Mode',
            style: TextStyle(
              fontSize: 12.5,
              color: textMuted.withValues(alpha: 0.8),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildSignUpWizardContent(bool isDark) {
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final stepInactive = isDark ? Colors.white.withValues(alpha: 0.12) : const Color(0xFFE2E8F0);
    final outlineBorder = isDark ? Colors.white.withValues(alpha: 0.18) : const Color(0xFFCBD5E1);

    return [
      Row(
        children: List.generate(4, (i) {
          final active = i <= _signUpStep;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              height: 4,
              margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
              decoration: BoxDecoration(
                color: active ? EnnvoColors.royalBlue : stepInactive,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 20),

      AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: Column(
          key: ValueKey('signup_step_$_signUpStep'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_signUpStep == 0) ...[
              Text(
                "What's your name?",
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Enter your name and claim a unique Ennvo username.',
                style: TextStyle(fontSize: 12.5, color: textMuted),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _PillAuthField(
                      controller: _firstNameCtrl,
                      label: 'First Name',
                      hint: 'Rita',
                      isDark: isDark,
                      onChanged: (_) => _onNameFieldChanged(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PillAuthField(
                      controller: _lastNameCtrl,
                      label: 'Last Name',
                      hint: 'Akter',
                      isDark: isDark,
                      onChanged: (_) => _onNameFieldChanged(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _PillAuthField(
                controller: _usernameCtrl,
                label: 'Username',
                hint: 'ritaakter',
                prefixText: '@',
                isDark: isDark,
                onChanged: (v) {
                  _usernameEditedManually = v.trim().isNotEmpty;
                  _scheduleUsernameCheck(v);
                },
                suffix: _checkingUsername
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.royalBlue),
                        ),
                      )
                    : (_usernameAvailable == true
                        ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.success, size: 20)
                        : _usernameAvailable == false
                            ? const Icon(Icons.error_rounded, color: EnnvoColors.danger, size: 20)
                            : null),
              ),
              if (_usernameAvailable == true)
                const Padding(
                  padding: EdgeInsets.only(top: 6, left: 12),
                  child: Text(
                    'Username is available',
                    style: TextStyle(fontSize: 12, color: EnnvoColors.success, fontWeight: FontWeight.w500),
                  ),
                )
              else if (_usernameAvailable == false)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Row(
                    children: [
                      const Text(
                        'Already taken.',
                        style: TextStyle(fontSize: 12, color: EnnvoColors.danger, fontWeight: FontWeight.w500),
                      ),
                      if (_suggestedUsername != null) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            final s = _suggestedUsername!;
                            _usernameCtrl.value = TextEditingValue(
                              text: s,
                              selection: TextSelection.collapsed(offset: s.length),
                            );
                            _usernameEditedManually = true;
                            _scheduleUsernameCheck(s);
                          },
                          child: Text(
                            'Use @$_suggestedUsername',
                            style: const TextStyle(
                              fontSize: 12,
                              color: EnnvoColors.royalBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 22),
              _PillPrimaryButton(
                label: 'Next',
                isLoading: _checkingUsername,
                onPressed: _nextSignUpStep,
              ),
            ] else if (_signUpStep == 1) ...[
              Text(
                'Contact & Location',
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Add your email or phone number and detect your exact area via GPS.',
                style: TextStyle(fontSize: 12.5, color: textMuted),
              ),
              const SizedBox(height: 18),
              _PillAuthField(
                controller: _contactCtrl,
                label: 'Email or Phone Number',
                hint: 'you@example.com or +8801...',
                keyboardType: TextInputType.emailAddress,
                isDark: isDark,
              ),
              const SizedBox(height: 14),
              _PillLocationBlock(
                controller: _locationCtrl,
                detecting: _detectingLocation,
                onDetect: _detectGpsLocation,
                isDark: isDark,
              ),
              const SizedBox(height: 22),
              _PillPrimaryButton(
                label: 'Next',
                isLoading: false,
                onPressed: _nextSignUpStep,
              ),
            ] else if (_signUpStep == 2) ...[
              Text(
                'Create a password',
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose a strong password with at least 6 characters.',
                style: TextStyle(fontSize: 12.5, color: textMuted),
              ),
              const SizedBox(height: 18),
              _PillAuthField(
                controller: _passwordCtrl,
                label: 'Password',
                hint: 'Create password',
                obscureText: _obscurePassword,
                isDark: isDark,
                suffix: IconButton(
                  icon: EnnvoEyeToggleIcon(
                    obscureText: _obscurePassword,
                    size: 19,
                    color: textMuted,
                  ),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              const SizedBox(height: 14),
              _PillAuthField(
                controller: _confirmPasswordCtrl,
                label: 'Confirm Password',
                hint: 'Re-enter password',
                obscureText: _obscureConfirm,
                isDark: isDark,
                suffix: IconButton(
                  icon: EnnvoEyeToggleIcon(
                    obscureText: _obscureConfirm,
                    size: 19,
                    color: textMuted,
                  ),
                  onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: Checkbox(
                      value: _agreeTerms,
                      activeColor: EnnvoColors.royalBlue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                      side: BorderSide(color: outlineBorder),
                      onChanged: (v) => setState(() => _agreeTerms = v ?? true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('I accept the ', style: TextStyle(fontSize: 12.5, color: textMuted)),
                  GestureDetector(
                    onTap: _showPrivacySheet,
                    child: const Text(
                      'policy and terms',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: EnnvoColors.royalBlue,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _PillPrimaryButton(
                label: 'Next',
                isLoading: false,
                onPressed: _nextSignUpStep,
              ),
            ] else ...[
              Text(
                'Profile Photo & Banner',
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose photos from your device and preview your live Ennvo profile.',
                style: TextStyle(fontSize: 12.5, color: textMuted),
              ),
              const SizedBox(height: 14),
              _FullProfileLivePreviewCard(
                name: '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim(),
                username: sanitizeUsername(_usernameCtrl.text),
                location: _locationCtrl.text.trim().isEmpty ? 'Dhaka, Bangladesh' : _locationCtrl.text.trim(),
                avatarUri: _avatarDataUri,
                bannerUri: _bannerDataUri,
                isDark: isDark,
                onTapAvatar: () => _pickDeviceImage(isBanner: false),
                onTapBanner: () => _pickDeviceImage(isBanner: true),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDeviceImage(isBanner: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: EnnvoColors.royalBlue,
                        side: BorderSide(color: outlineBorder),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: Text(
                        _avatarDataUri.isEmpty ? 'Profile Photo' : 'Change Photo',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDeviceImage(isBanner: true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: EnnvoColors.royalBlue,
                        side: BorderSide(color: outlineBorder),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.wallpaper_rounded, size: 18),
                      label: Text(
                        _bannerDataUri.isEmpty ? 'Cover Banner' : 'Change Banner',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              KeyedSubtree(
                key: _signUpSubmitKey,
                child: _PillPrimaryButton(
                  label: 'Create Account',
                  isLoading: _isLoading,
                  onPressed: _handleCompleteEmailSignUp,
                ),
              ),
            ],
          ],
        ),
      ),

      const SizedBox(height: 22),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Already have an account? ',
            style: TextStyle(fontSize: 12.5, color: textMuted),
          ),
          GestureDetector(
            onTap: () => _switchMode(_AuthScreenMode.signIn),
            child: const Text(
              'Log in',
              style: TextStyle(
                fontSize: 12.5,
                color: EnnvoColors.royalBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildForgotContent(bool isDark) {
    return [
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'Your Email or Username',
        hint: 'you@example.com',
        keyboardType: TextInputType.emailAddress,
        isDark: isDark,
      ),
      const SizedBox(height: 20),
      _PillPrimaryButton(
        label: 'Send Reset Link',
        isLoading: _isLoading,
        onPressed: _handleForgotPassword,
      ),
      const SizedBox(height: 22),
      Center(
        child: GestureDetector(
          onTap: () => _switchMode(_AuthScreenMode.signIn),
          child: const Text(
            'Return to login',
            style: TextStyle(
              fontSize: 13,
              color: EnnvoColors.royalBlue,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ];
  }

  Widget _buildLandingContent(BuildContext context, bool isDark) {
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final dividerCol = isDark ? Colors.white.withValues(alpha: 0.1) : const Color(0xFFE2E8F0);

    return LayoutBuilder(
      key: const ValueKey('mode_landing'),
      builder: (context, constraints) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: math.max(0, constraints.maxHeight - 44)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EnnvoCleanAuthHeader(
                kicker: 'Ennvo',
                title: 'Create your account',
                subtitle: 'Join friends, discover Reels, and share your moments.',
                showBack: true,
                isDark: isDark,
                onBack: () => _switchMode(_AuthScreenMode.signIn),
              ),
              const SizedBox(height: 28),
              if (_error != null) _StatusBanner(message: _error!, isError: true, isDark: isDark),
              _PillGoogleButton(
                isLoading: _isLoading,
                onPressed: _handleGoogleSignIn,
              ),
              const SizedBox(height: 12),
              _PillFacebookButton(
                isLoading: _isLoading,
                onPressed: _handleFacebookSignUpOption,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: Divider(color: dividerCol)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'OR',
                      style: TextStyle(fontSize: 11, color: textMuted, letterSpacing: 1),
                    ),
                  ),
                  Expanded(child: Divider(color: dividerCol)),
                ],
              ),
              const SizedBox(height: 18),
              _PillPrimaryButton(
                label: 'Use Email or Password',
                isLoading: false,
                onPressed: () => _switchMode(_AuthScreenMode.signUp),
              ),
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Already have an account? ',
                    style: TextStyle(fontSize: 13, color: textMuted),
                  ),
                  GestureDetector(
                    onTap: () => _switchMode(_AuthScreenMode.signIn),
                    child: const Text(
                      'Log in',
                      style: TextStyle(
                        fontSize: 13,
                        color: EnnvoColors.royalBlue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleSetupContent(BuildContext context, bool isDark) {
    final pending = _pendingGoogle!;
    return LayoutBuilder(
      key: const ValueKey('mode_googleSetup'),
      builder: (context, constraints) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: math.max(0, constraints.maxHeight - 44)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EnnvoCleanAuthHeader(
                kicker: 'Ennvo',
                title: 'Almost there!',
                subtitle: 'Choose your unique username and confirm your area.',
                showBack: true,
                isDark: isDark,
                onBack: () => _switchMode(_AuthScreenMode.landing),
              ),
              const SizedBox(height: 24),
              Center(
                child: EnnvoAvatar(
                  imageUrl: pending.photoUrl ?? '',
                  fallbackName: pending.displayName,
                  radius: 38,
                  ringColor: EnnvoColors.royalBlue,
                  ringWidth: 2.2,
                ),
              ),
              const SizedBox(height: 22),
              if (_error != null) _StatusBanner(message: _error!, isError: true, isDark: isDark),
              _PillAuthField(
                controller: _googleUsernameCtrl,
                label: 'Choose Username',
                hint: 'ritaakter',
                prefixText: '@',
                isDark: isDark,
              ),
              const SizedBox(height: 14),
              _PillLocationBlock(
                controller: _locationCtrl,
                detecting: _detectingLocation,
                onDetect: _detectGpsLocation,
                isDark: isDark,
              ),
              const SizedBox(height: 24),
              KeyedSubtree(
                key: _googleSubmitKey,
                child: _PillPrimaryButton(
                  label: 'Complete Setup',
                  isLoading: _isLoading,
                  onPressed: _handleCompleteGoogleSetup,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight drifting ambient orbs with zero heavy blur or muddy blue header wash.
class _AmbientMotionBackdrop extends StatelessWidget {
  final AnimationController controller;
  final bool isDark;

  const _AmbientMotionBackdrop({required this.controller, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final t = controller.value;
        final driftX = math.sin(t * math.pi * 2) * 18;
        final driftY = math.cos(t * math.pi * 2) * 14;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -90 + driftY,
              right: -70 + driftX,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: isDark
                        ? [
                            EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                            Colors.transparent,
                          ]
                        : [
                            EnnvoColors.skyAccent.withValues(alpha: 0.11),
                            Colors.transparent,
                          ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -110 - driftY,
              left: -80 - driftX * 0.7,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: isDark
                        ? [
                            EnnvoColors.royalBlue.withValues(alpha: 0.12),
                            Colors.transparent,
                          ]
                        : [
                            EnnvoColors.royalBlue.withValues(alpha: 0.065),
                            Colors.transparent,
                          ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Silky button-to-fullscreen zoom expansion reveal when Login / Sign Up succeeds.
class _ButtonZoomRevealOverlay extends StatelessWidget {
  final Animation<double> animation;
  final Rect originRect;
  final Color accentColor;
  final bool isDark;
  final EnnvoUser? user;

  const _ButtonZoomRevealOverlay({
    required this.animation,
    required this.originRect,
    required this.accentColor,
    required this.isDark,
    required this.user,
  });

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final fullRect = Offset.zero & screen;

    return AnimatedBuilder(
      animation: animation,
      builder: (_, __) {
        final rawT = Curves.easeInOutCubic.transform(animation.value);
        final rect = Rect.lerp(originRect, fullRect, rawT) ?? fullRect;
        final radius = lerpDouble(999, 0, Curves.easeOutCubic.transform(rawT)) ?? 0;
        final targetBg = isDark ? EnnvoColors.darkCanvas : Colors.white;
        final color = Color.lerp(accentColor, targetBg, (rawT * 1.15 - 0.15).clamp(0.0, 1.0)) ?? accentColor;
        final checkOpacity = (rawT < 0.25)
            ? (rawT / 0.25)
            : (rawT > 0.72 ? (1.0 - (rawT - 0.72) / 0.28) : 1.0);
        final checkScale = 0.85 + 0.35 * Curves.easeOutBack.transform(rawT.clamp(0.0, 0.7) / 0.7);

        return Positioned(
          left: rect.left,
          top: rect.top,
          width: rect.width,
          height: rect.height,
          child: IgnorePointer(
            child: Material(
              color: color,
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: Clip.antiAlias,
              child: Center(
                child: Opacity(
                  opacity: checkOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: checkScale,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: rawT < 0.55 ? 0.2 : 0.08),
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 34,
                        color: rawT < 0.55 ? Colors.white : accentColor,
                      ),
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

class _FullProfileLivePreviewCard extends StatelessWidget {
  final String name;
  final String username;
  final String location;
  final String avatarUri;
  final String bannerUri;
  final bool isDark;
  final VoidCallback onTapAvatar;
  final VoidCallback onTapBanner;

  const _FullProfileLivePreviewCard({
    required this.name,
    required this.username,
    required this.location,
    required this.avatarUri,
    required this.bannerUri,
    required this.isDark,
    required this.onTapAvatar,
    required this.onTapBanner,
  });

  @override
  Widget build(BuildContext context) {
    final displayName = name.isNotEmpty ? name : 'Your Name';
    final displayHandle = username.isNotEmpty ? '@$username' : '@username';
    final cardBg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final borderCol = isDark ? Colors.white.withValues(alpha: 0.09) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final tabBg = isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF8FAFC);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderCol),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onTap: onTapBanner,
                child: Container(
                  height: 92,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? const [Color(0xFF151C2B), Color(0xFF1B253A)]
                          : const [Color(0xFFF1F5F9), Color(0xFFE2E8F0)],
                    ),
                  ),
                  child: bannerUri.isNotEmpty
                      ? EnnvoMediaImage(source: bannerUri, fit: BoxFit.cover)
                      : Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 16,
                                color: EnnvoColors.royalBlue.withValues(alpha: 0.8),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Tap to pick cover banner',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: EnnvoColors.royalBlue.withValues(alpha: 0.85),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              Positioned(
                bottom: -28,
                left: 16,
                child: GestureDetector(
                  onTap: onTapAvatar,
                  child: Stack(
                    children: [
                      EnnvoAvatar(
                        imageUrl: avatarUri,
                        fallbackName: displayName,
                        radius: 30,
                        ringColor: cardBg,
                        ringWidth: 3.2,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: EnnvoColors.royalBlue,
                            shape: BoxShape.circle,
                            border: Border.all(color: cardBg, width: 1.8),
                          ),
                          child: const Icon(Icons.camera_alt_rounded, size: 11, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 34),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  displayHandle,
                  style: TextStyle(fontSize: 12.5, color: textMuted),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined, size: 13.5, color: EnnvoColors.royalBlue),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: textMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _PreviewStat(count: '0', label: 'Posts', isDark: isDark),
                    const SizedBox(width: 18),
                    _PreviewStat(count: '0', label: 'Followers', isDark: isDark),
                    const SizedBox(width: 18),
                    _PreviewStat(count: '0', label: 'Following', isDark: isDark),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 30,
                  decoration: BoxDecoration(
                    color: tabBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      const Text('Posts', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: EnnvoColors.royalBlue)),
                      Text('Reels', style: TextStyle(fontSize: 11.5, color: textMuted)),
                      Text('Saved', style: TextStyle(fontSize: 11.5, color: textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewStat extends StatelessWidget {
  final String count;
  final String label;
  final bool isDark;
  const _PreviewStat({required this.count, required this.label, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          count,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }
}

class _CongratsWelcomeScreen extends StatefulWidget {
  final EnnvoUser user;
  final VoidCallback onContinue;

  const _CongratsWelcomeScreen({required this.user, required this.onContinue});

  @override
  State<_CongratsWelcomeScreen> createState() => _CongratsWelcomeScreenState();
}

class _CongratsWelcomeScreenState extends State<_CongratsWelcomeScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    )..forward();
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (mounted && !_navigated) {
        _navigated = true;
        widget.onContinue();
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: Column(
              children: [
                const Spacer(),
                ScaleTransition(
                  scale: CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack),
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: EnnvoColors.royalBlue.withValues(alpha: isDark ? 0.18 : 0.1),
                    ),
                    child: const Icon(Icons.check_rounded, color: EnnvoColors.royalBlue, size: 46),
                  ),
                ),
                const SizedBox(height: 22),
                FadeTransition(
                  opacity: CurvedAnimation(parent: _ctrl, curve: Curves.easeOut),
                  child: Column(
                    children: [
                      Text(
                        'Hello, ${widget.user.name}!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Your Ennvo space is ready.\nDiscover Reels, connect nearby, and share your moments.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: textMuted,
                          fontSize: 14.5,
                          height: 1.48,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _PillPrimaryButton(
                  label: 'Start Exploring',
                  isLoading: false,
                  onPressed: () {
                    if (_navigated) return;
                    _navigated = true;
                    widget.onContinue();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EnnvoCleanAuthHeader extends StatelessWidget {
  final String kicker;
  final String title;
  final String subtitle;
  final bool showBack;
  final bool isDark;
  final bool showBrandMark;
  final VoidCallback? onBack;

  const _EnnvoCleanAuthHeader({
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.isDark,
    this.showBack = false,
    this.showBrandMark = false,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final backBg = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (showBack && onBack != null)
              GestureDetector(
                onTap: onBack,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 38,
                  height: 38,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: backBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.arrow_back_ios_new_rounded, color: textPrimary, size: 17),
                ),
              )
            else if (showBrandMark)
              Container(
                width: 42,
                height: 42,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: EnnvoColors.royalBlue,
                ),
                alignment: Alignment.center,
                child: const Text(
                  'E',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            Text(
              kicker,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: EnnvoColors.royalBlue,
                letterSpacing: 0.25,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          title,
          style: TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.w700,
            color: textPrimary,
            letterSpacing: -0.7,
            height: 1.15,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 14,
              color: textMuted,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

class _PillAuthField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscureText;
  final bool isDark;
  final TextInputType? keyboardType;
  final Widget? suffix;
  final String? prefixText;
  final ValueChanged<String>? onChanged;

  const _PillAuthField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.isDark,
    this.obscureText = false,
    this.keyboardType,
    this.suffix,
    this.prefixText,
    this.onChanged,
  });

  @override
  State<_PillAuthField> createState() => _PillAuthFieldState();
}

class _PillAuthFieldState extends State<_PillAuthField> {
  final FocusNode _focus = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() => _focused = _focus.hasFocus);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fill = widget.isDark
        ? (_focused ? const Color(0xFF151C28) : EnnvoColors.darkSurface)
        : Colors.white;
    final textPrimary = widget.isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = widget.isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final subtleBorder = widget.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE5E9F0);

    return TextField(
      controller: widget.controller,
      focusNode: _focus,
      obscureText: widget.obscureText,
      keyboardType: widget.keyboardType,
      onChanged: widget.onChanged,
      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, color: textPrimary),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: _focused ? widget.hint : null,
        floatingLabelBehavior: FloatingLabelBehavior.auto,
        labelStyle: TextStyle(color: textMuted, fontSize: 14, fontWeight: FontWeight.w400),
        floatingLabelStyle: TextStyle(
          color: _focused ? EnnvoColors.royalBlue : textMuted,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(color: textMuted.withValues(alpha: 0.65), fontSize: 13.5),
        prefixText: widget.prefixText,
        prefixStyle: TextStyle(color: textMuted, fontSize: 14.5, fontWeight: FontWeight.w500),
        suffixIcon: widget.suffix,
        filled: true,
        fillColor: fill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.4),
        ),
      ),
    );
  }
}

class _PillLocationBlock extends StatelessWidget {
  final TextEditingController controller;
  final bool detecting;
  final bool isDark;
  final VoidCallback onDetect;

  const _PillLocationBlock({
    required this.controller,
    required this.detecting,
    required this.isDark,
    required this.onDetect,
  });

  @override
  Widget build(BuildContext context) {
    final fill = isDark ? EnnvoColors.darkSurface : Colors.white;
    final textPrimary = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF0F172A);
    final textMuted = isDark ? EnnvoColors.darkTextMuted : const Color(0xFF64748B);
    final subtleBorder = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE5E9F0);
    final chipBg = isDark ? EnnvoColors.royalBlue.withValues(alpha: 0.16) : const Color(0xFFF0F7FF);

    return TextField(
      controller: controller,
      style: TextStyle(fontSize: 14.5, color: textPrimary),
      decoration: InputDecoration(
        labelText: 'Village / Upazila, District, Country',
        floatingLabelBehavior: FloatingLabelBehavior.auto,
        labelStyle: TextStyle(color: textMuted, fontSize: 14),
        floatingLabelStyle: const TextStyle(
          color: EnnvoColors.royalBlue,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
        hintText: 'Tap Detect GPS or enter your area',
        hintStyle: TextStyle(color: textMuted.withValues(alpha: 0.65), fontSize: 13.5),
        prefixIcon: const Icon(Icons.location_on_outlined, size: 18, color: EnnvoColors.royalBlue),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: TextButton.icon(
            onPressed: detecting ? null : onDetect,
            style: TextButton.styleFrom(
              backgroundColor: chipBg,
              foregroundColor: EnnvoColors.royalBlue,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              shape: const StadiumBorder(),
            ),
            icon: detecting
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: EnnvoColors.royalBlue),
                  )
                : const Icon(Icons.my_location_rounded, size: 13),
            label: Text(
              detecting ? 'Locating' : 'Detect GPS',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        filled: true,
        fillColor: fill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.4),
        ),
      ),
    );
  }
}

class _PillPrimaryButton extends StatefulWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  const _PillPrimaryButton({
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  @override
  State<_PillPrimaryButton> createState() => _PillPrimaryButtonState();
}

class _PillPrimaryButtonState extends State<_PillPrimaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: SizedBox(
          height: 51,
          width: double.infinity,
          child: ElevatedButton(
            onPressed: widget.isLoading ? null : widget.onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: EnnvoColors.royalBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: const StadiumBorder(),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: widget.isLoading
                  ? const SizedBox(
                      key: ValueKey('btn_load'),
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(strokeWidth: 2.1, color: Colors.white),
                    )
                  : Text(
                      widget.label,
                      key: ValueKey(widget.label),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PillSecondaryButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const _PillSecondaryButton({
    required this.label,
    this.icon,
    this.onPressed,
  });

  @override
  State<_PillSecondaryButton> createState() => _PillSecondaryButtonState();
}

class _PillSecondaryButtonState extends State<_PillSecondaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.royalBlue.withValues(alpha: 0.14) : const Color(0xFFEFF6FF);
    final border = isDark ? EnnvoColors.royalBlue.withValues(alpha: 0.35) : const Color(0xFFBFDBFE);
    final fg = isDark ? EnnvoColors.skyAccent : EnnvoColors.royalBlue;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.975 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: SizedBox(
          height: 50,
          width: double.infinity,
          child: OutlinedButton(
            onPressed: widget.onPressed,
            style: OutlinedButton.styleFrom(
              backgroundColor: bg,
              foregroundColor: fg,
              side: BorderSide(color: border),
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 18),
                  const SizedBox(width: 8),
                ],
                Text(
                  widget.label,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PillGoogleButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;

  const _PillGoogleButton({required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final border = isDark ? Colors.white.withValues(alpha: 0.1) : const Color(0xFFE2E8F0);
    final fg = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF1E293B);

    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: border),
          shape: const StadiumBorder(),
          backgroundColor: bg,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CustomPaint(
              size: const Size.square(18),
              painter: _GoogleLogoPainter(),
            ),
            const SizedBox(width: 10),
            Text(
              'Continue with Google',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

class _PillFacebookButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;

  const _PillFacebookButton({required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final border = isDark ? Colors.white.withValues(alpha: 0.1) : const Color(0xFFE2E8F0);
    final fg = isDark ? EnnvoColors.darkTextPrimary : const Color(0xFF1E293B);

    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: border),
          shape: const StadiumBorder(),
          backgroundColor: bg,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(color: Color(0xFF1877F2), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: const Text(
                'f',
                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Continue with Facebook',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.44;
    final rect = Rect.fromCircle(center: c, radius: r);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.19
      ..strokeCap = StrokeCap.butt;

    stroke.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.85, false, stroke);
    stroke.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.35, 1.38, false, stroke);
    stroke.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.72, 1.65, false, stroke);
    stroke.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.05, 0.85, false, stroke);
    canvas.drawLine(
      Offset(c.dx, c.dy),
      Offset(c.dx + r + size.width * 0.06, c.dy),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = size.width * 0.19
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StatusBanner extends StatelessWidget {
  final String message;
  final bool isError;
  final bool isDark;

  const _StatusBanner({
    required this.message,
    required this.isError,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isError
        ? (isDark ? const Color(0xFF3B1219) : const Color(0xFFFFF1F2))
        : (isDark ? const Color(0xFF0E2F26) : const Color(0xFFECFDF5));
    final border = isError
        ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECDD3))
        : (isDark ? const Color(0xFF065F46) : const Color(0xFFA7F3D0));
    final fg = isError
        ? (isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C))
        : (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857));
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 17, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}
