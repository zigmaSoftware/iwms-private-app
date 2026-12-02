
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';

import '../../../logic/auth/auth_bloc.dart';
import '../../../logic/auth/auth_event.dart';
import '../../../logic/auth/auth_state.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const Color _mutedInk = Color(0xFF617069);
  static const Color _green = Color(0xFF177A4B);
  static const Color _fieldFill = Color(0xFFF3F6F4);

  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _rememberMe = true;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    if (color == Colors.red || color == Colors.redAccent) {
      AppFlash.error(context, message);
    } else if (color == Colors.green || color == Colors.teal) {
      AppFlash.success(context, message);
    } else if (color == Colors.orange || color == Colors.amber) {
      AppFlash.warning(context, message);
    } else {
      AppFlash.info(context, message);
    }
  }

  void _handleLogin(BuildContext context) {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      _showSnack('Please enter a valid username and password.', Colors.red);
      return;
    }
    FocusScope.of(context).unfocus();
    context.read<AuthBloc>().add(
          AuthCitizenLoginRequested(
            username: _phoneController.text.trim(),
            password: _passwordController.text.trim(),
          ),
        );
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(
        color: _mutedInk,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: const TextStyle(
        color: _green,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      prefixIcon: Icon(icon, size: 21, color: _green),
      filled: true,
      fillColor: _fieldFill,
      contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      enabledBorder: border(const Color(0xFFDDE5E0)),
      focusedBorder: border(_green, 1.5),
      errorBorder: border(const Color(0xFFC83C3C), 1.2),
      focusedErrorBorder: border(const Color(0xFFC83C3C), 1.5),
      errorStyle: const TextStyle(
        color: Color(0xFFB42318),
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F8F6),
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            const Positioned.fill(child: _AbstractBackground()),
            const Positioned.fill(child: _MovingBackgroundElements()),
            SafeArea(
              child: BlocConsumer<AuthBloc, AuthState>(
                listener: (context, state) {
                  if (state is AuthStateFailure) {
                    _showSnack(state.message, Colors.red);
                  }
                },
                builder: (context, state) {
                  final isLoading = state is AuthStateLoading;
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxHeight < 700;
                      return SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          24,
                          compact ? 20 : 34,
                          24,
                          28,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                constraints.maxHeight - (compact ? 48 : 62),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 430),
                              child: AutofillGroup(
                                child: Form(
                                  key: _formKey,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const _BrandLockup(),
                                      SizedBox(height: compact ? 26 : 42),
                                      const _WelcomeCopy(),
                                      SizedBox(height: compact ? 24 : 34),
                                      _LoginPanel(
                                        phoneController: _phoneController,
                                        passwordController: _passwordController,
                                        rememberMe: _rememberMe,
                                        obscurePassword: _obscurePassword,
                                        isSubmitting: isLoading,
                                        inputDecorationBuilder:
                                            _inputDecoration,
                                        onRememberMeChanged: (value) {
                                          setState(() {
                                            _rememberMe = value ?? false;
                                          });
                                        },
                                        onTogglePasswordVisibility: () {
                                          setState(() {
                                            _obscurePassword =
                                                !_obscurePassword;
                                          });
                                        },
                                        onForgotPassword: () {
                                          _showSnack(
                                            'Password resets will arrive shortly!',
                                            const Color(0xFF1B2F72),
                                          );
                                        },
                                        onLogin: () => _handleLogin(context),
                                      ),
                                      SizedBox(height: compact ? 18 : 24),
                                      const _SecurityNote(),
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
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AbstractBackground extends StatelessWidget {
  const _AbstractBackground();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _AbstractBackgroundPainter(),
      child: const ColoredBox(color: Colors.transparent),
    );
  }
}

class _AbstractBackgroundPainter extends CustomPainter {
  const _AbstractBackgroundPainter();

  static const Color _green = Color(0xFF177A4B);

  @override
  void paint(Canvas canvas, Size size) {
    final topGlow = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x261E9C61), Color(0x001E9C61)],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.92, size.height * 0.04),
          radius: size.width * 0.72,
        ),
      );
    canvas.drawRect(Offset.zero & size, topGlow);

    final bottomGlow = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x1646B978), Color(0x0046B978)],
      ).createShader(
        Rect.fromCircle(
          center: Offset(-size.width * 0.08, size.height * 0.98),
          radius: size.width * 0.82,
        ),
      );
    canvas.drawRect(Offset.zero & size, bottomGlow);

    final route = Path()
      ..moveTo(size.width * 0.76, -24)
      ..cubicTo(
        size.width * 1.05,
        size.height * 0.16,
        size.width * 0.60,
        size.height * 0.24,
        size.width * 0.86,
        size.height * 0.43,
      );
    canvas.drawPath(
      route,
      Paint()
        ..color = _green.withValues(alpha: 0.075)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    for (final point in <Offset>[
      Offset(size.width * 0.82, size.height * 0.055),
      Offset(size.width * 0.88, size.height * 0.245),
      Offset(size.width * 0.81, size.height * 0.40),
    ]) {
      canvas.drawCircle(
        point,
        4,
        Paint()..color = _green.withValues(alpha: 0.10),
      );
      canvas.drawCircle(
        point,
        1.7,
        Paint()..color = _green.withValues(alpha: 0.34),
      );
    }

    final arcRect = Rect.fromCircle(
      center: Offset(-size.width * 0.10, size.height * 0.87),
      radius: size.width * 0.50,
    );
    canvas.drawArc(
      arcRect,
      -1.3,
      2.15,
      false,
      Paint()
        ..color = _green.withValues(alpha: 0.045)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 28,
    );
  }

  @override
  bool shouldRepaint(covariant _AbstractBackgroundPainter oldDelegate) => false;
}

class _MovingBackgroundElements extends StatefulWidget {
  const _MovingBackgroundElements();

  @override
  State<_MovingBackgroundElements> createState() =>
      _MovingBackgroundElementsState();
}

class _MovingBackgroundElementsState extends State<_MovingBackgroundElements>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final angle = _controller.value * math.pi * 2;
              final wave = math.sin(angle);
              final crossWave = math.cos(angle);

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: constraints.maxHeight * 0.12,
                    right: 16,
                    child: Transform.translate(
                      offset: Offset(wave * 18, crossWave * 10),
                      child: Transform.rotate(
                        angle: angle * 0.08,
                        child: const RepaintBoundary(child: _FloatingRing()),
                      ),
                    ),
                  ),
                  Positioned(
                    top: constraints.maxHeight * 0.32,
                    left: -12,
                    child: Transform.translate(
                      offset: Offset(-crossWave * 12, wave * 20),
                      child: Transform.rotate(
                        angle: -0.18 + (wave * 0.10),
                        child: const RepaintBoundary(child: _FloatingPill()),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: constraints.maxHeight * 0.08,
                    right: -4,
                    child: Transform.translate(
                      offset: Offset(crossWave * 14, -wave * 18),
                      child: Transform.rotate(
                        angle: -angle * 0.055,
                        child:
                            const RepaintBoundary(child: _FloatingDotCluster()),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _FloatingRing extends StatelessWidget {
  const _FloatingRing();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0x0D177A4B),
        border: Border.all(color: const Color(0x2E177A4B), width: 1.4),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(
          color: Color(0x52177A4B),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _FloatingPill extends StatelessWidget {
  const _FloatingPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 17,
      decoration: BoxDecoration(
        color: const Color(0x16177A4B),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0x24177A4B)),
      ),
    );
  }
}

class _FloatingDotCluster extends StatelessWidget {
  const _FloatingDotCluster();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        children: const [
          Positioned(left: 4, top: 17, child: _BackgroundDot(size: 9)),
          Positioned(left: 19, top: 4, child: _BackgroundDot(size: 6)),
          Positioned(right: 2, bottom: 5, child: _BackgroundDot(size: 12)),
        ],
      ),
    );
  }
}

class _BackgroundDot extends StatelessWidget {
  const _BackgroundDot({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0x24177A4B),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x33177A4B)),
      ),
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF177A4B),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Color(0x24177A4B),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(
            Icons.route_rounded,
            color: Colors.white,
            size: 23,
          ),
        ),
        const SizedBox(width: 13),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'IWMS',
                style: TextStyle(
                  color: Color(0xFF10251C),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  height: 1.1,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'Integrated Waste Management',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFF617069),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.15,
                ),
              ),
            ],
          ),
        ),
      ],
    ).animate().fadeIn(duration: 500.ms).slideY(
          begin: -0.08,
          end: 0,
          duration: 550.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

class _WelcomeCopy extends StatelessWidget {
  const _WelcomeCopy();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Welcome back',
          style: TextStyle(
            color: Color(0xFF10251C),
            fontSize: 36,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.15,
            height: 1.08,
          ),
        ),
        SizedBox(height: 10),
        Text(
          'Sign in to manage routes, collections and field operations.',
          style: TextStyle(
            color: Color(0xFF617069),
            fontSize: 15,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
      ],
    ).animate().fadeIn(delay: 80.ms, duration: 520.ms).slideY(
          begin: 0.06,
          end: 0,
          delay: 80.ms,
          duration: 600.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

class _LoginPanel extends StatelessWidget {
  const _LoginPanel({
    required this.phoneController,
    required this.passwordController,
    required this.rememberMe,
    required this.obscurePassword,
    required this.isSubmitting,
    required this.inputDecorationBuilder,
    required this.onRememberMeChanged,
    required this.onTogglePasswordVisibility,
    required this.onForgotPassword,
    required this.onLogin,
  });

  final TextEditingController phoneController;
  final TextEditingController passwordController;
  final bool rememberMe;
  final bool obscurePassword;
  final bool isSubmitting;
  final InputDecoration Function({
    required String label,
    required IconData icon,
  }) inputDecorationBuilder;
  final ValueChanged<bool?> onRememberMeChanged;
  final VoidCallback onTogglePasswordVisibility;
  final VoidCallback onForgotPassword;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE1E8E3)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12142B20),
            blurRadius: 32,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sign in to your account',
            style: TextStyle(
              color: Color(0xFF10251C),
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: phoneController,
            enabled: !isSubmitting,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            cursorColor: const Color(0xFF177A4B),
            style: const TextStyle(
              color: Color(0xFF10251C),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: inputDecorationBuilder(
              label: 'Username or phone',
              icon: Icons.person_outline_rounded,
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Please enter your username or phone';
              }
              return null;
            },
          ),
          const SizedBox(height: 15),
          TextFormField(
            controller: passwordController,
            enabled: !isSubmitting,
            obscureText: obscurePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) {
              if (!isSubmitting) onLogin();
            },
            cursorColor: const Color(0xFF177A4B),
            style: const TextStyle(
              color: Color(0xFF10251C),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: inputDecorationBuilder(
              label: 'Password',
              icon: Icons.lock_outline_rounded,
            ).copyWith(
              suffixIcon: IconButton(
                onPressed: isSubmitting ? null : onTogglePasswordVisibility,
                tooltip: obscurePassword ? 'Show password' : 'Hide password',
                icon: Icon(
                  obscurePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 21,
                  color: const Color(0xFF617069),
                ),
              ),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Enter your password';
              }
              if (value.trim().length < 4) {
                return 'Password must be at least 4 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 34,
                height: 42,
                child: Checkbox(
                  value: rememberMe,
                  onChanged: isSubmitting ? null : onRememberMeChanged,
                  activeColor: const Color(0xFF177A4B),
                  checkColor: Colors.white,
                  side: const BorderSide(
                    color: Color(0xFF9DACA4),
                    width: 1.4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
              const Expanded(
                child: Text(
                  'Remember me',
                  style: TextStyle(
                    color: Color(0xFF4E5F56),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              TextButton(
                onPressed: isSubmitting ? null : onForgotPassword,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF177A4B),
                  disabledForegroundColor: const Color(0xFF9DACA4),
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Forgot password?',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              onPressed: isSubmitting ? null : onLogin,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF177A4B),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFF9FB9AA),
                disabledForegroundColor: Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: isSubmitting
                    ? const SizedBox(
                        key: ValueKey('loading'),
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : const Row(
                        key: ValueKey('label'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Sign in',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                            ),
                          ),
                          SizedBox(width: 10),
                          Icon(Icons.arrow_forward_rounded, size: 20),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(delay: 140.ms, duration: 560.ms).slideY(
          begin: 0.045,
          end: 0,
          delay: 140.ms,
          duration: 650.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

class _SecurityNote extends StatelessWidget {
  const _SecurityNote();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            color: Color(0xFF78877F),
            size: 15,
          ),
          SizedBox(width: 7),
          Text(
            'Secure access for authorised IWMS users',
            style: TextStyle(
              color: Color(0xFF78877F),
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}



