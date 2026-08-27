param(
    [Parameter(Mandatory = $true)]
    [string]$Chapter,

    [Parameter(Mandatory = $true)]
    [int]$Scene,

    [string]$Volume = "V01",

    [string]$Model = "",

    [string]$ContextFile = "",

    [int]$NumCtx = 65536,

    [double]$Temperature = 0.7,

    [double]$TopP = 0.8,

    [int]$TopK = 20,

    [double]$MinP = 0.0,

    [double]$RepeatPenalty = 1.05,

    [int]$NumPredict = 2200,

    [string]$OllamaBaseUrl = "http://127.0.0.1:11434"
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$CanonPath = Join-Path $RepoRoot "canon\PROJECT_CANON.md"
$CharactersPath = Join-Path $RepoRoot "canon\CHARACTERS.md"
$TaskPath = Join-Path $RepoRoot ("tasks\{0}\{1}.md" -f $Volume, $Chapter)
$OutputDir = Join-Path $RepoRoot ("qwen_output\{0}" -f $Volume)
$OutputPath = Join-Path $OutputDir ("{0}_S{1}.md" -f $Chapter, $Scene)
$MetaPath = Join-Path $OutputDir ("{0}_S{1}.meta.json" -f $Chapter, $Scene)

foreach ($Path in @($CanonPath, $CharactersPath, $TaskPath)) {
    if (-not (Test-Path $Path)) {
        throw "Required file not found: $Path"
    }
}

try {
    $Tags = Invoke-RestMethod -Method Get -Uri "$OllamaBaseUrl/api/tags"
}
catch {
    throw "Cannot connect to Ollama at $OllamaBaseUrl. Confirm Ollama is running and port 11434 is listening."
}

if ([string]::IsNullOrWhiteSpace($Model)) {
    # 优先匹配用户当前实际使用的模型标签。
    $Match = $Tags.models |
        Where-Object { $_.name -eq 'qwen3:30b-instruct' -or $_.model -eq 'qwen3:30b-instruct' } |
        Select-Object -First 1

    if (-not $Match) {
        $Match = $Tags.models |
            Where-Object {
                $_.name -match '(?i)qwen3.*30b.*instruct' -or
                $_.model -match '(?i)qwen3.*30b.*instruct'
            } |
            Select-Object -First 1
    }

    if (-not $Match) {
        $Available = ($Tags.models | ForEach-Object { $_.name }) -join "`n  - "
        throw "Could not auto-detect the local Qwen 30B Instruct model. Run 'ollama list' and pass the exact tag with -Model. Available models:`n  - $Available"
    }

    $Model = $Match.name
}

$ShowPayload = @{ model = $Model } | ConvertTo-Json
try {
    $ModelInfo = Invoke-RestMethod `
        -Method Post `
        -Uri "$OllamaBaseUrl/api/show" `
        -ContentType "application/json; charset=utf-8" `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($ShowPayload))
}
catch {
    throw "Ollama model '$Model' was not found. Run 'ollama list' and pass the exact tag with -Model."
}

$Canon = Get-Content $CanonPath -Raw -Encoding UTF8
$Characters = Get-Content $CharactersPath -Raw -Encoding UTF8
$TaskAll = Get-Content $TaskPath -Raw -Encoding UTF8

# Robust scene parsing. Supports headings such as:
#   # 场景1：意识归来
#   ## 场景 1: 意识归来
# and does not depend on an exact literal marker.
$SceneHeaderPattern = "(?m)^#{1,6}\s*场景\s*$Scene(?:\s*[:：\-—]\s*[^\r\n]*)?\s*$"
$SceneHeaderMatch = [regex]::Match($TaskAll, $SceneHeaderPattern)

if (-not $SceneHeaderMatch.Success) {
    $DetectedHeadings = [regex]::Matches($TaskAll, "(?m)^#{1,6}\s*场景[^\r\n]*$") |
        ForEach-Object { $_.Value.Trim() }

    $HeadingText = if ($DetectedHeadings.Count -gt 0) {
        ($DetectedHeadings -join "`n  - ")
    }
    else {
        "(none detected)"
    }

    throw "Scene $Scene was not found in $TaskPath. Detected scene headings:`n  - $HeadingText"
}

$SceneStart = $SceneHeaderMatch.Index
$AfterCurrentHeader = $SceneHeaderMatch.Index + $SceneHeaderMatch.Length
$RemainingTask = $TaskAll.Substring($AfterCurrentHeader)
$NextSceneHeaderMatch = [regex]::Match(
    $RemainingTask,
    "(?m)^#{1,6}\s*场景\s*\d+(?:\s*[:：\-—]\s*[^\r\n]*)?\s*$"
)

if ($NextSceneHeaderMatch.Success) {
    $SceneEnd = $AfterCurrentHeader + $NextSceneHeaderMatch.Index
    $SceneTask = $TaskAll.Substring($SceneStart, $SceneEnd - $SceneStart).Trim()
}
else {
    $SceneTask = $TaskAll.Substring($SceneStart).Trim()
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

    # 只取上一场景末尾，避免把整个历史正文不断叠加进上下文。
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
9. 避免反复使用同一种句式、比喻和总结句；不要为了华丽而堆砌形容词。
10. 若多个约束同时存在，以“当前场景任务 > 人物设定 > Project Canon”的具体程度执行；任何内容都不得违反 Project Canon。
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
        temperature = $Temperature
        top_p = $TopP
        top_k = $TopK
        min_p = $MinP
        repeat_penalty = $RepeatPenalty
        num_ctx = $NumCtx
        num_predict = $NumPredict
    }
}

$Json = $Payload | ConvertTo-Json -Depth 8

Write-Host "Running local Qwen..." -ForegroundColor Cyan
Write-Host "Ollama        : $OllamaBaseUrl"
Write-Host "Model         : $Model"
Write-Host "Quantization  : $($ModelInfo.details.quantization_level)"
Write-Host "Chapter       : $Chapter"
Write-Host "Scene         : $Scene"
Write-Host "Context       : $NumCtx"
Write-Host "Temperature   : $Temperature"
Write-Host "TopP / TopK   : $TopP / $TopK"
Write-Host "RepeatPenalty : $RepeatPenalty"

$StartedAt = Get-Date
$Response = Invoke-RestMethod `
    -Method Post `
    -Uri "$OllamaBaseUrl/api/chat" `
    -ContentType "application/json; charset=utf-8" `
    -Body ([System.Text.Encoding]::UTF8.GetBytes($Json))
$FinishedAt = Get-Date

$Content = $Response.message.content
if ([string]::IsNullOrWhiteSpace($Content)) {
    throw "Qwen returned empty content."
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
Set-Content -Path $OutputPath -Value $Content -Encoding UTF8

$Meta = [ordered]@{
    volume = $Volume
    chapter = $Chapter
    scene = $Scene
    model = $Model
    parameter_size = $ModelInfo.details.parameter_size
    quantization = $ModelInfo.details.quantization_level
    ollama_base_url = $OllamaBaseUrl
    num_ctx = $NumCtx
    temperature = $Temperature
    top_p = $TopP
    top_k = $TopK
    min_p = $MinP
    repeat_penalty = $RepeatPenalty
    num_predict = $NumPredict
    started_at = $StartedAt.ToString("o")
    finished_at = $FinishedAt.ToString("o")
    elapsed_seconds = [math]::Round(($FinishedAt - $StartedAt).TotalSeconds, 2)
    prompt_eval_count = $Response.prompt_eval_count
    eval_count = $Response.eval_count
    prompt_eval_duration_ns = $Response.prompt_eval_duration
    eval_duration_ns = $Response.eval_duration
    output_file = $OutputPath
}

$Meta | ConvertTo-Json -Depth 6 | Set-Content -Path $MetaPath -Encoding UTF8

Write-Host ""
Write-Host "Done." -ForegroundColor Green
Write-Host "Output : $OutputPath" -ForegroundColor Green
Write-Host "Meta   : $MetaPath" -ForegroundColor Green
Write-Host ""
Write-Host "Next: submit this Qwen output to ChatGPT for review. ChatGPT should review it, not rewrite it directly." -ForegroundColor Yellow
