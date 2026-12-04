"""
Inspecte l'ancienne base SQLite (7outnet.db) en LECTURE SEULE :
colonnes, clés étrangères et nombre de lignes de chaque table.

Usage :
    python schema_inspect.py                      # chemin par défaut ci-dessous
    python schema_inspect.py "D:\\autre\\base.db"  # chemin personnalisé
"""

import json
import sqlite3
import sys
from pathlib import Path

DEFAULT_DB = Path(r"C:\Users\ranya\OneDrive\Desktop\7outnet\7outnet_Backend\7outnet.db")


def quote(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def inspect(db_path: Path) -> dict:
    if not db_path.is_file():
        sys.exit(f"Base introuvable : {db_path}")

    # mode=ro : ne crée jamais de base vide si le chemin est faux
    conn = sqlite3.connect(f"file:{db_path.as_posix()}?mode=ro", uri=True)
    try:
        cur = conn.cursor()
        cur.execute(
            "SELECT name FROM sqlite_master "
            "WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
        )
        tables = [row[0] for row in cur.fetchall()]

        result = {}
        for table in tables:
            q = quote(table)
            columns = [
                {
                    "cid": c[0],
                    "name": c[1],
                    "type": c[2],
                    "notnull": bool(c[3]),
                    "default": c[4],
                    "pk": bool(c[5]),
                }
                for c in cur.execute(f"PRAGMA table_info({q})").fetchall()
            ]
            foreign_keys = [
                {"column": f[3], "ref_table": f[2], "ref_column": f[4]}
                for f in cur.execute(f"PRAGMA foreign_key_list({q})").fetchall()
            ]
            rows = cur.execute(f"SELECT COUNT(*) FROM {q}").fetchone()[0]
            result[table] = {"rows": rows, "columns": columns, "foreign_keys": foreign_keys}
        return result
    finally:
        conn.close()


if __name__ == "__main__":
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_DB
    print(json.dumps(inspect(path), indent=2, ensure_ascii=False))