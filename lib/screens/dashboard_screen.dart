import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/shared_widgets.dart';

// ══════════════════════════════════════════════════════════
// DASHBOARD SCREEN – Capteurs ESP32 + Caméra YOLO11 + Position sélectionnée
// ══════════════════════════════════════════════════════════
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  int _currentNavIndex = 0;
  late AnimationController _fadeController;
  Timer? _pollTimer;

  // Données Capteurs
  double _temperature = 18.4;
  double _profondeur = 26.0;
  bool _tempSensorOk = false;
  bool _depthSensorOk = false;

  // Données Caméra & Zone sélectionnée depuis la carte
  Map<String, dynamic>? _selectedZone;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();

    _refreshData();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refreshData());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      _selectedZone = args;
    }
  }

  Future<void> _refreshData() async {
    // Heartbeat : { online, temperature (bool), depth (bool), last_seen, timestamp }
    final hb = await ApiService.getHeartbeat();
    // Valeurs capteurs : { temperature (double), depth (double), latitude, longitude, timestamp }
    final values = await ApiService.getSensorValues();
    if (mounted) {
      setState(() {
        if (hb != null) {
          _tempSensorOk  = hb['temperature']  == true;
          _depthSensorOk = hb['depth']        == true;
        }
        if (values != null) {
          _temperature = (values['temperature'] as num?)?.toDouble() ?? _temperature;
          _profondeur  = (values['depth']       as num?)?.toDouble() ?? _profondeur;
        }
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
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
                        if (_selectedZone != null) ...[
                          _buildSelectedZoneCard(_selectedZone!),
                          const SizedBox(height: 12),
                        ],
                        _buildCameraYoloCard(),
                        const SizedBox(height: 18),
                        _buildTelemetryTitle(),
                        const SizedBox(height: 10),
                        _buildTelemetryGrid(),
                        const SizedBox(height: 14),
                        _buildMapReturnCard(),
                        const SizedBox(height: 80),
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

  Widget _buildBoatCard() {
    final captainName = ApiService.nomComplet ?? 'Capitaine';
    final matricule = ApiService.matricule ?? 'SF-8924';
    final depart = ApiService.zoneDepart ?? 'Sfax';

    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.cyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(child: Text('🚢', style: TextStyle(fontSize: 24))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$captainName · $matricule',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Départ : $depart',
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
    );
  }

  Widget _buildSelectedZoneCard(Map<String, dynamic> z) {
    final bool fav = z['favorable'] == true;
    final Color c = fav ? AppTheme.greenAccent : AppTheme.pinkAccent;

    return GlassCard(
      borderColor: c.withValues(alpha: 0.5),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.place_rounded, color: c, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Position sélectionnée : ${z['name']}',
                  style: GoogleFonts.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              BadgeChip(text: fav ? 'FAVORABLE' : 'DÉFAVORABLE', color: c),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'GPS : ${(z['lat'] as num).toStringAsFixed(4)}, ${(z['lng'] as num).toStringAsFixed(4)} · '
            'Temp. zone : ${z['temp']} °C · Prof. : ${z['prof']} m',
            style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraYoloCard() {
    final int poissons = (_selectedZone?['poissons'] as num?)?.toInt() ?? 12;

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '📹 Caméra Sous-Marine',
            style: GoogleFonts.inter(
              color: AppTheme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: _camStat('Poissons détectés', '$poissons', AppTheme.greenAccent),
          ),
        ],
      ),
    );
  }

  Widget _camStat(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 11)),
          const SizedBox(height: 4),
          Text(
            val,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(color: color, fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryTitle() {
    return Text(
      'DONNÉES CAPTEURS EN DIRECT',
      style: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
      ),
    );
  }

  Widget _buildTelemetryGrid() {
    return Row(
      children: [
        Expanded(
          child: _telemetryCard(
            label: 'Température DS18B20',
            icon: '🌡️',
            value: _temperature.toStringAsFixed(1),
            unit: '°C',
            valueColor: AppTheme.primary,
            status: _tempSensorOk ? 'Capteur FONCTIONNEL' : 'En attente capteur',
            statusColor: _tempSensorOk ? AppTheme.greenAccent : AppTheme.orangeAccent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _telemetryCard(
            label: 'Profondeur HX710B',
            icon: '🔊',
            value: _profondeur.toStringAsFixed(1),
            unit: 'm',
            valueColor: AppTheme.textPrimary,
            status: _depthSensorOk ? 'Capteur FONCTIONNEL' : 'En attente capteur',
            statusColor: _depthSensorOk ? AppTheme.greenAccent : AppTheme.orangeAccent,
          ),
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
          const SizedBox(height: 8),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: GoogleFonts.inter(
                    color: valueColor,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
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

  Widget _buildMapReturnCard() {
    return PrimaryButton(
      text: 'Retour à la Carte & Itinéraire',
      icon: Icons.map_rounded,
      onPressed: () => Navigator.pushReplacementNamed(context, '/map'),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.cardBorder.withValues(alpha: 0.5))),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _navItem(icon: Icons.home_rounded, label: 'Dashboard', index: 0),
              _navItem(icon: Icons.map_rounded, label: 'Carte Mer', index: 1),
              _navItem(icon: Icons.logout_rounded, label: 'Déconnexion', index: 2),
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
      onTap: () async {
        setState(() => _currentNavIndex = index);
        if (index == 1) {
          Navigator.pushReplacementNamed(context, '/map');
        } else if (index == 2) {
          await ApiService.logout();
          if (mounted) Navigator.pushReplacementNamed(context, '/auth');
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: isActive ? AppTheme.primary : AppTheme.textMuted, size: 24),
          const SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.inter(
              color: isActive ? AppTheme.primary : AppTheme.textMuted,
              fontSize: 10.5,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
