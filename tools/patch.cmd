@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"
set "HERE=%~dp0"

set "SCRIPT="
if exist "%HERE%tools\patch_region.ps1" set "SCRIPT=%HERE%tools\patch_region.ps1"
if not defined SCRIPT if exist "%HERE%patch_region.ps1" set "SCRIPT=%HERE%patch_region.ps1"
if not defined SCRIPT (
  echo [ERROR] patch_region.ps1 not found next to this file or in .\tools\
  echo         Extract the whole zip package first, then run this .cmd inside it.
  echo.
  pause
  exit /b 1
)

set "OFFICIAL="
if exist "%HERE%PCL2_CE_Release_x64.exe" set "OFFICIAL=%HERE%PCL2_CE_Release_x64.exe"
if not defined OFFICIAL if exist "%HERE%..\PCL2_CE_Release_x64.exe" set "OFFICIAL=%HERE%..\PCL2_CE_Release_x64.exe"

echo ==========================================================
echo  PCL CE v2.15.1 local patch helper (third-party, unofficial)
echo ==========================================================
echo.

if not defined OFFICIAL (
  echo [ERROR] Official file not found:
  echo         PCL2_CE_Release_x64.exe
  echo.
  echo  1^) Download it from the official release page:
  echo       https://github.com/PCL-Community/PCL-CE/releases/tag/v2.15.1
  echo  2^) Put it in this folder or in the parent folder
  echo  3^) Run this .cmd again
  echo.
  echo  Expected size  : 23486024 bytes
  echo  Expected sha256: 168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C
  echo.
  pause
  exit /b 1
)

echo Using : !OFFICIAL!
echo.
echo Verifying and patching...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "!SCRIPT!" -In "!OFFICIAL!"
if errorlevel 1 (
  echo.
  echo [FAILED] Aborted, nothing was modified. See the message above.
  echo.
  pause
  exit /b 1
)

echo.
echo [DONE] PCL2_CE_RegionFree.exe created next to the official file.
echo        Double-click that one to start. Official file untouched.
echo.
pause