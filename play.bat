@echo off
rem Launches the Elemental Movement Lab prototype.
for %%G in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v*_win64.exe") do set GODOT=%%G
start "" "%GODOT%" --path "%~dp0."
