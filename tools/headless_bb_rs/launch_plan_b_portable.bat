@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion

set "GAME_DIR=%~dp0"
if "%GAME_DIR:~-1%"=="\" set "GAME_DIR=%GAME_DIR:~0,-1%"
set "AI_DIR=%GAME_DIR%\plan_b_ai"
set "SERVER_EXE=%AI_DIR%\plan_b_server.exe"
set "HEALTH_URL=http://127.0.0.1:18765/health"
set "SHUTDOWN_URL=http://127.0.0.1:18765/shutdown"
set "STARTED_BY_US=0"
set "SERVER_PID="

echo =====================================================================
echo  Battle Brothers + Gen 81 Plan B AI Backend (Standalone Rust + ONNX)
echo =====================================================================

:: 1. Probe 127.0.0.1:18765/health first to avoid duplicate server / GPU processes
powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri '%HEALTH_URL%' -TimeoutSec 2; if ($r.ok) { exit 0 } else { exit 1 } } catch { exit 1 }" >nul 2>&1
if "%ERRORLEVEL%"=="0" (
    echo [AI] Detected existing Plan B server on 127.0.0.1:18765. Reusing it.
) else (
    if not exist "%SERVER_EXE%" (
        echo [AI] WARNING: Missing "%SERVER_EXE%". Launching game in built-in Plan A mode.
    ) else (
        echo [AI] Starting standalone Gen 81 Plan B backend ^(%SERVER_EXE%^)...
        for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$p = Start-Process -FilePath '%SERVER_EXE%' -ArgumentList @('--port','18765') -WorkingDirectory '%AI_DIR%' -WindowStyle Minimized -PassThru; Write-Output $p.Id"`) do (
            set "SERVER_PID=%%P"
        )
        if "!SERVER_PID!"=="" (
            echo [AI] WARNING: Failed to start plan_b_server.exe. Launching game in built-in Plan A mode.
        ) else (
            set "STARTED_BY_US=1"
            echo [AI] Backend PID=!SERVER_PID!. Waiting for model warmup ^(/health^)...
            set "READY=0"
            for /L %%I in (1,1,60) do (
                if "!READY!"=="0" (
                    powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri '%HEALTH_URL%' -TimeoutSec 2; if ($r.ok) { Write-Host ('[AI] Ready: engine=' + $r.engine + ' ep=' + $r.ep); exit 0 } else { exit 1 } } catch { exit 1 }"
                    if "!ERRORLEVEL!"=="0" (
                        set "READY=1"
                    ) else (
                        powershell -NoProfile -Command "if (Get-Process -Id !SERVER_PID! -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 1; exit 0 } else { exit 2 }" >nul 2>&1
                        if "!ERRORLEVEL!"=="2" (
                            echo [AI] WARNING: Backend PID=!SERVER_PID! exited prematurely. Game will fall back to Plan A.
                            set "READY=2"
                        )
                    )
                )
            )
            if "!READY!"=="0" (
                echo [AI] WARNING: Backend still warming up ^(TensorRT first-run cache can take ~60s^); game will auto-connect once ready.
            )
        )
    )
)

:: 2. Launch Battle Brothers via bb-launcher-gog.exe and wait for BOTH launcher and game child process to exit
echo [GAME] Launching bb-launcher-gog.exe ...
if not exist "%GAME_DIR%\bb-launcher-gog.exe" (
    echo [GAME] ERROR: bb-launcher-gog.exe not found in "%GAME_DIR%".
    echo        Please extract all files from V1.8.0.zip to your Battle Brothers root folder.
    pause
) else (
    pushd "%GAME_DIR%"
    start "" "%GAME_DIR%\bb-launcher-gog.exe"
    popd
    powershell -NoProfile -Command "Start-Sleep -Seconds 3; while (Get-Process -Name 'bb-launcher-gog','BattleBrothers' -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 2 }"
    echo [GAME] Battle Brothers exited.
)

:: 3. Gracefully shut down the backend WE started to release RAM/VRAM
if "%STARTED_BY_US%"=="1" (
    if not "%SERVER_PID%"=="" (
        echo [AI] Shutting down Plan B backend PID=%SERVER_PID% ...
        powershell -NoProfile -Command "try { Invoke-RestMethod -Method Post -Uri '%SHUTDOWN_URL%' -TimeoutSec 3 | Out-Null } catch {}" >nul 2>&1
        powershell -NoProfile -Command "for ($i=0; $i -lt 16; $i++) { if (-not (Get-Process -Id %SERVER_PID% -ErrorAction SilentlyContinue)) { exit 0 }; Start-Sleep -Milliseconds 500 }; exit 1" >nul 2>&1
        if not "!ERRORLEVEL!"=="0" (
            taskkill /F /PID %SERVER_PID% >nul 2>&1
        )
        echo [AI] Plan B backend stopped cleanly.
    )
)

endlocal
exit /b 0
