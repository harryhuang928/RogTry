@echo off
setlocal
set "project=%~dp0.."
set "godot=%~dp0..\..\..\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
if not exist "%godot%" set "godot=godot"
if not exist "%project%\.godot\global_script_class_cache.cfg" (
  "%godot%" --headless --path "%project%" --import
  if errorlevel 1 exit /b 1
)
"%godot%" --path "%project%" -- --rogtry-seed=supply-4
