@echo off
cd /d "%~dp0"
py -m pip install pyinstaller || goto :fail
py -m PyInstaller --onefile --console --name PukeyCheatsInstaller --icon icon.ico --add-data "ue4ss;ue4ss" install.py || goto :fail
echo.
echo Done. Your exe is in the dist folder.
pause
exit /b 0
:fail
echo Build failed. Take a screenshot of this window.
pause
