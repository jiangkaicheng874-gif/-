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
./scripts/tablet-services.sh start
./scripts/tablet-services.sh status
./scripts/tablet-services.sh stop
./scripts/tablet-services.sh restart
```

`run` 在当前终端启动，按 Ctrl+C 停止。桌面启动脚本使用这种方式。切换实验模式可运行
`AGENT_EXPERIMENT_MODE=B ./scripts/tablet-services.sh restart`，团队平板验收使用默认 C。

脚本自动读取 Mac 的 en0 IPv4 地址，在该地址的 8000 端口启动 Flask，关闭调试器和重载。Agent 只监听 127.0.0.1，优先使用 8001，端口被占用时使用空闲端口，两个服务之间使用每次启动重新生成的凭据。在其他 Wi-Fi 接口上，可指定 `TABLET_HOST` 为对应接口的 IPv4 地址。脚本使用独立的 `backend/instance/tablet.sqlite3`，首次启动会填入演示账号和作业。保持 Mac 唤醒。切换网络后用 restart 重新读取 IP。

## 手机热点连接

1. 先将 Mac 和安卓平板连上同一个手机热点，再启动上述脚本。终端会显示「平板连接」和实际 IP、端口。默认 Flask 端口为 8000，也可运行 `TABLET_PORT=8080 ./scripts/tablet-services.sh`。
2. 安装并打开 Debug APK。启动页会自动发现同网的教学服务，并请求 Flask 健康接口。看到「连接成功（Agent 模式）」后点「进入应用」。多台 Mac 同时提供服务时，可点选对应的 IP 和端口。
3. 若热点屏蔽 Bonjour 广播，可输入 Mac 终端显示的 IPv4 地址和端口，点「测试连接」。点「保存地址」可单独保存，点「进入应用」也会保存。下次打开时优先发现当前网络的服务，未发现时尝试上次保存的地址。
4. 更换热点后，在 Mac 终端按 Ctrl+C，连上新热点再重启脚本。从登录页底部的地址或「个人中心 → 连接设置」打开连接页，点「重新发现」，或手动改地址。原服务器的教学记录保存在 Mac；切换到不同地址后，进入教学时需重新登录。
5. 若手动连接也失败，在平板浏览器打开 `http://<Mac IP>:<端口>/api/v1/health`。检查 Mac 防火墙和热点「客户端隔离」设置。健康检查验证的是 Flask 可达和后端模式，实际模型调用请用一轮讲题验收。

## 构建与安装

在另一个终端，从仓库根目录构建通用的局域网 Debug 包。热点地址有变化时，使用应用内的连接页即可。

```sh
cd mobile
flutter pub get
flutter build apk --debug
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

USB 安装前，在平板开启开发者选项和 USB 调试，解锁并确认授权。也可单独把 APK 传到平板「下载」目录，在文件管理器点开安装。若 Android 提示，从系统设置临时允许当前文件管理器安装应用。调试包具有 INTERNET 权限，HTTP 明文仅在 debug 清单放行；验收用本地演示账号。服务地址由连接页保存到平板本机。旧的 TEACHING_API_BASE_URL 构建参数仍可用于固定地址联调。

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

## V0.3 教学验收

- 授课页的「教师作业」读取已发布且对当前学生可见的作业。「自由讲题」可输入主题、可选要求和基础档位。每次新建自由讲题使用独立会话，私人主题仅可在所属会话中读取，不进入班级作业或教师报告。
- 讲题页展开「小知的知识状态」可以在第一轮前初始化并查看前置知识和目标。直接发第一轮时也会自动规划。之后从 SQLite 恢复同一份规划与证据。已有 V0.1 会话升级时保留初始知识 ID 和教学证据，新档位的规划策略在新会话生效。
- 可以先问「你自己做一下……」，接着讲定义、公式和理由，然后重复同一测试题，比较小知的推导、结论和卡点。知识面板中的覆盖表示存在相关讲解证据，讲解事实仍待核验。
- 教学 API 包括 `POST /practice/sessions`（`topic`、`requirements`、`basis`、`request_id`），及 `GET /sessions/:id/knowledge`（读已保存状态）、`POST /sessions/:id/knowledge`（如需则初始化）。既有作业、讲解、提示和结束路径继续可用。
- 终端也支持通用题目，例如 `agent/.venv/bin/python -m agent.student --basis weak --topic '循环队列怎样区分队空与队满？'`。每轮显示模型调用数、Token 和耗时，`/state` 显示带来源的知识。
- 生成与核验都使用模型。核验可拦截部分未教知识，也可能误放行或过度拦截。连续两次无法核验时输出保守回复。API 故障沿用重试和事务保护。同一会话的近期上下文保留最近 32 条消息，较早的讲解证据由快照保存。


## Windows 与 macOS 构建

保持 Gradle Wrapper 的 JAR、`gradlew` 和 `gradlew.bat` 同版本。两端从 Flutter 和 Android SDK 的本机安装生成忽略的 `mobile/android/local.properties`。Flutter 构建从 `mobile/` 执行 `flutter pub get` 和 `flutter build apk --debug`。如 Gradle 需要，使用 SDK Manager 安装目标 Android SDK、NDK 和 CMake。配置 `JAVA_HOME` 及 `ANDROID_HOME` 使用各机器的本地安装。

Mac 使用本页的局域网管理脚本。Windows 可分别以 `agent\.venv\Scripts\python.exe -m agent.service --port 8001 --mode C` 与 `backend\.venv\Scripts\python.exe` 启动服务。Flask 命令需在 `backend/` 下运行，配好 `AI_MODE=agent`、`AI_AGENT_STATEFUL=1`、`AI_AGENT_URL=http://127.0.0.1:8001/teaching`，两端设置同一个本地生成的 `AI_AGENT_API_KEY`。平板可在连接页手动填 Windows 机器的局域网地址。Windows 环境需要团队成员另行真机复验。

V0.3 的首页推荐和课程库来自演示目录，学生报告显示本人服务端讲题记录和评价。暂未接入的功能包括学生端正式测验成绩、掌握度、虚拟考试、前端教师发布表单。教师是否完成的数据来自后端班级进度。第一周前端交付说明保留作历史记录。

学生本人可用 `GET /sessions?status=active` 恢复会话，或用 `status=completed` 查最近 50 条已结束记录。保存数据仍使用原 SQLite 文件。

## V0.3.1 语音和讲题交互

在已有 Flask 虚拟环境中更新依赖，然后重启服务器：

```sh
backend/.venv/bin/python -m pip install -r backend/requirements.txt
./scripts/tablet-services.sh restart
```

Android 讲题框可按麦克风开始听写，暂停时尝试通过系统识别服务分段续接。可以取消录音，结束后结果并入原草稿，手动修改和发送。完整程度依赖平板安装的语言包、厂商识别服务和网络，个别设备会在短暂停顿后关麦或略过分段边界的发音。应用不保存音频文件。

「个人中心 → 声音设置」支持浏览微软实时音色、按语言和性别筛选、试听、调整语速音调与自动朗读。需要点击「保存」。配置持久化在当前设备上，按后端地址、账号和小知角色隔离。

- `GET /api/v1/speech/voices` 返回当前供应商音色目录。
- `POST /api/v1/speech/preview` 只合成统一试听语句。
- `POST /api/v1/sessions/:id/messages/:message_id/speech` 只合成会话所有者可访问的、已交付且带 C 模式核验记录的小知回复。历史消息仍可查看，升级前未记录核验标记的消息不可播放。音频接口只接受 `voice`、`rate`、`pitch`，响应是 MP3 数据。
- `GET /api/v1/sessions/:id/reference` 返回原题、要求、已保存教案和当前教学目标。自由讲题可选填 `lesson_plan`。
- 提交消息可带 `quote_message_id`。引用必须来自同一会话，单独保存。只有用户新输入进入本轮 Reflect 证据处理。重试复用原 `request_id` 与引用。引用或音频接口失败有各自的提示。

从 Mac 构建可分享的 Debug APK 时，在仓库根目录运行 `./scripts/build-private-debug-apk.sh`。脚本使用虚拟源码 URI 并关闭 Debug 核心文件的源码嵌入，保留 Debug 签名和局域网调试权限。Flutter Inspector 的源码定位有所减少。
