@echo off
chcp 65001 >nul
setlocal

cd /d "%~dp0.."

echo ========================================
echo TaiYuan Novel - Qwen Scene Revision
echo Chapter C001 / Scene 1 / Revision 1
echo ========================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File ".\workflow\Run-QwenScene.ps1" -Chapter C001 -Scene 1 -RevisionRound 1 -BaseDraftFile ".\qwen_output\V01\C001_S1.md" -RevisionFile ".\reviews\V01\C001_S1_R1.md"

set EXITCODE=%ERRORLEVEL%
echo.
if not "%EXITCODE%"=="0" (
    echo Run failed. Please copy the error output and send it to ChatGPT.
) else (
    echo Run finished successfully.
    echo Output: qwen_output\V01\C001_S1_R1.md
    echo Meta  : qwen_output\V01\C001_S1_R1.meta.json
)
echo.
pause
exit /b %EXITCODE%
