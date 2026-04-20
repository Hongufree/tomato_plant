$ErrorActionPreference = "Stop"

$ModelHealthUrl = "http://127.0.0.1:8000/health"
$ModelGenerateUrl = "http://127.0.0.1:8000/generate"
$BackendGenerateUrl = "http://127.0.0.1:8080/chat/generate"
$PromptEncoded = "%E7%95%AA%E8%8C%84%E5%B8%B8%E7%94%A8%E7%9A%84%E7%A7%8D%E6%A4%8D%E6%8A%80%E6%9C%AF%EF%BC%8C%E8%AF%B7%E7%94%A8%E5%A4%A7%E6%A8%A1%E5%9E%8B%E7%AE%80%E8%A6%81%E5%9B%9E%E7%AD%94"

function Write-Step {
    param([string]$Message)
    Write-Host ""
    Write-Host "==== $Message ====" -ForegroundColor Cyan
}

function Invoke-TimedRequest {
    param(
        [string]$Name,
        [string]$Uri,
        [int]$TimeoutSec = 180
    )

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Uri -TimeoutSec $TimeoutSec
        $watch.Stop()
        Write-Host "[OK] $Name returned in $([math]::Round($watch.Elapsed.TotalSeconds, 2))s" -ForegroundColor Green
        return $response
    }
    catch {
        $watch.Stop()
        Write-Host "[FAIL] $Name failed after $([math]::Round($watch.Elapsed.TotalSeconds, 2))s" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        throw
    }
}

Write-Step "1. Check model service health"
$healthResponse = Invoke-TimedRequest -Name "8000 /health" -Uri $ModelHealthUrl -TimeoutSec 20
$health = $healthResponse.Content | ConvertFrom-Json

Write-Host "text_use_llm      : $($health.text_use_llm)"
Write-Host "text_model_loaded : $($health.text_model_loaded)"
Write-Host "text_model_device : $($health.text_model_device)"
Write-Host "cuda_available    : $($health.cuda_available)"
Write-Host "device_name       : $($health.device_name)"
Write-Host "text_max_length   : $($health.text_max_length)"
Write-Host "image_use_llm     : $($health.image_use_llm)"
Write-Host "detect_device     : $($health.detect_device)"

if ($health.text_use_llm -ne $true) {
    throw "Text QA is not using the large model. Expected text_use_llm=true."
}

if ($health.text_model_device -ne "cuda") {
    throw "Text model is not running on GPU. Expected text_model_device=cuda."
}

if ($health.text_model_loaded -ne $true) {
    Write-Host "[WARN] Text model is not loaded yet. The first generate request may wait for model loading." -ForegroundColor Yellow
}

Write-Step "2. Test direct large-model API on port 8000"
$modelResponse = Invoke-TimedRequest -Name "8000 /generate" -Uri "$ModelGenerateUrl`?prompt=$PromptEncoded" -TimeoutSec 240
$modelJson = $modelResponse.Content | ConvertFrom-Json

if ([string]::IsNullOrWhiteSpace($modelJson.generated_text)) {
    throw "8000 /generate returned empty generated_text."
}

Write-Host ""
Write-Host "8000 answer preview:" -ForegroundColor Yellow
Write-Host ($modelJson.generated_text.Substring(0, [Math]::Min(300, $modelJson.generated_text.Length)))

Write-Step "3. Test backend forwarding API on port 8080"
$backendResponse = Invoke-TimedRequest -Name "8080 /chat/generate" -Uri "$BackendGenerateUrl`?prompt=$PromptEncoded" -TimeoutSec 300
$backendJson = $backendResponse.Content | ConvertFrom-Json

if ($backendJson.code -ne 100) {
    throw "Backend returned non-success code: code=$($backendJson.code), msg=$($backendJson.msg)"
}

if ([string]::IsNullOrWhiteSpace($backendJson.data)) {
    throw "Backend returned empty data."
}

Write-Host ""
Write-Host "8080 answer preview:" -ForegroundColor Yellow
Write-Host ($backendJson.data.Substring(0, [Math]::Min(300, $backendJson.data.Length)))

Write-Step "Result"
Write-Host "[PASS] Large-model QA is enabled, loaded on GPU, and backend forwarding works." -ForegroundColor Green
