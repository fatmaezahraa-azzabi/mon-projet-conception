import requests

BASE = "http://localhost:8000"
payload = {
    "nom": "TestPecheur", "prenom": "Capitaine", "password": "123456",
    "matricule_bateau": "TN-9999", "zone_depart": "Sfax",
}

r = requests.post(f"{BASE}/auth/register", json=payload)
print("register:", r.status_code, r.text)

r = requests.post(f"{BASE}/auth/login", json={k: payload[k] for k in ("nom", "prenom", "password")})
print("login:", r.status_code)
r.raise_for_status()
token = r.json()["access_token"]

r = requests.get(f"{BASE}/api/me", headers={"Authorization": f"Bearer {token}"})
print("me:", r.status_code, r.text)