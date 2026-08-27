param(
    [Parameter(Mandatory = $true)]
    [string]$Chapter,

    [Parameter(Mandatory = $true)]
    [int]$Scene,

    [string]$Volume = "V01",
    [string]$Model = "",
    [string]$ContextFile = "",
    [string]$RevisionFile = "",
    [string]$BaseDraftFile = "",
    [int]$RevisionRound = 0,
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

$OutputStem = if ($RevisionRound -gt 0) {
    "{0}_S{1}_R{2}" -f $Chapter, $Scene, $RevisionRound
}
else {
    "{0}_S{1}" -f $Chapter, $Scene
}

$OutputPath = Join-Path $OutputDir ("{0}.md" -f $OutputStem)
$MetaPath = Join-Path $OutputDir ("{0}.meta.json" -f $OutputStem)

foreach ($Path in @($CanonPath, $CharactersPath, $TaskPath, $PromptPath)) {
    if (-not (Test-Path $Path)) {
        throw "Required file not found: $Path"
    }
}

function Resolve-RepoPath {
    param([string]$PathValue)

    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return ""
    }

    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return $PathValue
    }

    return (Join-Path $RepoRoot $PathValue)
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

    $Model = [string]$Match.name
}

$ShowPayload = @{ model = [string]$Model } | ConvertTo-Json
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

$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Canon = [System.IO.File]::ReadAllText($CanonPath, $Utf8)
$Characters = [System.IO.File]::ReadAllText($CharactersPath, $Utf8)
$TaskAll = [System.IO.File]::ReadAllText($TaskPath, $Utf8)
$SystemPrompt = [System.IO.File]::ReadAllText($PromptPath, $Utf8)

$Blocks = [regex]::Split($TaskAll, '(?m)^\s*---\s*$')
$SceneBlocks = @(
    $Blocks |
        Select-Object -Skip 1 |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)

if ($Scene -lt 1 -or $Scene -gt $SceneBlocks.Count) {
    $Preview = (($TaskAll -split "`r?`n") | Select-Object -First 24) -join "`n"
    throw "Scene $Scene was not found in $TaskPath. Parsed scene block count: $($SceneBlocks.Count).`n`nTask preview:`n$Preview"
}

$SceneTask = [string]$SceneBlocks[$Scene - 1].Trim()
$SceneHeading = (($SceneTask -split "`r?`n") | Where-Object { $_ -match '^#\s' } | Select-Object -First 1)
if ([string]::IsNullOrWhiteSpace($SceneHeading)) {
    $SceneHeading = "Scene $Scene"
}
else {
    $SceneHeading = [string]$SceneHeading.Trim()
}

$Context = ""
if ($ContextFile) {
    $ResolvedContext = Resolve-RepoPath $ContextFile

    if (-not (Test-Path $ResolvedContext)) {
        throw "Context file not found: $ResolvedContext"
    }

    $Context = [System.IO.File]::ReadAllText($ResolvedContext, $Utf8)
    if ($Context.Length -gt 5000) {
        $Context = $Context.Substring($Context.Length - 5000)
    }
}

$RevisionText = ""
$BaseDraft = ""
$ResolvedRevisionFile = ""
$ResolvedBaseDraftFile = ""

if ($RevisionFile) {
    if ($RevisionRound -lt 1) {
        throw "RevisionFile requires RevisionRound >= 1."
    }
    if ([string]::IsNullOrWhiteSpace($BaseDraftFile)) {
        throw "RevisionFile requires BaseDraftFile."
    }

    $ResolvedRevisionFile = Resolve-RepoPath $RevisionFile
    $ResolvedBaseDraftFile = Resolve-RepoPath $BaseDraftFile

    if (-not (Test-Path $ResolvedRevisionFile)) {
        throw "Revision file not found: $ResolvedRevisionFile"
    }
    if (-not (Test-Path $ResolvedBaseDraftFile)) {
        throw "Base draft file not found: $ResolvedBaseDraftFile"
    }

    $RevisionText = [System.IO.File]::ReadAllText($ResolvedRevisionFile, $Utf8)
    $BaseDraft = [System.IO.File]::ReadAllText($ResolvedBaseDraftFile, $Utf8)
}
elseif ($RevisionRound -gt 0 -or $BaseDraftFile) {
    throw "RevisionRound/BaseDraftFile cannot be used without RevisionFile."
}

$UserPrompt = [string]@"
Use the following canon and character files only as constraints. Do not summarize or copy them into the prose.

===== PROJECT CANON =====
$Canon

===== CHARACTERS =====
$Characters

===== CURRENT SCENE TASK =====
$SceneTask
"@

if ($Context) {
    $UserPrompt += [string]@"

===== PREVIOUS APPROVED CONTEXT =====
Use this only for continuity of position, tone, and state. Do not repeat it at length.
$Context
"@
}

if ($RevisionText) {
    $UserPrompt += [string]@"

===== ORIGINAL DRAFT TO REVISE =====
$BaseDraft

===== REVISION INSTRUCTIONS =====
$RevisionText

This is a revision pass. Produce a complete replacement draft for the current scene. Preserve valid material only when it still satisfies the current scene task, canon, and revision instructions. Do not explain the changes. Output prose only.
"@
}

if ($SystemPrompt -isnot [string]) {
    throw "System prompt is not a string. Actual type: $($SystemPrompt.GetType().FullName)"
}
if ($UserPrompt -isnot [string]) {
    throw "User prompt is not a string. Actual type: $($UserPrompt.GetType().FullName)"
}

$Payload = [ordered]@{
    model = [string]$Model
    system = [string]$SystemPrompt
    prompt = [string]$UserPrompt
    stream = $false
    keep_alive = "10m"
    options = [ordered]@{
        temperature = $Temperature
        top_p = $TopP
        top_k = $TopK
        min_p = $MinP
        repeat_penalty = $RepeatPenalty
        num_ctx = $NumCtx
        num_predict = $NumPredict
    }
}

$Json = $Payload | ConvertTo-Json -Depth 6

Write-Host "Running local Qwen..." -ForegroundColor Cyan
Write-Host "Ollama        : $OllamaBaseUrl"
Write-Host "API           : /api/generate"
Write-Host "Model         : $Model"
Write-Host "Quantization  : $($ModelInfo.details.quantization_level)"
Write-Host "Chapter       : $Chapter"
Write-Host "Scene         : $Scene"
Write-Host "Scene heading : $SceneHeading"
Write-Host "Context       : $NumCtx"
Write-Host "Temperature   : $Temperature"
Write-Host "TopP / TopK   : $TopP / $TopK"
Write-Host "RepeatPenalty : $RepeatPenalty"
if ($RevisionText) {
    Write-Host "Revision      : R$RevisionRound"
    Write-Host "Base draft    : $ResolvedBaseDraftFile"
    Write-Host "Review file   : $ResolvedRevisionFile"
}

$StartedAt = Get-Date
try {
    $Response = Invoke-RestMethod `
        -Method Post `
        -Uri "$OllamaBaseUrl/api/generate" `
        -ContentType "application/json; charset=utf-8" `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($Json))
}
catch {
    throw "Ollama generate request failed: $($_.Exception.Message)"
}
$FinishedAt = Get-Date

$Content = [string]$Response.response
if ([string]::IsNullOrWhiteSpace($Content)) {
    throw "Qwen returned empty content."
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
[System.IO.File]::WriteAllText($OutputPath, $Content, $Utf8)

$Meta = [ordered]@{
    volume = $Volume
    chapter = $Chapter
    scene = $Scene
    scene_heading = $SceneHeading
    revision_round = $RevisionRound
    revision_file = $ResolvedRevisionFile
    base_draft_file = $ResolvedBaseDraftFile
    model = $Model
    parameter_size = $ModelInfo.details.parameter_size
    quantization = $ModelInfo.details.quantization_level
    ollama_base_url = $OllamaBaseUrl
    api = "/api/generate"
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

$MetaJson = $Meta | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($MetaPath, $MetaJson, $Utf8)

Write-Host ""
Write-Host "Done." -ForegroundColor Green
Write-Host "Output : $OutputPath" -ForegroundColor Green
Write-Host "Meta   : $MetaPath" -ForegroundColor Green
Write-Host ""
Write-Host "Next: submit this Qwen output to ChatGPT for review. ChatGPT should review it, not rewrite it directly." -ForegroundColor Yellow
