@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

set "ACTION=%~1"
set "INTERACTIVE=0"

if "%ACTION%"=="" (
    set "INTERACTIVE=1"
    echo ============================================
    echo   ClipForge AI - Release ^& Build Helper
    echo ============================================
    echo.
    echo   1. Build Split APKs ^(.env included^) [Recommended]
    echo   2. Build ARM64 APK only ^(.env included, fastest^)
    echo   3. Build Play Store App Bundle ^(.aab + .env^)
    echo   4. Clean Native Cache + Build Split APKs
    echo   5. Run Dart Analyze ^& Flutter Tests
    echo   0. Exit
    echo.
    set /p "CHOICE=Select an option [1-5, default=1]: "
    if "!CHOICE!"=="" set "CHOICE=1"
    if "!CHOICE!"=="1" set "ACTION=apk"
    if "!CHOICE!"=="2" set "ACTION=apk-arm64"
    if "!CHOICE!"=="3" set "ACTION=aab"
    if "!CHOICE!"=="4" set "ACTION=clean-apk"
    if "!CHOICE!"=="5" set "ACTION=test"
    if "!CHOICE!"=="0" exit /b 0
)

if /i "%ACTION%"=="test" goto :run_tests

if not exist ".env" (
    echo [ERROR] Missing "%~dp0.env".
    echo Copy .env.example to .env and fill in your values before building.
    goto :fail
)

if /i "%ACTION%"=="apk" (
    echo.
    echo Running: flutter build apk --release --split-per-abi --dart-define-from-file=.env
    call flutter build apk --release --split-per-abi --dart-define-from-file=.env
    if errorlevel 1 goto :fail
    echo.
    echo [OK] Built split APKs in: "%~dp0build\app\outputs\flutter-apk\"
    echo Use app-arm64-v8a-release.apk for modern Android phones.
    goto :done
)

if /i "%ACTION%"=="apk-arm64" (
    echo.
    echo Running: flutter build apk --release --target-platform android-arm64 --dart-define-from-file=.env
    call flutter build apk --release --target-platform android-arm64 --dart-define-from-file=.env
    if errorlevel 1 goto :fail
    echo.
    echo [OK] Built ARM64 APK in: "%~dp0build\app\outputs\flutter-apk\app-release.apk"
    goto :done
)

if /i "%ACTION%"=="aab" (
    echo.
    echo Running: flutter build appbundle --release --dart-define-from-file=.env
    call flutter build appbundle --release --dart-define-from-file=.env
    if errorlevel 1 goto :fail
    echo.
    echo [OK] Built App Bundle in: "%~dp0build\app\outputs\bundle\release\app-release.aab"
    goto :done
)

if /i "%ACTION%"=="clean-apk" (
    echo.
    echo Stopping Gradle daemon and clearing stale build/native_assets caches...
    if exist "android\gradlew.bat" call android\gradlew.bat --stop
    if exist "build\app" rmdir /s /q "build\app"
    if exist "build\native_assets" rmdir /s /q "build\native_assets"
    if exist ".dart_tool\flutter_build" rmdir /s /q ".dart_tool\flutter_build"
    if exist ".dart_tool\hooks_runner" rmdir /s /q ".dart_tool\hooks_runner"
    echo Running flutter pub get...
    call flutter pub get
    if errorlevel 1 goto :fail
    echo Building split APKs with .env...
    call flutter build apk --release --split-per-abi --dart-define-from-file=.env
    if errorlevel 1 goto :fail
    echo.
    echo [OK] Clean split APKs built in: "%~dp0build\app\outputs\flutter-apk\"
    goto :done
)

echo [ERROR] Unknown command "%ACTION%".
echo Usage: build_release.bat [apk ^| apk-arm64 ^| aab ^| clean-apk ^| test]
goto :fail

:run_tests
echo.
echo Running: dart analyze lib test
call dart analyze lib test
if errorlevel 1 goto :fail
echo.
echo Running: flutter test
call flutter test
if errorlevel 1 goto :fail
goto :done

:fail
echo.
echo Build/command failed.
if "%INTERACTIVE%"=="1" pause
exit /b 1

:done
if "%INTERACTIVE%"=="1" pause
exit /b 0
