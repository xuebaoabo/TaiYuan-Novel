param(
    [Parameter(Mandatory = $true)]
    [string]$Chapter,

    [Parameter(Mandatory = $true)]
    [int]$Scene,

    [string]$Volume = "V01",

    [string]$Model = "qwen3:8b",

    [string]$ContextFile = ""
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$CanonPath = Join-Path $RepoRoot "canon\PROJECT_CANON.md"
$CharactersPath = Join-Path $RepoRoot "canon\CHARACTERS.md"
$TaskPath = Join-Path $RepoRoot ("tasks\{0}\{1}.md" -f $Volume, $Chapter)
$OutputDir = Join-Path $RepoRoot ("qwen_output\{0}" -f $Volume)
$OutputPath = Join-Path $OutputDir ("{0}_S{1}.md" -f $Chapter, $Scene)

foreach ($Path in @($CanonPath, $CharactersPath, $TaskPath)) {
    if (-not (Test-Path $Path)) {
        throw "Required file not found: $Path"
    }
}

try {
    Invoke-RestMethod -Method Get -Uri "http://localhost:11434/api/tags" | Out-Null
}
catch {
    throw "Cannot connect to Ollama at http://localhost:11434. Install/start Ollama first."
}

$Canon = Get-Content $CanonPath -Raw -Encoding UTF8
$Characters = Get-Content $CharactersPath -Raw -Encoding UTF8
$TaskAll = Get-Content $TaskPath -Raw -Encoding UTF8

$SceneMarker = "# 场景$Scene"
$SceneStart = $TaskAll.IndexOf($SceneMarker)
if ($SceneStart -lt 0) {
    throw "Scene $Scene was not found in $TaskPath"
}

$TaskFromScene = $TaskAll.Substring($SceneStart)
$NextSceneMatch = [regex]::Match($TaskFromScene, "(?ms)\r?\n---\r?\n# 场景\d+")
if ($NextSceneMatch.Success) {
    $SceneTask = $TaskFromScene.Substring(0, $NextSceneMatch.Index)
}
else {
    $SceneTask = $TaskFromScene
}

$Context = ""
if ($ContextFile) {
    $ResolvedContext = if ([System.IO.Path]::IsPathRooted($ContextFile)) {
        $ContextFile
    }
    else {
        Join-Path $RepoRoot $ContextFile
    }

    if (-not (Test-Path $ResolvedContext)) {
        throw "Context file not found: $ResolvedContext"
    }

    $Context = Get-Content $ResolvedContext -Raw -Encoding UTF8

    if ($Context.Length -gt 5000) {
        $Context = $Context.Substring($Context.Length - 5000)
    }
}

$SystemPrompt = @"
你是本小说工作流中的正文执行模型。

你的唯一职责：把已经明确的单场景任务写成小说正文。

必须遵守：
1. 严格遵守 Project Canon、人物设定和当前单场景任务。
2. 不负责规划下一章或下一场景。
3. 不得新增关键人物、关键宝物、关键能力、境界、世界规则或长期剧情。
4. 如果任务没有明确某项重要设定，保持模糊，不要自行补完。
5. 太元不是现代穿越者，不使用现代网络人物口吻。
6. 彼岸之隙不是传统系统，不得自行添加任务、积分、商城、奖励、面板等功能。
7. 只输出小说正文，不输出分析、大纲、创作说明、设定解释或“以下是正文”等提示语。
8. 只写当前场景，不提前写下一场景内容。
"@

$UserPrompt = @"
下面的 Canon 和人物库只用于约束正文，不要在正文中照抄或集中复述。

===== PROJECT CANON =====
$Canon

===== CHARACTERS =====
$Characters

===== CURRENT SCENE TASK =====
$SceneTask
"@

if ($Context) {
    $UserPrompt += @"

===== PREVIOUS APPROVED CONTEXT =====
以下内容仅用于衔接语气、人物位置和前文状态，不得重复大段复述：
$Context
"@
}

$Payload = @{
    model = $Model
    stream = $false
    think = $false
    keep_alive = "10m"
    messages = @(
        @{
            role = "system"
            content = $SystemPrompt
        },
        @{
            role = "user"
            content = $UserPrompt
        }
    )
    options = @{
        temperature = 0.85
        top_p = 0.9
        repeat_penalty = 1.05
        num_ctx = 32768
    }
}

$Json = $Payload | ConvertTo-Json -Depth 8

Write-Host "Running local Qwen..." -ForegroundColor Cyan
Write-Host "Model   : $Model"
Write-Host "Chapter : $Chapter"
Write-Host "Scene   : $Scene"

$Response = Invoke-RestMethod `
    -Method Post `
    -Uri "http://localhost:11434/api/chat" `
    -ContentType "application/json; charset=utf-8" `
    -Body ([System.Text.Encoding]::UTF8.GetBytes($Json))

$Content = $Response.message.content
if ([string]::IsNullOrWhiteSpace($Content)) {
    throw "Qwen returned empty content."
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
Set-Content -Path $OutputPath -Value $Content -Encoding UTF8

Write-Host "" 
Write-Host "Done." -ForegroundColor Green
Write-Host "Output: $OutputPath" -ForegroundColor Green
Write-Host ""
Write-Host "Next: submit this Qwen output to ChatGPT for review. ChatGPT should review it, not rewrite it directly." -ForegroundColor Yellow
