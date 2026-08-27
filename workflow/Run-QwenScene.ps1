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
$PromptPath = Join-Path $PSScriptRoot "QWEN_SYSTEM_PROMPT.txt"
$OutputDir = Join-Path $RepoRoot ("qwen_output\{0}" -f $Volume)
$OutputPath = Join-Path $OutputDir ("{0}_S{1}.md" -f $Chapter, $Scene)
$MetaPath = Join-Path $OutputDir ("{0}_S{1}.meta.json" -f $Chapter, $Scene)

foreach ($Path in @($CanonPath, $CharactersPath, $TaskPath, $PromptPath)) {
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
$SystemPrompt = Get-Content $PromptPath -Raw -Encoding UTF8

# Match top-level scene headings without embedding non-ASCII source text.
# Example shape: '# <text>1<full-width-colon><text>'
$SceneHeaderPattern = '(?m)^#\s*[^\r\n]*?(\d+)\s*(?:\uFF1A|:)[^\r\n]*$'
$AllSceneHeaders = [regex]::Matches($TaskAll, $SceneHeaderPattern)

$SceneHeaderMatch = $AllSceneHeaders |
    Where-Object { [int]$_.Groups[1].Value -eq $Scene } |
    Select-Object -First 1

if (-not $SceneHeaderMatch) {
    $Detected = $AllSceneHeaders |
        ForEach-Object { "SceneNumber=" + $_.Groups[1].Value + "; Heading=" + $_.Value.Trim() }

    $DetectedText = if ($Detected.Count -gt 0) {
        ($Detected -join "`n  - ")
    }
    else {
        "(none detected)"
    }

    $Preview = (($TaskAll -split "`r?`n") | Select-Object -First 20) -join "`n"
    throw "Scene $Scene was not found in $TaskPath. Detected top-level scene headings:`n  - $DetectedText`n`nTask preview:`n$Preview"
}

$NextSceneHeaderMatch = $AllSceneHeaders |
    Where-Object { $_.Index -gt $SceneHeaderMatch.Index } |
    Sort-Object Index |
    Select-Object -First 1

$SceneStart = $SceneHeaderMatch.Index
if ($NextSceneHeaderMatch) {
    $SceneEnd = $NextSceneHeaderMatch.Index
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
    if ($Context.Length -gt 5000) {
        $Context = $Context.Substring($Context.Length - 5000)
    }
}

$UserPrompt = @"
Use the following canon and character files only as constraints. Do not summarize or copy them into the prose.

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
Use this only for continuity of position, tone, and state. Do not repeat it at length.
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
Write-Host "Scene heading : $($SceneHeaderMatch.Value.Trim())"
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
    scene_heading = $SceneHeaderMatch.Value.Trim()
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
