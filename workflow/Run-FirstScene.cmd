@echo off
chcp 65001 >nul
setlocal

cd /d "%~dp0.."

echo ========================================
echo TaiYuan Novel - Qwen First Scene Test
echo Chapter C001 / Scene 1
 echo ========================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File ".\workflow\Run-QwenScene.ps1" -Chapter C001 -Scene 1

set EXITCODE=%ERRORLEVEL%
echo.
if not "%EXITCODE%"=="0" (
    echo Run failed. Please copy the error output and send it to ChatGPT.
) else (
    echo Run finished successfully.
    echo Output: qwen_output\V01\C001_S1.md
    echo Meta  : qwen_output\V01\C001_S1.meta.json
)
echo.
pause
exit /b %EXITCODE%
