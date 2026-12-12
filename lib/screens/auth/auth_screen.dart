import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';

enum _AuthScreenMode { signIn, signUp, forgot, googleSetup }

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
      // Fall back gracefully to selected preset city.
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
      setState(() => _error = 'Please accept the policy and terms to continue.');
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
        setState(() => _successMsg = 'Reset link sent to $sentEmail');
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

  @override
  Widget build(BuildContext context) {
    final (subtitle, title) = switch (_mode) {
      _AuthScreenMode.signIn => ('Welcome Back,', 'Log In!'),
      _AuthScreenMode.signUp => ('Join Ennvo,', 'Create Account'),
      _AuthScreenMode.forgot => ('Account Recovery,', 'Reset Password'),
      _AuthScreenMode.googleSetup => ('Almost Ready,', 'Finish Setup'),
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
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) _StatusBanner(message: _error!, isError: true),
                    if (_successMsg != null) _StatusBanner(message: _successMsg!, isError: false),

                    if (_mode == _AuthScreenMode.signIn) ...[
                      _AuthField(
                        controller: _identifierCtrl,
                        label: 'Email or @username',
                        hint: 'name@example.com or alexmorgan',
                        icon: Icons.alternate_email_rounded,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 14),
                      _AuthField(
                        controller: _passwordCtrl,
                        label: 'Password',
                        hint: 'Enter your password',
                        icon: Icons.lock_outline_rounded,
                        obscureText: _obscurePassword,
                        suffix: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            size: 20,
                            color: EnnvoColors.lightTextMuted,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Checkbox(
                            value: _rememberMe,
                            activeColor: EnnvoColors.primaryBlue,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                            onChanged: (v) => setState(() => _rememberMe = v ?? true),
                          ),
                          const Text(
                            'Remember me',
                            style: TextStyle(fontSize: 13, color: EnnvoColors.lightTextMuted),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => _switchMode(_AuthScreenMode.forgot),
                            child: const Text(
                              'Forgot password?',
                              style: TextStyle(
                                fontSize: 13,
                                color: EnnvoColors.primaryBlue,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _PrimaryBlueButton(
                        label: 'Log In',
                        isLoading: _isLoading,
                        onPressed: _handleSignIn,
                      ),
                      const SizedBox(height: 14),
                      const _OrDivider(),
                      const SizedBox(height: 14),
                      _GoogleSignInButton(
                        isLoading: _isLoading,
                        onPressed: _handleGoogleSignIn,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _isLoading ? null : _enterDemoMode,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          side: const BorderSide(color: EnnvoColors.lightDivider),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.play_circle_outline_rounded, size: 19, color: EnnvoColors.primaryBlue),
                        label: const Text(
                          'Preview Reels Instantly',
                          style: TextStyle(
                            color: EnnvoColors.lightTextPrimary,
                            fontWeight: FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            "Don't have an account? ",
                            style: TextStyle(fontSize: 13.5, color: EnnvoColors.lightTextMuted),
                          ),
                          GestureDetector(
                            onTap: () => _switchMode(_AuthScreenMode.signUp),
                            child: const Text(
                              'Sign Up',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: EnnvoColors.primaryBlue,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (_mode == _AuthScreenMode.signUp) ...[
                      _AuthField(
                        controller: _nameCtrl,
                        label: 'Full Name',
                        hint: 'Alex Morgan',
                        icon: Icons.person_outline_rounded,
                      ),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _identifierCtrl,
                        label: 'Email Address',
                        hint: 'name@example.com',
                        icon: Icons.mail_outline_rounded,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _passwordCtrl,
                        label: 'Password (min 6 characters)',
                        hint: 'Create a strong password',
                        icon: Icons.lock_outline_rounded,
                        obscureText: _obscurePassword,
                        suffix: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            size: 20,
                            color: EnnvoColors.lightTextMuted,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _LocationPickerBlock(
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
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Checkbox(
                            value: _agreeTerms,
                            activeColor: EnnvoColors.primaryBlue,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                            onChanged: (v) => setState(() => _agreeTerms = v ?? true),
                          ),
                          const Expanded(
                            child: Text(
                              'I agree to Ennvo Privacy Policy & Terms of Service',
                              style: TextStyle(fontSize: 12.5, color: EnnvoColors.lightTextMuted),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _PrimaryBlueButton(
                        label: 'Create Account',
                        isLoading: _isLoading,
                        onPressed: _handleSignUp,
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            'Already have an account? ',
                            style: TextStyle(fontSize: 13.5, color: EnnvoColors.lightTextMuted),
                          ),
                          GestureDetector(
                            onTap: () => _switchMode(_AuthScreenMode.signIn),
                            child: const Text(
                              'Log In',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: EnnvoColors.primaryBlue,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (_mode == _AuthScreenMode.forgot) ...[
                      const Text(
                        'Enter your email or @username and we will send a password reset link.',
                        style: TextStyle(fontSize: 13.5, color: EnnvoColors.lightTextMuted, height: 1.45),
                      ),
                      const SizedBox(height: 16),
                      _AuthField(
                        controller: _identifierCtrl,
                        label: 'Email or @username',
                        hint: 'name@example.com',
                        icon: Icons.mark_email_read_outlined,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 16),
                      _PrimaryBlueButton(
                        label: 'Send Reset Link',
                        isLoading: _isLoading,
                        onPressed: _handleForgotPassword,
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: () => _switchMode(_AuthScreenMode.signIn),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back to Log In'),
                      ),
                    ],

                    if (_mode == _AuthScreenMode.googleSetup) ...[
                      const Text(
                        'Choose your unique @username and city to finish setting up your Ennvo profile.',
                        style: TextStyle(fontSize: 13.5, color: EnnvoColors.lightTextMuted, height: 1.45),
                      ),
                      const SizedBox(height: 14),
                      _AuthField(
                        controller: _googleUsernameCtrl,
                        label: 'Username',
                        hint: 'alexmorgan',
                        icon: Icons.alternate_email_rounded,
                      ),
                      const SizedBox(height: 12),
                      _LocationPickerBlock(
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
                      const SizedBox(height: 16),
                      _PrimaryBlueButton(
                        label: 'Complete Profile',
                        isLoading: _isLoading,
                        onPressed: _handleCompleteGoogleSetup,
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
}

class _EnnvoLiquidWaveHeader extends StatelessWidget {
  final String subtitle;
  final String title;

  const _EnnvoLiquidWaveHeader({required this.subtitle, required this.title});

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return SizedBox(
      height: 175 + topPad * 0.5,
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
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 2),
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
      ..lineTo(w, h * 0.42)
      ..cubicTo(w * 0.94, h * 0.68, w * 0.80, h * 0.98, w * 0.61, h * 0.98)
      ..cubicTo(w * 0.40, h * 0.98, w * 0.21, h * 0.77, 0, h * 0.82)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AuthField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final Widget? suffix;

  const _AuthField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.keyboardType,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: EnnvoColors.lightTextMuted,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: EnnvoColors.lightTextPrimary),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
            prefixIcon: Icon(icon, size: 19, color: EnnvoColors.primaryBlue),
            suffixIcon: suffix,
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: EnnvoColors.lightDivider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: EnnvoColors.primaryBlue, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _LocationPickerBlock extends StatelessWidget {
  final TextEditingController controller;
  final bool detecting;
  final VoidCallback onDetect;
  final ValueChanged<CityPreset> onPresetSelected;

  const _LocationPickerBlock({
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
        Row(
          children: [
            const Text(
              'City / Location',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: EnnvoColors.lightTextMuted),
            ),
            const Spacer(),
            GestureDetector(
              onTap: detecting ? null : onDetect,
              child: Row(
                children: [
                  Icon(
                    detecting ? Icons.sync_rounded : Icons.my_location_rounded,
                    size: 14,
                    color: EnnvoColors.primaryBlue,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    detecting ? 'Detecting...' : 'Use GPS',
                    style: const TextStyle(fontSize: 12, color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          style: const TextStyle(fontSize: 14.5, color: EnnvoColors.lightTextPrimary),
          decoration: InputDecoration(
            hintText: 'Dhaka, Bangladesh',
            prefixIcon: const Icon(Icons.location_on_outlined, size: 19, color: EnnvoColors.primaryBlue),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: EnnvoColors.lightDivider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: EnnvoColors.primaryBlue, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kEnnvoCityPresets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final preset = kEnnvoCityPresets[idx];
              return GestureDetector(
                onTap: () => onPresetSelected(preset),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: EnnvoColors.softBlueWash,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    preset.city,
                    style: const TextStyle(fontSize: 11.5, color: EnnvoColors.royalBlue, fontWeight: FontWeight.w500),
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

class _PrimaryBlueButton extends StatelessWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  const _PrimaryBlueButton({required this.label, required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: EnnvoColors.primaryBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Text(label, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500)),
      ),
    );
  }
}

class _GoogleSignInButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;

  const _GoogleSignInButton({required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: EnnvoColors.lightDivider),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 10,
              backgroundColor: Color(0xFFF1F5F9),
              child: Text('G', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EnnvoColors.royalBlue)),
            ),
            SizedBox(width: 10),
            Text(
              'Continue with Google',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: EnnvoColors.lightTextPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: Divider(color: EnnvoColors.lightDivider)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('or', style: TextStyle(fontSize: 12.5, color: EnnvoColors.lightTextMuted)),
        ),
        Expanded(child: Divider(color: EnnvoColors.lightDivider)),
      ],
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(fontSize: 12.5, color: fg, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}
