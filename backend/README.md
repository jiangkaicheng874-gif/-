# 不懂同学 · 第一周后端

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
.venv/bin/python demo.py
.venv/bin/python -m unittest discover -s tests -v
```

`demo.py` 通过实际 HTTP 请求依次演示师生登录、教师发布作业、学生保存教案、两轮讲题、大老师提示、回查对话、教师查看进度，并检查其他班级的学生无法读取该作业。演示每次发布一份新作业，可重复运行。自动化测试使用独立的临时数据库，并覆盖重启后数据保留。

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

接口路径、请求字段、响应结构、角色权限见 [API 接口规范](API.md)。本机使用 `http://127.0.0.1:8000/api/v1`。Android 模拟器通常通过 `http://10.0.2.2:8000/api/v1` 访问宿主机。真机联调时，可在局域网内将监听地址改为 `0.0.0.0` 并使用电脑的局域网 IP。Flutter Web 联调时，通过 `APP_CORS_ORIGINS` 指定浏览器页面的来源，多个来源用逗号分隔，例如 `http://localhost:3000`。

| 环境变量 | 用途 |
| --- | --- |
| `APP_DB` | 指定 SQLite 数据库文件，可为绝对路径 |
| `APP_CORS_ORIGINS` | Flutter Web 允许发起跨域请求的来源 |
| `AI_MODE` | 默认 `mock`。指定 `model` 时启用外部模型回复 |
| `AI_CHAT_URL` | 完整的 Chat Completions 兼容地址，例如 `https://provider.example/v1/chat/completions` |
| `AI_MODEL` | 模型名称 |
| `AI_API_KEY` | 模型服务密钥，通过环境变量设置 |

模型模式会向配置的服务发送题目、作业要求、有限的会话历史和当前讲解，用于生成小知的追问。大老师提示由后端规则提供。模型调用失败返回 `502 tutor_unavailable`，保留原有会话；前端可用同一 `request_id` 重试。默认模拟模式无需模型凭据即可完成联调。

## 本周交付状态

- 已完成数据库初始化、测试数据、账号和角色权限、课程与班级管理、作业发布和查询、学生教案存储、讲题会话与历史、教师进度查询。
- 已提供可直接调用的 HTTP 接口及运行演示。接口字段和 Flutter 真机效果待与 B 同学确认。
- 已接好可配置的模型适配器。适配器的成功和失败路径使用模拟服务响应验证，项目模型的地址、模型名和凭据确定后再进行真实服务验证。
