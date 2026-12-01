@echo off
rem Free Space op Windows: de catalogus draait op deze pc en opent in je browser.
rem Collega's in hetzelfde netwerk kunnen meekijken via http://<naam-van-deze-pc>:8099
setlocal
cd /d "%~dp0"
set "DATA=%APPDATA%\FreeSpace"
if not exist "%DATA%\share" mkdir "%DATA%\share"
set "CATALOG_DB=%DATA%\catalog.db"
set "CATALOG_SHARE=%DATA%\share"
set "PORT=8099"
set "PY="
where py >nul 2>nul && set "PY=py -3"
if not defined PY where python >nul 2>nul && set "PY=python"
if not defined PY (
  echo Python 3 is nodig. Installeer het via https://www.python.org/downloads/ en vink "Add python.exe to PATH" aan.
  pause
  exit /b 1
)
echo Free Space start op http://localhost:8099  (dit venster openlaten; sluiten = stoppen)
%PY% -u "..\free_space\app\server.py" --no-local-index
pause
