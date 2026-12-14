import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';

enum _AuthScreenMode { signIn, landing, signUp, forgot, googleSetup }

class AuthScreen extends StatefulWidget {
  final ValueChanged<EnnvoUser> onAuthenticated;

  const AuthScreen({super.key, required this.onAuthenticated});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  _AuthScreenMode _mode = _AuthScreenMode.signIn;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _agreeTerms = true;
  bool _detectingLocation = false;
  String? _error;
  String? _successMsg;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _identifierCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _locationCtrl = TextEditingController(text: 'Dhaka, Bangladesh');
  final TextEditingController _googleUsernameCtrl = TextEditingController();

  double? _lat = 23.8103;
  double? _lng = 90.4125;
  GoogleSignInPendingOnboarding? _pendingGoogle;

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
    _nameCtrl.dispose();
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    _locationCtrl.dispose();
    _googleUsernameCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthScreenMode next) {
    setState(() {
      _mode = next;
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

  Future<void> _handleSignUp() async {
    if (!_agreeTerms) {
      setState(() => _error = 'Please accept the policy and terms to proceed');
      return;
    }
    setState(() {
      _error = null;
      _successMsg = null;
      _isLoading = true;
    });
    try {
      final user = await AuthService.instance.signUp(
        name: _nameCtrl.text,
        email: _identifierCtrl.text,
        password: _passwordCtrl.text,
        location: _locationCtrl.text,
        lat: _lat,
        lng: _lng,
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
      if (mounted) widget.onAuthenticated(user);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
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
        setState(() => _successMsg = 'A password reset link has been sent to $sentEmail.');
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
            _EnnvoLiquidWaveHeader(subtitle: subtitle, title: title),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) _StatusBanner(message: _error!, isError: true),
                    if (_successMsg != null) _StatusBanner(message: _successMsg!, isError: false),

                    if (_mode == _AuthScreenMode.signIn) ...[
                      _PillAuthField(
                        controller: _identifierCtrl,
                        label: 'EMAIL ADDRESS',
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
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: Checkbox(
                              value: _rememberMe,
                              activeColor: EnnvoColors.royalBlue,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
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
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _PillBlueButton(
                        label: 'Log in',
                        isLoading: _isLoading,
                        onPressed: _handleSignIn,
                      ),
                      const SizedBox(height: 12),
                      _PillGoogleButton(
                        isLoading: _isLoading,
                        onPressed: _handleGoogleSignIn,
                      ),
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            "Don't have an account? ",
                            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                          ),
                          GestureDetector(
                            onTap: () => _switchMode(_AuthScreenMode.landing),
                            child: const Text(
                              'Sign Up',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: EnnvoColors.royalBlue,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: TextButton(
                          onPressed: _isLoading ? null : _enterDemoMode,
                          child: const Text(
                            'Explore Demo Mode',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (_mode == _AuthScreenMode.signUp) ...[
                      _PillAuthField(
                        controller: _nameCtrl,
                        label: 'USER NAME',
                        hint: 'Jacob josef',
                      ),
                      const SizedBox(height: 14),
                      _PillAuthField(
                        controller: _identifierCtrl,
                        label: 'EMAIL ADDRESS',
                        hint: 'Jacob@gmail.com',
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 14),
                      _PillAuthField(
                        controller: _passwordCtrl,
                        label: 'PASSWORD',
                        hint: 'Enter password',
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
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: Checkbox(
                              value: _agreeTerms,
                              activeColor: EnnvoColors.royalBlue,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              onChanged: (v) => setState(() => _agreeTerms = v ?? true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'I accept the ',
                            style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                          ),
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
                      const SizedBox(height: 18),
                      _PillBlueButton(
                        label: 'Sign up',
                        isLoading: _isLoading,
                        onPressed: _handleSignUp,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _SocialCircleBtn(
                            label: 'G',
                            fg: EnnvoColors.royalBlue,
                            onTap: _isLoading ? null : _handleGoogleSignIn,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            'Already have account? ',
                            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                          ),
                          GestureDetector(
                            onTap: () => _switchMode(_AuthScreenMode.signIn),
                            child: const Text(
                              'Login',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: EnnvoColors.royalBlue,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (_mode == _AuthScreenMode.forgot) ...[
                      const SizedBox(height: 8),
                      _PillAuthField(
                        controller: _identifierCtrl,
                        label: 'YOUR EMAIL',
                        hint: 'Jacob@gmail.com',
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 18),
                      _PillBlueButton(
                        label: 'Send Reset Link',
                        isLoading: _isLoading,
                        onPressed: _handleForgotPassword,
                      ),
                      const SizedBox(height: 20),
                      Center(
                        child: GestureDetector(
                          onTap: () => _switchMode(_AuthScreenMode.signIn),
                          child: const Text(
                            'Return to login',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: EnnvoColors.royalBlue,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLandingScreen(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 26),
          child: Column(
            children: [
              const SizedBox(height: 18),
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFF1F5F9)),
                  boxShadow: [
                    BoxShadow(
                      color: EnnvoColors.royalBlue.withValues(alpha: 0.2),
                      blurRadius: 26,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/ennvo_icon.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const CircleAvatar(
                      backgroundColor: EnnvoColors.royalBlue,
                      child: Text('E', style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'ENNVO',
                style: TextStyle(
                  fontSize: 15,
                  letterSpacing: 2.8,
                  fontWeight: FontWeight.w500,
                  color: EnnvoColors.royalBlue,
                ),
              ),
              const Spacer(),
              const Text(
                'Sign Up',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                "it's easier to sign up now",
                style: TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 28),
              if (_error != null) _StatusBanner(message: _error!, isError: true),
              _PillGoogleButton(
                isLoading: _isLoading,
                onPressed: _handleGoogleSignIn,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _isLoading ? null : () => _switchMode(_AuthScreenMode.signUp),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.mail_outline_rounded, size: 17, color: Color(0xFF475569)),
                  label: const Text(
                    "I'll use email or username",
                    style: TextStyle(
                      color: Color(0xFF334155),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'Already have account? ',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                  GestureDetector(
                    onTap: () => _switchMode(_AuthScreenMode.signIn),
                    child: const Text(
                      'Login',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: EnnvoColors.royalBlue,
                        fontWeight: FontWeight.w500,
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
                'Welcome to Ennvo!',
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
                label: 'Enter Ennvo',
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

class _EnnvoLiquidWaveHeader extends StatelessWidget {
  final String subtitle;
  final String title;

  const _EnnvoLiquidWaveHeader({required this.subtitle, required this.title});

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return SizedBox(
      height: 170 + topPad * 0.48,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _WaveHeaderPainter()),
          ),
          Positioned(
            top: topPad + 16,
            left: 24,
            right: 24,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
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
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.6,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.72), width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.24),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/ennvo_icon.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const CircleAvatar(
                        backgroundColor: Colors.white,
                        child: Text('E', style: TextStyle(color: EnnvoColors.royalBlue, fontWeight: FontWeight.w700)),
                      ),
                    ),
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
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [EnnvoColors.royalBlue, EnnvoColors.deepRoyalBlue, EnnvoColors.darkRoyalBlue],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.38)
      ..cubicTo(w * 0.94, h * 0.63, w * 0.81, h * 0.97, w * 0.61, h * 0.97)
      ..cubicTo(w * 0.40, h * 0.97, w * 0.21, h * 0.76, 0, h * 0.81)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PillAuthField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscureText;
  final TextInputType? keyboardType;
  final Widget? suffix;
  final String? prefixText;

  const _PillAuthField({
    required this.controller,
    required this.label,
    required this.hint,
    this.obscureText = false,
    this.keyboardType,
    this.suffix,
    this.prefixText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 14, bottom: 5),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.85,
              color: Color(0xFF64748B),
            ),
          ),
        ),
        TextField(
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: Color(0xFF0F172A)),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
            prefixText: prefixText,
            prefixStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14, fontWeight: FontWeight.w500),
            suffixIcon: suffix,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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

class _PillBlueButton extends StatelessWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  const _PillBlueButton({required this.label, required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 49,
      width: double.infinity,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: EnnvoColors.royalBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(side: BorderSide(color: EnnvoColors.deepRoyalBlue)),
        ),
        child: isLoading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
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
      height: 47,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFFCBD5E1)),
          shape: const StadiumBorder(),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 9.5,
              backgroundColor: Color(0xFFF1F5F9),
              child: Text('G', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EnnvoColors.royalBlue)),
            ),
            SizedBox(width: 10),
            Text(
              'Continue with Google',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Color(0xFF334155)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SocialCircleBtn extends StatelessWidget {
  final String label;
  final Color fg;
  final VoidCallback? onTap;

  const _SocialCircleBtn({required this.label, required this.fg, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
      ),
    );
  }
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
