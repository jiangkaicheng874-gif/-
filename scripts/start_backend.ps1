# 一键启动后端：虚拟环境(失败则退回全局) → 装依赖 → 生成演示数据 → 起服务
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$backend = Join-Path $root 'backend'
$venvPython = Join-Path $backend '.venv\Scripts\python.exe'
Set-Location $backend

# Web 预览（Edge）需要跨域许可；端口固定 8080 以便这里精确放行
$env:APP_CORS_ORIGINS = 'http://localhost:8080,http://127.0.0.1:8080'

Write-Host ''
Write-Host '[1/4] 准备 Python 环境' -ForegroundColor Cyan

$useVenv = $false
if (Test-Path $venvPython) {
    & $venvPython -m pip --version 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $useVenv = $true }
}
if (-not $useVenv) {
    Write-Host '      正在创建 .venv ...'
    & py -m venv .venv 2>$null | Out-Null
    if (Test-Path $venvPython) {
        & $venvPython -m pip --version 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { $useVenv = $true }
    }
}

if ($useVenv) {
    $python = $venvPython
    Write-Host '      使用虚拟环境 .venv' -ForegroundColor DarkGray
} else {
    $python = 'py'
    Write-Host '      虚拟环境不可用，改用系统 Python（依赖装到全局）' -ForegroundColor Yellow
}

Write-Host '[2/4] 安装依赖' -ForegroundColor Cyan
& $python -m pip install --disable-pip-version-check -i https://pypi.tuna.tsinghua.edu.cn/simple -r (Join-Path $backend 'requirements.txt')
if ($LASTEXITCODE -ne 0) {
    Write-Host '      清华源失败，改用官方源重试' -ForegroundColor Yellow
    & $python -m pip install --disable-pip-version-check -r (Join-Path $backend 'requirements.txt')
}
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host 'XXX 依赖安装失败，把上面的红色报错发给我' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

Write-Host '[3/4] 生成演示数据' -ForegroundColor Cyan
& $python -m flask --app app seed-demo
if ($LASTEXITCODE -ne 0) {
    Write-Host 'XXX seed-demo 失败' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

Write-Host ''
Write-Host '[4/4] 启动后端... 看到 Running on http://127.0.0.1:8000 就成功了' -ForegroundColor Green
Write-Host '      这个窗口不要关！停止按 Ctrl+C' -ForegroundColor Yellow
Write-Host ''
& $python -m flask --app app run --host 127.0.0.1 --port 8000
