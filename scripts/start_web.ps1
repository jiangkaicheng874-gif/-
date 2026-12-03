# 在 Edge 浏览器里预览界面：不需要 Gradle / Android 工具链
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$mobile = Join-Path $root 'mobile'
$port = 8080
Set-Location $mobile

Write-Host ''
$flutter = 'flutter'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    if (Test-Path 'D:\flutter\bin\flutter.bat') { $flutter = 'D:\flutter\bin\flutter.bat' }
}

Write-Host "[1/4] 释放 $port 端口（上次没退干净的进程）" -ForegroundColor Cyan
$listeners = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
if ($listeners) {
    foreach ($l in $listeners) {
        try {
            Stop-Process -Id $l.OwningProcess -Force -ErrorAction Stop
            Write-Host "      已结束占用进程 $($l.OwningProcess)" -ForegroundColor Yellow
        } catch {
            Write-Host "      无法结束进程 $($l.OwningProcess)，请手动关闭" -ForegroundColor Red
        }
    }
    Start-Sleep -Seconds 2
} else {
    Write-Host '      端口空闲' -ForegroundColor DarkGray
}

Write-Host '[2/4] 检查后端' -ForegroundColor Cyan
try {
    $health = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/api/v1/health' -TimeoutSec 5
    Write-Host ('      后端正常，ai_mode=' + $health.data.ai_mode) -ForegroundColor Green
} catch {
    Write-Host '      警告：连不上 127.0.0.1:8000，登录会失败' -ForegroundColor Yellow
}

Write-Host '[3/4] 拉依赖（改了 pubspec 后必须走这步）' -ForegroundColor Cyan
& $flutter pub get
if ($LASTEXITCODE -ne 0) {
    Write-Host 'XXX pub get 失败，把上面的报错发给我' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

Write-Host ''
Write-Host "[4/4] 启动 Web 预览（http://localhost:$port）" -ForegroundColor Green
Write-Host '      改代码按 r 热重载，R 热重启，q 退出（别直接叉窗口）' -ForegroundColor Yellow
Write-Host ''
& $flutter run -d edge --web-port $port
