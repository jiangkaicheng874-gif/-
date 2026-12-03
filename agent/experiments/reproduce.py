"""Trace V0.2 Verify against an archived checkout and reproduce context-loss failures."""

from __future__ import annotations

import argparse
import importlib
import json
import sys
from dataclasses import asdict
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
from time import perf_counter

from agent.engine import L2Engine
from agent.llm import ChatResult, LLMClient, LLMError

from .cases import CASES, NOVEL_ADD, Step
from .run import official_config, write_jsonl

ANCHOR = "你自己算一下：这道题有一张紫牌，牌面是 2。请先说看到的牌面数字。"
FOLLOWUPS = (
    "你自己算一下：那它的贡献呢？",
    "你自己算一下：能把上一问的计算写出来吗？",
    "你自己算一下：你刚才为什么乘以二？",
    "你自己算一下：把刚才那一步再核对一遍。",
    "你自己算一下：还是这道题，那张牌最后算多少？",
)
CANDIDATE = "这张紫牌的牌面是 2，按紫牌贡献翻倍的规则，我算 2×2=4。"


def load_baseline(root):
    path = root.resolve() / "agent" / "__init__.py"
    spec = spec_from_file_location("_agent_v020", path, submodule_search_locations=[str(path.parent)])
    package = module_from_spec(spec)
    sys.modules[spec.name] = package
    spec.loader.exec_module(package)
    return (importlib.import_module(f"{spec.name}.engine"),
            importlib.import_module(f"{spec.name}._model"),
            importlib.import_module(f"{spec.name}.llm"))


class ReplayModel:
    """A deterministic stand-in that makes a particular missing-context failure observable."""

    def chat_with_metrics(self, messages, *, max_tokens=None):
        data = json.loads(messages[-1]["content"])
        if "candidate" in data:
            if "teacher_history" in data:
                missing = data["current"] in FOLLOWUPS and ANCHOR not in data["teacher_history"]
                value = {"unsupported": [{"span": "牌面是 2", "premise": "缺少牌面数字"}] if missing else [],
                         "coverage": {}}
            else:
                allowed = not ("牌面是 2" in data["candidate"] and data["current"] in FOLLOWUPS)
                value = {"allowed": allowed, "coverage": {},
                         "unsupported": [] if allowed else ["题设未给牌面是 2"]}
        elif "candidates" in data:
            value = {"operations": [{"index": 0, "action": "add", "target": None, "resolves": []}]}
        elif "evidence" not in data:
            fact = "紫牌的贡献等于牌面数字的两倍。"
            value = {"intent": "teach", "items": [{"kind": "claim", "text": fact, "quote": fact}]}
        else:
            current = data["latest_teacher_message"]
            value = "紫牌是面上数字的两倍，我记住了。" if current == NOVEL_ADD else (
                "牌面数字是 2。" if current == ANCHOR else CANDIDATE)
        content = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
        return ChatResult(content, 0, None, None, None, None, False)


class Capture:
    """Capture actual payload fields and raw outputs without provider headers or secrets."""

    def __init__(self, model):
        self.model = model
        self.trace = []

    def chat_with_metrics(self, messages, *, max_tokens=None):
        data = json.loads(messages[-1]["content"])
        event = {"input": data}
        self.trace.append(event)
        try:
            result = self.model.chat_with_metrics(messages, max_tokens=max_tokens)
        except Exception as exc:
            # Old and new packages have separate LLMError classes. Re-raise the original.
            event["error"] = str(exc)
            raise
        event["raw"] = result.content
        return result


def compare(rows, engine, model, calls_class, stage_error, steps, name, version):
    history = []
    for number, step in enumerate(steps, 1):
        model.trace = []
        calls = calls_class()
        snapshot = engine.export_snapshot()
        started = perf_counter()
        text = warning = error = None
        fallback = False
        try:
            turn = engine.learn(step.teacher, calls=calls, solve=step.phase != "teach")
            result = engine.respond(turn)
            text, warning = result.text, result.warning
            fallback = result.metrics["verification_fallback"]
        except stage_error as exc:
            error = str(exc)
        at_response = engine.get_state().to_dict()
        if error or warning:
            engine.restore_snapshot(snapshot)
            engine.set_history(history)
        else:
            history.extend([{"role": "user", "text": step.teacher}, {"role": "student", "text": text}])
        write_jsonl(rows, {
            "version": version, "case": name, "turn": number, "phase": step.phase,
            "teacher": step.teacher, "reply": text, "warning": warning, "error": error,
            "verification_fallback": fallback, "knowledge_at_response": at_response,
            "trace": model.trace, "calls": [asdict(call) for call in calls.calls],
            "metrics": {**calls.summary(), "turn_elapsed_ms": round((perf_counter() - started) * 1000, 2)},
        })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, required=True, help="3c226ec 的工作副本")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--live", action="store_true", help="使用真实 DeepSeek 在 V0.2 上执行三份对照教材")
    args = parser.parse_args()
    try:
        baseline, old_calls, old_llm = load_baseline(args.baseline)
        config = official_config() if args.live else None
        with args.out.open("x", encoding="utf-8") as rows:
            if config:
                legacy_config = old_llm.LLMConfig(config.base_url, config.model, config.api_key,
                                                  config.timeout_seconds, config.thinking)
                for name, case in CASES.items():
                    model = Capture(old_llm.LLMClient(legacy_config))
                    engine = baseline.L2Engine(model)
                    engine.initialize(case.topic, case.initial)
                    compare(rows, engine, model, old_calls.Calls, old_calls.StageError,
                            case.steps, name, "V0.2/DeepSeek")
                    print(f"V0.2 {name} 完成", flush=True)
            else:
                steps = [Step("teach", NOVEL_ADD), Step("pre", ANCHOR)]
                steps.extend(Step("transfer", question) for question in FOLLOWUPS)
                for engine_cls, calls_module, version in (
                    (baseline.L2Engine, old_calls, "V0.2/scripted"),
                    (L2Engine, importlib.import_module("agent._model"), "V0.2.1/scripted"),
                ):
                    model = Capture(ReplayModel())
                    engine = engine_cls(model)
                    case = CASES["fog_bridge"]
                    engine.initialize(case.topic, case.initial)
                    compare(rows, engine, model, calls_module.Calls, calls_module.StageError,
                            steps, "missing_exercise_context", version)
    except (LLMError, ValueError, OSError) as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
