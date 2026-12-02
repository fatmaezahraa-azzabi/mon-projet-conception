import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:local_auth/local_auth.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/face_camera_preview.dart';
import '../widgets/shared_widgets.dart';

// ══════════════════════════════════════════════════════════
// AUTH SCREEN – Face ID en premier → Inscription ou Connexion
// Puis redirection vers Activation Localisation (/permissions)
// ══════════════════════════════════════════════════════════
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with TickerProviderStateMixin {
  final LocalAuthentication _localAuth = LocalAuthentication();

  // ── Mode : true = Inscription, false = Connexion (Login) ──
  bool _isRegisterMode = true;
  bool _isScanning = false;
  bool _faceIdFailed = false;
  bool _isLoading = false;
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  String? _statusMessage;
  String? _errorMessage;

  // ── Champs formulaire ──
  final _nomCtrl = TextEditingController();
  final _prenomCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _matriculeCtrl = TextEditingController(text: 'SF-8924');
  String _selectedZoneDepart = 'Sfax';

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
      duration: const Duration(milliseconds: 450),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _fallbackSlide, curve: Curves.easeOut));

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    // Face ID s'ouvre en premier automatiquement
    Future.delayed(const Duration(milliseconds: 400), () {
      _attemptFaceId();
    });
  }

  @override
  void dispose() {
    _scanController.dispose();
    _pulseController.dispose();
    _fallbackSlide.dispose();
    _waveController.dispose();
    _nomCtrl.dispose();
    _prenomCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _matriculeCtrl.dispose();
    super.dispose();
  }

  void _switchMode(bool registerMode) {
    setState(() {
      _isRegisterMode = registerMode;
      _errorMessage = null;
    });
    // Relance la reconnaissance faciale en premier lors du changement de mode
    _attemptFaceId();
  }

  // Updated Face ID attempt with longer timeout and retry loop
Future<void> _attemptFaceId() async {
  setState(() {
    _isScanning = true;
    _faceIdFailed = false;
    _errorMessage = null;
    _statusMessage = 'Reconnaissance faciale en cours...';
  });
  _fallbackSlide.reset();
  _scanController.repeat();

  const int maxWaitSeconds = 15; // allow up to 15 s for detection
  final DateTime start = DateTime.now();

  while (true) {
    try {
      // give the scanner UI time to appear
      await Future.delayed(const Duration(milliseconds: 1400));
      if (!mounted) return;

      final savedUser = await ApiService.getSavedFaceIdUser();
      bool didAuthenticate = false;

      if (!kIsWeb) {
        final bool canCheckBiometrics = await _localAuth.canCheckBiometrics;
        final bool isDeviceSupported = await _localAuth.isDeviceSupported();
        if (canCheckBiometrics && isDeviceSupported) {
          didAuthenticate = await _localAuth.authenticate(
            localizedReason: _isRegisterMode
                ? 'Scanner votre visage pour l\'inscription Face ID 7outnet'
                : 'Authentifiez-vous avec Face ID pour vous connecter',
            options: const AuthenticationOptions(
              biometricOnly: false,
              stickyAuth: true,
            ),
          );
        }
      } else {
        // Web fallback: if a user is already saved, consider it authenticated
        if (!_isRegisterMode && savedUser != null && savedUser.isNotEmpty) {
          didAuthenticate = true;
        }
      }

      if (!mounted) return;

      if (didAuthenticate) {
        final res = await ApiService.loginFaceId();
        if (!mounted) return;
        if (res['success'] == true) {
          setState(() {
            _isScanning = false;
            _statusMessage =
                'Visage reconnu : ${res['data']?['nom_complet'] ?? savedUser} ✅';
          });
          await Future.delayed(const Duration(milliseconds: 500));
          _navigateToPermissions();
          return; // success – exit the loop
        } else {
          _onFaceIdFallback(
            res['error'] ??
                'Aucun compte associé · Complétez le formulaire ci-dessous',
          );
        }
      } else {
        _onFaceIdFallback(
          _isRegisterMode
              ? 'Visage non reconnu · Remplissez le formulaire d\'inscription'
              : 'Visage non reconnu · Connectez-vous avec Nom, Prénom et Mot de passe',
        );
      }
    } on PlatformException {
      _onFaceIdFallback(
          'Face ID non disponible · Utilisez le formulaire ci-dessous');
    } catch (_) {
      _onFaceIdFallback('Visage non détecté · Utilisez le formulaire ci-dessous');
    }

    // check elapsed time – retry if we still have time left
    final int elapsed = DateTime.now().difference(start).inSeconds;
    if (elapsed >= maxWaitSeconds) {
      // timeout reached – stop retrying
      return;
    }
    // small back‑off before next attempt
    await Future.delayed(const Duration(seconds: 2));
  }
}


  void _onFaceIdFallback(String reason) {
    if (!mounted) return;
    _scanController.stop();
    setState(() {
      _isScanning = false;
      _faceIdFailed = true;
      _statusMessage = reason;
    });
    _fallbackSlide.forward();
  }

  void _navigateToPermissions() {
    _scanController.stop();
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, '/permissions');
  }

  Future<void> _submitAuth() async {
    final nom = _nomCtrl.text.trim();
    final prenom = _prenomCtrl.text.trim();
    final password = _passwordCtrl.text.trim();
    final confirmPassword = _confirmPasswordCtrl.text.trim();
    final matricule = _matriculeCtrl.text.trim();

    if (nom.isEmpty || prenom.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Veuillez saisir votre nom, prénom et mot de passe.');
      return;
    }

    if (_isRegisterMode) {
      if (matricule.isEmpty) {
        setState(() => _errorMessage = 'Veuillez saisir la matricule du bateau.');
        return;
      }
      if (password != confirmPassword) {
        setState(() => _errorMessage = 'Les deux mots de passe ne correspondent pas.');
        return;
      }
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final Map<String, dynamic> res;
      if (_isRegisterMode) {
        res = await ApiService.register(
          nom: nom,
          prenom: prenom,
          password: password,
          matriculeBateau: matricule,
          zoneDepart: _selectedZoneDepart,
          enableFaceId: true,
        );
      } else {
        res = await ApiService.login(
          nom: nom,
          prenom: prenom,
          password: password,
        );
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (res['success'] == true) {
        _navigateToPermissions();
      } else {
        setState(() => _errorMessage = res['error'] ?? 'Erreur de connexion au serveur');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage =
            'Backend inaccessible. Vérifiez que python main.py tourne sur le port 8000.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const BubbleBackground(child: SizedBox.expand()),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 110,
            child: AnimatedBuilder(
              animation: _waveController,
              builder: (ctx, _) => CustomPaint(
                painter: WavePainter(
                  animValue: _waveController.value,
                  color: AppTheme.primary.withValues(alpha: 0.06),
                  amplitude: 14,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const StatusBarWidget(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        _buildLogo(),
                        const SizedBox(height: 16),
                        _buildModeBar(),
                        const SizedBox(height: 18),
                        _buildFaceIdArea(),
                        const SizedBox(height: 18),
                        if (_faceIdFailed) _buildAuthForm(),
                        const SizedBox(height: 36),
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

  Widget _buildLogo() {
    return Column(
      children: [
        Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.15),
                blurRadius: 20,
                spreadRadius: 3,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Image.asset('assets/images/logo_7outnet.png', fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '7outnet',
          style: GoogleFonts.inter(
            color: AppTheme.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          _isRegisterMode ? 'Inscription Pêcheur' : 'Connexion Pêcheur',
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildModeBar() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _modeTab('Inscription', _isRegisterMode, () => _switchMode(true)),
          ),
          Expanded(
            child: _modeTab('J\'ai déjà un compte', !_isRegisterMode, () => _switchMode(false)),
          ),
        ],
      ),
    );
  }

  Widget _modeTab(String title, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? AppTheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Text(
            title,
            style: GoogleFonts.inter(
              color: active ? Colors.white : AppTheme.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFaceIdArea() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                if (_isScanning)
                  Container(
                    width: 144 + (_pulseAnimation.value * 18),
                    height: 144 + (_pulseAnimation.value * 18),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.16 * _pulseAnimation.value),
                        width: 2,
                      ),
                    ),
                  ),
                GestureDetector(
                  onTap: _isScanning ? null : _attemptFaceId,
                  child: Container(
                    width: 124,
                    height: 124,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      color: AppTheme.surfaceLight,
                      border: Border.all(
                        color: _isScanning
                            ? AppTheme.primary.withValues(alpha: _pulseAnimation.value)
                            : _faceIdFailed
                                ? AppTheme.pinkAccent.withValues(alpha: 0.4)
                                : AppTheme.cardBorder,
                        width: _isScanning ? 2.5 : 1.5,
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (_isScanning && kIsWeb)
                          Positioned.fill(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: const FaceCameraPreview(),
                            ),
                          ),
                        ..._buildCorners(
                          _isScanning
                              ? AppTheme.primary
                              : _faceIdFailed
                                  ? AppTheme.pinkAccent
                                  : AppTheme.primaryLight,
                          26,
                          3,
                          10,
                        ),
                        Center(
                          child: Icon(
                            _faceIdFailed
                                ? Icons.face_retouching_off
                                : Icons.face_retouching_natural_rounded,
                            size: 54,
                            color: _isScanning
                                ? AppTheme.primary.withValues(alpha: _pulseAnimation.value)
                                : _faceIdFailed
                                    ? AppTheme.pinkAccent.withValues(alpha: 0.7)
                                    : AppTheme.primaryLight,
                          ),
                        ),
                        if (_isScanning)
                          AnimatedBuilder(
                            animation: _scanAnimation,
                            builder: (ctx, _) => Positioned(
                              top: _scanAnimation.value * 112,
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
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              _statusMessage ?? 'Scan Face ID...',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: _isScanning ? AppTheme.primary : AppTheme.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_faceIdFailed) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: _attemptFaceId,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.face_rounded, color: AppTheme.primary, size: 17),
                      const SizedBox(width: 6),
                      Text(
                        'Réessayer Face ID',
                        style: GoogleFonts.inter(
                          color: AppTheme.primary,
                          fontSize: 12,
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

  Widget _buildAuthForm() {
    return SlideTransition(
      position: _slideAnim,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: AppTheme.glassCard,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isRegisterMode ? 'Formulaire d\'inscription' : 'Connexion par identifiants',
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),

            if (_errorMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppTheme.pinkAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.pinkAccent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  _errorMessage!,
                  style: GoogleFonts.inter(
                    color: AppTheme.pinkAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _fieldLabel('Nom'),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _nomCtrl,
                        style: GoogleFonts.inter(color: AppTheme.textPrimary, fontSize: 14),
                        decoration: AppTheme.inputDecoration('Trabelsi'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _fieldLabel('Prénom'),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _prenomCtrl,
                        style: GoogleFonts.inter(color: AppTheme.textPrimary, fontSize: 14),
                        decoration: AppTheme.inputDecoration('Mohamed'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_isRegisterMode) ...[
              _fieldLabel('Matricule du bateau'),
              const SizedBox(height: 6),
              TextField(
                controller: _matriculeCtrl,
                style: GoogleFonts.inter(color: AppTheme.textPrimary, fontSize: 14),
                decoration: AppTheme.inputDecoration('SF-8924'),
              ),
              const SizedBox(height: 12),

              _fieldLabel('Zone de départ (Port)'),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _selectedZoneDepart,
                decoration: AppTheme.inputDecoration('Choisir le port de départ'),
                items: ApiService.tunisianZones.keys.map((zone) {
                  return DropdownMenuItem(value: zone, child: Text(zone));
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedZoneDepart = val);
                },
              ),
              const SizedBox(height: 12),
            ],

            _fieldLabel('Mot de passe'),
            const SizedBox(height: 6),
            TextField(
              controller: _passwordCtrl,
              obscureText: _obscurePass,
              style: GoogleFonts.inter(color: AppTheme.textPrimary, fontSize: 14),
              decoration: AppTheme.inputDecoration('••••••••••••').copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _obscurePass = !_obscurePass),
                ),
              ),
            ),

            if (_isRegisterMode) ...[
              const SizedBox(height: 12),
              _fieldLabel('Confirmer le mot de passe'),
              const SizedBox(height: 6),
              TextField(
                controller: _confirmPasswordCtrl,
                obscureText: _obscureConfirm,
                style: GoogleFonts.inter(color: AppTheme.textPrimary, fontSize: 14),
                decoration: AppTheme.inputDecoration('••••••••••••').copyWith(
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirm ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                      color: AppTheme.textMuted,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),
            _isLoading
                ? const Center(child: CircularProgressIndicator())
                : PrimaryButton(
                    text: _isRegisterMode ? 'S\'inscrire & Continuer' : 'Se connecter & Continuer',
                    icon: _isRegisterMode ? Icons.person_add_rounded : Icons.login_rounded,
                    onPressed: _submitAuth,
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

  List<Widget> _buildCorners(Color color, double size, double thickness, double radius) {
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
      path.quadraticBezierTo(size.width, size.height, size.width - radius, size.height);
      path.lineTo(0, size.height);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
