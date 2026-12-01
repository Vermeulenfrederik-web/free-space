# Free Space voor Windows: start de catalogus op deze pc en opent ze in de browser.
# Wordt met PyInstaller tot FreeSpace.exe gebouwd (zie .github/workflows/release.yml).
# Copyright (C) 2026 Fred Raket - GNU GPL v3.0 of later, zie LICENSE.
import os
import runpy
import sys

base = getattr(sys, "_MEIPASS", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "free_space"))
app = os.path.join(base, "app")
data = os.path.join(os.environ.get("APPDATA") or os.path.expanduser("~"), "FreeSpace")
os.makedirs(os.path.join(data, "share"), exist_ok=True)
os.environ.setdefault("CATALOG_DB", os.path.join(data, "catalog.db"))
os.environ.setdefault("CATALOG_SHARE", os.path.join(data, "share"))
os.environ.setdefault("PORT", "8099")
print("Free Space draait op http://localhost:" + os.environ["PORT"])
print("Laat dit venster open. Sluiten = Free Space stoppen.")
print("Je catalogus staat in", data)
sys.path.insert(0, app)
sys.argv = [os.path.join(app, "server.py"), "--no-local-index"] + sys.argv[1:]
runpy.run_path(os.path.join(app, "server.py"), run_name="__main__")
