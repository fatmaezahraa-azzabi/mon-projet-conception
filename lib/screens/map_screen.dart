import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/shared_widgets.dart';

// ══════════════════════════════════════════════════════════
// CARTE MARINE DE TUNISIE (style photo1)
// Fond bathymétrique Esri Ocean + balises OpenSeaMap (sans clé API),
// zones réelles (/api/zones), dernier point du bateau
// (/api/sensors/values + /api/sensors/heartbeat), position GPS du
// téléphone, itinéraire en ligne droite et ouverture du Dashboard.
//
// Règles d'affichage :
//  • aucune position inventée : la carte démarre en vue monde et se
//    centre sur la position GPS ou, à défaut, sur le bateau ;
//  • une position (0, 0) est un GPS sans fix : zone et bateau sont ignorés ;
//  • zone favorable = poisson vert (bleu quand sélectionnée), autre zone = ancre bleue.
// ══════════════════════════════════════════════════════════

const Color _kBlue = Color(0xFF1273B8);
const Color _kSoftBlue = Color(0xFFEAF6FD);
const Color _kBorder = Color(0xFFE8F4FC);

/// Au-delà de ce délai (minutes), une mesure n'est plus considérée « en direct ».
const int _kStaleMin = 30;

/// (0, 0) = module GPS sans fix : jamais une vraie position de pêche.
bool _validCoord(double? lat, double? lon) =>
    lat != null &&
    lon != null &&
    lat.abs() <= 90 &&
    lon.abs() <= 180 &&
    !(lat == 0 && lon == 0);

double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const earthKm = 6371.0;
  final p1 = lat1 * math.pi / 180;
  final p2 = lat2 * math.pi / 180;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dLon / 2), 2);
  return 2 * earthKm * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
}

/// Génère un nom maritime lisible (ex. « Au large de Sousse ») si la zone
/// est proche d'un port tunisien connu, sinon « Zone #id ».
String _resolveZoneName(int id, double lat, double lon) {
  String? nearestPort;
  double minKm = 85.0; // rayon max 85 km autour d'un port de référence
  for (final entry in ApiService.tunisianZones.entries) {
    final dKm = _haversineKm(lat, lon, entry.value[0], entry.value[1]);
    if (dKm < minKm) {
      minKm = dKm;
      nearestPort = entry.key;
    }
  }
  return nearestPort != null ? 'Au large de $nearestPort' : 'Zone #$id';
}

class _ZoneCarte {
  final int idZone;
  final String idBateau;
  final String nom;
  final double latitude;
  final double longitude;
  final double temperature;
  final double profondeur;
  final int nombrePoissons;
  final bool favorable;
  final DateTime? dateHeure;
  final int? fraicheurMin;

  const _ZoneCarte({
    required this.idZone,
    required this.idBateau,
    required this.nom,
    required this.latitude,
    required this.longitude,
    required this.temperature,
    required this.profondeur,
    required this.nombrePoissons,
    required this.favorable,
    this.dateHeure,
    this.fraicheurMin,
  });

  /// Format attendu par `DashboardScreen` (`ModalRoute.of(context)?.settings.arguments`).
  Map<String, dynamic> toDashboardArgs() => {
        'id_zone': idZone,
        'id_bateau': idBateau,
        'name': nom,
        'lat': latitude,
        'lng': longitude,
        'temp': temperature,
        'prof': profondeur,
        'poissons': nombrePoissons,
        'favorable': favorable,
        'date_heure': dateHeure?.toIso8601String() ?? '',
      };

  /// Retourne null si la zone n'a pas de position exploitable (rien n'est inventé).
  static _ZoneCarte? tryParse(Map<String, dynamic> z) {
    final lat = (z['latitude'] as num?)?.toDouble();
    final lon = (z['longitude'] as num?)?.toDouble();
    if (!_validCoord(lat, lon)) return null;

    final id = (z['id_zone'] as num?)?.toInt() ?? 0;
    final rawDate = z['date_heure'] as String?;
    final parsedDate = rawDate != null ? DateTime.tryParse(rawDate) : null;
    final fresh = parsedDate != null
        ? DateTime.now().toUtc().difference(parsedDate.toUtc()).inMinutes
        : null;

    return _ZoneCarte(
      idZone: id,
      idBateau: z['id_bateau'] as String? ?? '',
      nom: _resolveZoneName(id, lat!, lon!),
      latitude: lat,
      longitude: lon,
      temperature: (z['temperature'] as num?)?.toDouble() ?? 0.0,
      profondeur: (z['profondeur'] as num?)?.toDouble() ?? 0.0,
      nombrePoissons: (z['nombre_poissons'] as num?)?.toInt() ?? 0,
      favorable: z['favorable'] == true,
      dateHeure: parsedDate,
      fraicheurMin: fresh != null && fresh < 0 ? 0 : fresh,
    );
  }
}

class _RouteInfo {
  final double distanceNm;
  final double bearingDeg;
  final double dureeMin;
  final double carburantEstimeL;
  final List<LatLng> waypoints;
  final String avertissement;

  const _RouteInfo({
    required this.distanceNm,
    required this.bearingDeg,
    required this.dureeMin,
    required this.carburantEstimeL,
    required this.waypoints,
    required this.avertissement,
  });
}

enum _Basemap { ocean, coastal }

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const double _defaultZoom = 9.5;
  final MapController _map = MapController();

  List<_ZoneCarte> _zones = const [];
  _ZoneCarte? _selected;
  _RouteInfo? _route;
  late LatLng _origin;

  bool _loading = true;
  bool _offline = false;
  bool _locating = true;
  String? _locationError;
  Timer? _refreshTimer;
  bool _routeLoading = false;
  bool _showSeamark = true;
  bool _hasFix = false;
  bool _navigating = false;
  bool _followBoat = true;
  String? _error;

  // Bateau de l'utilisateur connecté : dernier point transmis par son nœud.
  LatLng? _boatPosition;
  String? _boatName;
  int? _boatFraicheurMin;
  bool _centeredOnBoat = false;

  _Basemap _basemap = _Basemap.ocean;
  StreamSubscription<Position>? _positionSub;
  double? _remainingNm;
  double? _bearingToTarget;
  double? _initialNm;

  @override
  void initState() {
    super.initState();
    // Aucune position inventée : démarre en vue monde puis se centre sur GPS / bateau.
    _origin = const LatLng(0, 0);
    _boatName = ApiService.matricule;

    _loadZones();
    _loadBoat();
    _initLocation();
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) {
        _loadZones();
        _loadBoat();
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _positionSub?.cancel();
    _map.dispose();
    super.dispose();
  }

  // ── Zones : GET /api/zones (lève une exception si offline / 401) ──
  Future<void> _loadZones() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawZones = await ApiService.getZonesOrThrow(limit: 100);
      if (!mounted) return;

      final parsed = rawZones
          .map(_ZoneCarte.tryParse)
          .whereType<_ZoneCarte>()
          .toList(growable: false);
      setState(() {
        _zones = parsed;
        _offline = false;
        if (_selected != null) {
          final match = parsed.where((z) => z.idZone == _selected!.idZone);
          _selected = match.isNotEmpty ? match.first : null;
          if (_selected == null) {
            _route = null;
            _navigating = false;
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _offline = true;
        _error =
            'Connexion indisponible. Impossible de charger les zones en direct.';
        _zones = const [];
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Bateau : dernier point reçu (/api/sensors/values + /api/sensors/heartbeat) ──
  Future<void> _loadBoat() async {
    Map<String, dynamic>? values;
    Map<String, dynamic>? hb;
    try {
      values = await ApiService.getSensorValues();
    } catch (_) {}
    try {
      hb = await ApiService.getHeartbeat();
    } catch (_) {}
    if (!mounted) return;

    final lat = (values?['latitude'] as num?)?.toDouble();
    final lon = (values?['longitude'] as num?)?.toDouble();
    final rawTs =
        (hb?['last_seen'] as String?) ?? (values?['timestamp'] as String?);
    final parsedTs = rawTs != null ? DateTime.tryParse(rawTs) : null;
    final fresh = parsedTs != null
        ? DateTime.now().toUtc().difference(parsedTs.toUtc()).inMinutes
        : null;

    setState(() {
      _boatName = ApiService.matricule ?? 'Mon bateau';
      _boatFraicheurMin = fresh != null && fresh < 0 ? 0 : fresh;
      _boatPosition = _validCoord(lat, lon) ? LatLng(lat!, lon!) : null;
    });
    if (!_centeredOnBoat && !_hasFix && _boatPosition != null) {
      _centeredOnBoat = true;
      _moveToBoat();
    }
  }

  void _moveToBoat([double zoom = 10.5]) {
    final position = _boatPosition;
    if (position == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _map.move(position, zoom);
      } catch (_) {}
    });
  }

  int get _favorables => _zones.where((zone) => zone.favorable).length;
  int get _autres => _zones.length - _favorables;

  // ── Position GPS du téléphone ──
  Future<void> _initLocation({bool askPermission = false}) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      if (!serviceEnabled) {
        setState(() {
          _locating = false;
          _locationError =
              'GPS désactivé. Activez la localisation pour vous situer.';
        });
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && askPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _locating = false;
          _locationError =
              'Localisation désactivée. Autorisez le GPS pour vous situer.';
        });
        return;
      }

      try {
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null && mounted) {
          setState(() {
            _origin = LatLng(lastKnown.latitude, lastKnown.longitude);
            _hasFix = true;
            _locating = false;
            _locationError = null;
          });
          _moveToOrigin(11.0);
        }
      } catch (_) {}

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted) return;
      setState(() {
        _origin = LatLng(position.latitude, position.longitude);
        _hasFix = true;
        _locating = false;
        _locationError = null;
      });
      _moveToOrigin(11.5);
    } catch (_) {
      if (!mounted || _hasFix) return;
      setState(() {
        _locating = false;
        _locationError =
            'Position GPS indisponible. Vérifiez votre signal et réessayez.';
      });
    }
  }

  Future<void> _retryLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    await _initLocation(askPermission: true);
  }

  void _moveToOrigin([double zoom = 11.5]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _map.move(_origin, zoom);
      } catch (_) {}
    });
  }

  Future<void> _recenter() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (!mounted) return;
      setState(() {
        _origin = LatLng(position.latitude, position.longitude);
        _hasFix = true;
        _locating = false;
        _locationError = null;
      });
      _map.move(_origin, 12);
    } catch (_) {
      if (!mounted) return;
      if (_boatPosition != null) {
        _map.move(_boatPosition!, 11.5);
      } else if (_zones.isNotEmpty) {
        _map.move(
          LatLng(_zones.first.latitude, _zones.first.longitude),
          10.0,
        );
      } else {
        _toast('Position indisponible. Vérifiez l’autorisation GPS.');
      }
    }
  }

  // ── Sélection et ouverture du Dashboard de la zone ──
  void _selectZone(_ZoneCarte zone) {
    setState(() {
      _selected = zone;
      _route = null;
      _remainingNm = null;
      _bearingToTarget = null;
    });
  }

  void _openZoneDashboard(_ZoneCarte item) {
    Navigator.pushNamed(
      context,
      '/dashboard',
      arguments: item.toDashboardArgs(),
    );
  }

  Future<void> _computeRoute() async {
    final target = _selected;
    if (target == null) return;

    setState(() => _routeLoading = true);

    if (!_hasFix) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 5),
          ),
        );
        if (mounted) {
          setState(() {
            _origin = LatLng(pos.latitude, pos.longitude);
            _hasFix = true;
          });
        }
      } catch (_) {
        if (_boatPosition != null && mounted) {
          setState(() {
            _origin = _boatPosition!;
            _hasFix = true;
          });
        }
      }
    }

    if (!mounted) return;
    if (!_hasFix) {
      setState(() => _routeLoading = false);
      _toast('Position GPS indisponible : activez la localisation.');
      return;
    }

    final route = _localRoute(target);
    setState(() {
      _route = route;
      _initialNm = route.distanceNm;
      _routeLoading = false;
    });
    _fitRoute(route);
  }

  void _fitRoute(_RouteInfo route) {
    if (route.waypoints.length < 2) return;
    try {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: route.waypoints,
          padding: const EdgeInsets.fromLTRB(50, 150, 70, 320),
        ),
      );
    } catch (_) {}
  }

  _RouteInfo _localRoute(_ZoneCarte zone) {
    final lat2 = zone.latitude;
    final lon2 = zone.longitude;
    final distance = _distanceNm(
      _origin.latitude,
      _origin.longitude,
      lat2,
      lon2,
    );
    final bearing = _bearing(_origin.latitude, _origin.longitude, lat2, lon2);
    final waypoints = List.generate(
      11,
      (index) => LatLng(
        _origin.latitude + (lat2 - _origin.latitude) * index / 10,
        _origin.longitude + (lon2 - _origin.longitude) * index / 10,
      ),
    );
    return _RouteInfo(
      distanceNm: double.parse(distance.toStringAsFixed(2)),
      bearingDeg: double.parse(bearing.toStringAsFixed(0)),
      dureeMin: double.parse((distance / 7.2 * 60).toStringAsFixed(0)),
      carburantEstimeL: double.parse((distance * 0.9).toStringAsFixed(1)),
      waypoints: waypoints,
      avertissement:
          'Cap direct à vol d’oiseau : ne tient pas compte des hauts-fonds, '
          'des épaves ni des chenaux balisés.',
    );
  }

  // ── Navigation réelle vers la zone sélectionnée ──
  Future<void> _startNavigation() async {
    final target = _selected;
    if (target == null) return;

    if (_route == null) {
      await _computeRoute();
      if (!mounted || _route == null) return;
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (!mounted) return;
      _origin = LatLng(pos.latitude, pos.longitude);
      _hasFix = true;
    } catch (_) {
      if (!_hasFix && _boatPosition == null) {
        _toast('Activez la localisation pour démarrer la navigation.');
        return;
      }
    }

    setState(() {
      _navigating = true;
      _followBoat = true;
      _initialNm ??= _distanceNm(
        _origin.latitude,
        _origin.longitude,
        target.latitude,
        target.longitude,
      );
      _updateNavMetrics();
    });
    try {
      _map.move(_origin, 12);
    } catch (_) {}

    await _positionSub?.cancel();
    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen(
      (position) {
        if (!mounted) return;
        setState(() {
          _origin = LatLng(position.latitude, position.longitude);
          _hasFix = true;
          _updateNavMetrics();
        });
        if (_followBoat) {
          try {
            _map.move(_origin, _map.camera.zoom < 11 ? 12 : _map.camera.zoom);
          } catch (_) {}
        }
        if ((_remainingNm ?? 99) < 0.12) {
          _toast('Vous êtes arrivé dans la zone.');
          _stopNavigation();
        }
      },
      onError: (_) {},
    );
  }

  void _stopNavigation() {
    _positionSub?.cancel();
    _positionSub = null;
    if (!mounted) return;
    setState(() {
      _navigating = false;
      _remainingNm = null;
      _bearingToTarget = null;
      _initialNm = null;
    });
  }

  void _updateNavMetrics() {
    final zone = _selected;
    if (zone == null) return;
    _remainingNm = _distanceNm(
      _origin.latitude,
      _origin.longitude,
      zone.latitude,
      zone.longitude,
    );
    _bearingToTarget = _bearing(
      _origin.latitude,
      _origin.longitude,
      zone.latitude,
      zone.longitude,
    );
  }

  double _distanceNm(double lat1, double lon1, double lat2, double lon2) {
    const radius = 3440.065;
    final p1 = lat1 * math.pi / 180;
    final p2 = lat2 * math.pi / 180;
    final dphi = (lat2 - lat1) * math.pi / 180;
    final dlambda = (lon2 - lon1) * math.pi / 180;
    final a = math.pow(math.sin(dphi / 2), 2) +
        math.cos(p1) * math.cos(p2) * math.pow(math.sin(dlambda / 2), 2);
    return 2 * radius * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
  }

  double _bearing(double lat1, double lon1, double lat2, double lon2) {
    final p1 = lat1 * math.pi / 180;
    final p2 = lat2 * math.pi / 180;
    final dl = (lon2 - lon1) * math.pi / 180;
    final x = math.sin(dl) * math.cos(p2);
    final y = math.cos(p1) * math.sin(p2) -
        math.sin(p1) * math.cos(p2) * math.cos(dl);
    return (math.atan2(x, y) * 180 / math.pi + 360) % 360;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String get _tileUrl {
    return switch (_basemap) {
      _Basemap.ocean =>
        'https://server.arcgisonline.com/ArcGIS/rest/services/'
            'Ocean/World_Ocean_Base/MapServer/tile/{z}/{y}/{x}',
      _Basemap.coastal =>
        'https://server.arcgisonline.com/ArcGIS/rest/services/'
            'World_Topo_Map/MapServer/tile/{z}/{y}/{x}',
    };
  }

  // ══════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _origin,
              initialZoom: _hasFix ? _defaultZoom : 2.2,
              minZoom: 2,
              maxZoom: 18,
              onTap: (_, __) {
                if (_navigating) return;
                setState(() {
                  _selected = null;
                  _route = null;
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: _tileUrl,
                userAgentPackageName: 'com.sevenoutnet.smartfish',
                maxNativeZoom: _basemap == _Basemap.ocean ? 13 : 19,
              ),
              if (_showSeamark)
                TileLayer(
                  urlTemplate:
                      'https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.sevenoutnet.smartfish',
                  maxNativeZoom: 18,
                ),
              CircleLayer(
                circles: _zones
                    .map(
                      (item) => CircleMarker(
                        point: LatLng(item.latitude, item.longitude),
                        radius: 650,
                        useRadiusInMeter: true,
                        color: _zoneColor(item).withValues(alpha: 0.06),
                        borderColor: _zoneColor(item).withValues(alpha: 0.22),
                        borderStrokeWidth: 1.2,
                      ),
                    )
                    .toList(growable: false),
              ),
              if (_route != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _route!.waypoints,
                      color: Colors.white.withValues(alpha: 0.9),
                      strokeWidth: 7,
                    ),
                    Polyline(
                      points: _route!.waypoints,
                      color: AppTheme.primary,
                      strokeWidth: 3.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_hasFix)
                    Marker(
                      point: _origin,
                      width: 54,
                      height: 54,
                      child: _userMarker(),
                    ),
                  if (_route != null && _selected != null)
                    Marker(
                      point: LatLng(_selected!.latitude, _selected!.longitude),
                      width: 64,
                      height: 76,
                      child: _destinationMarker(),
                    ),
                  ..._zones.map(
                    (item) => Marker(
                      point: LatLng(item.latitude, item.longitude),
                      width: 118,
                      height: 64,
                      child: _zoneMarker(item),
                    ),
                  ),
                  if (_boatPosition != null)
                    Marker(
                      point: _boatPosition!,
                      width: 140,
                      height: 72,
                      child: _boatMarker(),
                    ),
                ],
              ),
            ],
          ),
          SafeArea(
            child: Stack(
              children: [
                Positioned(top: 10, left: 12, right: 12, child: _topBar()),
                if (_navigating)
                  Positioned(
                    top: 82,
                    left: 12,
                    right: 68,
                    child: _navigationBanner(),
                  ),
                Positioned(
                  right: 12,
                  top: _navigating ? 150 : 88,
                  child: _mapControls(),
                ),
                if (_loading)
                  Positioned(
                    top: _navigating ? 158 : 96,
                    left: 0,
                    right: 0,
                    child: const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ),
                  ),
                if (_error != null || _locationError != null)
                  Positioned(
                    top: _navigating ? 150 : 88,
                    left: 12,
                    right: 66,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_locationError != null) ...[
                          _locationBanner(),
                          const SizedBox(height: 8),
                        ],
                        if (_error != null)
                          _errorBanner(message: _error!, onRetry: _loadZones),
                      ],
                    ),
                  ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: _bottomPanel(),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // ── Barre supérieure flottante (fidèle à photo1) ──
  Widget _topBar() {
    final statusText = _loading
        ? 'Chargement des zones…'
        : _offline
            ? 'Hors ligne · données indisponibles'
            : _autres == 0
                ? '$_favorables zone(s) favorable(s) en direct'
                : '$_favorables favorable(s) · $_autres autre(s)';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.1),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/images/logo_7outnet.png',
            width: 46,
            height: 34,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const LogoBadge(size: 32),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Carte marine · Tunisie',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _offline
                            ? AppTheme.orangeAccent
                            : AppTheme.greenAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _topIcon(
            Icons.layers_rounded,
            'Couches cartographiques',
            _openLayers,
          ),
          _topIcon(Icons.gps_fixed_rounded, 'Recentrer', _recenter),
        ],
      ),
    );
  }

  Widget _topIcon(IconData icon, String tooltip, VoidCallback onTap) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, color: AppTheme.primary, size: 21),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    );
  }

  Widget _locationBanner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.orangeAccent.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.location_off_rounded,
            color: AppTheme.orangeAccent,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _locationError!,
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
          TextButton(
            onPressed: _locating ? null : _retryLocation,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Réessayer',
              style: GoogleFonts.inter(
                color: AppTheme.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBanner({required String message, required VoidCallback onRetry}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.pinkAccent.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, color: AppTheme.pinkAccent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Réessayer',
              style: GoogleFonts.inter(
                color: AppTheme.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Contrôles de la carte ──
  Widget _mapControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.1),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _zoomButton(Icons.add_rounded, 1),
              Container(width: 22, height: 1, color: _kBorder),
              _zoomButton(Icons.remove_rounded, -1),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _circleButton(Icons.gps_fixed_rounded, 'Ma position', _recenter),
        const SizedBox(height: 10),
        _circleButton(Icons.layers_rounded, 'Couches', _openLayers),
      ],
    );
  }

  Widget _zoomButton(IconData icon, double delta) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        try {
          _map.move(
            _map.camera.center,
            (_map.camera.zoom + delta).clamp(2.0, 18.0).toDouble(),
          );
        } catch (_) {}
      },
      child: SizedBox(
        width: 42,
        height: 40,
        child: Icon(icon, color: AppTheme.primary, size: 21),
      ),
    );
  }

  Widget _circleButton(IconData icon, String tooltip, VoidCallback onTap) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.97),
            shape: BoxShape.circle,
            border: Border.all(color: _kBorder),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.12),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, color: AppTheme.primary, size: 21),
        ),
      ),
    );
  }

  // ── Marqueurs ──
  Color _zoneColor(_ZoneCarte item) =>
      item.favorable ? AppTheme.greenAccent : _kBlue;

  Widget _userMarker() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.primary.withValues(alpha: 0.16),
            border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
          ),
        ),
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: const Color(0xFF1E88E5),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E88E5).withValues(alpha: 0.45),
                blurRadius: 10,
                spreadRadius: 2,
              ),
            ],
          ),
          child: _navigating
              ? const Icon(
                  Icons.navigation_rounded,
                  color: Colors.white,
                  size: 13,
                )
              : null,
        ),
      ],
    );
  }

  Widget _boatMarker() {
    final stale = (_boatFraicheurMin ?? 0) > _kStaleMin;
    final color = stale ? AppTheme.orangeAccent : _kBlue;
    final name = _boatName == null || _boatName!.trim().isEmpty
        ? 'Mon bateau'
        : _boatName!.trim();
    return SizedBox(
      width: 140,
      height: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 0,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 136),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.97),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: 0.3)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Text(
                stale ? 'Dernière position' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  color: AppTheme.textPrimary,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.5),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _destinationMarker() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppTheme.primary,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.4),
                blurRadius: 14,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Icon(
            Icons.flag_rounded,
            color: Colors.white,
            size: 19,
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            'Arrivée',
            style: GoogleFonts.inter(
              color: AppTheme.textPrimary,
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _zoneMarker(_ZoneCarte item) {
    final selected = _selected?.idZone == item.idZone;
    final color = selected ? AppTheme.primary : _zoneColor(item);

    return GestureDetector(
      onTap: () => _selectZone(item),
      onDoubleTap: () => _openZoneDashboard(item),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: selected ? 36 : 30,
            height: selected ? 36 : 30,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: selected ? 3 : 2),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.4),
                  blurRadius: selected ? 14 : 8,
                  spreadRadius: selected ? 3 : 1,
                ),
              ],
            ),
            child: Center(
              child: item.favorable
                  ? _FishGlyph(size: selected ? 20 : 17, eyeColor: color)
                  : Icon(
                      Icons.anchor_rounded,
                      color: Colors.white,
                      size: selected ? 19 : 16,
                    ),
            ),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(6),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Text(
              item.nom,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: AppTheme.textPrimary,
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Bandeau de navigation ──
  Widget _navigationBanner() {
    final name = _selected?.nom ?? '';
    final initial = _initialNm ?? 0;
    final remaining = _remainingNm ?? initial;
    final progress = initial <= 0
        ? 0.0
        : ((initial - remaining) / initial).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.navigation_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Navigation · $name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${remaining.toStringAsFixed(1)} mn restants · '
                      'cap ${_bearingToTarget?.round() ?? '—'}° · ligne droite',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _followBoat ? 'Ne plus suivre' : 'Suivre le bateau',
                onPressed: () => setState(() => _followBoat = !_followBoat),
                icon: Icon(
                  _followBoat
                      ? Icons.gps_fixed_rounded
                      : Icons.gps_not_fixed_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                visualDensity: VisualDensity.compact,
              ),
              TextButton(
                onPressed: _stopNavigation,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Arrêter',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.22),
              valueColor: const AlwaysStoppedAnimation(Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // ── Panneau inférieur ──
  Widget _bottomPanel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: _selected == null ? _hintContent() : _selectedContent(),
    );
  }

  Widget _hintContent() {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppTheme.surfaceLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.touch_app_rounded,
            color: AppTheme.primary,
            size: 21,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _loading
                    ? 'Chargement des zones…'
                    : (_zones.isEmpty
                        ? 'Aucune zone disponible'
                        : 'Touchez une zone pour voir ses données'),
                style: GoogleFonts.inter(
                  color: AppTheme.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                _loading
                    ? 'Les zones enregistrées et les mesures récentes sont en cours de chargement.'
                    : _zones.isEmpty
                        ? 'Aucune zone enregistrée par votre bateau pour le moment.'
                        : (_hasFix
                            ? 'Zones de pêche enregistrées et zones favorables · Touchez une icône pour voir ses mesures.'
                            : 'Activez la localisation pour afficher votre position et la distance.'),
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _selectedContent() {
    final item = _selected!;
    final isStale = (item.fraicheurMin ?? 0) > _kStaleMin;
    final title = item.favorable
        ? '${isStale ? 'Zone non actualisée' : 'Zone favorable'} · ${item.nom}'
        : 'Zone de pêche · ${item.nom}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openZoneDashboard(item),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isStale ? AppTheme.orangeAccent : _zoneColor(item),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: item.favorable
                            ? const _FishGlyph(size: 21, eyeColor: Colors.white)
                            : const Icon(
                                Icons.anchor_rounded,
                                size: 21,
                                color: Colors.white,
                              ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: AppTheme.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _distanceLabel(item),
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
              ),
            ),
            Tooltip(
              message: 'Ouvrir le Dashboard',
              child: GestureDetector(
                onTap: () => _openZoneDashboard(item),
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ),
            GestureDetector(
              onTap: () => setState(() {
                _selected = null;
                _route = null;
                _navigating = false;
              }),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppTheme.textMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_route != null) _routeLine() else _conditionsLine(item),
        if (isStale) ...[
          const SizedBox(height: 6),
          Text(
            'Données trop anciennes (${item.fraicheurMin} min) : cette zone n’est pas affichée comme en direct.',
            style: GoogleFonts.inter(
              color: AppTheme.orangeAccent,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (_route != null) ...[
          const SizedBox(height: 6),
          Text(
            _route!.avertissement,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              color: AppTheme.orangeAccent,
              fontSize: 10.5,
              height: 1.3,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _softButton(
                _route == null ? 'Voir la direction' : 'Recalculer',
                Icons.alt_route_rounded,
                _routeLoading ? null : _computeRoute,
                loading: _routeLoading,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: _navButton()),
          ],
        ),
      ],
    );
  }

  String _distanceLabel(_ZoneCarte item) {
    final fresh = item.fraicheurMin;
    final freshText = fresh == null
        ? 'Aucune mesure récente'
        : fresh <= 0
            ? 'Mise à jour: à l’instant'
            : 'Mise à jour: il y a $fresh min';
    if (!_hasFix) return 'Distance · GPS inactif · $freshText';
    final distance = _distanceNm(
      _origin.latitude,
      _origin.longitude,
      item.latitude,
      item.longitude,
    );
    final km = distance * 1.852;
    return 'Distance · ${km.toStringAsFixed(1)} km · $freshText';
  }

  Widget _conditionsLine(_ZoneCarte item) {
    final parts = <String>[
      'Température: ${item.temperature.toStringAsFixed(1)} °C',
      'Profondeur: ${item.profondeur.toStringAsFixed(1)} m',
      'Poissons détectés: ${item.nombrePoissons}',
    ];
    return Text(
      parts.join(' · '),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 11.5,
        height: 1.35,
      ),
    );
  }

  Widget _routeLine() {
    final route = _route!;
    final km = route.distanceNm * 1.852;
    return Row(
      children: [
        Expanded(
          child: Text(
            'Direction: ${route.bearingDeg.round()}° · ${km.toStringAsFixed(1)} km '
            '(${route.distanceNm.toStringAsFixed(1)} mn) · ~${route.dureeMin.round()} min · ligne droite',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 11,
              height: 1.3,
            ),
          ),
        ),
        GestureDetector(
          onTap: () => setState(() => _route = null),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              'Effacer',
              style: GoogleFonts.inter(
                color: AppTheme.primary,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _softButton(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    bool loading = false,
  }) {
    return Material(
      color: _kSoftBlue,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: 40,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.primary,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 15, color: _kBlue),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: _kBlue,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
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

  Widget _navButton() {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: Ink(
        decoration: BoxDecoration(
          gradient: AppTheme.primaryGradient,
          borderRadius: BorderRadius.circular(22),
        ),
        child: InkWell(
          onTap: _navigating ? _stopNavigation : _startNavigation,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 40,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _navigating ? Icons.stop_rounded : Icons.navigation_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _navigating ? 'Arrêter' : 'Naviguer vers cette zone',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Sélecteur de couches ──
  void _openLayers() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Couches cartographiques',
                      style: GoogleFonts.inter(
                        color: AppTheme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _layerTile(
                      sheetContext,
                      'Fond marin',
                      'Bathymétrie Esri Ocean',
                      _Basemap.ocean,
                      Icons.water_rounded,
                    ),
                    const SizedBox(height: 8),
                    _layerTile(
                      sheetContext,
                      'Carte côtière',
                      'Relief, routes et littoral',
                      _Basemap.coastal,
                      Icons.terrain_rounded,
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _showSeamark,
                      activeColor: AppTheme.primary,
                      onChanged: (value) {
                        setSheetState(() => _showSeamark = value);
                        setState(() => _showSeamark = value);
                      },
                      title: Text(
                        'Repères marins',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Afficher les repères de navigation',
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _layerTile(
    BuildContext sheetContext,
    String title,
    String subtitle,
    _Basemap value,
    IconData icon,
  ) {
    final selected = _basemap == value;
    return InkWell(
      onTap: () {
        setState(() => _basemap = value);
        Navigator.pop(sheetContext);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected ? AppTheme.surfaceLight : const Color(0xFFF7FBFE),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? AppTheme.primary.withValues(alpha: 0.35)
                : _kBorder,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected ? Colors.white : _kSoftBlue,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppTheme.primary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle_rounded,
                color: AppTheme.primary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }

  // ── Barre de navigation inférieure (alignée avec DashboardScreen) ──
  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: AppTheme.cardBorder.withValues(alpha: 0.5)),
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
              _navItem(Icons.logout_rounded, 'Déconnexion', 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, int index) {
    final isActive = index == 1;
    return GestureDetector(
      onTap: () async {
        if (index == 0) {
          Navigator.pushReplacementNamed(
            context,
            '/dashboard',
            arguments: _selected?.toDashboardArgs(),
          );
        } else if (index == 2) {
          await ApiService.logout();
          if (mounted) Navigator.pushReplacementNamed(context, '/auth');
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: isActive ? AppTheme.primary : AppTheme.textMuted,
            size: 24,
          ),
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

// ── Pictogramme poisson (zones favorables) ──
class _FishGlyph extends StatelessWidget {
  final double size;
  final Color color;
  final Color eyeColor;

  const _FishGlyph({
    required this.size,
    required this.eyeColor,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _FishPainter(color: color, eyeColor: eyeColor),
    );
  }
}

class _FishPainter extends CustomPainter {
  final Color color;
  final Color eyeColor;

  const _FishPainter({required this.color, required this.eyeColor});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final body = Path()
      ..moveTo(w * 0.04, h * 0.5)
      ..quadraticBezierTo(w * 0.30, h * 0.10, w * 0.66, h * 0.5)
      ..quadraticBezierTo(w * 0.30, h * 0.90, w * 0.04, h * 0.5)
      ..close();
    canvas.drawPath(body, fill);

    final tail = Path()
      ..moveTo(w * 0.60, h * 0.5)
      ..lineTo(w * 0.96, h * 0.22)
      ..lineTo(w * 0.96, h * 0.78)
      ..close();
    canvas.drawPath(tail, fill);

    canvas.drawCircle(
      Offset(w * 0.22, h * 0.45),
      w * 0.06,
      Paint()..color = eyeColor,
    );
  }

  @override
  bool shouldRepaint(covariant _FishPainter old) =>
      old.color != color || old.eyeColor != eyeColor;
}
