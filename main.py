"""
SmartFish / 7outnet – backend FastAPI aligné sur le schéma de la base Supabase.

Schéma :
    auth.users  1──1  pecheurs (id_pecheur, nom, prenom, created_at)
    pecheurs    1──N  bateaux  (id_bateau, matricule, id_pecheur, created_at)
    bateaux     1──N  zones    (id_zone, id_bateau, latitude, longitude, temperature,
                                profondeur, nombre_poissons, favorable, date_heure,
                                position_geographique)

Authentification
    Gérée par Supabase Auth (table auth.users). L'appli mobile n'a pas d'e-mail :
    on dérive un e-mail technique à partir de (nom, prénom). Aucun mail n'est envoyé.

Face ID
    Purement local (biométrie du téléphone, côté Flutter). Le modèle YOLO n'est PAS
    utilisé pour l'authentification. Après un Face ID réussi, l'appli rejoue le
    refresh_token stocké en sécurité sur le téléphone via POST /auth/refresh.

YOLO (best.pt)
    Sert uniquement à compter les poissons sur une image (POST /api/fish-detect).

LoRaWAN (télémétrie)
    Le nœud Heltec WiFi LoRa 32 V3 envoie GPS + température + profondeur (13 octets).
    Le serveur réseau (TTN / ChirpStack) appelle POST /api/lorawan/uplink.
    Le format du message est décrit au-dessus de decode_uplink().
    L'identifiant de l'appareil (device ID) = matricule du bateau. Chaque message valide
    devient une ligne de la table zones : aucune table ni colonne supplémentaire.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import io
import logging
import os
import struct
import unicodedata
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional

from dotenv import load_dotenv
from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from PIL import Image
from pydantic import BaseModel, Field, ValidationError
from supabase import Client, create_client

load_dotenv()
log = logging.getLogger("7outnet")

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
def _require_env(name: str) -> str:
    value = os.getenv(name)
    if not value:
        raise RuntimeError(f"Variable d'environnement manquante : {name} (voir .env.example)")
    return value


SUPABASE_URL = _require_env("SUPABASE_URL")
SUPABASE_SERVICE_KEY = _require_env("SUPABASE_SERVICE_KEY")  # clé service_role : serveur uniquement
SUPABASE_ANON_KEY = _require_env("SUPABASE_ANON_KEY")

BASE_DIR = Path(__file__).parent
MODEL_PATH = BASE_DIR / "best.pt"
CONF_THRESHOLD = float(os.getenv("CONF_THRESHOLD", "0.25"))
# Seuil provisoire pour marquer une zone "favorable" : à adapter à votre logique métier.
FAVORABLE_MIN_FISH = int(os.getenv("FAVORABLE_MIN_FISH", "5"))
EMAIL_DOMAIN = "7outnet.app"
LORAWAN_WEBHOOK_SECRET = os.getenv("LORAWAN_WEBHOOK_SECRET")  # secret partagé avec TTN / ChirpStack
WIFI_DEVICE_SECRET = os.getenv("WIFI_DEVICE_SECRET")  # optionnel : secret partagé pour POST /api/data
DEFAULT_BOAT_MATRICULE = os.getenv("DEFAULT_BOAT_MATRICULE")  # optionnel : matricule par défaut pour ESP32 Wi-Fi
DEFAULT_LATITUDE = float(os.getenv("DEFAULT_LATITUDE", "34.700000"))
DEFAULT_LONGITUDE = float(os.getenv("DEFAULT_LONGITUDE", "10.850000"))
OFFLINE_AFTER_MIN = int(os.getenv("OFFLINE_AFTER_MIN", "30"))  # sans message depuis X min = hors ligne
ZONE_MAX_AGE_MIN = int(os.getenv("ZONE_MAX_AGE_MIN", "15"))  # une photo se rattache à une zone de moins de X min

# Client admin (service_role) : accès aux tables + gestion des comptes.
admin: Client = create_client(SUPABASE_URL, SUPABASE_SERVICE_KEY)
# Client dédié à la vérification des tokens.
verifier: Client = create_client(SUPABASE_URL, SUPABASE_ANON_KEY)


def anon_client() -> Client:
    """Client jetable pour sign_in / refresh (ils modifient la session du client)."""
    return create_client(SUPABASE_URL, SUPABASE_ANON_KEY)


# ---------------------------------------------------------------------------
# App & CORS
# ---------------------------------------------------------------------------
app = FastAPI(title="SmartFish Backend", version="2.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=[o.strip() for o in os.getenv("CORS_ORIGINS", "*").split(",")],
    allow_credentials=False,  # on utilise un header Bearer, pas de cookies
    allow_methods=["*"],
    allow_headers=["*"],
)

# ---------------------------------------------------------------------------
# Schémas Pydantic
# ---------------------------------------------------------------------------
class RegisterIn(BaseModel):
    nom: str = Field(min_length=1, max_length=50)
    prenom: str = Field(min_length=1, max_length=50)
    password: str = Field(min_length=6, max_length=72)
    matricule_bateau: str = Field(min_length=1, max_length=50)
    zone_depart: Optional[str] = None  # non stocké : aucune colonne dans le schéma actuel
    enable_face_id: bool = False       # indicatif : Face ID est géré côté appli


class LoginIn(BaseModel):
    nom: str = Field(min_length=1, max_length=50)
    prenom: str = Field(min_length=1, max_length=50)
    password: str = Field(min_length=1, max_length=72)


class RefreshIn(BaseModel):
    refresh_token: str


class PecheurOut(BaseModel):
    id_pecheur: str
    nom: str
    prenom: str
    created_at: Optional[datetime] = None


class BateauOut(BaseModel):
    id_bateau: str
    matricule: str
    id_pecheur: str
    created_at: Optional[datetime] = None


class AuthOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: Optional[int] = None
    nom_complet: str
    pecheur: PecheurOut
    bateau: Optional[BateauOut] = None


class MeOut(BaseModel):
    pecheur: PecheurOut
    bateaux: List[BateauOut]


class ZoneIn(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    temperature: float
    profondeur: float
    nombre_poissons: int = Field(default=0, ge=0)
    favorable: Optional[bool] = None  # calculé si absent


class WifiSensorIn(BaseModel):
    """Payload JSON envoyé directement par l'ESP32 en Wi-Fi sur POST /api/data."""
    matricule: Optional[str] = None
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    temperature: Optional[float] = None
    temp: Optional[float] = None
    profondeur: Optional[float] = None
    prof: Optional[float] = None
    nombre_poissons: int = Field(default=0, ge=0)
    t_ok: bool = True
    p_ok: bool = True
    seq: Optional[int] = None
    up: Optional[int] = None


class ZoneOut(BaseModel):
    id_zone: int
    id_bateau: str
    latitude: float
    longitude: float
    temperature: float
    profondeur: float
    nombre_poissons: int
    favorable: bool
    date_heure: datetime


# On ne sélectionne jamais position_geographique (geography = hex EWKB illisible).
ZONE_COLUMNS = (
    "id_zone,id_bateau,latitude,longitude,temperature,profondeur,"
    "nombre_poissons,favorable,date_heure"
)

# ---------------------------------------------------------------------------
# Helpers base de données
# ---------------------------------------------------------------------------
def _norm(text: str) -> str:
    return unicodedata.normalize("NFKC", text).strip().casefold()


def pecheur_email(nom: str, prenom: str) -> str:
    """E-mail technique déterministe (fonctionne aussi avec des noms en arabe)."""
    digest = hashlib.sha256(f"{_norm(nom)}|{_norm(prenom)}".encode("utf-8")).hexdigest()[:32]
    return f"{digest}@{EMAIL_DOMAIN}"


def get_pecheur(user_id: str) -> dict:
    res = admin.table("pecheurs").select("*").eq("id_pecheur", user_id).limit(1).execute()
    if not res.data:
        raise HTTPException(404, "Profil pêcheur introuvable")
    return res.data[0]


def get_boats(user_id: str) -> List[dict]:
    res = admin.table("bateaux").select("*").eq("id_pecheur", user_id).order("created_at").execute()
    return res.data or []


def boat_ids_of(user_id: str) -> List[str]:
    return [b["id_bateau"] for b in get_boats(user_id)]


def primary_boat_id(user_id: str) -> str:
    ids = boat_ids_of(user_id)
    if not ids:
        raise HTTPException(400, "Aucun bateau associé à ce pêcheur")
    return ids[0]


def insert_zone(boat_id: str, data: ZoneIn) -> dict:
    favorable = data.favorable if data.favorable is not None else data.nombre_poissons >= FAVORABLE_MIN_FISH
    row = {
        "id_bateau": boat_id,
        "latitude": data.latitude,
        "longitude": data.longitude,
        "temperature": data.temperature,
        "profondeur": data.profondeur,
        "nombre_poissons": data.nombre_poissons,
        "favorable": favorable,
        "date_heure": datetime.now(timezone.utc).isoformat(),
        "position_geographique": f"SRID=4326;POINT({data.longitude} {data.latitude})",
    }
    return admin.table("zones").insert(row).execute().data[0]


def latest_zone(user_id: str) -> Optional[dict]:
    ids = boat_ids_of(user_id)
    if not ids:
        return None
    rows = (
        admin.table("zones")
        .select(ZONE_COLUMNS)
        .in_("id_bateau", ids)
        .order("date_heure", desc=True)
        .limit(1)
        .execute()
        .data
    )
    return rows[0] if rows else None


def attach_count_to_latest_zone(boat_id: str, count: int) -> Optional[dict]:
    """Rattache le comptage de poissons à la dernière zone du bateau, si elle est récente."""
    rows = (
        admin.table("zones")
        .select(ZONE_COLUMNS)
        .eq("id_bateau", boat_id)
        .order("date_heure", desc=True)
        .limit(1)
        .execute()
        .data
    )
    if not rows:
        return None
    zone = ZoneOut(**rows[0])
    if datetime.now(timezone.utc) - zone.date_heure > timedelta(minutes=ZONE_MAX_AGE_MIN):
        return None
    updated = (
        admin.table("zones")
        .update({"nombre_poissons": count, "favorable": count >= FAVORABLE_MIN_FISH})
        .eq("id_zone", zone.id_zone)
        .execute()
        .data
    )
    return updated[0] if updated else None


# ---------------------------------------------------------------------------
# Authentification (Supabase Auth)
# ---------------------------------------------------------------------------
bearer = HTTPBearer(auto_error=False)
_UNAUTH = {"WWW-Authenticate": "Bearer"}


def current_user_id(creds: Optional[HTTPAuthorizationCredentials] = Depends(bearer)) -> str:
    if creds is None:
        raise HTTPException(401, "Token manquant", headers=_UNAUTH)
    try:
        res = verifier.auth.get_user(creds.credentials)
        user = res.user if res else None
    except Exception:
        user = None
    if user is None:
        raise HTTPException(401, "Token invalide ou expiré", headers=_UNAUTH)
    return str(user.id)


def _sign_in(email: str, password: str):
    res = anon_client().auth.sign_in_with_password({"email": email, "password": password})
    if res.session is None or res.user is None:
        raise ValueError("Pas de session")
    return res.session, str(res.user.id)


def build_auth_out(session, user_id: str) -> AuthOut:
    pecheur = get_pecheur(user_id)
    boats = get_boats(user_id)
    return AuthOut(
        access_token=session.access_token,
        refresh_token=session.refresh_token,
        expires_in=session.expires_in,
        nom_complet=f"{pecheur['prenom']} {pecheur['nom']}",
        pecheur=pecheur,
        bateau=boats[0] if boats else None,
    )


def _rollback_register(user_id: str) -> None:
    steps = (
        lambda: admin.table("bateaux").delete().eq("id_pecheur", user_id).execute(),
        lambda: admin.table("pecheurs").delete().eq("id_pecheur", user_id).execute(),
        lambda: admin.auth.admin.delete_user(user_id),
    )
    for step in steps:
        try:
            step()
        except Exception:
            log.exception("Échec d'une étape de rollback")


@app.post("/auth/register", response_model=AuthOut, status_code=201)
def register(body: RegisterIn):
    nom, prenom, matricule = body.nom.strip(), body.prenom.strip(), body.matricule_bateau.strip()
    if not nom or not prenom or not matricule:
        raise HTTPException(422, "Nom, prénom et matricule sont obligatoires")

    existing = admin.table("bateaux").select("id_bateau").eq("matricule", matricule).limit(1).execute()
    if existing.data:
        raise HTTPException(409, "Cette matricule de bateau est déjà enregistrée")

    email = pecheur_email(nom, prenom)
    try:
        created = admin.auth.admin.create_user(
            {"email": email, "password": body.password, "email_confirm": True}
        )
        user_id = str(created.user.id)
    except Exception:
        log.warning("create_user a échoué", exc_info=True)
        raise HTTPException(409, "Un compte existe déjà pour ce nom et ce prénom")

    try:
        admin.table("pecheurs").insert({"id_pecheur": user_id, "nom": nom, "prenom": prenom}).execute()
        admin.table("bateaux").insert({"matricule": matricule, "id_pecheur": user_id}).execute()
    except Exception:
        log.exception("Insertion pecheur/bateau impossible")
        _rollback_register(user_id)
        raise HTTPException(500, "Création du compte impossible")

    try:
        session, _ = _sign_in(email, body.password)
    except Exception:
        log.exception("Connexion après inscription impossible")
        raise HTTPException(500, "Compte créé, mais la connexion a échoué : reconnectez-vous")
    return build_auth_out(session, user_id)


@app.post("/auth/login", response_model=AuthOut)
def login(body: LoginIn):
    email = pecheur_email(body.nom, body.prenom)
    try:
        session, user_id = _sign_in(email, body.password)
    except Exception:
        raise HTTPException(401, "Nom, prénom ou mot de passe incorrect")
    return build_auth_out(session, user_id)


@app.post("/auth/refresh", response_model=AuthOut)
def refresh(body: RefreshIn):
    """Utilisé après un Face ID local réussi. Le refresh_token est à usage unique :
    l'appli doit enregistrer celui renvoyé ici pour la prochaine fois."""
    try:
        res = anon_client().auth.refresh_session(body.refresh_token)
        session = res.session
        user = res.user or (session.user if session else None)
    except Exception:
        session, user = None, None
    if session is None or user is None:
        raise HTTPException(401, "Session expirée : reconnectez-vous avec vos identifiants")
    return build_auth_out(session, str(user.id))


# ---------------------------------------------------------------------------
# Santé & capteurs
# ---------------------------------------------------------------------------
@app.get("/health")
def health():
    return {"status": "ok", "model_file": MODEL_PATH.name, "model_present": MODEL_PATH.is_file()}


# ---------------------------------------------------------------------------
# Télémétrie LoRaWAN : Heltec WiFi LoRa 32 V3 -> TTN / ChirpStack -> webhook
# ---------------------------------------------------------------------------
# Message applicatif, 13 octets, big-endian :
#   int32   latitude  x 1e6     (4 octets)
#   int32   longitude x 1e6     (4 octets)
#   int16   température x 100   (2 octets)  en °C
#   uint16  profondeur x 10     (2 octets)  en mètres
#   uint8   drapeaux            (1 octet)   bit0 GPS fixé, bit1 température OK, bit2 profondeur OK
UPLINK_FORMAT = ">iihHB"
UPLINK_SIZE = struct.calcsize(UPLINK_FORMAT)  # 13
FLAG_GPS, FLAG_TEMP, FLAG_DEPTH = 0x01, 0x02, 0x04

# Dernier message reçu par bateau (drapeaux + heure). Gardé en mémoire : sert au heartbeat,
# perdu au redémarrage du serveur (aucune table dédiée dans le schéma).
NODE_STATUS: Dict[str, Dict[str, Any]] = {}


def decode_uplink(raw: bytes) -> Dict[str, Any]:
    if len(raw) != UPLINK_SIZE:
        raise ValueError(f"{len(raw)} octets reçus, {UPLINK_SIZE} attendus")
    lat, lon, temp, depth, flags = struct.unpack(UPLINK_FORMAT, raw)
    return {
        "latitude": lat / 1e6 if flags & FLAG_GPS else None,
        "longitude": lon / 1e6 if flags & FLAG_GPS else None,
        "temperature": temp / 100 if flags & FLAG_TEMP else None,
        "profondeur": depth / 10 if flags & FLAG_DEPTH else None,
        "flags": flags,
    }


def extract_uplink(body: Dict[str, Any]) -> tuple[str, bytes]:
    """Accepte le webhook TTN v3 et l'intégration HTTP ChirpStack v4.
    Le device ID (TTN) ou deviceName (ChirpStack) doit être la matricule du bateau."""
    device_id = (body.get("end_device_ids") or {}).get("device_id") or (body.get("deviceInfo") or {}).get("deviceName")
    payload_b64 = (body.get("uplink_message") or {}).get("frm_payload") or body.get("data")
    if not device_id or not payload_b64:
        raise ValueError("device ID ou payload absent")
    return str(device_id).strip(), base64.b64decode(payload_b64)


def _like_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def find_boat_id(matricule: Optional[str] = None) -> str:
    """Retourne l'id_bateau correspondant à la matricule, ou le premier bateau enregistré."""
    target = (matricule or DEFAULT_BOAT_MATRICULE or "").strip()
    if target:
        rows = (
            admin.table("bateaux")
            .select("id_bateau")
            .ilike("matricule", _like_escape(target))
            .limit(1)
            .execute()
            .data
        )
        if not rows:
            raise HTTPException(404, f"Aucun bateau avec la matricule « {target} »")
        return rows[0]["id_bateau"]

    rows = admin.table("bateaux").select("id_bateau").order("created_at").limit(1).execute().data
    if not rows:
        raise HTTPException(404, "Aucun bateau enregistré dans la base")
    return rows[0]["id_bateau"]


@app.post("/api/data", status_code=201)
def wifi_sensor_data(body: WifiSensorIn, x_device_secret: Optional[str] = Header(None)):
    """Point d'entrée HTTP Wi-Fi direct pour l'ESP32 / Heltec V3.
    Accepte soit {temperature, profondeur, latitude, longitude}, soit {temp, prof, t_ok, p_ok}."""
    if WIFI_DEVICE_SECRET and (
        not x_device_secret
        or not hmac.compare_digest(x_device_secret.encode("utf-8"), WIFI_DEVICE_SECRET.encode("utf-8"))
    ):
        raise HTTPException(401, "Secret appareil invalide")

    temperature = body.temperature if body.temperature is not None else body.temp
    profondeur = body.profondeur if body.profondeur is not None else body.prof
    if temperature is None or profondeur is None:
        raise HTTPException(422, "temperature (ou temp) et profondeur (ou prof) sont obligatoires")

    boat_id = find_boat_id(body.matricule)
    flags = FLAG_GPS | (FLAG_TEMP if body.t_ok else 0) | (FLAG_DEPTH if body.p_ok else 0)
    NODE_STATUS[boat_id] = {"received_at": datetime.now(timezone.utc), "flags": flags}

    if not body.t_ok or not body.p_ok:
        return JSONResponse(status_code=202, content={"stored": False, "t_ok": body.t_ok, "p_ok": body.p_ok})

    zone_in = ZoneIn(
        latitude=body.latitude if body.latitude is not None else DEFAULT_LATITUDE,
        longitude=body.longitude if body.longitude is not None else DEFAULT_LONGITUDE,
        temperature=temperature,
        profondeur=profondeur,
        nombre_poissons=body.nombre_poissons,
    )
    zone = insert_zone(boat_id, zone_in)
    return {"stored": True, "id_zone": zone["id_zone"]}


@app.post("/api/lorawan/uplink", status_code=201)
def lorawan_uplink(body: Dict[str, Any], x_webhook_secret: Optional[str] = Header(None)):
    """Webhook appelé par TTN / ChirpStack à chaque message du nœud. Pas de Bearer token :
    l'appel est authentifié par le header X-Webhook-Secret. Le bateau est retrouvé par sa
    matricule (= device ID, sans tenir compte des majuscules). Un message complet crée une
    ligne dans zones ; si le GPS ou un capteur est en défaut, rien n'est enregistré (202)."""
    if not LORAWAN_WEBHOOK_SECRET:
        raise HTTPException(503, "LORAWAN_WEBHOOK_SECRET n'est pas configuré")
    if not x_webhook_secret or not hmac.compare_digest(
        x_webhook_secret.encode("utf-8"), LORAWAN_WEBHOOK_SECRET.encode("utf-8")
    ):
        raise HTTPException(401, "Secret invalide")

    try:
        device_id, raw = extract_uplink(body)
        data = decode_uplink(raw)
    except Exception as exc:
        raise HTTPException(422, f"Message LoRaWAN illisible : {exc}")

    boat_id = find_boat_id(device_id)

    NODE_STATUS[boat_id] = {"received_at": datetime.now(timezone.utc), "flags": data["flags"]}

    missing = [k for k in ("latitude", "longitude", "temperature", "profondeur") if data[k] is None]
    if missing:  # les colonnes de zones sont NOT NULL
        return JSONResponse(status_code=202, content={"stored": False, "missing": missing})
    try:
        zone_in = ZoneIn(
            latitude=data["latitude"],
            longitude=data["longitude"],
            temperature=data["temperature"],
            profondeur=data["profondeur"],
            nombre_poissons=0,
        )
    except ValidationError as exc:
        raise HTTPException(422, f"Valeurs hors limites : {exc.errors()[0]['loc']}")
    zone = insert_zone(boat_id, zone_in)
    return {"stored": True, "id_zone": zone["id_zone"]}


@app.get("/api/sensors/values")
def sensor_values(user_id: str = Depends(current_user_id)):
    """Dernières mesures reçues du nœud = dernière zone enregistrée."""
    zone = latest_zone(user_id)
    if zone is None:
        return {"temperature": None, "depth": None, "latitude": None, "longitude": None, "timestamp": None}
    return {
        "temperature": zone["temperature"],
        "depth": zone["profondeur"],
        "latitude": zone["latitude"],
        "longitude": zone["longitude"],
        "timestamp": zone["date_heure"],
    }


@app.get("/api/sensors/heartbeat")
def heartbeat(user_id: str = Depends(current_user_id)):
    """État du nœud. En ligne = message reçu depuis moins de OFFLINE_AFTER_MIN minutes. Les
    drapeaux gps / temperature / depth viennent du dernier message (mémoire du serveur) :
    null si le serveur a redémarré depuis. La caméra ne passe pas par LoRaWAN : null."""
    now = datetime.now(timezone.utc)
    status = next((NODE_STATUS[i] for i in boat_ids_of(user_id) if i in NODE_STATUS), None)
    gps = temperature = depth = None
    if status is not None:
        last_seen = status["received_at"]
        flags = status["flags"]
        gps, temperature, depth = bool(flags & FLAG_GPS), bool(flags & FLAG_TEMP), bool(flags & FLAG_DEPTH)
    else:
        zone = latest_zone(user_id)
        last_seen = ZoneOut(**zone).date_heure if zone else None
    return {
        "online": last_seen is not None and now - last_seen <= timedelta(minutes=OFFLINE_AFTER_MIN),
        "last_seen": last_seen.isoformat() if last_seen else None,
        "gps": gps,
        "temperature": temperature,
        "depth": depth,
        "camera": None,
        "timestamp": int(now.timestamp()),
    }


# ---------------------------------------------------------------------------
# Données métier
# ---------------------------------------------------------------------------
@app.get("/api/me", response_model=MeOut)
def me(user_id: str = Depends(current_user_id)):
    return {"pecheur": get_pecheur(user_id), "bateaux": get_boats(user_id)}


@app.get("/api/bateaux", response_model=List[BateauOut])
def list_bateaux(user_id: str = Depends(current_user_id)):
    return get_boats(user_id)


@app.get("/api/zones", response_model=List[ZoneOut])
def list_zones(limit: int = Query(100, ge=1, le=1000), user_id: str = Depends(current_user_id)):
    ids = boat_ids_of(user_id)
    if not ids:
        return []
    res = (
        admin.table("zones")
        .select(ZONE_COLUMNS)
        .in_("id_bateau", ids)
        .order("date_heure", desc=True)
        .limit(limit)
        .execute()
    )
    return res.data


@app.post("/api/zones", response_model=ZoneOut, status_code=201)
def create_zone(body: ZoneIn, user_id: str = Depends(current_user_id)):
    return insert_zone(primary_boat_id(user_id), body)


@app.get("/api/detections/count")
def detection_count(user_id: str = Depends(current_user_id)):
    """Total de poissons comptés sur toutes les zones du pêcheur."""
    ids = boat_ids_of(user_id)
    total_fish, total_zones, start, page = 0, 0, 0, 1000
    while ids:
        rows = (
            admin.table("zones")
            .select("nombre_poissons")
            .in_("id_bateau", ids)
            .order("id_zone")
            .range(start, start + page - 1)
            .execute()
            .data
        )
        total_fish += sum(r["nombre_poissons"] or 0 for r in rows)
        total_zones += len(rows)
        if len(rows) < page:
            break
        start += page
    return {"total_detections": total_fish, "total_zones": total_zones}


# ---------------------------------------------------------------------------
# Détection de poissons (YOLO)
# ---------------------------------------------------------------------------
_yolo = None


def get_model():
    global _yolo
    if _yolo is None:
        if not MODEL_PATH.is_file():
            raise HTTPException(503, f"Modèle introuvable : {MODEL_PATH.name}")
        from ultralytics import YOLO

        _yolo = YOLO(str(MODEL_PATH))
    return _yolo


def run_inference(img_bytes: bytes) -> List[Dict[str, Any]]:
    try:
        img = Image.open(io.BytesIO(img_bytes)).convert("RGB")
    except Exception:
        raise HTTPException(400, "Image illisible")
    result = get_model()(img, conf=CONF_THRESHOLD, verbose=False)[0]
    detections: List[Dict[str, Any]] = []
    for box in result.boxes:
        cls_id = int(box.cls.item())
        detections.append(
            {
                "class_id": cls_id,
                "class_name": result.names[cls_id],
                "confidence": float(box.conf.item()),
                "bbox": [float(x) for x in box.xyxy[0].tolist()],
            }
        )
    detections.sort(key=lambda d: d["confidence"], reverse=True)
    return detections


@app.post("/api/fish-detect")
def fish_detect(
    file: UploadFile = File(...),
    latitude: Optional[float] = Form(None, ge=-90, le=90),
    longitude: Optional[float] = Form(None, ge=-180, le=180),
    temperature: Optional[float] = Form(None),
    profondeur: Optional[float] = Form(None),
    user_id: str = Depends(current_user_id),
):
    """Compte les poissons sur l'image. Si latitude, longitude, temperature et profondeur
    sont fournies, une nouvelle zone est enregistrée. Sinon, le comptage est rattaché à la
    dernière zone du bateau (créée par le nœud LoRaWAN) si elle date de moins de
    ZONE_MAX_AGE_MIN minutes ; une nouvelle image remplace le comptage précédent."""
    if not (file.content_type or "").startswith("image/"):
        raise HTTPException(415, "Seules les images sont acceptées")

    measures = (latitude, longitude, temperature, profondeur)
    save_zone = all(v is not None for v in measures)
    if not save_zone and any(v is not None for v in measures):
        raise HTTPException(422, "latitude, longitude, temperature et profondeur doivent être fournies ensemble")

    detections = run_inference(file.file.read())
    count = len(detections)

    response: Dict[str, Any] = {
        "message": "Poissons détectés" if count else "Aucun poisson détecté",
        "nombre_poissons": count,
        "top_detection": detections[0] if detections else None,
        "all_detections": detections,
        "zone_saved": False,
        "zone": None,
    }
    if save_zone:
        zone = insert_zone(
            primary_boat_id(user_id),
            ZoneIn(
                latitude=latitude,
                longitude=longitude,
                temperature=temperature,
                profondeur=profondeur,
                nombre_poissons=count,
            ),
        )
    else:
        zone = attach_count_to_latest_zone(primary_boat_id(user_id), count)
    if zone:
        response["zone_saved"] = True
        response["zone"] = ZoneOut(**zone)
    return response


# ---------------------------------------------------------------------------
if __name__ == "__main__":
    import uvicorn

    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)