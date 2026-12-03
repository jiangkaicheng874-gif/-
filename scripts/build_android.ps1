# 直接调用 gradlew 编译，并把完整日志存到 scripts\out\build.log
# 用途：flutter run 卡住时，用来看它到底卡在下载哪个依赖
$ErrorActionPreference = 'Continue'
chcp 65001 | Out-Null
$root = Split-Path -Parent $PSScriptRoot
$android = Join-Path $root 'mobile\android'
$outDir = Join-Path $root 'scripts\out'
New-Item -ItemType Directory -Force $outDir | Out-Null
$log = Join-Path $outDir 'build.log'

$env:JAVA_HOME = 'D:\android studio\jbr'
# 把 Gradle 的网络超时压短：卡住时能快速报错，而不是无限等
$env:GRADLE_OPTS = '-Dorg.gradle.internal.http.connectionTimeout=15000 -Dorg.gradle.internal.http.socketTimeout=15000'

Set-Location $android
Write-Host ''
Write-Host '开始编译，日志同时写入:' $log -ForegroundColor Cyan
Write-Host '如果卡住不动，把 build.log 的尾部发给对方即可' -ForegroundColor DarkGray
Write-Host ''

& .\gradlew.bat assembleDebug --console=plain --info --stacktrace 2>&1 | Tee-Object -FilePath $log

Write-Host ''
Write-Host ('结束，退出码 ' + $LASTEXITCODE) -ForegroundColor Yellow
