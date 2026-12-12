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
set "SHOULD_STOP_SERVER=0"

echo =====================================================================
echo  Battle Brothers + Gen 87 Plan B AI Backend (Standalone Rust + ONNX)
echo =====================================================================

:: 1. Probe 127.0.0.1:18765/health first to avoid duplicate server / GPU processes
for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri '%HEALTH_URL%' -TimeoutSec 2; if ($r.ok) { if ($r.pid) { Write-Output $r.pid } else { Write-Output 'REUSED' } } } catch {}"`) do (
    set "SERVER_PID=%%P"
)
if not "!SERVER_PID!"=="" (
    set "SHOULD_STOP_SERVER=1"
    echo [AI] Detected existing Plan B server on 127.0.0.1:18765 ^(PID=!SERVER_PID!^). Reusing it.
) else (
    if not exist "%SERVER_EXE%" (
        echo [AI] WARNING: Missing "%SERVER_EXE%". Launching game in built-in Plan A mode.
    ) else (
        echo [AI] Starting standalone Gen 87 Plan B backend ^(%SERVER_EXE%^)...
        for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$p = Start-Process -FilePath '%SERVER_EXE%' -ArgumentList @('--port','18765') -WorkingDirectory '%AI_DIR%' -WindowStyle Minimized -PassThru; Write-Output $p.Id"`) do (
            set "SERVER_PID=%%P"
        )
        if "!SERVER_PID!"=="" (
            echo [AI] WARNING: Failed to start plan_b_server.exe. Launching game in built-in Plan A mode.
        ) else (
            set "STARTED_BY_US=1"
            set "SHOULD_STOP_SERVER=1"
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

:: 2. Launch Battle Brothers via bb-launcher-gog.exe and watch the real SFML_Window.
::    Track ALL bb-launcher-gog PIDs seen during the session so when SFML_Window closes
::    (3s+1s grace, immune to minimize/Alt-Tab/fullscreen switches), we terminate the
::    entire launcher process tree (outer wrapper FIRST via taskkill /F /T, plus any
::    orphaned pause/cmd.exe/conhost.exe children holding the launcher window open).
echo [GAME] Launching bb-launcher-gog.exe ...
if not exist "%GAME_DIR%\bb-launcher-gog.exe" (
    echo [GAME] ERROR: bb-launcher-gog.exe not found in "%GAME_DIR%".
    echo        Please extract all files from the V2.2 modpack archive to your Battle Brothers root folder.
    pause
) else (
    pushd "%GAME_DIR%"
    start "" "%GAME_DIR%\bb-launcher-gog.exe"
    popd
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Add-Type -TypeDefinition 'using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; public static class BBWinWatch { delegate bool EnumProc(IntPtr h, IntPtr l); [DllImport(\"user32.dll\")] static extern bool EnumWindows(EnumProc cb, IntPtr l); [DllImport(\"user32.dll\")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p); [DllImport(\"user32.dll\", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int c); [DllImport(\"user32.dll\", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int c); [DllImport(\"user32.dll\")] static extern bool IsWindowVisible(IntPtr h); [DllImport(\"user32.dll\")] static extern bool IsIconic(IntPtr h); public static bool HasGameWindow(uint[] pids) { var set = new HashSet<uint>(pids); bool ok = false; EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (set.Contains(p) == false) return true; if (IsWindowVisible(h) == false && IsIconic(h) == false) return true; var cls = new StringBuilder(128); GetClassName(h, cls, 128); if (cls.ToString() == \"SFML_Window\") { ok = true; return false; } var t = new StringBuilder(256); GetWindowText(h, t, 256); if (t.ToString().StartsWith(\"Battle Brothers\", StringComparison.OrdinalIgnoreCase)) { ok = true; return false; } return true; }, IntPtr.Zero); return ok; } }'; function Stop-BBTree([int[]]$known) { $flt = \"Name='bb-launcher-gog.exe' OR Name='BattleBrothers.exe' OR Name='cmd.exe' OR Name='conhost.exe'\"; for ($pass = 0; $pass -lt 2; $pass++) { $all = @(Get-CimInstance Win32_Process -Filter $flt -ErrorAction SilentlyContinue); $targets = New-Object 'System.Collections.Generic.List[int]'; foreach ($p in $all) { $id = [int]$p.ProcessId; $pp = [int]$p.ParentProcessId; if (($p.Name -eq 'bb-launcher-gog.exe') -or ($p.Name -eq 'BattleBrothers.exe')) { if (($known -contains $pp) -eq $false) { $targets.Insert(0, $id) } else { $targets.Add($id) } } elseif ($known -contains $pp) { $targets.Add($id) } }; foreach ($tid in ($targets | Select-Object -Unique)) { & taskkill /F /T /PID $tid 2>&1 | Out-Null }; if ($targets.Count -eq 0) { break }; Start-Sleep -Milliseconds 300 } }; Start-Sleep -Seconds 2; $seen = $false; $miss = 0; $wait = 0; $known = New-Object 'System.Collections.Generic.HashSet[int]'; while ($true) { $procs = @(Get-Process -Name 'bb-launcher-gog','BattleBrothers' -ErrorAction SilentlyContinue); foreach ($pr in $procs) { [void]$known.Add([int]$pr.Id) }; if ($procs.Count -eq 0) { if ($seen -and $known.Count -gt 0) { Stop-BBTree ([int[]]@($known)) }; break }; $pids = [uint32[]]@($procs | ForEach-Object { [uint32]$_.Id }); if ([BBWinWatch]::HasGameWindow($pids)) { $seen = $true; $miss = 0 } elseif ($seen) { $miss++; if ($miss -ge 3) { Start-Sleep -Seconds 1; $procs2 = @(Get-Process -Name 'bb-launcher-gog','BattleBrothers' -ErrorAction SilentlyContinue); foreach ($pr in $procs2) { [void]$known.Add([int]$pr.Id) }; if ($procs2.Count -gt 0) { $pids2 = [uint32[]]@($procs2 | ForEach-Object { [uint32]$_.Id }); if ([BBWinWatch]::HasGameWindow($pids2)) { $miss = 0; continue } }; Write-Host '[GAME] Game window closed; terminating bb-launcher-gog.exe process tree ...'; Stop-BBTree ([int[]]@($known)); break } } else { $wait++; if ($wait -ge 180) { break } }; Start-Sleep -Seconds 1 }"
    echo [GAME] Battle Brothers exited.
)

:: 3. Gracefully shut down Plan B backend to release RAM/VRAM
if "!SHOULD_STOP_SERVER!"=="1" (
    echo [AI] Shutting down Plan B backend ^(PID=!SERVER_PID!^)...
    powershell -NoProfile -Command "try { Invoke-RestMethod -Method Post -Uri '%SHUTDOWN_URL%' -TimeoutSec 3 | Out-Null } catch {}; $sid = '!SERVER_PID!'; if ($sid -match '^\d+$') { $id = [int]$sid; for ($i=0; $i -lt 16; $i++) { if (-not (Get-Process -Id $id -ErrorAction SilentlyContinue)) { exit 0 }; Start-Sleep -Milliseconds 400 }; & taskkill /F /T /PID $id 2>&1 | Out-Null }" >nul 2>&1
    echo [AI] Plan B backend stopped cleanly.
)

endlocal
exit /b 0
