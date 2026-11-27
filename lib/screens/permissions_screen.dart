import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/shared_widgets.dart';

// ══════════════════════════════════════════════════════════
// PERMISSIONS SCREEN – localisation uniquement
// ══════════════════════════════════════════════════════════
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late AnimationController _fadeController;
  late Animation<double> _pulseAnim;

  bool? _locationGranted;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BubbleBackground(
        child: SafeArea(
          child: Column(
            children: [
              const StatusBarWidget(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: FadeTransition(
                    opacity: _fadeController,
                    child: Column(
                      children: [
                        const SizedBox(height: 30),
                        _buildSatelliteIcon(),
                        const SizedBox(height: 16),
                        const BadgeChip(
                          text: 'AUTORISATION REQUISE',
                          color: AppTheme.teal,
                        ),
                        const SizedBox(height: 20),
                        _buildTitle(),
                        const SizedBox(height: 28),
                        _buildLocationCard(),
                        const SizedBox(height: 32),
                        _buildContinueButton(),
                        const SizedBox(height: 30),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSatelliteIcon() {
    return AnimatedBuilder(
      animation: _pulseAnim,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 100 + (_pulseAnim.value * 30),
              height: 100 + (_pulseAnim.value * 30),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.primary
                      .withValues(alpha: 0.1 * _pulseAnim.value),
                  width: 1.5,
                ),
              ),
            ),
            Container(
              width: 85 + (_pulseAnim.value * 15),
              height: 85 + (_pulseAnim.value * 15),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.primary
                      .withValues(alpha: 0.2 * _pulseAnim.value),
                  width: 1.5,
                ),
              ),
            ),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.surfaceLight,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.15),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: const Center(
                child: Text('🛰️', style: TextStyle(fontSize: 32)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTitle() {
    return Column(
      children: [
        Text(
          'Autoriser la localisation',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: AppTheme.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'SmartFish a besoin de votre position GPS pour guider votre bateau vers les meilleures zones de pêche.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildLocationCard() {
    return GlassCard(
      glowColor: const Color(0xFFFF5252),
      borderColor: const Color(0xFFFF5252).withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF5252).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.location_on_rounded,
                    color: Color(0xFFFF5252), size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Localisation GPS',
                      style: GoogleFonts.inter(
                        color: AppTheme.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Navigation en mer & SOS',
                      style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Trace la route directe vers les bancs de poissons et permet le SOS en cas de panne.',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _choiceButton(
                  label: 'Ne pas autoriser',
                  selected: _locationGranted == false,
                  selectedColor: AppTheme.pinkAccent,
                  onTap: () =>
                      setState(() => _locationGranted = false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _choiceButton(
                  label: 'Autoriser',
                  selected: _locationGranted == true,
                  selectedColor: AppTheme.greenAccent,
                  onTap: () =>
                      setState(() => _locationGranted = true),
                ),
              ),
            ],
          ),
          if (_locationGranted != null) ...[
            const SizedBox(height: 10),
            Text(
              _locationGranted!
                  ? '✓ Localisation autorisée'
                  : '✗ Localisation refusée – certaines fonctions seront limitées.',
              style: GoogleFonts.inter(
                color: _locationGranted!
                    ? AppTheme.greenAccent
                    : AppTheme.pinkAccent,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _choiceButton({
    required String label,
    required bool selected,
    required Color selectedColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 44,
        decoration: BoxDecoration(
          color: selected
              ? selectedColor.withValues(alpha: 0.1)
              : AppTheme.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? selectedColor
                : AppTheme.cardBorder,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: GoogleFonts.inter(
              color: selected ? selectedColor : AppTheme.textSecondary,
              fontSize: 13,
              fontWeight:
                  selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContinueButton() {
    return PrimaryButton(
      text: _locationGranted == null
          ? 'Choisissez une option ci-dessus'
          : 'Continuer → Ouvrir la Carte Marine',
      onPressed: _locationGranted == null
          ? () {}
          : () {
              Navigator.pushReplacementNamed(context, '/dashboard');
            },
    );
  }
}
