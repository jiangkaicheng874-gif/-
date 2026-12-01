# 第一周联调接口

测验、学情报告、对照实验和智能体接入见 [第二周联调接口](WEEK2_API.md)。

以 `http://127.0.0.1:8000/api/v1` 为例。请求和响应使用 UTF-8 JSON。传入 JSON 时设置 `Content-Type: application/json`。登录后在受保护的接口上发送 `Authorization: Bearer <access_token>`。

```json
{"data":{"id":1,"username":"demo_teacher","display_name":"演示教师","role":"teacher"}}
```

```json
{"error":{"code":"not_found","message":"记录不存在。"}}
```

列表接口的 `data` 为数组。ID 是正整数，时间为 UTC ISO 8601 字符串，可空字段返回 `null`。`role` 在账号里是 `student` 或 `teacher`，在对话里沿用 Flutter 的 `user`（正在讲题的学生）、`student`（小知）、`teacher`（大老师）。

## 登录与教学管理

省略路径前缀 `/api/v1`。

| 方法与路径 | 访问权限 | 请求及返回的 `data` |
| --- | --- | --- |
| `GET /health` | 无需登录 | `{status, ai_mode}` |
| `POST /auth/login` | 无需登录 | 传 `{username, password}`，返回 `{access_token, token_type, expires_in, user}`。`expires_in` 单位为秒，默认 7 天 |
| `GET /auth/me` | 已登录 | 返回 `{id, username, display_name, role}` |
| `POST /auth/logout` | 已登录 | 撤销当前令牌，返回 `204` 和空响应体 |
| `GET /courses` | 师生 | 返回课程列表，课程含 `{id, title, teacher_id}` |
| `POST /courses` | 教师 | 传 `{title}`，`201` 返回创建的课程 |
| `GET /courses/{course_id}/classes` | 师生 | 返回班级列表，班级含 `{id, course_id, name}` |
| `POST /courses/{course_id}/classes` | 任课教师 | 传 `{name}`，`201` 返回班级 |
| `GET /classes/{class_id}/students` | 任课教师 | 返回该班学生账号列表 |
| `POST /classes/{class_id}/students` | 任课教师 | 传 `{username}`，添加已有学生账号。`201` 表示新增，`200` 表示已经在班 |
| `GET /assignments` | 师生 | 返回作业列表，支持 `?class_id=1`。作业按发布顺序倒序排列 |
| `POST /assignments` | 任课教师 | 传 `{class_id, title, question, requirements?, due_at?, knowledge_point_id?}`，`201` 返回已发布作业 |
| `GET /assignments/{assignment_id}` | 班内学生、任课教师 | 返回作业详情 |
| `GET /assignments/{assignment_id}/progress` | 任课教师 | 返回 `{student_id, display_name, plan_updated_at, status}` 列表。按阶段输出 `not_started`、`plan_saved`、`in_progress`、`completed` |

课程、班级、作业的查询范围由任课关系和学生班级成员关系确定。教师进度的 `completed` 表示讲题组学生至少结束过一次讲题会话，或常规组学生已提交常规作业。`due_at` 用于显示截止时间，可传 `2026-12-07T22:00:00+08:00`；第一周接口保存并返回该值。

```json
{
  "data": {
    "id": 1,
    "course_id": 1,
    "class_id": 1,
    "title": "协方差为零与独立性",
    "question": "为什么协方差为零，不一定代表两个随机变量独立？",
    "requirements": "保存教案，讲清定义并举例。",
    "knowledge_point_id": "cov-indep",
    "due_at": null,
    "published_at": "2026-12-01T11:00:00Z"
  }
}
```

`knowledge_point_id` 为 `cov-indep` 时，模拟讲题和提示围绕现有 Flutter 示例题。其他作业使用通用讲题规则。

## 教案与讲题会话

以下接口仅学生本人在可访问作业或自有会话内使用。

| 方法与路径 | 请求及返回的 `data` |
| --- | --- |
| `GET /assignments/{assignment_id}/lesson-plan` | 返回 `{assignment_id, student_id, content, updated_at}`，首次保存前返回 `null` |
| `PUT /assignments/{assignment_id}/lesson-plan` | 传 `{content}`，覆盖并返回教案。允许空字符串，最多 8000 字符 |
| `GET /assignments/{assignment_id}/sessions` | 返回本人在该作业的会话列表，最新会话排在最前 |
| `POST /assignments/{assignment_id}/sessions` | 可传 `{basis}`，省略请求体时默认为 `normal`，可取 `weak`、`normal`、`strong`。`201` 表示新建并写入开场白，`200` 表示继续已有会话 |
| `GET /sessions/{session_id}` | 返回会话详情 |
| `POST /sessions/{session_id}/finish` | 无需请求体，将会话标为完成并返回详情，可重复调用 |
| `GET /sessions/{session_id}/messages` | 返回按消息 ID 升序排列的历史，包括开场白和提示 |
| `POST /sessions/{session_id}/messages` | 传 `{request_id, text}`，`201` 返回 `[学生讲解消息, 小知回复消息]`。`text` 去除首尾空白后为 1–4000 字符 |
| `POST /sessions/{session_id}/hints` | 传 `{request_id}`，`201` 返回一条大老师提示。连续请求最多递进到第三级 |

会话对象含 `{id, assignment_id, student_id, basis, status, created_at, ended_at}`。`status` 为 `active` 或 `completed`。消息对象含 `{id, session_id, role, text, source, created_at}`。`source` 为 `user`、`system`、`mock` 或 `model`。

每次发送或请求提示时由前端生成新的 `request_id`（1–64 字符，例如 UUID），网络重试复用原 ID。请求已成功时，重试返回 `200` 和原消息。相同讲解 ID 对应不同文本时返回 `409 request_id_conflict`。若其他请求在生成回复期间更新了会话，返回 `409 session_changed`，可用同一 ID 重试。结束后发送新请求返回 `409 session_completed`。`502 tutor_unavailable` 表示模型回复未生成，本次讲解和回复均未写入数据库。

常见错误包括 `400 invalid_request`、`401 unauthenticated`、`401 invalid_credentials`、`403 forbidden` 和 `404 not_found`。资源不属于当前账号访问范围时按 `404` 处理。
