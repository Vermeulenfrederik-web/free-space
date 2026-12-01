#!/bin/bash
# Free Space zonder Home Assistant en zonder de Mac-app: de catalogus draait op deze Mac,
# collega's in hetzelfde netwerk kunnen meekijken via http://<deze-mac>:8099
cd "$(dirname "$0")"
DATA="$HOME/Library/Application Support/FreeSpace-server"
mkdir -p "$DATA/share"
export CATALOG_DB="$DATA/catalog.db" CATALOG_SHARE="$DATA/share" PORT=8099
echo "Free Space start op http://localhost:8099  (venster openlaten; stoppen met Ctrl+C)"
exec /usr/bin/python3 -u ../free_space/app/server.py
