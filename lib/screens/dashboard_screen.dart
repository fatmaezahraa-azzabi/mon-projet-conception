import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/shared_widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  int _currentNavIndex = 0;
  late AnimationController _fadeController;
  late AnimationController _glowController;
  late Animation<double> _glowAnim;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();

    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _glowAnim = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _glowController.dispose();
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
                child: FadeTransition(
                  opacity: _fadeController,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        _buildBoatCard(),
                        const SizedBox(height: 12),
                        _buildZoneAlert(),
                        const SizedBox(height: 20),
                        _buildTelemetryTitle(),
                        const SizedBox(height: 12),
                        _buildTelemetryGrid(),
                        const SizedBox(height: 12),
                        _buildPartnerCard(),
                        const SizedBox(height: 90),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // ── Boat Info Card ──
  Widget _buildBoatCard() {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          // Boat icon
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.cyan.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Text('🚢', style: TextStyle(fontSize: 24)),
            ),
          ),
          const SizedBox(width: 12),
          // Boat info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'El Baraka (SF-8924)',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppTheme.greenAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Cap 138° · Vitesse : 7.2 nœuds',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          // Right side
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const BadgeChip(text: 'ESP32 Actif', color: AppTheme.cyan),
              const SizedBox(height: 4),
              Text(
                'Batterie 96% · 12V',
                style: GoogleFonts.inter(
                  color: AppTheme.textMuted,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Zone Alert Card ──
  Widget _buildZoneAlert() {
    return AnimatedBuilder(
      animation: _glowAnim,
      builder: (context, child) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.cardBg.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppTheme.teal.withValues(alpha: 0.25 + _glowAnim.value * 0.15),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.teal.withValues(alpha: 0.08 * _glowAnim.value),
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '🐟 Zone Favorable Détectée',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.cyan.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.cyan.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      '94% IA',
                      style: GoogleFonts.inter(
                        color: AppTheme.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              RichText(
                text: TextSpan(
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                  children: [
                    const TextSpan(text: 'Banc de '),
                    TextSpan(
                      text: 'Sardines & Poissons Bleus',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const TextSpan(text: ' à '),
                    TextSpan(
                      text: '2.6 milles nautiques',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const TextSpan(
                      text: '. Gradient thermique et profondeur propices.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    '⛽ Économie : -32% gasoil',
                    style: GoogleFonts.inter(
                      color: AppTheme.greenAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () {
                      setState(() => _currentNavIndex = 1);
                      Navigator.pushReplacementNamed(context, '/map');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        gradient: AppTheme.cyanGradient,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.cyan.withValues(alpha: 0.3),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Text(
                        'Voir sur la Carte →',
                        style: GoogleFonts.inter(
                          color: Colors.black,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Telemetry Title ──
  Widget _buildTelemetryTitle() {
    return Text(
      'TÉLÉMÉTRIE DES 4 CAPTEURS RETENUS',
      style: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
  }

  // ── Telemetry Grid ──
  Widget _buildTelemetryGrid() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _telemetryCard(
                label: 'Température Mer',
                icon: '🌡️',
                value: '18.4',
                unit: '°C',
                valueColor: AppTheme.cyan,
                status: 'Thermocline active',
                statusColor: AppTheme.greenAccent,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _telemetryCard(
                label: 'Profondeur Sondeur',
                icon: '🔊',
                value: '26',
                unit: 'mètres',
                valueColor: Colors.white,
                status: 'Fosse pélagique',
                statusColor: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _telemetryCard(
                label: 'Carburant Épargné',
                icon: '⛽',
                value: '-16.5',
                unit: 'Litres',
                valueColor: AppTheme.cyan,
                status: 'Route directe GPS',
                statusColor: AppTheme.greenAccent,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _telemetryCard(
                label: 'Caméra / Face ID',
                icon: '📹',
                value: 'Actif',
                unit: '',
                valueColor: Colors.white,
                status: 'Prêt sans contact',
                statusColor: AppTheme.cyan,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _telemetryCard({
    required String label,
    required String icon,
    required String value,
    required String unit,
    required Color valueColor,
    required String status,
    required Color statusColor,
  }) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(icon, style: const TextStyle(fontSize: 18)),
            ],
          ),
          const SizedBox(height: 10),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: GoogleFonts.inter(
                    color: valueColor,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            status,
            style: GoogleFonts.inter(
              color: statusColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── Partner Fishermen Card ──
  Widget _buildPartnerCard() {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                '🚢 Pêcheurs Partenaires',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                'Canal VHF 16',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppTheme.cardBorder.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Text(
                  'Bateau "Nedjma" (Cap. Hédi)',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Text(
                  '1.1 NM',
                  style: GoogleFonts.inter(
                    color: AppTheme.cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  ' · ',
                  style: GoogleFonts.inter(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '📢 Prises signalées',
                  style: GoogleFonts.inter(
                    color: AppTheme.cyan,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Bottom Navigation ──
  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF081426),
        border: Border(
          top: BorderSide(
            color: AppTheme.cardBorder.withValues(alpha: 0.3),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _navItem(
                icon: Icons.home_rounded,
                label: 'Dashboard',
                index: 0,
              ),
              _navItem(
                icon: Icons.map_rounded,
                label: 'Carte Mer',
                index: 1,
              ),
              _navItem(
                icon: Icons.person_rounded,
                label: 'Face ID / Profil',
                index: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required int index,
  }) {
    final isActive = _currentNavIndex == index;
    return GestureDetector(
      onTap: () {
        setState(() => _currentNavIndex = index);
        if (index == 1) {
          Navigator.pushReplacementNamed(context, '/map');
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: isActive ? AppTheme.cyan : AppTheme.textMuted,
            size: 24,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.inter(
              color: isActive ? AppTheme.cyan : AppTheme.textMuted,
              fontSize: 10.5,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
