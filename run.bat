@echo off
call build.bat
if errorlevel 1 exit /b 1

REM The project is tested in mega65-emu, by default a build of it in a sibling folder
REM (..\mega65-emu). Set M65EMU to use another copy.
if "%M65EMU%"=="" set M65EMU=%~dp0..\mega65-emu\src\Mega65Emu\bin\Release\net8.0-windows\Mega65Emu.exe
"%M65EMU%" -8 "%~dp0target\RetroGridIron.d81" --mousetype none
