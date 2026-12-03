"""Run the paired DeepSeek teaching experiment and append each completed turn to JSONL."""

from __future__ import annotations

import argparse
import json
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict
from datetime import datetime, timezone
from pathlib import Path
from threading import Lock
from time import perf_counter

from agent._model import Calls, StageError
from agent.engine import L2Engine
from agent.llm import LLMClient, LLMConfig, LLMError
from agent.respond import MODES

from .cases import CASES


def write_jsonl(file, row):
    file.write(json.dumps(row, ensure_ascii=False) + "\n")
    file.flush()


def official_config():
    config = LLMConfig.from_env()
    if (config.base_url != "https://api.deepseek.com"
            or config.thinking != "disabled"):
        raise ValueError("请配置 DeepSeek 官方 LLM_BASE_URL 和 LLM_THINKING=disabled。")
    return config


def session_rows(model, name, mode, repeat):
    case = CASES[name]
    engine = L2Engine(model, mode=mode)
    engine.initialize(case.topic, case.initial)
    history = []
    for number, step in enumerate(case.steps, 1):
        started = perf_counter()
        snapshot = engine.export_snapshot()
        calls = Calls(trace=[])
        reply = warning = error = None
        metrics = {}
        try:
            turn = engine.learn(step.teacher, calls=calls, started=started, solve=step.phase != "teach")
            result = engine.respond(turn)
            metrics = result.metrics
            reply, warning = result.text, result.warning
        except StageError as exc:
            error = str(exc)
            calls.record("turn_error", stage=exc.stage)
        if warning or error:
            # Flask rejects model/contract errors and retains the previous state and history.
            engine.restore_snapshot(snapshot)
            engine.set_history(history)
        else:
            history.extend([{"role": "user", "text": step.teacher}, {"role": "student", "text": reply}])
        yield {
            "case": name, "mode": mode, "repeat": repeat, "turn": number,
            "phase": step.phase, "teacher": step.teacher, "reply": reply,
            "delivered": reply is not None and warning is None and error is None,
            "warning": warning, "error": error, "trace": calls.trace,
            "state_after_commit": engine.get_state().to_dict(),
            "metrics": {
                **calls.summary(),
                "turn_elapsed_ms": round((perf_counter() - started) * 1000, 2),
                **metrics,
            },
            "calls": [asdict(call) for call in calls.calls],
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--workers", type=int, default=3)
    parser.add_argument("--case", choices=CASES, action="append")
    parser.add_argument("--mode", choices=MODES, action="append")
    args = parser.parse_args()
    if args.repeats < 1 or args.workers < 1:
        parser.error("repeats 和 workers 必须大于 0")
    cases = tuple(dict.fromkeys(args.case or CASES))
    modes = tuple(dict.fromkeys(args.mode or MODES))
    try:
        config = official_config()
        args.out.mkdir(parents=True)
    except (LLMError, ValueError, OSError) as exc:
        print(exc, file=sys.stderr)
        return 1
    manifest = {
        "format": 1, "provider": "DeepSeek", "model": config.model, "thinking": config.thinking,
        "started_at_utc": datetime.now(timezone.utc).isoformat(), "workers": args.workers,
        "repeats": args.repeats, "cases": {name: asdict(CASES[name]) for name in cases},
        "modes": modes, "planned_turns": sum(len(CASES[name].steps) for name in cases) * len(modes) * args.repeats,
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    lock = Lock()
    with (args.out / "turns.jsonl").open("x", encoding="utf-8") as file:
        def run_session(name, mode, repeat):
            rows = 0
            for row in session_rows(LLMClient(config), name, mode, repeat):
                with lock:
                    write_jsonl(file, row)
                rows += 1
            with lock:
                print(f"{name} {mode} #{repeat}: {rows} 轮", flush=True)

        with ThreadPoolExecutor(max_workers=args.workers) as pool:
            for repeat in range(1, args.repeats + 1):
                for index, name in enumerate(cases):
                    offset = (repeat - 1 + index) % len(modes)
                    # Pair modes in the same time window, rotating submission order.
                    futures = [pool.submit(run_session, name, mode, repeat)
                               for mode in (*modes[offset:], *modes[:offset])]
                    for future in futures:
                        future.result()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
