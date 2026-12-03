"""运行命令：python -m agent.main。"""

from __future__ import annotations

import sys

from .llm import LLMClient, LLMConfig, LLMError, Message


def run_chat(client: LLMClient) -> None:
    history: list[Message] = []
    print("《不懂同学》模型连通测试。输入 /exit 或按 Ctrl+C 退出。")
    while True:
        try:
            text = input("你：").strip()
            if text == "/exit":
                return
            if not text:
                continue
            turn: Message = {"role": "user", "content": text}
            try:
                reply = client.chat([*history, turn])
            except LLMError as exc:
                print(f"调用失败：{exc}", file=sys.stderr)
                continue
            history.extend([turn, {"role": "assistant", "content": reply}])
            print(f"模型：{reply}")
        except (EOFError, KeyboardInterrupt):
            print()
            return


def main() -> int:
    try:
        config = LLMConfig.from_env()
    except LLMError as exc:
        print(f"启动失败：{exc}", file=sys.stderr)
        return 1
    run_chat(LLMClient(config))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
