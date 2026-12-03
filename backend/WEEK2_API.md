# 第二周联调接口

所有路径的前缀为 `/api/v1`。响应沿用第一周的 `{"data": ...}` 和 `{"error": {"code": ..., "message": ...}}`。受保护的端点使用 `Authorization: Bearer <access_token>`，JSON 请求使用 `Content-Type: application/json`。完整登录、发布作业和讲题接口见 [第一周联调接口](API.md)。

## 联调流程

1. 教师使用 `POST /assignments` 发布作业，再调用 `PUT /assignments/{id}/quiz/questions` 发布独立测验。
2. 对照实验作业由教师从 `GET /classes/{id}/students` 取得学生 ID，调用 `PUT /assignments/{id}/experiment` 分组。普通作业默认 `teaching`。
3. 学生通过 `GET /assignments/{id}/learning` 选择流程。`teaching` 组沿用教案、讲题和结束会话接口。`regular` 组开始并提交常规作业。`mode: null` 时提示等待教师分组。
4. 两组完成各自学习活动后调用同一测验的 `POST .../quiz/start` 和 `POST .../quiz/submit`。刷新或重新登录后可用 `GET .../quiz` 恢复题目或查看成绩。
5. 讲题结束后的评价可单独生成并重试。学生查看个人报告，教师查询班级汇总和组间比较。

## 学习模式与对照实验

下表中的 `{id}` 是作业 ID。

| 方法和路径 | 权限 | 请求及响应的 `data` |
| --- | --- | --- |
| `GET /assignments/{id}/learning` | 班内学生 | `{assignment_id, mode, learning_completed, quiz_available}`。`quiz_available` 表示教师已配置题目，是否可开考还取决于 `learning_completed` |
| `GET /assignments/{id}/experiment` | 任课教师 | 返回实验设置和统计，未启用实验时为 `null` |
| `PUT /assignments/{id}/experiment` | 任课教师 | 提交 `{"groups":{"regular":[3],"teaching":[2]}}`，首次 `201`，后续 `200`。覆盖当前班级全体学生，每人一次。学生保存教案、开始讲题、常规作业或测验后，所在模式锁定 |
| `POST /assignments/{id}/regular-work/start` | 常规组学生 | 无请求体，`201` 创建学习记录，重复调用 `200` |
| `GET /assignments/{id}/regular-work` | 常规组学生 | 返回常规作业记录，开始前为 `null` |
| `PUT /assignments/{id}/regular-work` | 常规组学生 | 传 `{"content":"学生作答"}`，开始后方可提交。提交后允许重传相同内容 |

常规作业记录含 `{assignment_id, student_id, started_at, completed_at, content, duration_seconds}`。完成前 `completed_at`、`content`、`duration_seconds` 均为 `null`。当前学生加入已经分组的班级后，需等教师补充分组才能开始该作业。常规组直接作答并提交后进入测验，讲题组结束至少一次讲题会话后进入测验。

实验数据含 `assignment_id`、`created_at`、`groups`、`unassigned_student_ids`、`statistics`、`teaching_minus_regular_percentage_points`。`statistics.regular` 和 `statistics.teaching` 分别返回 `students`、`learning_started`、`learning_completed`、`quiz_started`、`quiz_completed`、`average_accuracy_percent`。平均正确率使用已提交的同一套测验成绩。无已提交测验时均值为 `null`，任一组无成绩时组间差为 `null`。差值是讲题组均值减去常规组均值，单位为百分点。

## 独立测验

| 方法和路径 | 权限 | 请求及响应的 `data` |
| --- | --- | --- |
| `GET /assignments/{id}/quiz/questions` | 任课教师 | 返回题库，包含正确选项 |
| `PUT /assignments/{id}/quiz/questions` | 任课教师 | 用 `{questions: [...]}` 全量保存 1–30 道单选题。题号由后端按顺序从 1 分配。首位学生开始测验后，原样重试可成功，修改将返回 `409 quiz_locked` |
| `GET /assignments/{id}/quiz` | 班内学生本人 | 未开始时为 `null`，否则返回 `{attempt, questions, answers}` |
| `POST /assignments/{id}/quiz/start` | 班内学生本人 | 无请求体。完成各自学习活动后才能开始，`201` 新建，重试 `200` 返回已有测验 |
| `POST /assignments/{id}/quiz/submit` | 班内学生本人 | 提交 `{answers: [...]}`，每道题必须作答一次。首次提交和内容相同的重试均返回已有成绩。提交后改答案返回 `409 quiz_completed` |

教师保存题库的 JSON 请求示例。

```json
{"questions":[{"prompt":"协方差为零一般能推出独立吗？","options":["能","不能"],"correct_option":1}]}
```

学生提交的 JSON 请求示例。所有选项索引从 0 开始。

```json
{"answers":[{"question_id":1,"selected_option":1}]}
```

`attempt` 含 `{assignment_id, student_id, mode, started_at, completed_at, question_count, correct_count, status, duration_seconds, accuracy_percent}`。`status` 为 `in_progress` 或 `completed`，正确率为 0–100。学生收到的题目只有 `{question_id, prompt, options}`。提交后 `answers` 含 `{question_id, selected_option, is_correct}`。

## 学情报告与教学评价

| 方法和路径 | 权限 | 响应的 `data` |
| --- | --- | --- |
| `GET /assignments/{id}/report` | 班内学生本人 | 本人的个人学情报告 |
| `GET /assignments/{id}/reports` | 任课教师 | `{assignment_id, summary, students}`，`students` 为个人报告列表 |
| `GET /classes/{class_id}/reports` | 任课教师 | `{class_id, assignments}`，每项为 `{assignment_id, title, summary}` |
| `GET /sessions/{session_id}/evaluation` | 会话学生本人或任课教师 | 已保存评价 `{session_id, text, source, created_at}`，未生成时为 `null` |
| `POST /sessions/{session_id}/evaluation` | 会话学生本人 | 结束讲题后无请求体调用，首次成功生成返回 `201`，再次调用 `200` 返回已保存评价 |

个人报告字段为 `assignment_id`、`student_id`、`display_name`、`mode`、`learning_started`、`learning_completed`、`session_count`、`teaching_turns`、`hint_count`、`learning_seconds`、`quiz_started_at`、`quiz_completed_at`、`quiz_duration_seconds`、`quiz_question_count`、`quiz_correct_count`、`quiz_accuracy_percent` 和 `evaluation`。讲题轮次每条成功保存的学生讲解计一轮，提示以存入会话的大老师消息计数。学习时长是已完成讲题会话的总时长或已提交常规作业的起止时长，单位为秒。测验时长单独记录。`evaluation` 是该学生最近有评价的已结束会话的评价。`summary` 字段与分组统计字段相同。

教师仍可调用已有的 `GET /assignments/{id}/progress` 查看学习进度。常规作业开始后为 `in_progress`，提交后为 `completed`；测验进度走报告接口。

## 教学智能体服务对接

默认 `AI_MODE=mock`，可本地验证全流程。`AI_MODE=model` 继续支持第一周 Chat Completions 协议。`AI_MODE=agent` 使用 `AI_AGENT_URL` 和 `AI_AGENT_API_KEY`，服务端通过带 Bearer 鉴权的 JSON POST 调用同一个智能体地址。

```json
{
  "operation": "reply",
  "session_id": 7,
  "request_id": "client-turn-001",
  "history_version": 12,
  "basis": "normal",
  "assignment": {"question": "协方差为零能推出独立吗？", "requirements": "给出反例", "knowledge_point_id": "cov-indep"},
  "history": [{"role": "student", "text": "老师好，今天想听你讲这个题。"}],
  "text": "协方差为零说明线性相关程度为零。"
}
```

生成评价时 `operation` 为 `evaluate`，不会发送 `text`，`request_id` 固定为 `evaluation-{session_id}`。两种操作均期望 `{"text":"中文文本"}`。历史最多发送最近 12 条消息，角色沿用 `user`、`student`、`teacher`。`history_version` 是当前会话最后一条消息的 ID，同一上下文的重试保持稳定。智能体可按 `(operation, session_id, request_id, history_version)` 做幂等处理。后端负责本地会话状态；大老师分层提示仍使用现有规则。已有讲题消息的外部回复 `source` 继续为 `model`，评价会标记 `mock`、`model` 或 `agent`。

设置 `AI_AGENT_STATEFUL=1` 时，Flask 额外发送 `snapshot`（新会话为 `null`）。本仓库 Agent 的 `reply` 返回 `text` 和候选 `snapshot`；仅在会话版本通过校验时，候选状态与两条消息一起写入。旧 Agent 可继续用默认配置，仍只需返回 `text`。详见[联调说明](../docs/agent-integration.md)。

调用超时、错误响应或无效文本返回 `502 tutor_unavailable`，不会写入半轮对话或空评价。讲题重试复用原 `request_id`，评价重试同一接口。正式智能体的地址、凭据和返回协议需与 A 同学确认。

## 常见联调错误

| 状态与错误码 | 前端处理 |
| --- | --- |
| `401 unauthenticated` | 登录或更新令牌 |
| `403 forbidden`、`404 not_found` | 按账号角色和作业归属显示权限或记录不存在 |
| `409 group_not_assigned`、`409 wrong_learning_mode` | 等待分组，或按 `GET .../learning` 显示正确流程 |
| `409 learning_incomplete`、`409 quiz_unavailable` | 引导先完成学习，或等待教师出题 |
| `409 quiz_not_started`、`409 regular_work_not_started` | 先调用对应的 `start` 接口 |
| `409 group_locked`、`409 quiz_locked` | 保留已开始学习的组别或试题 |
| `409 session_incomplete` | 先结束会话，再生成评价 |
| `502 tutor_unavailable` | 给出可重试提示，并保留页面上的学习状态 |
