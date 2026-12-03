# 一键跑前端：找 flutter → 检查后端 → pub get → flutter run
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$mobile = Join-Path $root 'mobile'
Set-Location $mobile

Write-Host ''
$flutter = 'flutter'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    if (Test-Path 'D:\flutter\bin\flutter.bat') {
        $flutter = 'D:\flutter\bin\flutter.bat'
        Write-Host '      当前窗口 PATH 里没有 flutter，直接用 D:\flutter\bin\flutter.bat' -ForegroundColor Yellow
    } else {
        Write-Host 'XXX 找不到 flutter，请确认已解压到 D:\flutter' -ForegroundColor Red
        Read-Host '按回车退出'
        exit 1
    }
}

Write-Host '[0/3] 检查后端' -ForegroundColor Cyan
try {
    $health = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/api/v1/health' -TimeoutSec 5
    Write-Host ('      后端正常，ai_mode=' + $health.data.ai_mode) -ForegroundColor Green
} catch {
    Write-Host '      警告：连不上 http://127.0.0.1:8000 —— App 登录会失败' -ForegroundColor Yellow
    Write-Host '            请先在另一个窗口运行 start_backend.ps1' -ForegroundColor Yellow
}

Write-Host '[1/3] flutter pub get' -ForegroundColor Cyan
& $flutter pub get
if ($LASTEXITCODE -ne 0) {
    Write-Host 'XXX pub get 失败，把上面的报错发给我' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

Write-Host '[2/3] 可用设备' -ForegroundColor Cyan
& $flutter devices

Write-Host '[3/3] flutter run（首次编译 5-15 分钟）' -ForegroundColor Green
Write-Host ''
& $flutter run
