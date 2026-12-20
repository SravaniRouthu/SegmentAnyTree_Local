# SegmentAnyTree - one-shot universal runner (GPU auto-select + CPU fallback).
# Applies runtime_overlays at startup so PredInstance works on any Hub digest
# (including late-June rev~9) via SAT_INSTANCE_DIST_TH=0 + score-gate patch.
#
# Usage:
#   .\run_sat_once.ps1
#   .\run_sat_once.ps1 -ForceCpu
#   .\run_sat_once.ps1 -ForceRerun
#   .\run_sat_once.ps1 -InputDir 'C:/data/in' -OutputDir 'C:/data/out'

param(
    [string]$InputDir = 'C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/input',
    [string]$OutputDir = 'C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/output',
    [switch]$ForceCpu,
    [switch]$ForceRerun,
    [switch]$SkipPull
)

$ErrorActionPreference = 'Stop'

function Convert-WindowsPath([string]$Path) {
    return ($Path -replace '\\', '/')
}

$ROOT = Split-Path -Parent $MyInvocation.MyCommand.Path
$UNIVERSAL_IMAGE = 'rs3234/segmentanytree:universal'
$OVERLAYS = Join-Path $ROOT 'runtime_overlays'
$INNER = Join-Path $OVERLAYS 'docker_inner_run.sh'
if (-not (Test-Path $INNER)) {
    throw ("Missing {0} - run_sat_once.ps1 requires runtime_overlays/" -f $INNER)
}
foreach ($sh in (Get-ChildItem $OVERLAYS -Filter '*.sh' -File -ErrorAction SilentlyContinue)) {
    $t = [System.IO.File]::ReadAllText($sh.FullName) -replace "`r`n", "`n" -replace "`r", "`n"
    [System.IO.File]::WriteAllText($sh.FullName, $t, [System.Text.UTF8Encoding]::new($false))
}
$OVERLAY_M = Convert-WindowsPath $OVERLAYS

function Write-Step([string]$Msg) {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host " $Msg" -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
}

$INPUT_DIR = Convert-WindowsPath $InputDir
$OUTPUT_DIR = Convert-WindowsPath $OutputDir
$CHECKPOINT_DIR = Join-Path $INPUT_DIR 'checkpoints'
$CACHE_DIR = Join-Path $INPUT_DIR 'cache'

Write-Step 'SegmentAnyTree One-Shot Universal Run (runtime overlays)'

if (-not (Test-Path $INPUT_DIR)) {
    New-Item -ItemType Directory -Path $INPUT_DIR -Force | Out-Null
}

$lazFiles = Get-ChildItem -Path $INPUT_DIR -Filter '*.laz' -File -ErrorAction SilentlyContinue
if (-not $lazFiles) {
    $workRoot = Split-Path $INPUT_DIR -Parent
    $fallback = Join-Path $workRoot 'cleanlaz.laz'
    if (Test-Path $fallback) {
        Write-Host "[INFO] Copying $(Split-Path $fallback -Leaf) -> $INPUT_DIR" -ForegroundColor Yellow
        Copy-Item -Force $fallback (Join-Path $INPUT_DIR 'cleanlaz.laz')
        $lazFiles = Get-ChildItem -Path $INPUT_DIR -Filter '*.laz' -File
    }
}

if (-not $lazFiles) {
    throw "No .laz files in $INPUT_DIR (place cleanlaz.laz or other LAZ there)"
}

New-Item -ItemType Directory -Path $OUTPUT_DIR, $CACHE_DIR, $CHECKPOINT_DIR -Force | Out-Null

docker version | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Docker is not running.' }

if (-not $SkipPull) {
    Write-Step 'Step 1 - Pull universal image'
    docker pull $UNIVERSAL_IMAGE
    if ($LASTEXITCODE -ne 0) { throw "docker pull $UNIVERSAL_IMAGE failed" }
}
else {
    Write-Host '[SKIP] docker pull' -ForegroundColor Yellow
}

Write-Step 'Step 2 - Clear stale checkpoint markers'
# Cache/checkpoints live in-container (/tmp) on Windows to avoid bind-mount gpu/ path bugs.
Remove-Item -Recurse -Force $CACHE_DIR, $CHECKPOINT_DIR -ErrorAction SilentlyContinue

Write-Step 'Step 3 - Run inference pipeline'

$dockerArgs = @(
    'run', '--rm',
    '--memory', '16g',
    '--shm-size', '8g',
    '-e', 'WANDB_MODE=disabled',
    '-e', 'WANDB_SILENT=true',
    '-e', 'OMP_NUM_THREADS=1',
    '-e', 'SAT_INSTANCE_DIST_TH=0',
    '-e', 'SAT_OVERLAY_DIR=/sat_overlays',
    '-e', 'SAT_INPUT_CACHE=/tmp/sat_cache',
    '-e', 'SAT_INPUT_CHECKPOINTS=/tmp/sat_checkpoints',
    '-v', "${INPUT_DIR}:/input",
    '-v', "${OUTPUT_DIR}:/output",
    '-v', "${OVERLAY_M}:/sat_overlays:ro"
)

if ($ForceRerun) {
    $dockerArgs += @('-e', 'SAT_FORCE_RERUN=1')
}

if ($ForceCpu) {
    Write-Host '[MODE] CPU (forced)' -ForegroundColor Yellow
    $dockerArgs += @('-e', 'CUDA_VISIBLE_DEVICES=')
}
else {
    Write-Host '[MODE] Universal (GPU if available, else CPU)' -ForegroundColor Green
    $dockerArgs += @(
        '--gpus', 'all',
        '-e', 'NVIDIA_VISIBLE_DEVICES=all',
        '-e', 'NVIDIA_DRIVER_CAPABILITIES=compute,utility'
    )
}

$dockerArgs += @(
    '--entrypoint', 'bash',
    $UNIVERSAL_IMAGE,
    '/sat_overlays/docker_inner_run.sh',
    '/input',
    '/output',
    '/tmp/sat_temp'
)

& docker @dockerArgs
$exitCode = $LASTEXITCODE

Write-Step 'Step 4 - Verify outputs'

$outLaz = Get-ChildItem -Path $OUTPUT_DIR -Recurse -Filter '*_out.laz' -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending
if ($outLaz) {
    $outLaz | Select-Object -First 5 | Format-Table FullName, Length, LastWriteTime
    Write-Host '[OK] Run completed with output LAZ file(s).' -ForegroundColor Green

    $verify = Join-Path $ROOT 'verify_predinstance.ps1'
    if (Test-Path $verify) {
        & $verify -OutputDir $OutputDir -Image $UNIVERSAL_IMAGE
    }
    exit 0
}

Write-Host "[WARN] No *_out.laz in output. Container exit code: $exitCode" -ForegroundColor Yellow
if ($exitCode -eq 0) { exit 0 }
exit $exitCode
