# 不懂同学 · 教学业务后端

## 本地启动和验收

需要 Python 3.11+。在仓库根目录执行以下命令。SQLite 数据库在首次启动时自动初始化，默认路径是 `backend/instance/classmate.sqlite3`。

```bash
cd backend
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m flask --app app seed-demo
.venv/bin/python -m flask --app app run --host 127.0.0.1 --port 8000
```

在另一个终端的 `backend/` 目录运行演示和自动化测试。

```bash
.venv/bin/python demo.py --week2
.venv/bin/python -m unittest discover -s tests -v
```

`demo.py` 通过实际 HTTP 请求依次演示师生登录、教师发布作业、学生保存教案、两轮讲题、大老师提示、回查对话、教师查看进度，并检查其他班级的学生无法读取该作业。`--week2` 继续演示常规组作业、两组独立测验、评价、个人报告、班级和实验统计。演示每次发布一份新作业，可重复运行。自动化测试使用独立的临时数据库，并覆盖重启后数据保留。

| 演示账号 | 身份和访问范围 |
| --- | --- |
| `demo_teacher` | 教师，管理演示课程和两个班级 |
| `demo_student` | 统计一班学生 |
| `demo_classmate` | 统计一班的另一名学生 |
| `demo_other` | 统计二班学生 |

上述本地演示账号的密码均为 `Demo123456`。`seed-demo` 可重复运行。联调时可以用命令行创建独立账号，命令会提示输入密码。

```bash
.venv/bin/python -m flask --app app create-user teacher01 --role teacher --name '张老师'
```

## 前端联调

登录与讲题见 [第一周联调接口](API.md)，测验、报告、分组和智能体接入见 [第二周联调接口](WEEK2_API.md)。本机使用 `http://127.0.0.1:8000/api/v1`。Android 模拟器通常通过 `http://10.0.2.2:8000/api/v1` 访问宿主机。真机联调时，可在局域网内将监听地址改为 `0.0.0.0` 并使用电脑的局域网 IP。Flutter Web 联调时，通过 `APP_CORS_ORIGINS` 指定浏览器页面的来源，多个来源用逗号分隔，例如 `http://localhost:3000`。

| 环境变量 | 用途 |
| --- | --- |
| `APP_DB` | 指定 SQLite 数据库文件，可为绝对路径 |
| `APP_CORS_ORIGINS` | Flutter Web 允许发起跨域请求的来源 |
| `AI_MODE` | 默认 `mock`；`model` 使用兼容模型；`agent` 使用教学智能体协议 |
| `AI_CHAT_URL` | 完整的 Chat Completions 兼容地址，例如 `https://provider.example/v1/chat/completions` |
| `AI_MODEL` | 模型名称 |
| `AI_API_KEY` | 模型服务密钥，通过环境变量设置 |
| `AI_AGENT_URL` | 教学智能体 JSON POST 地址 |
| `AI_AGENT_API_KEY` | 教学智能体 Bearer 凭据，通过环境变量设置 |
| `AI_AGENT_STATEFUL` | 设为 `1` 启用会话知识快照；配合本仓库 Agent 服务 |
| `AI_AGENT_TIMEOUT_SECONDS` | Agent HTTP 请求超时，默认 30 秒 |

模型模式会向配置的服务发送题目、作业要求、有限的会话历史和当前讲解，用于生成小知的追问。大老师提示由后端规则提供。模型调用失败返回 `502 tutor_unavailable`，保留原有会话；前端可用同一 `request_id` 重试。默认模拟模式无需模型凭据即可完成联调。

## 第二周交付状态

- 已完成题库管理、独立测验和自动评分，支持恢复测验及重试提交。已有学生开考后，锁定该作业的共同试题。
- 已完成个人报告、班级汇总和教学评价存储，统计讲题轮次、提示次数、学习和测验时长、正确率。
- 已完成名单分组、常规作业过程记录和两组共同测验的汇总对比。教师既可查阅第二周报告，也可继续使用第一周的进度接口。
- 第二周数据库是增量升级。启动时自动执行 `schema.sql` 和 `week2.sql`，保留第一周数据。未配置实验的已有作业沿用讲题模式。
- 自动化测试覆盖第一周回归以及两组学习闭环、评分与重试、权限、数据库升级、智能体异常和评价入库。HTTP 演示可复现两组流程。
- Flutter 在线讲题和本仓库 Agent 可按[联调说明](../docs/agent-integration.md)启动；默认模拟模式仍可独立使用。

## 安卓讲题的普通话转写

Mac 可在实例目录的 dictation/ 中配置 whisper.cpp 的可执行文件 whisper-cli 和多语言权重。优先使用 ggml-small-q5_1.bin，只有旧权重时仍可使用 ggml-tiny.bin。模型和程序各自保留在本机，使用平板服务脚本启动 Flask。资源齐备时，讲题页优先经局域网上传一段 WAV 供 Mac 转写。资源缺失时，应用尝试 Android 系统识别。

学生点「完成识别」才上传本段音频，每段上限 60 秒。接口只允许当前讲题会话的学生调用，处理结束后删除临时音频文件。转写结果统一转换为简体中文草稿，由学生编辑后点「发送文字」。Mac 转写不需要云端语音密钥。权重出处见 [whisper.cpp 多语言模型](https://huggingface.co/ggerganov/whisper.cpp/blob/0b364b566045a405be7225ee1e415a073e04da77/ggml-small-q5_1.bin)。

## 手写教学板

新版 APK 通过讲题页画笔进入画板。点识别才向 DeepSeek 提交 PNG，也可手动转录。确认时可选择“用于讲解”或“题设 / 提问”，后者通过现有会话的参考上下文传给 Agent。合并发送后的图片和笔迹保存于数据库旁的私有 \`*.sqlite3.board-files\` 目录，数据库持有附件信息。迁移到另一台机器时，请备份 SQLite 和同名附件目录。

平板启动脚本会为独立板书识别复用项目根目录下的现有 DeepSeek 配置。手工从后端目录启动识别服务时，将项目根目录配置进 \`PYTHONPATH\`。识别只接受实际 PNG，每张上限 1 MB；笔迹、转录和请求体分别有大小限制。日志记录请求大小、耗时、供应方用量及故障类型。
