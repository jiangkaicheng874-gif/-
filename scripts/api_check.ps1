# 接口自检：不经过前端，直接按前端的调用顺序打一遍后端
$ErrorActionPreference = 'Stop'
$base = 'http://127.0.0.1:8000/api/v1'
$ok = 0
$fail = 0

function Step($name, $script) {
    try {
        & $script
        Write-Host ("  [OK]   " + $name) -ForegroundColor Green
        $script:ok++
    } catch {
        Write-Host ("  [FAIL] " + $name + "  -> " + $_.Exception.Message) -ForegroundColor Red
        $script:fail++
    }
}

Write-Host ''
Write-Host '=== 不懂同学 · 接口自检 ===' -ForegroundColor Cyan
Write-Host ''

$tokenStudent = $null
$tokenTeacher = $null
$assignmentId = $null

Step 'GET /health' {
    $r = Invoke-RestMethod -Uri "$base/health" -TimeoutSec 8
    if ($r.data.status -ne 'ok') { throw 'status 不是 ok' }
    Write-Host ("         ai_mode=" + $r.data.ai_mode) -ForegroundColor DarkGray
}

Step 'POST /auth/login  学生 demo_student' {
    $body = @{ username = 'demo_student'; password = 'Demo123456' } | ConvertTo-Json
    $r = Invoke-RestMethod -Uri "$base/auth/login" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 8
    if (-not $r.data.access_token) { throw '没拿到 access_token' }
    if ($r.data.user.role -ne 'student') { throw 'role 不是 student' }
    $script:tokenStudent = $r.data.access_token
    Write-Host ("         用户名=" + $r.data.user.display_name + " 角色=" + $r.data.user.role) -ForegroundColor DarkGray
}

Step 'GET /auth/me  学生' {
    $r = Invoke-RestMethod -Uri "$base/auth/me" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    if (-not $r.data.id) { throw '返回里没有 id' }
}

Step 'GET /assignments  学生（作业列表）' {
    $r = Invoke-RestMethod -Uri "$base/assignments" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    $list = @($r.data)
    if ($list.Count -eq 0) { throw '作业列表是空的（没跑 seed-demo？）' }
    $script:assignmentId = $list[0].id
    Write-Host ("         共 " + $list.Count + " 条，第一条：" + $list[0].title) -ForegroundColor DarkGray
    foreach ($k in @('id','class_id','course_id','title','question','requirements','published_at')) {
        if (-not ($list[0].PSObject.Properties.Name -contains $k)) { throw ("缺字段 " + $k) }
    }
}

Step 'GET /assignments/{id}  作业详情' {
    $r = Invoke-RestMethod -Uri "$base/assignments/$assignmentId" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    if ($r.data.id -ne $assignmentId) { throw 'id 对不上' }
}

Step 'GET /lesson-plan  首次应为 null' {
    $r = Invoke-RestMethod -Uri "$base/assignments/$assignmentId/lesson-plan" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    Write-Host ("         data = " + ($(if ($null -eq $r.data) { 'null' } else { '有内容' }))) -ForegroundColor DarkGray
}

Step 'PUT /lesson-plan  保存教案' {
    $body = @{ content = ('自检写入 ' + (Get-Date -Format 'HH:mm:ss')) } | ConvertTo-Json -Compress
    $r = Invoke-RestMethod -Uri "$base/assignments/$assignmentId/lesson-plan" -Method Put -Body $body -ContentType 'application/json; charset=utf-8' -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    if (-not $r.data.content) { throw '返回没有 content' }
    if (-not $r.data.updated_at) { throw '返回没有 updated_at（前端要显示"上次保存"）' }
}

Step 'GET /lesson-plan  读回来应一致' {
    $r = Invoke-RestMethod -Uri "$base/assignments/$assignmentId/lesson-plan" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8
    if (-not $r.data.content) { throw '读回来是空的' }
    Write-Host ("         内容=" + $r.data.content) -ForegroundColor DarkGray
}

Step 'POST /auth/login  教师 demo_teacher' {
    $body = @{ username = 'demo_teacher'; password = 'Demo123456' } | ConvertTo-Json
    $r = Invoke-RestMethod -Uri "$base/auth/login" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 8
    if ($r.data.user.role -ne 'teacher') { throw 'role 不是 teacher' }
    $script:tokenTeacher = $r.data.access_token
}

Step 'GET /assignments/{id}/progress  教师看进度' {
    $r = Invoke-RestMethod -Uri "$base/assignments/$assignmentId/progress" -Headers @{ Authorization = "Bearer $tokenTeacher" } -TimeoutSec 8
    $rows = @($r.data)
    if ($rows.Count -eq 0) { throw '进度列表是空的' }
    foreach ($row in $rows) {
        if (-not ($row.PSObject.Properties.Name -contains 'status')) { throw '缺 status 字段' }
        if ($row.status -notin @('not_started','plan_saved','in_progress','completed')) {
            throw ("未知状态 " + $row.status)
        }
    }
    Write-Host ("         " + $rows.Count + " 人：" + (($rows | ForEach-Object { $_.display_name + '=' + $_.status }) -join ', ')) -ForegroundColor DarkGray
}

Step '权限：学生不能看 progress（应 403）' {
    try {
        Invoke-RestMethod -Uri "$base/assignments/$assignmentId/progress" -Headers @{ Authorization = "Bearer $tokenStudent" } -TimeoutSec 8 | Out-Null
    } catch {
        $code = $_.Exception.Response.StatusCode.value__
        if ($code -eq 403) { return } else { throw ("期望 403，实际 " + $code) }
    }
    throw '学生竟然拿到了进度数据'
}

Write-Host ''
Write-Host ("=== 结果：通过 $ok 项，失败 $fail 项 ===") -ForegroundColor $(if ($fail -eq 0) { 'Green' } else { 'Red' })
Write-Host ''
Read-Host '按回车关闭'
