# SmartFish Backend

FastAPI backend for the **SmartFish / 7outnet** Flutter app. It uses **Supabase** (Postgres + Auth) for data and accounts, and a **YOLO** model (`best.pt`) to count fish on images.

## Data model

```
auth.users  1──1  pecheurs (id_pecheur, nom, prenom, created_at)
pecheurs    1──N  bateaux  (id_bateau, matricule, id_pecheur, created_at)
bateaux     1──N  zones    (id_zone, id_bateau, latitude, longitude, temperature,
                            profondeur, nombre_poissons, favorable, date_heure,
                            position_geographique)
```

The LoRaWAN telemetry needs no extra table or column: every complete message becomes a row of `zones`.

## Prerequisites

- Python 3.10+
- A Supabase project with the tables above (`zones`, `bateaux`, `pecheurs`) and PostGIS enabled (for `position_geographique`)
- The YOLO model file **`best.pt`**, placed in this folder (`7outnet_Backend`)

## Quick start

```powershell
# 1. Go to the backend folder
cd "C:\Users\ranya\OneDrive\Desktop\7outnet\7outnet_Backend"

# 2. (Optional) create a virtual environment
python -m venv .venv
.\.venv\Scripts\Activate.ps1      # PowerShell  (cmd.exe: .\.venv\Scripts\activate)

# 3. Install dependencies
pip install -r requirements.txt

# 4. Configure Supabase keys
Copy-Item .env.example .env
#    then fill in SUPABASE_URL, SUPABASE_SERVICE_KEY and SUPABASE_ANON_KEY

# 5. Make sure best.pt is in this folder

# 6. Launch the server
python main.py
#    or: uvicorn main:app --host 0.0.0.0 --port 8000
```

The server is reachable at `http://127.0.0.1:8000` (interactive docs at `/docs`).

## Environment variables (`.env`)

| Variable | Required | Description |
|----------|----------|-------------|
| `SUPABASE_URL` | yes | Project URL, e.g. `https://xxxx.supabase.co` |
| `SUPABASE_SERVICE_KEY` | yes | `service_role` key. **Server only, never put it in the Flutter app.** |
| `SUPABASE_ANON_KEY` | yes | `anon` / publishable key |
| `LORAWAN_WEBHOOK_SECRET` | yes, for LoRaWAN | Secret shared with TTN / ChirpStack (header `X-Webhook-Secret`). Generate one with `python -c "import secrets; print(secrets.token_urlsafe(32))"` |
| `OFFLINE_AFTER_MIN` | no | Minutes without a message before the node is reported offline (default `30`) |
| `ZONE_MAX_AGE_MIN` | no | A fish-count from a photo is attached to the boat's latest zone only if it is newer than this (default `15`) |
| `CORS_ORIGINS` | no | Comma-separated origins (default `*`) |
| `CONF_THRESHOLD` | no | YOLO confidence threshold (default `0.25`) |
| `FAVORABLE_MIN_FISH` | no | Fish count from which a zone is `favorable` (default `5`) |

## Endpoints

"Auth" means the header `Authorization: Bearer <access_token>` is required.

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| `GET` | `/health` | no | Health check, tells whether `best.pt` is present. |
| `POST` | `/auth/register` | no | Creates the account (Supabase Auth), the `pecheurs` row and the `bateaux` row. Returns tokens. |
| `POST` | `/auth/login` | no | Logs in with `nom`, `prenom`, `password`. Returns tokens. |
| `POST` | `/auth/refresh` | no | Exchanges a `refresh_token` for new tokens (used after a successful local Face ID). |
| `GET` | `/api/me` | yes | Current fisherman and their boats. |
| `GET` | `/api/bateaux` | yes | Boats of the current fisherman. |
| `GET` | `/api/zones?limit=100` | yes | Zones recorded by the fisherman's boats, newest first. |
| `POST` | `/api/zones` | yes | Manually records a zone (lat, lon, temperature, depth, fish count). |
| `POST` | `/api/lorawan/uplink` | secret | Webhook called by TTN / ChirpStack. Decodes the 13-byte message, finds the boat by its matricule (= LoRaWAN device ID) and creates a row in `zones`. Authenticated by the `X-Webhook-Secret` header, not by Bearer. |
| `GET` | `/api/sensors/values` | yes | Latest temperature, depth and position (from the latest zone). |
| `GET` | `/api/sensors/heartbeat` | yes | Node status: `online`, `last_seen`, and `gps` / `temperature` / `depth` flags of the last message (`null` after a server restart). `camera` is `null` (the camera does not use LoRaWAN). |
| `POST` | `/api/fish-detect` | yes | Multipart image (`file`): counts fish with YOLO. With `latitude`, `longitude`, `temperature` and `profondeur` as form fields, a new zone is saved; without them, the count is attached to the boat's latest zone if it is recent. |
| `GET` | `/api/detections/count` | yes | Total fish counted (`total_detections`) and number of zones. |

### Register / login

```http
POST /auth/register
{
  "nom": "Trabelsi", "prenom": "Mohamed", "password": "secret123",
  "matricule_bateau": "SF-8924", "zone_depart": "Sfax", "enable_face_id": true
}
```

Response (register and login):

```json
{
  "access_token": "...", "refresh_token": "...", "token_type": "bearer",
  "expires_in": 3600, "nom_complet": "Mohamed Trabelsi",
  "pecheur": { "id_pecheur": "...", "nom": "Trabelsi", "prenom": "Mohamed" },
  "bateau": { "id_bateau": "...", "matricule": "SF-8924", "id_pecheur": "..." }
}
```

Errors are returned as `{"detail": "..."}`.

## LoRaWAN telemetry (Heltec WiFi LoRa 32 V3)

```
Heltec V3 (GPS + temperature + depth) -> LoRaWAN gateway -> TTN / ChirpStack -> POST /api/lorawan/uplink -> zones
```

1. In TTN (or ChirpStack), name the end device with the **boat's matricule**, in lowercase (matricule `SF-8924` -> device ID `sf-8924`; the match ignores case). Use only letters, digits and hyphens in the matricule typed in the app, because TTN refuses other characters.
2. Add a webhook to `https://<your-server>/api/lorawan/uplink` with the additional header `X-Webhook-Secret: <LORAWAN_WEBHOOK_SECRET>`. The server decodes the raw bytes itself, so no payload formatter is needed.
3. The node sends **13 bytes, big-endian** on every uplink:

| Bytes | Content |
|-------|---------|
| 0-3 | latitude, signed int32, degrees x 10^6 |
| 4-7 | longitude, signed int32, degrees x 10^6 |
| 8-9 | temperature, signed int16, °C x 100 |
| 10-11 | depth, unsigned int16, metres x 10 |
| 12 | flags: bit0 GPS fix, bit1 temperature OK, bit2 depth OK |

A complete message creates a row in `zones` (`nombre_poissons` = 0, `favorable` = false until a photo is counted). The columns of `zones` cannot be empty, so if the GPS has no fix or a sensor is faulty, nothing is stored and the webhook answers `202`. Each message adds a row, so send one every few minutes rather than every few seconds (TTN also limits airtime).

The ESP32-CAM images cannot go through LoRaWAN (a message carries at most a few hundred bytes): they use WiFi and `/api/fish-detect`, and the fish count is attached to the latest zone.

## Face ID

Face ID is **only an interface on the mobile app** (the phone's biometrics through `local_auth`). The YOLO model is **not** trained for faces and plays no role in authentication.

Flow in the app:
1. After `register` or `login`, store the `refresh_token` in secure storage (`flutter_secure_storage`).
2. On the next launch, if the local Face ID succeeds, call `POST /auth/refresh` with that token.
3. Save the new `refresh_token` from the response: refresh tokens are single use.

## Notes

- `zone_depart` is accepted at registration but not stored (no column in the schema yet).
- A fisherman is identified by `nom` + `prenom`: two people with the same first and last name cannot both register.
- All objects detected by `best.pt` are counted as fish. If the model has several classes, filter them in `run_inference`.
- The TTN server must be reachable from the Internet (public URL, HTTPS). On a local PC, use a tunnel such as ngrok or Cloudflare Tunnel while developing.

## Troubleshooting

- `RuntimeError: Variable d'environnement manquante` → your `.env` file is missing or incomplete.
- `503 Modèle introuvable` on `/api/fish-detect` → `best.pt` is not in this folder (the server itself still starts, so login keeps working).
- `404 Aucun bateau avec la matricule` on the webhook → the TTN device ID must be the boat's matricule (case does not matter).
- `422 Message LoRaWAN illisible` → the node does not send exactly 13 bytes in the format above.
- `401 Secret invalide` on the webhook → the `X-Webhook-Secret` header in TTN differs from `LORAWAN_WEBHOOK_SECRET`.
- `401 Token manquant / invalide` → the app must send `Authorization: Bearer <access_token>`; the access token expires, so use `/auth/refresh`.
- `ModuleNotFoundError` → run `pip install -r requirements.txt` inside the activated virtual environment.