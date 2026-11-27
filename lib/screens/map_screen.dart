import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:math';
import '../theme/app_theme.dart';


class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  int _currentNavIndex = 1;
  late AnimationController _glowController;
  late AnimationController _waveController;
  late Animation<double> _glowAnim;

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _glowAnim = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _glowController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              _buildTopBar(),
              Expanded(child: _buildSeaMap()),
              _buildBottomInfo(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // ── Top Bar ──
  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: AppTheme.greenAccent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppTheme.greenAccent.withValues(alpha: 0.4),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'Sfax → Kerkennah Sud',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.surfaceLight,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppTheme.cardBorder),
            ),
            child: Text(
              '26m fond',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => Navigator.pushReplacementNamed(context, '/dashboard'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.cyan.withValues(alpha: 0.4)),
              ),
              child: Text(
                'Dashboard →',
                style: GoogleFonts.inter(
                  color: AppTheme.cyan,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Sea Map ──
  Widget _buildSeaMap() {
    return Stack(
      children: [
        // Grid background
        CustomPaint(
          painter: GridPainter(),
          size: Size.infinite,
        ),

        // Isobath lines
        AnimatedBuilder(
          animation: _waveController,
          builder: (context, _) {
            return CustomPaint(
              painter: IsobathPainter(animValue: _waveController.value),
              size: Size.infinite,
            );
          },
        ),

        // Isobath labels
        Positioned(
          top: 60,
          left: 12,
          child: _isoLabel('Isobathe -10m (Plateau côtier)'),
        ),
        Positioned(
          top: 200,
          left: 12,
          child: _isoLabel('Isobathe -25m (Tombant pélagique)'),
        ),
        Positioned(
          bottom: 130,
          left: 12,
          child: _isoLabel('Isobathe -45m (Fosse)'),
        ),

        // Navigation path (dashed line)
        CustomPaint(
          painter: NavigationPathPainter(),
          size: Size.infinite,
        ),

        // Boat marker
        Positioned(
          top: 30,
          right: 60,
          child: _buildBoatMarker(),
        ),

        // Fish zone (glowing circle)
        Positioned(
          top: 150,
          left: 0,
          right: 0,
          child: Center(child: _buildFishZone()),
        ),
      ],
    );
  }

  Widget _isoLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.inter(
        color: AppTheme.cyan.withValues(alpha: 0.4),
        fontSize: 11,
        fontWeight: FontWeight.w400,
        fontStyle: FontStyle.italic,
      ),
    );
  }

  Widget _buildBoatMarker() {
    return Column(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: const Color(0xFF4488FF),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4488FF).withValues(alpha: 0.4),
                blurRadius: 8,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Bateau Nedjma',
          style: GoogleFonts.inter(
            color: Colors.white.withValues(alpha: 0.7),
            fontSize: 10,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildFishZone() {
    return AnimatedBuilder(
      animation: _glowAnim,
      builder: (context, child) {
        return SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer glow
              Container(
                width: 180 + _glowAnim.value * 20,
                height: 180 + _glowAnim.value * 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppTheme.cyan.withValues(alpha: 0.08 * _glowAnim.value),
                      AppTheme.cyan.withValues(alpha: 0.02),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              // Inner glow circle
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppTheme.cyan.withValues(alpha: 0.15 * _glowAnim.value),
                      AppTheme.cyan.withValues(alpha: 0.05),
                      Colors.transparent,
                    ],
                  ),
                  border: Border.all(
                    color: AppTheme.cyan.withValues(alpha: 0.25 * _glowAnim.value),
                    width: 1.5,
                  ),
                ),
              ),
              // Tags
              Positioned(
                top: 40,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF6B00).withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '🌡️ Eau: 18.4°C',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 50,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.cyan.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '🐟 94% IA',
                    style: GoogleFonts.inter(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Bottom Info ──
  Widget _buildBottomInfo() {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardBg.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorder.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '🧭 Cap Éco-Navigation Actif',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                'Arrivée : 16 min',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statBox('Distance', '2.6 NM', Colors.white)),
              const SizedBox(width: 8),
              Expanded(child: _statBox('Gain Gasoil', '-32 %', AppTheme.greenAccent)),
              const SizedBox(width: 8),
              Expanded(child: _statBox('Profondeur', '26 mètres', AppTheme.cyan)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.cardBorder.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.inter(
              color: valueColor,
              fontSize: 15,
              fontWeight: FontWeight.w800,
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
          ),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _navItem(Icons.home_rounded, 'Dashboard', 0),
              _navItem(Icons.map_rounded, 'Carte Mer', 1),
              _navItem(Icons.person_rounded, 'Face ID / Profil', 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, int index) {
    final isActive = _currentNavIndex == index;
    return GestureDetector(
      onTap: () {
        setState(() => _currentNavIndex = index);
        if (index == 0) {
          Navigator.pushReplacementNamed(context, '/dashboard');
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

// ══════════════════════════════════════════════════════════
// GRID PAINTER (subtle map grid)
// ══════════════════════════════════════════════════════════
class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.cyan.withValues(alpha: 0.04)
      ..strokeWidth = 0.5;

    const spacing = 40.0;

    // Vertical lines
    for (double x = 0; x < size.width; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    // Horizontal lines
    for (double y = 0; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ══════════════════════════════════════════════════════════
// ISOBATH PAINTER (wavy depth lines)
// ══════════════════════════════════════════════════════════
class IsobathPainter extends CustomPainter {
  final double animValue;

  IsobathPainter({required this.animValue});

  @override
  void paint(Canvas canvas, Size size) {
    _drawIsobath(canvas, size, size.height * 0.18, 0.25, '10m');
    _drawIsobath(canvas, size, size.height * 0.48, 0.2, '25m');
    _drawIsobath(canvas, size, size.height * 0.75, 0.15, '45m');
  }

  void _drawIsobath(
    Canvas canvas,
    Size size,
    double baseY,
    double opacity,
    String label,
  ) {
    final paint = Paint()
      ..color = AppTheme.cyan.withValues(alpha: opacity)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(0, baseY);

    for (double x = 0; x <= size.width; x += 2) {
      final y = baseY +
          sin((x / size.width * 2 * pi) + (animValue * 2 * pi)) * 8 +
          sin((x / size.width * 4 * pi) + (animValue * 3 * pi)) * 3;
      path.lineTo(x, y);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant IsobathPainter oldDelegate) =>
      oldDelegate.animValue != animValue;
}

// ══════════════════════════════════════════════════════════
// NAVIGATION PATH PAINTER (dashed line)
// ══════════════════════════════════════════════════════════
class NavigationPathPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.cyan.withValues(alpha: 0.6)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    // Draw dashed line from top-right to center
    final startX = size.width * 0.7;
    final startY = size.height * 0.08;
    final endX = size.width * 0.48;
    final endY = size.height * 0.65;

    const dashLength = 8.0;
    const dashGap = 6.0;
    final dx = endX - startX;
    final dy = endY - startY;
    final distance = sqrt(dx * dx + dy * dy);
    final unitX = dx / distance;
    final unitY = dy / distance;

    double drawn = 0;
    bool drawing = true;

    while (drawn < distance) {
      final segLength = drawing ? dashLength : dashGap;
      final nextDrawn = (drawn + segLength).clamp(0.0, distance);

      if (drawing) {
        canvas.drawLine(
          Offset(startX + unitX * drawn, startY + unitY * drawn),
          Offset(startX + unitX * nextDrawn, startY + unitY * nextDrawn),
          paint,
        );
      }
      drawn = nextDrawn;
      drawing = !drawing;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
