# 《不懂同学》Agent：V0.1 可教导学生

这是根目录下独立运行的 Python 模块。原来的模型连通命令仍可使用；`agent.student` 是带独立知识状态的教学终端。团队仓库中的 Flask 后端（`backend/`）和 Flutter 客户端（`mobile/`）独立运行；在线讲题由独立 HTTP 服务提供，对接和启动见[联调方案](../docs/agent-integration.md)。

## V0.1 教学终端

配置好 DeepSeek 密钥后，在项目根目录运行：

```sh
agent/.venv/bin/python -m agent.student
```

固定题目是「为什么协方差为零不能推出两个随机变量独立？」。AI 同学起初只预设了解数学期望和方差。可以先讲一个定义，再讲结论和理由；也可以故意讲错，下一轮用“更正，刚才的说法不对……”撤回旧说法并给出新说法，观察证据的变化。

- `/state`：显示当前会话的完整 JSON，包括条目 ID、状态、证据摘录、输入原文和轮次。
- `/reset`：清空后天习得知识和对话上下文，恢复初始知识与题目；不同实例不共享状态。
- `/exit`：退出。状态仅在内存中保存，命令不会创建持久化知识库。

每轮展示新增、修正、待解问题和分阶段用量。模型耗时是各次请求耗时之和；整轮耗时还包括本地处理。失败调用计入调用次数；服务未返回用量时单独计为未知，不等同于零消耗。

### 知识怎么进入状态

V0.1 参考 Jin 等人的 [TeachYou Reflect–Respond 流程](https://doi.org/10.1145/3613904.3642349)。Extract 用模型从当轮讲解逐字摘录候选知识；过去两轮讲解仅用于理解指代。Update 让模型提议新增、重复、修订、纠正或记录问题，程序校验证据、条目 ID 和操作类型后整轮提交。

习得条目始终标为 `unverified`（记录了老师说法，未验证其数学正确性）。明确纠错会把旧说法归入 `misconceptions` 并关联新的条目；新说法仍需核验。没有明确纠错前，互相冲突的说法可能同时待核验。问题被标为 `addressed_by_teacher` 只表示模型认为本轮讲解直接回应了问题，不代表知识已正确或学生已掌握。

Retrieve 通过词项和中文二元组匹配筛选可用条目；Respond 只让模型挑选可引用的条目和追问类型，实际回复由程序用原文和固定句式组装。它不直接显示模型自由生成的数学答案，错误说法在被纠正前仍可能被作为“老师教过的说法”引用。结构约束可以防止无证据写入，但模型仍可能误判摘录是否合适、两句话是否重复、一个问题是否已被完整回应。

Reflect 任一步失败不会提交任何本轮知识；Respond 失败会用安全的追问回应，已经提交的知识保留。

## 创建环境和启动

支持 Python 3.9 或更新版本，建议使用 Python 3.12。在项目根目录执行：

```sh
python3 -m venv agent/.venv
source agent/.venv/bin/activate
python -m pip install -r agent/requirements.txt
cp -n agent/.env.example agent/.env
chmod 600 agent/.env
```

Windows PowerShell 可用 `agent\.venv\Scripts\Activate.ps1` 激活；也可以直接使用虚拟环境内的 Python。

在本地编辑 `agent/.env`。同名进程环境变量优先于文件：

| 变量 | 用途 |
| --- | --- |
| `LLM_BASE_URL` | 服务商提供的兼容 API 基础地址，例如 `https://api.openai.com/v1`。保留服务商要求的路径前缀，客户端追加 `/chat/completions`。远程地址使用 HTTPS；本机回环可使用 HTTP。 |
| `LLM_MODEL` | 服务商提供的模型 ID。 |
| `LLM_API_KEY` | API 密钥，仅存本地环境变量或 `agent/.env`。 |
| `LLM_TIMEOUT_SECONDS` | 可选，默认 30 秒，用于连接和阻塞读取；不是整个请求的总时限。 |
| `LLM_THINKING` | 可选。DeepSeek 设为 `disabled`，发送 `"thinking": {"type": "disabled"}`。其他兼容服务不识别此字段时留空。 |

`.env` 支持空行、整行注释以及普通或成对引号包裹的单行 `KEY=VALUE`；不执行 shell 展开，也不支持行尾注释。示例文件没有密钥。Git 忽略本地环境文件（保留 `.env.example`）、虚拟环境和 Python 缓存；不要使用 `git add -f` 添加含密钥的文件。

```sh
python -m agent.main
```

输入一条消息，再输入依赖第一轮上下文的追问即可检查多轮对话。输入 `/exit`、按 Ctrl+C 或结束输入可退出。失败的请求不会写入对话历史；终端只展示整理后的报错，不输出认证头、原始上游错误或密钥。

客户端使用非流式文本接口 [OpenAI Chat Completions](https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create)，返回首条非空文本。当前不处理流式事件、工具调用或多模态消息。

## DeepSeek 真实连通测试

示例文件已设置 DeepSeek 官方地址 `https://api.deepseek.com`、模型 `deepseek-flash` 和非思考模式。只需在本地 `agent/.env` 的 `LLM_API_KEY=` 后填写自己的密钥，保留这一行为空的示例文件。不要把密钥发到聊天或写入源码。

```sh
agent/.venv/bin/python -m agent.smoke
```

该命令最多发送三次短请求：一次独立对话、一次新会话的首轮和一次依赖首轮信息的追问。每次请求最多生成 32 个 Token。输出逐行 JSON，可保存到本地（例如追加 `> deepseek-smoke.jsonl` 到命令末尾）；测试失败返回非零状态。记录包含从开始发送到读完响应的耗时（毫秒）、输入/输出 Token、输入缓存命中与未命中 Token。命中数为零即未命中；服务未返回的字段显示为 `null`。缓存命中由服务决定，未命中不构成连通性失败。

用量及非思考参数参见 [DeepSeek Chat Completions 文档](https://api-docs.deepseek.com/api/create-chat-completion/) 和 [Thinking Mode](https://api-docs.deepseek.com/guides/thinking_mode/)。

## 测试

在项目根目录，用虚拟环境执行：

```sh
python -m unittest discover -s agent/tests -v
```

测试使用替身，不读真实的 `agent/.env`、不联网、不消耗模型额度。覆盖配置优先级与校验、请求与响应格式、HTTP 错误、超时、连接错误、异常响应及多轮历史。

## 文件职责

- `llm.py`：读取模型配置，封装请求、响应和异常。后续模块可复用 `LLMClient.chat(messages)`。
- `main.py`：本地多轮对话入口，持有进程内的验证用消息历史。
- `smoke.py`：DeepSeek 官方接口的实际单轮和多轮测试，并记录耗时、Token 和缓存数据。
- `knowledge.py`：独立知识状态、证据、纠错记录和 JSON 导出。
- `reflect.py`：证据抽取、更新提案与提交前校验。
- `respond.py`：知识检索和受约束的学生回复。
- `engine.py`：`LearningEngine` 接口与 L2 实现。
- `student.py`：可教导学生 CLI，保留 `/state`、`/reset` 与逐轮用量。
- `service.py`、`snapshot.py`：团队内部 Agent HTTP 接口、请求去重和快照校验。
- `_model.py`：内部 JSON 调用边界和分阶段计量。
- `tests/`：模型客户端和命令行的基础测试。
- `requirements.txt`：依赖入口；当前只有标准库。
- `.env.example`、`.gitignore`：提供配置模板及本地文件忽略规则。
