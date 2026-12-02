@echo off
setlocal
title LEONIDA CITY - Costa Violeta
cd /d "%~dp0"
if not defined GODOT (
    where godot.exe >nul 2>nul
    if not errorlevel 1 set "GODOT=godot.exe"
)
if not defined GODOT (
    echo No encontre Godot. Abre project.godot con Godot 4 o configura GODOT con la ruta de godot.exe.
    pause
    exit /b 1
)
"%GODOT%" --headless --path . --import
if errorlevel 1 exit /b 1
start "" "%GODOT%" --rendering-driver opengl3 --path .
