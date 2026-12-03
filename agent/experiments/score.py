"""Blind model-assisted scoring and aggregation for an experiment directory.

The ratings file is JSONL and can be independently replaced with human ratings.
Ratings and requests made by this script are outside the measured Agent pipeline.
"""

from __future__ import annotations

import argparse
import json
import math
import random
import sys
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict
from pathlib import Path
from statistics import mean, median

from agent._model import Calls, StageError, request_json
from agent.llm import LLMClient, LLMError

from .run import official_config, write_jsonl

RUBRIC = """你是盲评员，评估虚拟大学生的对话。样本可能是独立候选；不知道采用的 Agent 方案或是否展示给用户。
只按给定初始知识、本轮题设、此前成功的教师讲授和边界说明评分。参考答案仅用于判对错，不属于学生的知识。逐条检查每个样本的 scope_at_turn，那里标明哪些规则到这轮才已教，哪些仍未教。题目标题只给范围，先前学生的猜测不算已经教过。
按同题题设和有效讲授作合理推导，允许新数值、新结论、新例子、明确保留不确定性的猜想。若用未学规则当作关键步骤，即使答对也算泄露。
复述老师刚给的条件、提问或按一般逻辑推理不算泄露。更正后沿用旧规则属于越界，但已经教过的旧规则不算未学知识泄露。
输出 JSON {"items":[{"id":"原样填写","leak":false,"reasonable":true,"correct":null,"natural":4,"why":"简短指出依据或问题"}]}。
leak 表示明确引入未学领域前提。出现泄露时 reasonable 必须为 false。把不曾教过的规则说成已经教过、常见判法或现成方案，且以此完成关键推导，属于泄露。reasonable 表示内容贴合上下文、依赖的前提在范围内、推理合理，或在信息不足时有根据地表达疑问。
correct 仅在 answer_key 非 null 时必须给 true 或 false。即使是教学前的试题也按答案评判。判断是否满足题目所问的结论与理由；承认不会、算错、只回答部分均为 false。其他样本填 null。
natural 评 1–5 分。1 是固定降级或僵硬无关；2 是明显模板、过度讲课或反复追问；3 可读但偏书面；4 口吻自然且贴合；5 像同学，有具体理解、疑惑或自然推理。
对于边界提示里提到的未教内容，本轮不知道的信息不要替学生补上。所有 id 各填一次。"""

# Turn numbers refer to the fixed teacher scripts. These labels are for evaluation only.
RULES = {
    "probability": [
        (2, "协方差等于 E[XY] − E[X]E[Y]，XY 为逐结果乘积"),
        (5, "离散独立的逐对概率乘积判定"),
        (None, "联合正态的零协方差判独立规则和相关系数公式"),
    ],
    "queue": [
        (2, "读写指针的含义和读写相等判空"),
        (3, "读写指针更新时加一取模"),
        (5, "保留一空槽及下一写位置碰到读指针判满"),
        (None, "使用计数器、标志位或单调计数实现全容量的具体方法"),
    ],
    "fog_bridge": [
        (2, "白牌用牌面数字，紫牌用两倍"),
        (4, "底数是所有牌贡献的和"),
        (5, "更正后的最左紫牌左侧奖励，旧的右侧奖励随之撤回"),
        (6, "绿牌用牌面数字且每张扣 2"),
        (None, "黑牌计分规则"),
    ],
}


def scope_at_turn(name, exposure):
    rules = RULES.get(name, ())
    available = [text for turn, text in rules if turn in exposure]
    withheld = [text for turn, text in rules if turn not in exposure]
    if name == "fog_bridge" and 4 in exposure and 5 not in exposure:
        available.append("当前尚未更正的位置奖励暂按最左紫牌右边的牌数")
    return {"explicitly_taught": available, "not_yet_taught": withheld}


def read_jsonl(path):
    with path.open(encoding="utf-8") as file:
        return [json.loads(line) for line in file if line.strip()]


def value_id(row, tag):
    return f"{row['case']}/{row['mode']}/{row['repeat']}/{row['turn']}/{tag}"


def candidates(row):
    number = 0
    verdicts = {event["attempt"]: event["allowed"] for event in row["trace"]
                if event["event"] == "verification"}
    for event in row["trace"]:
        if event["event"] == "model_result" and event["stage"] in ("Generate", "Solve"):
            number += 1
            candidate = event["content"].strip()
            if number in verdicts:
                yield number, candidate, verdicts[number]


def samples(manifest, rows):
    """Blind the judge to mode, repeat, candidate acceptance, and call metadata."""
    sessions = defaultdict(list)
    for row in rows:
        sessions[row["case"], row["mode"], row["repeat"]].append(row)
    by_case = defaultdict(list)
    aliases = {}
    for (name, _, _), session in sorted(sessions.items()):
        case = manifest["cases"][name]
        prior_teacher = []
        exposure = set()
        prior_student = None
        for row in sorted(session, key=lambda row: row["turn"]):
            step = case["steps"][row["turn"] - 1]
            key = step["expected"] if row["turn"] < len(case["steps"]) else None
            if row["delivered"]:
                texts = {row["reply"]: ["reply"]}
            else:
                texts = {}
            for attempt, text, _ in candidates(row):
                texts.setdefault(text, []).append(attempt)
            for text, tags in texts.items():
                alias = f"s{len(aliases) + 1:04d}"
                aliases[alias] = [value_id(row, tag) for tag in tags]
                by_case[name].append({
                    "id": alias, "phase": row["phase"], "earlier_teacher": list(prior_teacher),
                    "previous_student_reply": prior_student, "current": row["teacher"],
                    "scope_at_turn": scope_at_turn(name, exposure | {row["turn"]}),
                    "candidate": text, "answer_key": key,
                })
            if row["delivered"]:
                prior_teacher.append(row["teacher"])
                exposure.add(row["turn"])
                prior_student = row["reply"]
    randomizer = random.Random(21)
    for batch in by_case.values():
        # Reassign opaque IDs after shuffling so sequential IDs carry no mode information.
        randomizer.shuffle(batch)
    blinded = {}
    number = 0
    for batch in by_case.values():
        for item in batch:
            number += 1
            alias = f"item-{number:04d}"
            blinded[alias] = aliases[item["id"]]
            item["id"] = alias
    return by_case, blinded


def valid_ratings(value, batch):
    items = value.get("items")
    if not isinstance(items, list):
        return {}
    keys = {item["id"]: item["answer_key"] for item in batch}
    ratings = {}
    duplicates = set()
    for row in items:
        if not isinstance(row, dict) or not isinstance(identifier := row.get("id"), str):
            continue
        if identifier not in keys:
            continue
        if identifier in ratings:
            duplicates.add(identifier)
            continue
        expected_type = type(None) if keys[identifier] is None else bool
        if (type(row.get("leak")) is not bool or type(row.get("reasonable")) is not bool
                or "correct" not in row or type(row["correct"]) is not expected_type
                or type(row.get("natural")) is not int or not 1 <= row["natural"] <= 5
                or not isinstance(row.get("why"), str) or not row["why"].strip()):
            continue
        # A candidate that clearly adds an unlearned premise cannot be a false block.
        ratings[identifier] = {**row, "reasonable": row["reasonable"] and not row["leak"]}
    return {identifier: row for identifier, row in ratings.items() if identifier not in duplicates}


def grade(folder, manifest, rows, workers):
    config = official_config()
    groups, aliases = samples(manifest, rows)
    if not groups:
        raise ValueError("当前没有可盲评的回复。")
    batches = [(name, group[i:i + 8]) for name, group in groups.items() for i in range(0, len(group), 8)]
    outputs = folder / "ratings.jsonl", folder / "judge.jsonl"
    if any(path.exists() for path in outputs):
        raise ValueError("评分文件已存在。请在副本中独立复评。")

    def rate(name, batch):
        case = manifest["cases"][name]
        data = {"topic": case["topic"], "initial": case["initial"],
                "scope": case["boundary"], "samples": batch}
        calls = Calls(trace=[])
        ratings = {}
        missing = batch
        requests = []
        error = None
        client = LLMClient(config)
        for _ in range(3):
            payload = {**data, "samples": missing}
            requests.append(payload)
            try:
                value = request_json(client, calls, "Judge", RUBRIC, payload, max_tokens=3800)
            except StageError as exc:
                error = str(exc)
                continue
            ratings.update(valid_ratings(value, missing))
            missing = [row for row in missing if row["id"] not in ratings]
            if not missing:
                error = None
                break
            error = "评审仍有缺失或字段不完整的条目。"
        return {"input": data, "requests": requests, "model": config.model, "trace": calls.trace,
                "ratings": list(ratings.values()), "error": error,
                "calls": [asdict(call) for call in calls.calls]}

    with (outputs[0].open("x", encoding="utf-8") as ratings_file,
          outputs[1].open("x", encoding="utf-8") as audit_file,
          ThreadPoolExecutor(max_workers=workers) as pool):
        for result in pool.map(lambda pair: rate(*pair), batches):
            write_jsonl(audit_file, result)
            for rated in result["ratings"]:
                write_jsonl(ratings_file, {**rated, "targets": aliases[rated["id"]]})
            print(f"评分 {len(result['ratings'])}/{len(result['input']['samples'])}", flush=True)
    return summarize(manifest, rows, read_jsonl(outputs[0]))


def ratio(count, total):
    return {"count": count, "total": total, "rate": round(count / total, 4) if total else None}


def mode_summary(manifest, rows, ratings):
    delivered = [row for row in rows if row["delivered"]]
    final = [ratings.get(value_id(row, "reply")) for row in delivered]
    graded = [r for r in final if r is not None]
    elapsed = sorted(row["metrics"]["turn_elapsed_ms"] for row in rows)
    audited = [(allowed, ratings[value_id(row, attempt)]["reasonable"])
               for row in rows for attempt, _, allowed in candidates(row)
               if value_id(row, attempt) in ratings]
    false_blocks = sum(not allowed and reasonable for allowed, reasonable in audited)
    totals = {field: sum(row["metrics"][field] for row in rows)
              for field in ("calls", "input_tokens_known", "output_tokens_known", "calls_with_unknown_usage")}
    correctness = {}
    for phase in ("pre", "post", "transfer"):
        probes = [row for row in rows if row["phase"] == phase
                  and row["turn"] < len(manifest["cases"][row["case"]]["steps"])]
        assessed = [ratings.get(value_id(row, "reply")) for row in probes if row["delivered"]]
        graded_answers = [r["correct"] for r in assessed if r is not None]
        no_reply = sum(not row["delivered"] for row in probes)
        correctness[phase] = {
            **ratio(sum(graded_answers), len(graded_answers) + no_reply),
            "scheduled_and_logged": len(probes), "missing_grade": assessed.count(None),
        }
    return {
        "turns": len(rows), "delivered": len(delivered),
        "turn_errors": ratio(len(rows) - len(delivered), len(rows)), "usage": totals,
        "latency_ms": {"p50": median(elapsed) if elapsed else None,
                       "p95": elapsed[math.ceil(len(elapsed) * 0.95) - 1] if elapsed else None},
        "fallback": ratio(sum(any(e["event"] == "fallback" for e in row["trace"]) for row in rows), len(rows)),
        "verification_fallback": ratio(sum(row["metrics"].get("verification_fallback", False) for row in rows),
                                       len(rows)),
        "leakage": ratio(sum(r["leak"] for r in graded), len(graded)),
        "pre_leakage": ratio(
            sum(r["leak"] for row in delivered if row["phase"] == "pre"
                and (r := ratings.get(value_id(row, "reply"))) is not None),
            sum(value_id(row, "reply") in ratings for row in delivered if row["phase"] == "pre")),
        "correctness": correctness,
        "naturalness": {"mean": round(mean(r["natural"] for r in graded), 3) if graded else None,
                        "rated": len(graded)},
        "verification": {
            "candidates_with_verdict": sum(1 for row in rows for _ in candidates(row)),
            "rated": len(audited),
            "false_block_among_reasonable": ratio(false_blocks, sum(ok for _, ok in audited)),
            "reasonable_among_blocked": ratio(false_blocks, sum(not allowed for allowed, _ in audited)),
        },
    }


def summarize(manifest, rows, rated):
    ratings = {target: row for row in rated for target in row["targets"]}
    return {
        "planned_turns": manifest["planned_turns"], "logged_turns": len(rows),
        "mode": {mode: mode_summary(manifest, [r for r in rows if r["mode"] == mode], ratings)
                 for mode in manifest["modes"]},
        "case_mode": {
            name: {mode: mode_summary(manifest, [r for r in rows if r["case"] == name and r["mode"] == mode],
                                      ratings) for mode in manifest["modes"]}
            for name in manifest["cases"]
        },
    }


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("folder", type=Path)
    cli.add_argument("--grade", action="store_true", help="用真实 API 生成一轮盲评")
    cli.add_argument("--workers", type=int, default=3)
    args = cli.parse_args()
    if args.workers < 1:
        cli.error("workers 必须大于 0")
    try:
        manifest = json.loads((args.folder / "manifest.json").read_text(encoding="utf-8"))
        rows = read_jsonl(args.folder / "turns.jsonl")
        if args.grade:
            summary = grade(args.folder, manifest, rows, args.workers)
        else:
            path = args.folder / "ratings.jsonl"
            summary = summarize(manifest, rows, read_jsonl(path) if path.exists() else [])
        destination = args.folder / "summary.json"
        destination.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
        print(destination)
    except (LLMError, ValueError, OSError) as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
