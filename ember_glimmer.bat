@echo off
setlocal
rem Ember v2.2 quick launcher for Ember-Glimmer-1.5-30B (Muse-Glimmer-1.5-30B EXL3 + DFlash-2 + zero-VRAM vision).
rem Usage: ember_glimmer.bat [model_dir] [context]
cd /d "%~dp0"

set "MODEL_DIR=%~1"
if "%MODEL_DIR%"=="" if defined EMBER_GLIMMER_MODEL set "MODEL_DIR=%EMBER_GLIMMER_MODEL%"
if "%MODEL_DIR%"=="" set "MODEL_DIR=%~dp0Ember-Glimmer-1.5-30B"

set "CTX=%~2"
if "%CTX%"=="" if defined EMBER_GLIMMER_CTX set "CTX=%EMBER_GLIMMER_CTX%"
if "%CTX%"=="" set "CTX=131072"

if not defined EMBER_GLIMMER_PORT set "EMBER_GLIMMER_PORT=19125"

if not defined EMBER_DFLASH2 (
    if exist "%~dp0Muse-Glimmer-1.5-30B-assistant-exl3-2.8bpw\model.safetensors" (
        set "EMBER_DFLASH2=%~dp0Muse-Glimmer-1.5-30B-assistant-exl3-2.8bpw\model.safetensors"
    )
)

set "WORKER=%~dp0glimmer_worker.exe"
if not exist "%WORKER%" set "WORKER=%~dp0src\glimmer\build\glimmer_worker.exe"
if not exist "%WORKER%" (
    echo glimmer_worker.exe not found. Download it from https://huggingface.co/Kryzern/ember-engine
    pause & exit /b 1
)

set "SERVE=%~dp0ember_glimmer_serve.py"
if not exist "%SERVE%" set "SERVE=%~dp0src\glimmer\ember_glimmer_serve.py"
if not exist "%SERVE%" (
    echo ember_glimmer_serve.py not found next to this script.
    pause & exit /b 1
)

if not exist "%MODEL_DIR%\config.json" (
    echo Model directory not found: %MODEL_DIR%
    echo Download it first: hf download Kryzern/Ember-Glimmer-1.5-30B --local-dir Ember-Glimmer-1.5-30B
    pause & exit /b 1
)

rem VRAM guard: WDDM frees a killed engine's VRAM asynchronously, and a second engine
rem (basalt, another glimmer_worker) may still hold the card. Starting with little free
rem VRAM degrades the hybrid KV (global layers fall back to mapped host RAM), which makes
rem decode ~10x slower at long contexts. Wait for the card, abort if it never frees.
set "MIN_FREE=%EMBER_MIN_FREE_MIB%"
if not defined MIN_FREE set "MIN_FREE=13000"
echo %MIN_FREE%| findstr /r "^[0-9][0-9]*$" >nul || set "MIN_FREE=13000"
set "WAITED=0"
:wait_vram
set "FREE="
nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits > "%TEMP%\ember_vram.txt" 2>nul
set /p FREE=<"%TEMP%\ember_vram.txt"
echo %FREE%| findstr /r "^[0-9][0-9]*$" >nul || set "FREE="
if not defined FREE (
    echo [ember] nvidia-smi free-VRAM query failed; skipping VRAM guard.
    goto vram_ok
)
if %FREE% GEQ %MIN_FREE% goto vram_ok
if %WAITED% GEQ 120 (
    echo [ember] Not enough free VRAM: %FREE% MiB, need %MIN_FREE% MiB.
    echo [ember] Stop other engines ^(basalt / glimmer_worker^) or close GPU-heavy apps, then retry.
    echo [ember] Override the threshold with EMBER_MIN_FREE_MIB.
    pause & exit /b 1
)
timeout /t 3 /nobreak >nul 2>&1
set /a WAITED+=3
goto wait_vram
:vram_ok
echo [ember] Free VRAM: %FREE% MiB

echo Starting Ember Engine v2.2.0 (Ember-Glimmer-1.5-30B, ctx=%CTX%) on http://127.0.0.1:%EMBER_GLIMMER_PORT%/v1 ...
python "%SERVE%" --model "%MODEL_DIR%" --worker "%WORKER%" --max-context %CTX% --port %EMBER_GLIMMER_PORT% --bind 127.0.0.1
