@echo off
chcp 65001 >nul
setlocal

cd /d "%~dp0.."

echo ========================================
echo TaiYuan Novel - Qwen Scene Revision
echo Chapter C001 / Scene 1 / Revision 2
echo ========================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File ".\workflow\Run-QwenScene.ps1" -Chapter C001 -Scene 1 -RevisionRound 2 -BaseDraftFile ".\qwen_output\V01\C001_S1_R1.md" -RevisionFile ".\reviews\V01\C001_S1_R2.md"

set EXITCODE=%ERRORLEVEL%
echo.
if not "%EXITCODE%"=="0" (
    echo Run failed. Please copy the error output and send it to ChatGPT.
    echo.
    pause
    exit /b %EXITCODE%
)

echo Run finished successfully.
echo Output: qwen_output\V01\C001_S1_R2.md
echo Meta  : qwen_output\V01\C001_S1_R2.meta.json
echo.
echo Pushing R2 output to GitHub...

git add "qwen_output/V01/C001_S1_R2.md" "qwen_output/V01/C001_S1_R2.meta.json"
git commit -m "qwen: C001 scene 1 R2"
if errorlevel 1 (
    echo Git commit returned a non-zero code. If there was nothing to commit, this can be ignored; otherwise check the message above.
)

git push
if errorlevel 1 (
    echo.
    echo Qwen generation succeeded, but git push failed.
    echo Please send this window to ChatGPT.
    echo.
    pause
    exit /b 1
)

echo.
echo R2 output generated and pushed successfully.
echo Return to ChatGPT and say: review C001 scene 1 R2

echo.
pause
exit /b 0
