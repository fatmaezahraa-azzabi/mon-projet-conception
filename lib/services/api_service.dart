import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// ══════════════════════════════════════════════════════════
// SERVICE API — Connexion au backend FastAPI 7outnet (Supabase Auth)
//
// Routes backend disponibles :
//   POST   /auth/register              → inscription pêcheur + bateau
//   POST   /auth/login                 → connexion avec nom + prénom + mdp
//   POST   /auth/refresh               → renouveler le token (Face ID)
//   GET    /api/me                     → profil pêcheur + bateaux
//   GET    /api/bateaux                → liste des bateaux du pêcheur
//   GET    /api/zones?limit=N          → historique zones (GPS + capteurs)
//   POST   /api/zones                  → créer une zone manuellement
//   GET    /api/sensors/heartbeat      → état du nœud LoRaWAN (online/offline)
//   GET    /api/sensors/values         → dernières mesures (temp, prof, GPS)
//   POST   /api/fish-detect            → détecter poissons (YOLO) + optionnel enr. zone
//   GET    /api/detections/count       → total poissons comptés
//   POST   /api/lorawan/uplink         → webhook LoRaWAN (TTN/ChirpStack)
//   GET    /health                     → santé du serveur
// ══════════════════════════════════════════════════════════

class ApiService {
  // ---------------------------------------------------------------------------
  // URL de base : sur émulateur Android → 10.0.2.2, sur web → localhost
  // Modifiez cette adresse si votre backend tourne sur une autre machine.
  // ---------------------------------------------------------------------------
  static String get _baseUrl {
    if (kIsWeb) return 'http://localhost:8000';
    // Émulateur Android
    return 'http://10.0.2.2:8000';
    // ⚠️ Si vous testez sur un vrai appareil, remplacez par l'IP locale du PC :
    // return 'http://192.168.1.X:8000';
  }

  static final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // ── Données de session ──
  static String? _accessToken;
  static String? _refreshToken;
  static String? _idPecheur;
  static String? _idBateau;
  static String? _nomComplet;
  static String? _matricule;
  static String? _zoneDepart;

  static String? get token        => _accessToken;
  static String? get idPecheur    => _idPecheur;
  static String? get idBateau     => _idBateau;
  static String? get nomComplet   => _nomComplet;
  static String? get matricule    => _matricule;
  static String? get zoneDepart   => _zoneDepart;
  static bool    get isLoggedIn   => _accessToken != null && _accessToken!.isNotEmpty;

  // Ports de départ tunisiens (non stockés dans le backend)
  static const Map<String, List<double>> tunisianZones = {
    'Sfax':     [34.7352, 10.7600],
    'Kerkennah':[34.7067, 11.2100],
    'Mahdia':   [35.5047, 11.0622],
    'Gabès':    [33.8815, 10.0982],
    'Zarzis':   [33.5040, 11.1122],
    'Kelibia':  [36.8476, 11.0939],
    'Bizerte':  [37.2744,  9.8739],
    'Sousse':   [35.8256, 10.6369],
  };

  // ---------------------------------------------------------------------------
  // Chargement du token depuis le stockage sécurisé (lancé au démarrage)
  // ---------------------------------------------------------------------------
  static Future<void> loadToken() async {
    _accessToken  = await _storage.read(key: 'access_token');
    _refreshToken = await _storage.read(key: 'refresh_token');
    _idPecheur    = await _storage.read(key: 'id_pecheur');
    _idBateau     = await _storage.read(key: 'id_bateau');
    _nomComplet   = await _storage.read(key: 'nom_complet');
    _matricule    = await _storage.read(key: 'matricule');
    _zoneDepart   = await _storage.read(key: 'zone_depart');
  }

  // ---------------------------------------------------------------------------
  // Sauvegarde de la réponse auth (register / login / refresh)
  // La réponse backend contient : access_token, refresh_token, nom_complet,
  // pecheur: {id_pecheur, nom, prenom}, bateau: {id_bateau, matricule, ...}
  // ---------------------------------------------------------------------------
  static Future<void> _saveSession(
    Map<String, dynamic> data, {
    String? zoneDepart,
  }) async {
    _accessToken  = data['access_token']  as String?;
    _refreshToken = data['refresh_token'] as String?;
    _nomComplet   = data['nom_complet']   as String?;

    final pecheur = data['pecheur'] as Map<String, dynamic>?;
    _idPecheur = pecheur?['id_pecheur'] as String?;

    final bateau = data['bateau'] as Map<String, dynamic>?;
    _idBateau  = bateau?['id_bateau']  as String?;
    _matricule = bateau?['matricule']  as String?;

    _zoneDepart = zoneDepart ?? 'Sfax';

    await _storage.write(key: 'access_token',  value: _accessToken  ?? '');
    await _storage.write(key: 'refresh_token', value: _refreshToken ?? '');
    await _storage.write(key: 'id_pecheur',    value: _idPecheur    ?? '');
    await _storage.write(key: 'id_bateau',     value: _idBateau     ?? '');
    await _storage.write(key: 'nom_complet',   value: _nomComplet   ?? '');
    await _storage.write(key: 'matricule',     value: _matricule    ?? '');
    await _storage.write(key: 'zone_depart',   value: _zoneDepart);
  }

  // ---------------------------------------------------------------------------
  // Headers communs (JSON + Bearer token si disponible)
  // ---------------------------------------------------------------------------
  static Map<String, String> get _jsonHeaders => {
    'Content-Type': 'application/json',
    if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
  };

  static Map<String, String> get _authHeaders => {
    if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
  };

  // ---------------------------------------------------------------------------
  // 1. INSCRIPTION  POST /auth/register
  //    Envoie : nom, prenom, password, matricule_bateau, zone_depart, enable_face_id
  //    Reçoit : AuthOut { access_token, refresh_token, nom_complet, pecheur, bateau }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>> register({
    required String nom,
    required String prenom,
    required String password,
    required String matriculeBateau,
    String zoneDepart = 'Sfax',
    bool enableFaceId = true,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'nom': nom.trim(),
              'prenom': prenom.trim(),
              'password': password,
              'matricule_bateau': matriculeBateau.trim(),
              'zone_depart': zoneDepart,
              'enable_face_id': enableFaceId,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 || response.statusCode == 201) {
        await _saveSession(data, zoneDepart: zoneDepart);
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': data['detail'] ?? 'Erreur d\'inscription'};
    } on SocketException {
      return {'success': false, 'error': 'Backend inaccessible. Vérifiez que le serveur tourne.'};
    } on TimeoutException {
      return {'success': false, 'error': 'Le serveur ne répond pas (timeout).'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 2. CONNEXION  POST /auth/login
  //    Envoie : nom, prenom, password  (JSON)
  //    Reçoit : AuthOut { access_token, refresh_token, nom_complet, pecheur, bateau }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>> login({
    required String nom,
    required String prenom,
    required String password,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'nom': nom.trim(),
              'prenom': prenom.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200) {
        await _saveSession(data);
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': data['detail'] ?? 'Identifiants incorrects'};
    } on SocketException {
      return {'success': false, 'error': 'Backend inaccessible. Vérifiez que le serveur tourne.'};
    } on TimeoutException {
      return {'success': false, 'error': 'Le serveur ne répond pas (timeout).'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 3. FACE ID → utilise le refresh_token stocké  POST /auth/refresh
  //    Le Face ID est géré localement par Flutter (local_auth).
  //    Après succès biométrique, on rejoue le refresh_token pour obtenir
  //    un nouvel access_token sans saisir le mot de passe.
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>> loginFaceId() async {
    final savedRefresh = await _storage.read(key: 'refresh_token');
    if (savedRefresh == null || savedRefresh.isEmpty) {
      return {
        'success': false,
        'error': 'Aucun compte enregistré. Connectez-vous d\'abord avec vos identifiants.',
      };
    }

    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': savedRefresh}),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200) {
        await _saveSession(data);
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': data['detail'] ?? 'Session expirée'};
    } on SocketException {
      return {'success': false, 'error': 'Backend inaccessible.'};
    } on TimeoutException {
      return {'success': false, 'error': 'Le serveur ne répond pas (timeout).'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 4. PROFIL  GET /api/me
  //    Reçoit : { pecheur: {...}, bateaux: [...] }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> getMe() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/me'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 5. HEARTBEAT  GET /api/sensors/heartbeat  (nécessite Bearer token)
  //    Reçoit :
  //      { online, last_seen, gps, temperature, depth, camera, timestamp }
  //
  //    Dans le dashboard, on lit :
  //      hb['online']       → bool
  //      hb['temperature']  → bool (capteur temp OK ?)
  //      hb['depth']        → bool (capteur prof OK ?)
  //      hb['last_seen']    → ISO string
  //
  //    Les valeurs numériques viennent de GET /api/sensors/values.
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> getHeartbeat() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/sensors/heartbeat'), headers: _authHeaders)
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 6. VALEURS CAPTEURS  GET /api/sensors/values  (nécessite Bearer token)
  //    Reçoit : { temperature, depth, latitude, longitude, timestamp }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> getSensorValues() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/sensors/values'), headers: _authHeaders)
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 7. ZONES (historique GPS + capteurs)  GET /api/zones?limit=N
  //    Reçoit : liste de ZoneOut
  // ---------------------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> getZonesOrThrow({
    int limit = 100,
  }) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/zones?limit=$limit'),
          headers: _authHeaders,
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list.cast<Map<String, dynamic>>();
    }
    throw Exception('Erreur serveur (${response.statusCode})');
  }

  static Future<List<Map<String, dynamic>>> getZones({int limit = 50}) async {
    try {
      return await getZonesOrThrow(limit: limit);
    } catch (_) {}
    return [];
  }

  // ---------------------------------------------------------------------------
  // 8. DÉTECTION POISSONS  POST /api/fish-detect  (multipart, nécessite Bearer)
  //    Envoie : image (file) + optionnel latitude, longitude, temperature, profondeur
  //    Reçoit : { nombre_poissons, top_detection, all_detections, zone_saved, zone }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> detectFish(
    List<int> imageBytes, {
    String filename = 'capture.jpg',
    double? latitude,
    double? longitude,
    double? temperature,
    double? profondeur,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/fish-detect');
      final req = http.MultipartRequest('POST', uri)
        ..headers.addAll(_authHeaders)
        ..files.add(http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: filename,
        ));

      // Ajouter les mesures si toutes fournies (le backend les vérifie ensemble)
      if (latitude != null && longitude != null && temperature != null && profondeur != null) {
        req.fields['latitude']   = latitude.toString();
        req.fields['longitude']  = longitude.toString();
        req.fields['temperature']= temperature.toString();
        req.fields['profondeur'] = profondeur.toString();
      }

      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 9. TOTAL DÉTECTIONS  GET /api/detections/count  (nécessite Bearer)
  //    Reçoit : { total_detections, total_zones }
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> getDetectionCount() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/detections/count'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 10. BATEAUX  GET /api/bateaux  (nécessite Bearer)
  // ---------------------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> getBateaux() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/bateaux'), headers: _authHeaders)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list.cast<Map<String, dynamic>>();
      }
    } catch (_) {}
    return [];
  }

  // ---------------------------------------------------------------------------
  // compat. : getMarineLive → utilise getSensorValues (même données)
  // Gardé pour ne pas casser le dashboard_screen existant.
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>?> getMarineLive() => getSensorValues();

  // ---------------------------------------------------------------------------
  // getSavedFaceIdUser → retourne le nom complet stocké localement
  // ---------------------------------------------------------------------------
  static Future<String?> getSavedFaceIdUser() async {
    return _nomComplet ?? await _storage.read(key: 'nom_complet');
  }

  // ---------------------------------------------------------------------------
  // DÉCONNEXION
  // ---------------------------------------------------------------------------
  static Future<void> logout() async {
    _accessToken  = null;
    _refreshToken = null;
    _idPecheur    = null;
    _idBateau     = null;
    _nomComplet   = null;
    _matricule    = null;
    _zoneDepart   = null;
    await _storage.deleteAll();
  }
}
