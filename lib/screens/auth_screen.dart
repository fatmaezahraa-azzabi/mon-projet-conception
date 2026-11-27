import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/shared_widgets.dart';

// ══════════════════════════════════════════════════════════
// AUTH SCREEN – iPhone-style: Face ID first → password fallback
// Single unified screen for login/register
// ══════════════════════════════════════════════════════════
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with TickerProviderStateMixin {
  // ── State ──
  bool _isScanning = false;
  bool _faceIdFailed = false;
  bool _obscurePass = true;
  bool _obscureConfirm = true;

  // ── Animation controllers ──
  late AnimationController _scanController;
  late AnimationController _pulseController;
  late AnimationController _fallbackSlide;
  late Animation<double> _scanAnimation;
  late Animation<double> _pulseAnimation;
  late Animation<Offset> _slideAnim;
  late AnimationController _waveController;

  @override
  void initState() {
    super.initState();

    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _scanAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _scanController, curve: Curves.easeInOut),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _fallbackSlide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _fallbackSlide, curve: Curves.easeOut));

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    // Auto-attempt Face ID on open (like iPhone)
    Future.delayed(const Duration(milliseconds: 500), () {
      _attemptFaceId();
    });
  }

  @override
  void dispose() {
    _scanController.dispose();
    _pulseController.dispose();
    _fallbackSlide.dispose();
    _waveController.dispose();
    super.dispose();
  }

  void _attemptFaceId() {
    setState(() {
      _isScanning = true;
      _faceIdFailed = false;
    });
    _fallbackSlide.reset();
    _scanController.repeat();

    // Simulate Face ID attempt (3s) → fail → show password
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _isScanning) {
        _scanController.stop();
        setState(() {
          _isScanning = false;
          _faceIdFailed = true;
        });
        _fallbackSlide.forward();
      }
    });
  }

  void _onFaceIdSuccess() {
    _scanController.stop();
    setState(() => _isScanning = false);
    Navigator.pushReplacementNamed(context, '/permissions');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // ── Background gradient + bubbles ──
          const BubbleBackground(child: SizedBox.expand()),

          // ── Bottom wave decoration ──
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 120,
            child: AnimatedBuilder(
              animation: _waveController,
              builder: (ctx, _) => CustomPaint(
                painter: WavePainter(
                  animValue: _waveController.value,
                  color: AppTheme.primary.withValues(alpha: 0.06),
                  amplitude: 15,
                ),
              ),
            ),
          ),

          // ── Main content ──
          SafeArea(
            child: Column(
              children: [
                const StatusBarWidget(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        const SizedBox(height: 40),
                        _buildLogo(),
                        const SizedBox(height: 32),
                        _buildFaceIdArea(),
                        const SizedBox(height: 24),
                        if (_faceIdFailed) _buildPasswordFallback(),
                        const SizedBox(height: 40),
                      ],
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

  // ── 7outnet Logo ──
  Widget _buildLogo() {
    return Column(
      children: [
        // Logo image
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.15),
                blurRadius: 30,
                spreadRadius: 5,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Image.asset(
              'assets/images/logo_7outnet.png',
              fit: BoxFit.contain,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          '7outnet',
          style: GoogleFonts.inter(
            color: AppTheme.textPrimary,
            fontSize: 32,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'SmartFish · Connexion Pêcheur',
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  // ── Face ID Area ──
  Widget _buildFaceIdArea() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Column(
          children: [
            // Face frame
            Stack(
              alignment: Alignment.center,
              children: [
                // Outer pulse ring
                if (_isScanning)
                  Container(
                    width: 190 + (_pulseAnimation.value * 20),
                    height: 190 + (_pulseAnimation.value * 20),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.primary.withValues(
                            alpha: 0.15 * _pulseAnimation.value),
                        width: 2,
                      ),
                    ),
                  ),
                // Middle ring
                if (_isScanning)
                  Container(
                    width: 175 + (_pulseAnimation.value * 10),
                    height: 175 + (_pulseAnimation.value * 10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.primary.withValues(
                            alpha: 0.08 * _pulseAnimation.value),
                        width: 1.5,
                      ),
                    ),
                  ),
                // Face bracket container
                Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    color: AppTheme.surfaceLight,
                    border: Border.all(
                      color: _isScanning
                          ? AppTheme.primary.withValues(
                              alpha: _pulseAnimation.value)
                          : _faceIdFailed
                              ? AppTheme.pinkAccent.withValues(alpha: 0.4)
                              : AppTheme.cardBorder,
                      width: _isScanning ? 2.5 : 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      // Corner brackets
                      ..._buildCorners(
                        _isScanning
                            ? AppTheme.primary
                            : _faceIdFailed
                                ? AppTheme.pinkAccent
                                : AppTheme.primaryLight,
                        36,
                        3,
                        12,
                      ),
                      // Face icon
                      Center(
                        child: Icon(
                          _faceIdFailed
                              ? Icons.face_retouching_off
                              : Icons.face_retouching_natural_rounded,
                          size: 72,
                          color: _isScanning
                              ? AppTheme.primary.withValues(
                                  alpha: _pulseAnimation.value)
                              : _faceIdFailed
                                  ? AppTheme.pinkAccent.withValues(alpha: 0.6)
                                  : AppTheme.primaryLight.withValues(alpha: 0.5),
                        ),
                      ),
                      // Scan line
                      if (_isScanning)
                        AnimatedBuilder(
                          animation: _scanAnimation,
                          builder: (ctx, _) => Positioned(
                            top: _scanAnimation.value * 150,
                            left: 10,
                            right: 10,
                            child: Container(
                              height: 3,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2),
                                gradient: LinearGradient(
                                  colors: [
                                    AppTheme.primary.withValues(alpha: 0),
                                    AppTheme.primary,
                                    AppTheme.primary.withValues(alpha: 0),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primary.withValues(alpha: 0.5),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Status label
            Text(
              _isScanning
                  ? 'Reconnaissance faciale en cours…'
                  : _faceIdFailed
                      ? 'Face ID non détecté'
                      : 'Regardez votre écran',
              style: GoogleFonts.inter(
                color: _isScanning
                    ? AppTheme.primary
                    : _faceIdFailed
                        ? AppTheme.pinkAccent
                        : AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isScanning
                  ? 'Regardez votre écran pour vous connecter'
                  : _faceIdFailed
                      ? 'Utilisez votre mot de passe pour continuer'
                      : 'Connexion automatique via Face ID',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
              ),
            ),
            if (_faceIdFailed) ...[
              const SizedBox(height: 14),
              GestureDetector(
                onTap: _attemptFaceId,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.refresh_rounded,
                        color: AppTheme.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Réessayer Face ID',
                        style: GoogleFonts.inter(
                          color: AppTheme.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  // ── Password Fallback (slides in like iPhone) ──
  Widget _buildPasswordFallback() {
    return SlideTransition(
      position: _slideAnim,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: AppTheme.glassCard,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.lock_outline_rounded,
                    color: AppTheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Connexion par mot de passe',
                  style: GoogleFonts.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Entrez vos identifiants pour déverrouiller',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 20),
            // Captain name
            _fieldLabel('Nom du Capitaine'),
            const SizedBox(height: 6),
            TextField(
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 14,
              ),
              decoration: AppTheme.inputDecoration('Capitaine Mohamed Trabelsi'),
            ),
            const SizedBox(height: 14),
            // Password
            _fieldLabel('Mot de passe'),
            const SizedBox(height: 6),
            TextField(
              obscureText: _obscurePass,
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 14,
              ),
              decoration: AppTheme.inputDecoration('••••••••••••').copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Confirm password
            _fieldLabel('Confirmer le mot de passe'),
            const SizedBox(height: 6),
            TextField(
              obscureText: _obscureConfirm,
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 14,
              ),
              decoration: AppTheme.inputDecoration('••••••••••••').copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Validate button
            PrimaryButton(
              text: 'Se connecter',
              icon: Icons.login_rounded,
              onPressed: () {
                Navigator.pushReplacementNamed(context, '/permissions');
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  // ── Corner bracket helpers ──
  List<Widget> _buildCorners(
      Color color, double size, double thickness, double radius) {
    Widget corner(Alignment a) {
      final isTop = a == Alignment.topLeft || a == Alignment.topRight;
      final isLeft = a == Alignment.topLeft || a == Alignment.bottomLeft;
      return Positioned(
        top: isTop ? 8 : null,
        bottom: !isTop ? 8 : null,
        left: isLeft ? 8 : null,
        right: !isLeft ? 8 : null,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: CornerPainter(
              isTop: isTop,
              isLeft: isLeft,
              color: color,
              thickness: thickness,
              radius: radius,
            ),
          ),
        ),
      );
    }

    return [
      corner(Alignment.topLeft),
      corner(Alignment.topRight),
      corner(Alignment.bottomLeft),
      corner(Alignment.bottomRight),
    ];
  }
}

// ══════════════════════════════════════════════════════════
// CORNER BRACKET PAINTER
// ══════════════════════════════════════════════════════════
class CornerPainter extends CustomPainter {
  final bool isTop;
  final bool isLeft;
  final Color color;
  final double thickness;
  final double radius;

  CornerPainter({
    required this.isTop,
    required this.isLeft,
    required this.color,
    required this.thickness,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();

    if (isTop && isLeft) {
      path.moveTo(0, size.height);
      path.lineTo(0, radius);
      path.quadraticBezierTo(0, 0, radius, 0);
      path.lineTo(size.width, 0);
    } else if (isTop && !isLeft) {
      path.moveTo(0, 0);
      path.lineTo(size.width - radius, 0);
      path.quadraticBezierTo(size.width, 0, size.width, radius);
      path.lineTo(size.width, size.height);
    } else if (!isTop && isLeft) {
      path.moveTo(0, 0);
      path.lineTo(0, size.height - radius);
      path.quadraticBezierTo(0, size.height, radius, size.height);
      path.lineTo(size.width, size.height);
    } else {
      path.moveTo(size.width, 0);
      path.lineTo(size.width, size.height - radius);
      path.quadraticBezierTo(
          size.width, size.height, size.width - radius, size.height);
      path.lineTo(0, size.height);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
