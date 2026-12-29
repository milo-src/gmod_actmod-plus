@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "game=D:\Steam\steamapps\common\GarrysMod\garrysmod"
set "src=%~dp0addons\actmod_plus"
set "dst=%game%\addons\actmod_plus"
set "result=1"

if not exist "%src%\addon.json" (
    echo ERROR: Cannot find the addon in "%src%".
    goto finish
)
if not exist "%game%\gameinfo.txt" (
    echo ERROR: Garry's Mod not found. Check the game path in this BAT file.
    goto finish
)

echo Installing ActMod Plus to "%dst%"...
robocopy "%src%" "%dst%" /E /XJ /R:2 /W:1 /NFL /NDL /NP /NJH
set "rc=%errorlevel%"
if %rc% GEQ 8 (
    echo ERROR: Copy failed. Robocopy exit code %rc%.
    goto finish
)

set "result=0"
echo ActMod Plus is ready for local testing.
set /a "extras=rc & 2" >nul
if %extras% NEQ 0 echo Note: Extra files in the game folder were kept.
echo Disable the Workshop copies of ActMod, Base Anim-AM4 and Dance Partner before testing.

:finish
if /i not "%~1"=="/nopause" pause
exit /b %result%
