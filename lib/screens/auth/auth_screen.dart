import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';

enum _AuthScreenMode { signIn, landing, signUp, forgot, googleSetup, congrats }

class AuthScreen extends StatefulWidget {
  final ValueChanged<EnnvoUser> onAuthenticated;

  const AuthScreen({super.key, required this.onAuthenticated});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const List<String> _presetAvatars = [
    'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=240&auto=format&fit=crop',
    'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=240&auto=format&fit=crop',
    'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=240&auto=format&fit=crop',
    'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=240&auto=format&fit=crop',
  ];

  static const List<String> _presetBanners = [
    'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=900&auto=format&fit=crop',
    'https://images.unsplash.com/photo-1519681393784-d120267933ba?w=900&auto=format&fit=crop',
    'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=900&auto=format&fit=crop',
  ];

  _AuthScreenMode _mode = _AuthScreenMode.signIn;
  int _signUpStep = 0; // 0: Name+Username, 1: Contact+Location, 2: Passwords, 3: Avatar+Banner
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _rememberMe = true;
  bool _agreeTerms = true;
  bool _detectingLocation = false;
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
  final TextEditingController _locationCtrl = TextEditingController(text: 'Dhaka, Bangladesh');
  final TextEditingController _avatarUrlCtrl = TextEditingController();
  final TextEditingController _bannerUrlCtrl = TextEditingController();
  final TextEditingController _googleUsernameCtrl = TextEditingController();

  double? _lat = 23.8103;
  double? _lng = 90.4125;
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
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _usernameCtrl.dispose();
    _contactCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _locationCtrl.dispose();
    _avatarUrlCtrl.dispose();
    _bannerUrlCtrl.dispose();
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

  Future<void> _detectGpsLocation() async {
    if (_detectingLocation) return;
    setState(() => _detectingLocation = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 6),
          ),
        );
        if (mounted) {
          setState(() {
            _lat = double.parse(pos.latitude.toStringAsFixed(4));
            _lng = double.parse(pos.longitude.toStringAsFixed(4));
            if (_locationCtrl.text.trim().isEmpty) {
              _locationCtrl.text = 'Dhaka, Bangladesh';
            }
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _detectingLocation = false);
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
      if (mounted) widget.onAuthenticated(user);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _nextSignUpStep() {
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
        location: _locationCtrl.text,
        username: _usernameCtrl.text.trim(),
        avatarUrl: _avatarUrlCtrl.text.trim(),
        bannerUrl: _bannerUrlCtrl.text.trim(),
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
        widget.onAuthenticated(outcome.user!);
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
        location: _locationCtrl.text,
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
                'You can create your Ennvo account in seconds using your Phone/Email or Google account—and sync your profile name, photo, and location instantly.',
                style: TextStyle(fontSize: 13.5, color: Color(0xFF475569), height: 1.45),
              ),
              const SizedBox(height: 18),
              _PillBlueButton(
                label: 'Quick Sign Up with Email / Phone',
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
    widget.onAuthenticated(demo);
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
                'Your city/location coordinates are stored with your Ennvo profile to power Nearby Friends discovery and local Reels recommendations. You can update or hide your visibility anytime in Settings.',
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
        onContinue: () => widget.onAuthenticated(_newlyCreatedUser!),
      );
    }
    if (_mode == _AuthScreenMode.landing) {
      return _buildLandingScreen(context);
    }
    if (_mode == _AuthScreenMode.googleSetup && _pendingGoogle != null) {
      return _buildGoogleSetupScreen(context);
    }

    final (subtitle, title) = switch (_mode) {
      _AuthScreenMode.signIn => ('Welcome Back,', 'Log In!'),
      _AuthScreenMode.signUp => ('Hello,', 'Sign Up!'),
      _AuthScreenMode.forgot => ('Account Help,', 'Reset Pass!'),
      _ => ('Welcome Back,', 'Log In!'),
    };

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _EnnvoLiquidWaveHeader(
              subtitle: subtitle,
              title: title,
              showBack: _mode == _AuthScreenMode.signUp && _signUpStep > 0,
              onBack: () => setState(() {
                _error = null;
                _signUpStep -= 1;
              }),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey('${_mode.name}_$_signUpStep'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) _StatusBanner(message: _error!, isError: true),
                        if (_successMsg != null) _StatusBanner(message: _successMsg!, isError: false),

                        if (_mode == _AuthScreenMode.signIn) ..._buildSignInContent(),
                        if (_mode == _AuthScreenMode.signUp) ..._buildSignUpWizardContent(),
                        if (_mode == _AuthScreenMode.forgot) ..._buildForgotContent(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSignInContent() {
    return [
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'EMAIL OR USERNAME',
        hint: 'Jacob@gmail.com',
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 16),
      _PillAuthField(
        controller: _passwordCtrl,
        label: 'PASSWORD',
        hint: '••••••••',
        obscureText: _obscurePassword,
        suffix: IconButton(
          icon: Icon(
            _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 18,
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
      // Facebook-style clean 4-step progress indicator
      Row(
        children: List.generate(4, (i) {
          final active = i <= _signUpStep;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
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
      const SizedBox(height: 14),

      if (_signUpStep == 0) ...[
        const Text(
          "What's your name?",
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Enter your first name, last name, and unique Ennvo handle.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _PillAuthField(
                controller: _firstNameCtrl,
                label: 'FIRST NAME',
                hint: 'Alex',
                onChanged: (_) {
                  if (_usernameCtrl.text.isEmpty && _firstNameCtrl.text.trim().length >= 2) {
                    _usernameCtrl.text = sanitizeUsername('${_firstNameCtrl.text}${_lastNameCtrl.text}');
                  }
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PillAuthField(
                controller: _lastNameCtrl,
                label: 'LAST NAME',
                hint: 'Morgan',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _PillAuthField(
          controller: _usernameCtrl,
          label: 'USERNAME',
          hint: 'alexmorgan',
          prefixText: '@',
        ),
        const SizedBox(height: 22),
        _PillBlueButton(
          label: 'Next',
          isLoading: false,
          onPressed: _nextSignUpStep,
        ),
      ] else if (_signUpStep == 1) ...[
        const Text(
          'Contact & Location',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 4),
        const Text(
          'Add your email or phone number and city to find friends nearby.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        _PillAuthField(
          controller: _contactCtrl,
          label: 'EMAIL OR PHONE NUMBER',
          hint: 'alex@gmail.com or +8801...',
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 16),
        _PillLocationBlock(
          controller: _locationCtrl,
          detecting: _detectingLocation,
          onDetect: _detectGpsLocation,
          onPresetSelected: (preset) {
            setState(() {
              _locationCtrl.text = preset.label;
              _lat = preset.lat;
              _lng = preset.lng;
            });
          },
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
          label: 'PASSWORD',
          hint: 'Create password',
          obscureText: _obscurePassword,
          suffix: IconButton(
            icon: Icon(
              _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
              size: 18,
              color: const Color(0xFF64748B),
            ),
            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
        const SizedBox(height: 14),
        _PillAuthField(
          controller: _confirmPasswordCtrl,
          label: 'CONFIRM PASSWORD',
          hint: 'Re-enter password',
          obscureText: _obscureConfirm,
          suffix: IconButton(
            icon: Icon(
              _obscureConfirm ? Icons.visibility_outlined : Icons.visibility_off_outlined,
              size: 18,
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
          'Pick a style or paste your own photo URLs (optional).',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 14),
        // Mini Live Preview Card
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 76,
                      width: double.infinity,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [EnnvoColors.royalBlue, EnnvoColors.skyAccent],
                        ),
                      ),
                      child: _bannerUrlCtrl.text.trim().isNotEmpty
                          ? CachedNetworkImage(imageUrl: _bannerUrlCtrl.text.trim(), fit: BoxFit.cover)
                          : null,
                    ),
                    Positioned(
                      bottom: -24,
                      left: 16,
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: EnnvoColors.softBlueWash,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: ClipOval(
                          child: _avatarUrlCtrl.text.trim().isNotEmpty
                              ? CachedNetworkImage(imageUrl: _avatarUrlCtrl.text.trim(), fit: BoxFit.cover)
                              : const Icon(Icons.person_rounded, color: EnnvoColors.royalBlue, size: 28),
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(80, 8, 14, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim(),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                        ),
                        Text(
                          '@${sanitizeUsername(_usernameCtrl.text)} · ${_locationCtrl.text.trim()}',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'AVATAR PRESETS',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.8, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),
        Row(
          children: _presetAvatars.map((url) {
            final selected = _avatarUrlCtrl.text.trim() == url;
            return GestureDetector(
              onTap: () => setState(() => _avatarUrlCtrl.text = url),
              child: Container(
                margin: const EdgeInsets.only(right: 10),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? EnnvoColors.royalBlue : Colors.transparent,
                    width: 2.2,
                  ),
                ),
                child: ClipOval(
                  child: CachedNetworkImage(imageUrl: url, width: 42, height: 42, fit: BoxFit.cover),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        _PillAuthField(
          controller: _avatarUrlCtrl,
          label: 'PROFILE PHOTO URL (OPTIONAL)',
          hint: 'https://...',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        const Text(
          'BANNER PRESETS',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.8, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _presetBanners.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final url = _presetBanners[idx];
              final selected = _bannerUrlCtrl.text.trim() == url;
              return GestureDetector(
                onTap: () => setState(() => _bannerUrlCtrl.text = url),
                child: Container(
                  width: 86,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? EnnvoColors.royalBlue : const Color(0xFFE2E8F0),
                      width: selected ? 2.2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
                  ),
                ),
              );
            },
          ),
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
      const SizedBox(height: 4),
      const Text(
        'Enter the email address or username linked to your account. We will send you a secure reset link right away.',
        style: TextStyle(fontSize: 13.5, color: Color(0xFF475569), height: 1.45),
      ),
      const SizedBox(height: 18),
      _PillAuthField(
        controller: _identifierCtrl,
        label: 'YOUR EMAIL OR USERNAME',
        hint: 'Jacob@gmail.com',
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
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const _EnnvoLiquidWaveHeader(
              subtitle: 'Join Ennvo,',
              title: 'Create Account',
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      "It's easier to sign up now",
                      style: TextStyle(fontSize: 14.5, color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 24),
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
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(child: Divider(color: Color(0xFFE2E8F0))),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'OR',
                            style: TextStyle(fontSize: 11.5, color: const Color(0xFF94A3B8), letterSpacing: 1),
                          ),
                        ),
                        const Expanded(child: Divider(color: Color(0xFFE2E8F0))),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _PillBlueButton(
                      label: 'Use Email or Password',
                      isLoading: false,
                      onPressed: () => _switchMode(_AuthScreenMode.signUp),
                    ),
                    const Spacer(),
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
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGoogleSetupScreen(BuildContext context) {
    final pending = _pendingGoogle!;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 14),
              Center(
                child: Container(
                  width: 68,
                  height: 68,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: EnnvoColors.royalBlue, width: 2),
                  ),
                  child: ClipOval(
                    child: pending.photoUrl != null && pending.photoUrl!.isNotEmpty
                        ? Image.network(pending.photoUrl!, fit: BoxFit.cover)
                        : const CircleAvatar(
                            backgroundColor: EnnvoColors.softBlueWash,
                            child: Icon(Icons.person_rounded, color: EnnvoColors.royalBlue),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Almost there!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w500, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 4),
              const Text(
                'Choose your unique username to complete setup.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 26),
              if (_error != null) _StatusBanner(message: _error!, isError: true),
              _PillAuthField(
                controller: _googleUsernameCtrl,
                label: 'CHOOSE USERNAME',
                hint: 'username',
                prefixText: '@',
              ),
              const SizedBox(height: 16),
              _PillLocationBlock(
                controller: _locationCtrl,
                detecting: _detectingLocation,
                onDetect: _detectGpsLocation,
                onPresetSelected: (preset) {
                  setState(() {
                    _locationCtrl.text = preset.label;
                    _lat = preset.lat;
                    _lng = preset.lng;
                  });
                },
              ),
              const SizedBox(height: 22),
              _PillBlueButton(
                label: 'Complete Setup',
                isLoading: _isLoading,
                onPressed: _handleCompleteGoogleSetup,
              ),
            ],
          ),
        ),
      ),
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
    return Scaffold(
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
    );
  }
}

class _EnnvoLiquidWaveHeader extends StatelessWidget {
  final String subtitle;
  final String title;
  final bool showBack;
  final VoidCallback? onBack;

  const _EnnvoLiquidWaveHeader({
    required this.subtitle,
    required this.title,
    this.showBack = false,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return SizedBox(
      height: 176 + topPad * 0.45,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(34),
                bottomRight: Radius.circular(34),
              ),
              child: CustomPaint(painter: _WaveHeaderPainter()),
            ),
          ),
          Positioned(
            top: topPad + 16,
            left: 24,
            right: 24,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showBack && onBack != null) ...[
                  GestureDetector(
                    onTap: onBack,
                    child: Container(
                      width: 36,
                      height: 36,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 19),
                    ),
                  ),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.6,
                        ),
                      ),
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

class _WaveHeaderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [EnnvoColors.skyAccent, EnnvoColors.royalBlue, EnnvoColors.deepRoyalBlue],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final basePath = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.72)
      ..cubicTo(w * 0.80, h * 0.98, w * 0.52, h * 0.96, w * 0.32, h * 0.84)
      ..cubicTo(w * 0.16, h * 0.74, w * 0.06, h * 0.82, 0, h * 0.86)
      ..close();

    canvas.drawPath(basePath, basePaint);

    // Soft translucent secondary wave layer
    final wavePaint = Paint()..color = Colors.white.withValues(alpha: 0.12);
    final wavePath = Path()
      ..moveTo(0, h * 0.56)
      ..cubicTo(w * 0.25, h * 0.78, w * 0.58, h * 0.44, w, h * 0.66)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(wavePath, wavePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 14, bottom: 5),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.85,
              color: _focused ? EnnvoColors.royalBlue : const Color(0xFF64748B),
            ),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: EnnvoColors.royalBlue.withValues(alpha: 0.14),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : const [],
          ),
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            obscureText: widget.obscureText,
            keyboardType: widget.keyboardType,
            onChanged: widget.onChanged,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: Color(0xFF0F172A)),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
              prefixText: widget.prefixText,
              prefixStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14, fontWeight: FontWeight.w500),
              suffixIcon: widget.suffix,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.6),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PillLocationBlock extends StatelessWidget {
  final TextEditingController controller;
  final bool detecting;
  final VoidCallback onDetect;
  final ValueChanged<CityPreset> onPresetSelected;

  const _PillLocationBlock({
    required this.controller,
    required this.detecting,
    required this.onDetect,
    required this.onPresetSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 14, bottom: 5),
          child: Text(
            'LOCATION',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.85,
              color: Color(0xFF64748B),
            ),
          ),
        ),
        TextField(
          controller: controller,
          style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
          decoration: InputDecoration(
            hintText: 'City, Country (e.g. Dhaka, Bangladesh)',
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
                  detecting ? 'Locating' : 'Detect',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ),
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: const BorderSide(color: EnnvoColors.royalBlue, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 28,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 5,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final preset = kEnnvoCityPresets[idx];
              final active = controller.text.toLowerCase().contains(preset.city.toLowerCase());
              return GestureDetector(
                onTap: () => onPresetSelected(preset),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                  decoration: BoxDecoration(
                    color: active ? EnnvoColors.royalBlue : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    preset.city,
                    style: TextStyle(
                      fontSize: 11,
                      color: active ? Colors.white : const Color(0xFF475569),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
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
              shape: const StadiumBorder(side: BorderSide(color: EnnvoColors.deepRoyalBlue)),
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
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFFCBD5E1)),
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
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFFCBD5E1)),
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

    // Red top-left arc
    stroke.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.85, false, stroke);
    // Yellow bottom-left arc
    stroke.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.35, 1.38, false, stroke);
    // Green bottom arc
    stroke.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.72, 1.65, false, stroke);
    // Blue right arc + horizontal bar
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
