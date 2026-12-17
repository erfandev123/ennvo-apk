import 'dart:async';
import 'dart:convert';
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

class _AuthScreenState extends State<AuthScreen> {
  final ImagePicker _picker = ImagePicker();

  _AuthScreenMode _mode = _AuthScreenMode.signIn;
  int _signUpStep = 0; // 0: Name+Username, 1: Contact+Location, 2: Passwords, 3: Device Photo & Profile Preview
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
    _usernameDebounce = Timer(const Duration(milliseconds: 360), () async {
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
      if (mounted) _notifyAuthenticated(user);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
        setState(() {
          _newlyCreatedUser = user;
          _mode = _AuthScreenMode.congrats;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
      if (!mounted || outcome == null) return;
      if (outcome.user != null) {
        _notifyAuthenticated(outcome.user!);
        return;
      }
      if (outcome.pendingOnboarding != null) {
        final pending = outcome.pendingOnboarding!;
        _googleUsernameCtrl.text = sanitizeUsername(pending.email, fallbackSeed: pending.uid);
        setState(() {
          _pendingGoogle = pending;
          _mode = _AuthScreenMode.googleSetup;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
        setState(() {
          _newlyCreatedUser = user;
          _mode = _AuthScreenMode.congrats;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _handleFacebookSignUpOption() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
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
                  const Expanded(
                    child: Text(
                      'Continue with Facebook',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Create your Ennvo account quickly with your Email/Phone or Google account and set up your profile in seconds.',
                style: TextStyle(fontSize: 13.5, color: Color(0xFF475569), height: 1.45),
              ),
              const SizedBox(height: 18),
              _PillBlueButton(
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
    _notifyAuthenticated(demo);
  }

  void _showPrivacySheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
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
                  const Text(
                    'Ennvo Privacy & Terms',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: Color(0xFF0F172A)),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Your city/area coordinates are stored with your Ennvo profile to power Nearby Friends discovery and local Reels recommendations. You can update or hide your visibility anytime in Settings.',
                style: TextStyle(fontSize: 13.5, color: Color(0xFF475569), height: 1.45),
              ),
              const SizedBox(height: 16),
              _PillBlueButton(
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
    if (_mode == _AuthScreenMode.congrats && _newlyCreatedUser != null) {
      return _CongratsWelcomeScreen(
        user: _newlyCreatedUser!,
        onContinue: () => _notifyAuthenticated(_newlyCreatedUser!),
      );
    }
    if (_mode == _AuthScreenMode.landing) {
      return _buildLandingScreen(context);
    }
    if (_mode == _AuthScreenMode.googleSetup && _pendingGoogle != null) {
      return _buildGoogleSetupScreen(context);
    }

    final (kicker, title, subtitle) = switch (_mode) {
      _AuthScreenMode.signIn => ('Ennvo', 'Log in to your space', 'Enter your email or username to continue.'),
      _AuthScreenMode.signUp => ('Step ${_signUpStep + 1} of 4', 'Create your account', 'Set up your profile cleanly in a few quick steps.'),
      _AuthScreenMode.forgot => ('Account Recovery', 'Reset your password', 'We will email you a secure password reset link.'),
      _ => ('Ennvo', 'Log in', ''),
    };

    final showBack = _mode != _AuthScreenMode.signIn || widget.allowCancel;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.22, 0.54, 1.0],
                colors: [Color(0xFF9ACFFF), Color(0xFFD5EAFF), Color(0xFFF4F8FF), Colors.white],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EnnvoCleanAuthHeader(
                          kicker: kicker,
                          title: title,
                          subtitle: subtitle,
                          showBack: showBack,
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
                        const SizedBox(height: 16),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_error != null) _StatusBanner(message: _error!, isError: true),
                            if (_successMsg != null) _StatusBanner(message: _successMsg!, isError: false),
                            if (_mode == _AuthScreenMode.signIn) ..._buildSignInContent(),
                            if (_mode == _AuthScreenMode.signUp) ..._buildSignUpWizardContent(),
                            if (_mode == _AuthScreenMode.forgot) ..._buildForgotContent(),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSignInContent() {
    return [
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'Email or Username',
        hint: 'rita.akter@gmail.com',
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 15),
      _PillAuthField(
        controller: _passwordCtrl,
        label: 'Password',
        hint: 'Enter your password',
        obscureText: _obscurePassword,
        suffix: IconButton(
          icon: EnnvoEyeToggleIcon(
            obscureText: _obscurePassword,
            size: 19,
            color: const Color(0xFF64748B),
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
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              onChanged: (v) => setState(() => _rememberMe = v ?? true),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Remember me',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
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
      const SizedBox(height: 20),
      _PillBlueButton(
        label: 'Log in',
        isLoading: _isLoading,
        onPressed: _handleSignIn,
      ),
      const SizedBox(height: 14),
      _PillGoogleButton(
        isLoading: _isLoading,
        onPressed: _handleGoogleSignIn,
      ),
      const SizedBox(height: 24),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            "Don't have an account? ",
            style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),
          GestureDetector(
            onTap: () => _switchMode(_AuthScreenMode.landing),
            child: const Text(
              'Sign Up',
              style: TextStyle(
                fontSize: 13,
                color: EnnvoColors.royalBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Center(
        child: TextButton(
          onPressed: _isLoading ? null : _enterDemoMode,
          child: const Text(
            'Explore Demo Mode',
            style: TextStyle(
              fontSize: 12.5,
              color: Color(0xFF94A3B8),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildSignUpWizardContent() {
    return [
      Row(
        children: List.generate(4, (i) {
          final active = i <= _signUpStep;
          return Expanded(
            child: Container(
              height: 4,
              margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
              decoration: BoxDecoration(
                color: active ? EnnvoColors.royalBlue : const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 18),

      if (_signUpStep == 0) ...[
        const Text(
          "What's your name?",
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Enter your name and claim a unique Ennvo username.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _PillAuthField(
                controller: _firstNameCtrl,
                label: 'First Name',
                hint: 'Rita',
                onChanged: (_) => _onNameFieldChanged(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PillAuthField(
                controller: _lastNameCtrl,
                label: 'Last Name',
                hint: 'Akter',
                onChanged: (_) => _onNameFieldChanged(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _PillAuthField(
          controller: _usernameCtrl,
          label: 'Username',
          hint: 'ritaakter',
          prefixText: '@',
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
        _PillBlueButton(
          label: 'Next',
          isLoading: _checkingUsername,
          onPressed: _nextSignUpStep,
        ),
      ] else if (_signUpStep == 1) ...[
        const Text(
          'Contact & Location',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Add your email or phone number and detect your exact area via GPS.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        _PillAuthField(
          controller: _contactCtrl,
          label: 'Email or Phone Number',
          hint: 'rita.akter@gmail.com or +8801...',
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 16),
        _PillLocationBlock(
          controller: _locationCtrl,
          detecting: _detectingLocation,
          onDetect: _detectGpsLocation,
        ),
        const SizedBox(height: 22),
        _PillBlueButton(
          label: 'Next',
          isLoading: false,
          onPressed: _nextSignUpStep,
        ),
      ] else if (_signUpStep == 2) ...[
        const Text(
          'Create a password',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Choose a strong password with at least 6 characters.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        _PillAuthField(
          controller: _passwordCtrl,
          label: 'Password',
          hint: 'Create password',
          obscureText: _obscurePassword,
          suffix: IconButton(
            icon: EnnvoEyeToggleIcon(
              obscureText: _obscurePassword,
              size: 19,
              color: const Color(0xFF64748B),
            ),
            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
        const SizedBox(height: 16),
        _PillAuthField(
          controller: _confirmPasswordCtrl,
          label: 'Confirm Password',
          hint: 'Re-enter password',
          obscureText: _obscureConfirm,
          suffix: IconButton(
            icon: EnnvoEyeToggleIcon(
              obscureText: _obscureConfirm,
              size: 19,
              color: const Color(0xFF64748B),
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
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                onChanged: (v) => setState(() => _agreeTerms = v ?? true),
              ),
            ),
            const SizedBox(width: 8),
            const Text('I accept the ', style: TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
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
        _PillBlueButton(
          label: 'Next',
          isLoading: false,
          onPressed: _nextSignUpStep,
        ),
      ] else ...[
        const Text(
          'Profile Photo & Banner',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Choose photos from your device and preview your live Ennvo profile.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 14),
        _FullProfileLivePreviewCard(
          name: '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim(),
          username: sanitizeUsername(_usernameCtrl.text),
          location: _locationCtrl.text.trim().isEmpty ? 'Dhaka, Bangladesh' : _locationCtrl.text.trim(),
          avatarUri: _avatarDataUri,
          bannerUri: _bannerDataUri,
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
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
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
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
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
        _PillBlueButton(
          label: 'Create Account',
          isLoading: _isLoading,
          onPressed: _handleCompleteEmailSignUp,
        ),
      ],

      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'Already have an account? ',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          GestureDetector(
            onTap: () => _switchMode(_AuthScreenMode.signIn),
            child: const Text(
              'Login',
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

  List<Widget> _buildForgotContent() {
    return [
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'Your Email or Username',
        hint: 'rita.akter@gmail.com',
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 20),
      _PillBlueButton(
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

  Widget _buildLandingScreen(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.24, 0.56, 1.0],
                colors: [Color(0xFFA8D4FF), Color(0xFFD8ECFF), Color(0xFFF3F8FF), Colors.white],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight - 34),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EnnvoCleanAuthHeader(
                          kicker: 'Ennvo',
                          title: 'Create your account',
                          subtitle: 'Join friends, discover Reels, and share your moments.',
                          showBack: true,
                          onBack: () => _switchMode(_AuthScreenMode.signIn),
                        ),
                        const SizedBox(height: 26),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_error != null) _StatusBanner(message: _error!, isError: true),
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
                            const Row(
                              children: [
                                Expanded(child: Divider(color: Color(0xFFE2E8F0))),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(
                                    'OR',
                                    style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8), letterSpacing: 1),
                                  ),
                                ),
                                Expanded(child: Divider(color: Color(0xFFE2E8F0))),
                              ],
                            ),
                            const SizedBox(height: 18),
                            _PillBlueButton(
                              label: 'Use Email or Password',
                              isLoading: false,
                              onPressed: () => _switchMode(_AuthScreenMode.signUp),
                            ),
                            const SizedBox(height: 28),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text(
                                  'Already have an account? ',
                                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                                ),
                                GestureDetector(
                                  onTap: () => _switchMode(_AuthScreenMode.signIn),
                                  child: const Text(
                                    'Login',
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleSetupScreen(BuildContext context) {
    final pending = _pendingGoogle!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.24, 0.56, 1.0],
                colors: [Color(0xFFA8D4FF), Color(0xFFD8ECFF), Color(0xFFF3F8FF), Colors.white],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight - 34),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EnnvoCleanAuthHeader(
                          kicker: 'Ennvo',
                          title: 'Almost there!',
                          subtitle: 'Choose your unique username and confirm your area.',
                          showBack: true,
                          onBack: () => _switchMode(_AuthScreenMode.landing),
                        ),
                        const SizedBox(height: 22),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: EnnvoAvatar(
                                imageUrl: pending.photoUrl ?? '',
                                fallbackName: pending.displayName,
                                radius: 36,
                                ringColor: EnnvoColors.royalBlue,
                                ringWidth: 2.2,
                              ),
                            ),
                            const SizedBox(height: 20),
                            if (_error != null) _StatusBanner(message: _error!, isError: true),
                            _PillAuthField(
                              controller: _googleUsernameCtrl,
                              label: 'Choose Username',
                              hint: 'ritaakter',
                              prefixText: '@',
                            ),
                            const SizedBox(height: 16),
                            _PillLocationBlock(
                              controller: _locationCtrl,
                              detecting: _detectingLocation,
                              onDetect: _detectGpsLocation,
                            ),
                            const SizedBox(height: 22),
                            _PillBlueButton(
                              label: 'Complete Setup',
                              isLoading: _isLoading,
                              onPressed: _handleCompleteGoogleSetup,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FullProfileLivePreviewCard extends StatelessWidget {
  final String name;
  final String username;
  final String location;
  final String avatarUri;
  final String bannerUri;
  final VoidCallback onTapAvatar;
  final VoidCallback onTapBanner;

  const _FullProfileLivePreviewCard({
    required this.name,
    required this.username,
    required this.location,
    required this.avatarUri,
    required this.bannerUri,
    required this.onTapAvatar,
    required this.onTapBanner,
  });

  @override
  Widget build(BuildContext context) {
    final displayName = name.isNotEmpty ? name : 'Your Name';
    final displayHandle = username.isNotEmpty ? '@$username' : '@username';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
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
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFE0F2FE), Color(0xFFDBEAFE), Color(0xFFEFF6FF)],
                    ),
                  ),
                  child: bannerUri.isNotEmpty
                      ? EnnvoMediaImage(source: bannerUri, fit: BoxFit.cover)
                      : Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_photo_alternate_outlined,
                                  size: 16, color: EnnvoColors.royalBlue.withValues(alpha: 0.7)),
                              const SizedBox(width: 6),
                              Text(
                                'Tap to pick cover banner',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: EnnvoColors.royalBlue.withValues(alpha: 0.8),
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
                        ringColor: Colors.white,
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
                            border: Border.all(color: Colors.white, width: 1.8),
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
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 2),
                Text(
                  displayHandle,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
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
                        style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Row(
                  children: [
                    _PreviewStat(count: '0', label: 'Posts'),
                    SizedBox(width: 18),
                    _PreviewStat(count: '0', label: 'Followers'),
                    SizedBox(width: 18),
                    _PreviewStat(count: '0', label: 'Following'),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Text('Posts', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: EnnvoColors.royalBlue)),
                      Text('Reels', style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
                      Text('Saved', style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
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
  const _PreviewStat({required this.count, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(count, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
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
      duration: const Duration(milliseconds: 900),
    )..forward();
    Future.delayed(const Duration(milliseconds: 2800), () {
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: true),
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF060B18), Color(0xFF0F2758), Color(0xFF1D4ED8)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: Column(
                children: [
                  const Spacer(),
                  ScaleTransition(
                    scale: CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack),
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.12),
                        border: Border.all(color: EnnvoColors.skyAccent, width: 2),
                      ),
                      child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 46),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FadeTransition(
                    opacity: CurvedAnimation(parent: _ctrl, curve: Curves.easeOut),
                    child: Column(
                      children: [
                        Text(
                          'Hello, ${widget.user.name}!',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Your Ennvo space is ready.\nDiscover trending Reels, connect nearby, and share your moments.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.84),
                            fontSize: 15,
                            height: 1.48,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () {
                        if (_navigated) return;
                        _navigated = true;
                        widget.onContinue();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: EnnvoColors.deepRoyalBlue,
                        shape: const StadiumBorder(),
                        elevation: 0,
                      ),
                      child: const Text(
                        'Start Exploring Reels',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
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
  final VoidCallback? onBack;

  const _EnnvoCleanAuthHeader({
    required this.kicker,
    required this.title,
    required this.subtitle,
    this.showBack = false,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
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
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF0F172A), size: 17),
                ),
              ),
            Text(
              kicker,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: EnnvoColors.royalBlue,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
            letterSpacing: -0.6,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 13.5,
              color: Color(0xFF64748B),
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
  final TextInputType? keyboardType;
  final Widget? suffix;
  final String? prefixText;
  final ValueChanged<String>? onChanged;

  const _PillAuthField({
    required this.controller,
    required this.label,
    required this.hint,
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
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: _focused ? 0.06 : 0.035),
            blurRadius: _focused ? 16 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        obscureText: widget.obscureText,
        keyboardType: widget.keyboardType,
        onChanged: widget.onChanged,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, color: Color(0xFF0F172A)),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: _focused ? widget.hint : null,
          floatingLabelBehavior: FloatingLabelBehavior.auto,
          labelStyle: const TextStyle(
            color: Color(0xFF64748B),
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
          floatingLabelStyle: TextStyle(
            color: _focused ? EnnvoColors.royalBlue : const Color(0xFF475569),
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
          hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
          prefixText: widget.prefixText,
          prefixStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 14.5, fontWeight: FontWeight.w500),
          suffixIcon: widget.suffix,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.4),
          ),
        ),
      ),
    );
  }
}

class _PillLocationBlock extends StatelessWidget {
  final TextEditingController controller;
  final bool detecting;
  final VoidCallback onDetect;

  const _PillLocationBlock({
    required this.controller,
    required this.detecting,
    required this.onDetect,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.035),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        style: const TextStyle(fontSize: 14.5, color: Color(0xFF0F172A)),
        decoration: InputDecoration(
          labelText: 'Village / Upazila, District, Country',
          floatingLabelBehavior: FloatingLabelBehavior.auto,
          labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
          floatingLabelStyle: const TextStyle(
            color: EnnvoColors.royalBlue,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
          hintText: 'Tap Detect GPS or enter your area',
          hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
          prefixIcon: const Icon(Icons.location_on_outlined, size: 18, color: EnnvoColors.royalBlue),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton.icon(
              onPressed: detecting ? null : onDetect,
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFF0F9FF),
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
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.4),
          ),
        ),
      ),
    );
  }
}

class _PillBlueButton extends StatefulWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  const _PillBlueButton({required this.label, required this.isLoading, required this.onPressed});

  @override
  State<_PillBlueButton> createState() => _PillBlueButtonState();
}

class _PillBlueButtonState extends State<_PillBlueButton> {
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
          height: 49,
          width: double.infinity,
          child: ElevatedButton(
            onPressed: widget.isLoading ? null : widget.onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: EnnvoColors.royalBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: const StadiumBorder(),
            ),
            child: widget.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(widget.label, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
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
    return Container(
      height: 48,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFFE2E8F0)),
          shape: const StadiumBorder(),
          backgroundColor: Colors.white,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CustomPaint(
              size: const Size.square(18),
              painter: _GoogleLogoPainter(),
            ),
            const SizedBox(width: 10),
            const Text(
              'Continue with Google',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Color(0xFF1E293B)),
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
    return Container(
      height: 48,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFFE2E8F0)),
          shape: const StadiumBorder(),
          backgroundColor: Colors.white,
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
            const Text(
              'Continue with Facebook',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Color(0xFF1E293B)),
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

  const _StatusBanner({required this.message, required this.isError});

  @override
  Widget build(BuildContext context) {
    final bg = isError ? const Color(0xFFFFF1F2) : const Color(0xFFECFDF5);
    final border = isError ? const Color(0xFFFECDD3) : const Color(0xFFA7F3D0);
    final fg = isError ? const Color(0xFFBE123C) : const Color(0xFF047857);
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
