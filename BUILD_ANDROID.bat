@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

echo ==============================================
echo       QAZAQ FOOTBALL - ANDROID APK BUILD
echo ==============================================
echo.
set "GODOT_EXE="
for /f "delims=" %%G in ('where godot.exe 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
for /f "delims=" %%G in ('where Godot_v4.3-stable_win64_console.exe 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4.3 не найден в PATH.
  echo Вставь полный путь к Godot 4.3 EXE-файлу.
  set /p GODOT_EXE=Путь к Godot: 
)
if not exist "%GODOT_EXE%" (
  echo.
  echo ОШИБКА: файл Godot не найден.
  pause
  exit /b 1
)

if not exist "build" mkdir "build"
echo.
echo Экспортирую APK. Нужны Android SDK, Java и export templates Godot 4.3.
echo.
"%GODOT_EXE%" --headless --path "%~dp0" --export-debug "Android" "%~dp0build\QAZAQ_FOOTBALL.apk"
if errorlevel 1 (
  echo.
  echo ЭКСПОРТ НЕ УДАЛСЯ.
  echo Проверь Android SDK, Java и шаблоны экспорта Godot 4.3.
  pause
  exit /b 1
)
if exist "build\QAZAQ_FOOTBALL.apk" (
  echo.
  echo ГОТОВО: build\QAZAQ_FOOTBALL.apk
  echo Этот APK можно отправить игрокам на Android.
) else (
  echo APK не найден после экспорта.
)
pause
