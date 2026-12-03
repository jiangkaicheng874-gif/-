"""V0.1 教学终端：python -m agent.student。"""

from __future__ import annotations

import json
import sys
from dataclasses import asdict

from ._model import StageError
from .engine import L2Engine, LearningEngine, TOPIC
from .llm import LLMClient, LLMConfig, LLMError


def run(engine: LearningEngine) -> None:
    print(f"《不懂同学》V0.1｜{TOPIC}")
    print("我学过数学期望和方差，这道题还不会。输入 /state、/reset 或 /exit。")
    while True:
        try:
            line = input("老师：")
            command = line.strip()
            if command == "/exit":
                return
            if command == "/state":
                print(engine.get_state().to_json())
                continue
            if command == "/reset":
                engine.reset()
                print("已重置：只保留初始知识和初始问题。")
                continue
            if not command:
                continue
            if command.startswith("/"):
                print("可用命令：/state、/reset、/exit。")
                continue
            try:
                turn = engine.learn(line)
            except StageError as exc:
                print(f"本轮未写入知识状态：{exc}")
                print("已尝试调用：" + json.dumps(exc.calls.summary(), ensure_ascii=False))
                continue
            reply = engine.respond(turn)
            state = engine.get_state()
            additions = [change.entry.text for change in turn.changes if change.action == "add"]
            corrections = [
                f"{change.previous.text} → {change.entry.text}" for change in turn.changes
                if change.action in ("correct", "revise") and change.previous is not None
            ]
            resolved = [change.entry.text for change in turn.changes if change.action == "resolve"]
            print(f"第 {turn.number} 轮")
            print("  新增知识（待核验）：" + ("；".join(additions) or "无"))
            print("  修正或补充：" + ("；".join(corrections) or "无"))
            print("  已回应问题：" + ("；".join(resolved) or "无"))
            print("  未解决问题：" + ("；".join(q.text for q in state.unresolved_questions.values()) or "无"))
            print(f"AI 同学：{reply.text}")
            if reply.warning:
                print(f"  回复降级：{reply.warning}；已提交的讲解证据保留。")
            print("  每轮用量：" + json.dumps(reply.metrics, ensure_ascii=False))
            print("  分阶段：" + json.dumps([asdict(c) for c in turn.calls.calls], ensure_ascii=False))
        except (EOFError, KeyboardInterrupt):
            print()
            return


def main() -> int:
    try:
        config = LLMConfig.from_env()
    except LLMError as exc:
        print(f"启动失败：{exc}", file=sys.stderr)
        return 1
    run(L2Engine(LLMClient(config)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
