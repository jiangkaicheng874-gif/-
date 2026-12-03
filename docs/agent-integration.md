# 《不懂同学》安卓平板联调

学生在 Flutter 的「授课」页备课并讲给小知。平板通过局域网调用 Flask，Flask 将教学请求转发给 Mac 本机的 Python Agent。只有 Agent 会访问 DeepSeek。当前在线验收题目是「协方差为零与独立性」。

## 在 Mac 启动服务

在团队仓库根目录操作。使用 Python 3.11 或以上版本建虚拟环境，安装 Flask，并在本机 `agent/.env` 填入 DeepSeek 密钥。示例中的模型与非思考模式已配置好。

```sh
python3 -m venv agent/.venv
python3 -m venv backend/.venv
backend/.venv/bin/python -m pip install -r backend/requirements.txt
cp -n agent/.env.example agent/.env
chmod 600 agent/.env
```

```sh
./scripts/tablet-services.sh
```

脚本自动读取 Mac 的 en0 IPv4 地址，在该地址的 8000 端口启动 Flask，关闭调试器和重载。Agent 只监听 127.0.0.1:8001，两个服务之间使用每次启动重新生成的凭据。在其他 Wi-Fi 接口上，可指定 `TABLET_HOST` 为对应接口的 IPv4 地址。脚本使用独立的 `backend/instance/tablet.sqlite3`，首次启动会填入演示账号和作业。保持 Mac 唤醒；在启动终端按 Ctrl+C 可同时停止服务。

## 构建与安装

Mac 与平板连接同一受信 Wi-Fi。在另一个终端，从仓库根目录运行以下命令；将 `LAN_IP` 换成服务监听的 IPv4 地址。如 Wi-Fi 地址改变，重新启动服务并用新地址构建安装包。

```sh
LAN_IP=$(ipconfig getifaddr en0)
cd mobile
flutter pub get
flutter build apk --debug --dart-define=TEACHING_API_BASE_URL=http://${LAN_IP}:8000/api/v1
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

USB 安装前，在平板开启开发者选项和 USB 调试，解锁并确认授权。也可单独把 APK 传到平板「下载」目录，在文件管理器点开安装。若 Android 提示，从系统设置临时允许当前文件管理器安装应用。调试包具有 INTERNET 权限，HTTP 明文仅在 debug 清单放行；验收用本地演示账号。APK 中只配置 Flask 的地址。未指定地址的 Flutter 构建继续使用本地模拟模式。

## 逐步验收

1. 平板浏览器打开 `http://<Mac 局域网 IP>:8000/api/v1/health`。应看到 `status=ok` 和 `ai_mode=agent`。若打不开，检查同网、Mac 是否休眠、防火墙是否允许 Python 接受局域网连接，以及 Wi-Fi 是否隔离设备。可以换用允许设备互访的个人热点。
2. 打开应用，点「授课」，选择协方差知识点。在「智能备课」选「基础一般」，写至少 10 个字的提纲，例如「先讲协方差的含义，再举一个不独立的反例」。
3. 点「开始教学」。用统计一班账号 `demo_student`，密码 `Demo123456` 登录。平板讲题入口使用学生身份。
4. 第一轮发「协方差等于乘积的期望减去期望的乘积。」等小知回复后，再发「设 X 等概率取 −1、0、1，Y=X²。E[X] 和 E[XY] 都为零，但知道 X 就能确定 Y。」检查两轮讲解与回复均显示。回复措辞随模型变化。
5. 点输入框旁的提示按钮，检查「AI 大老师」提示。点「结束」→「结束并查看报告」→「查看本次讲题评价」，确认评价记录本次的讲解轮数。提示使用后端规则，评价汇总本次教学证据。首页成长数值、虚拟考试与独立测验页面仍属于原型展示。

## 会话和故障处理

- 外部接口见[讲题 API](../backend/API.md)和[第二周 API](../backend/WEEK2_API.md)。Flutter 只保存本次登录 token，按作业保存提纲并创建或恢复教学会话。
- Flask 启用 `AI_MODE=agent`、`AI_AGENT_STATEFUL=1`，调用 `POST /teaching`。请求含操作、会话 ID、请求 ID、历史版本、作业和有限上下文，并携带该会话已提交的快照。Agent 通过 Extract、Update、Retrieve、Respond 生成回复和候选快照。评价只读。
- Flask 校验历史版本，将该轮的两条消息和快照在一个 SQLite 事务中提交。同一会话重复提交相同请求可读取已保存回复。上下文发生变化时，旧候选不会写入。Agent 未完成时，界面保留草稿，可用原文重试。单个状态快照上限为 512 KiB。
- 当前 Flask 对 Agent 的 HTTP 等待默认为 30 秒，Flutter 等待 40 秒。只有模型调用成功的教学回复会以 `model` 来源写入在线会话。
- 终端调试使用 `agent/.venv/bin/python -m agent.student`。输入 `/state` 查看知识与来源，每轮会显示 Token 和耗时；该终端有自己独立的会话。Python 自动化测试分别位于 `agent/tests` 和 `backend/tests`。Flutter 测试在 `mobile/` 运行 `flutter test`。真实页面测试可指定 `LIVE_TEACHING_BASE_URL`，使用专门的空白演示数据库，避免占用平板验收账号的会话。
