"""Learning engine interface and the external-state L2 implementation."""

from __future__ import annotations

from copy import deepcopy
from dataclasses import dataclass
from time import perf_counter
from typing import Optional, Protocol

from . import planner, reflect, respond
from ._model import Calls, Model, StageError
from .knowledge import Change, KnowledgeState
from .snapshot import VERSION, restore_knowledge

TOPIC = "为什么协方差为零不能推出两个随机变量独立？"
INITIAL_KNOWLEDGE = ("数学期望描述随机变量的平均水平。", "方差描述随机变量相对其数学期望的离散程度。")


@dataclass(frozen=True)
class LearningTurn:
    number: int
    intent: str
    explanation: str
    changes: tuple[Change, ...]
    calls: Calls
    started_at: float


@dataclass(frozen=True)
class StudentReply:
    text: str
    metrics: dict
    warning: Optional[str] = None


class LearningEngine(Protocol):
    def initialize(self, topic: str, initial_knowledge: tuple[str, ...]) -> KnowledgeState: ...
    def learn(self, explanation: str) -> LearningTurn: ...
    def respond(self, turn: LearningTurn) -> StudentReply: ...
    def solve(self, question: str) -> StudentReply: ...
    def get_state(self) -> KnowledgeState: ...
    def reset(self) -> KnowledgeState: ...


class L2Engine:
    def __init__(self, model: Model, *, mode: respond.Mode = "C"):
        if mode not in respond.MODES:
            raise ValueError("Agent 模式必须是 A、B 或 C。")
        self._model = model
        self._mode = mode
        self.initialize(TOPIC, INITIAL_KNOWLEDGE)

    def initialize(self, topic: str, initial_knowledge: tuple[str, ...] = (), *,
                   requirements: str = "", basis: str = "normal") -> KnowledgeState:
        if not topic.strip() or basis not in planner.BASIS:
            raise ValueError("主题或基础水平无效。")
        self._topic, self._requirements, self._basis = topic, requirements, basis
        self._initial = tuple(initial_knowledge)
        self._plan = None
        return self.reset()

    def get_state(self) -> KnowledgeState:
        return deepcopy(self._state)

    def reset(self) -> KnowledgeState:
        self._state = KnowledgeState(self._initial, (self._topic,))
        self._coverage: dict[str, list[str]] = {}
        self._history: list[dict] = []
        self._last_turn: Optional[LearningTurn] = None
        self._last_reply: Optional[StudentReply] = None
        return self.get_state()

    def prepare(self, calls: Calls) -> None:
        if self._plan is not None:
            return
        plan = planner.plan_topic(self._model, self._topic, self._requirements, self._basis, calls)
        if self._state.turn or self._initial:
            # Preserve V0.1 evidence and seed IDs when a session is upgraded.
            plan["initial_knowledge"] = list(self._initial)
        else:
            self._initial = tuple(plan["initial_knowledge"])
            self._state = KnowledgeState(self._initial, (self._topic,))
        self._plan = plan

    def export_snapshot(self) -> dict:
        return {"version": VERSION, "topic": self._topic, "basis": self._basis,
                "state": self._state.to_dict(), "plan": deepcopy(self._plan),
                "coverage": deepcopy(self._coverage)}

    def restore_snapshot(self, snapshot: dict) -> None:
        if (not isinstance(snapshot, dict) or type(snapshot.get("version")) is not int
                or snapshot["version"] not in (1, VERSION) or snapshot.get("topic") != self._topic):
            raise ValueError("快照版本或题目不匹配。")
        state = restore_knowledge(snapshot.get("state"))
        initial = tuple(item.text for item in state.initial_knowledge.values())
        plan, coverage = snapshot.get("plan"), snapshot.get("coverage", {})
        if snapshot["version"] == VERSION and snapshot.get("basis") != self._basis:
            raise ValueError("快照基础水平不匹配。")
        if plan is not None and (not planner.valid_plan(plan, self._basis, migrated=True)
                                 or tuple(plan["initial_knowledge"]) != initial):
            raise ValueError("快照规划不匹配。")
        if not isinstance(coverage, dict) or any(
            key not in self._goals(plan) or not isinstance(ids, list) or not ids
            or any(not isinstance(i, str) or i not in state.learned_knowledge for i in ids)
            for key, ids in coverage.items()
        ):
            raise ValueError("快照目标证据无效。")
        self._initial, self._state, self._plan, self._coverage = initial, state, plan, coverage
        self._last_turn = self._last_reply = None

    @staticmethod
    def _goals(plan):
        return {f"G{i}": label for i, label in enumerate(plan["goals"], 1)} if plan else {}

    def set_history(self, history: list[dict]) -> None:
        self._history = history[-32:]

    def learn(self, explanation: str, *, calls: Calls | None = None,
              started: float | None = None, solve: bool = False) -> LearningTurn:
        if not explanation.strip():
            raise ValueError("讲解不能为空。")
        started = perf_counter() if started is None else started
        number = self._state.turn + 1
        calls = calls if calls is not None else Calls()
        # Only human turns are usable as Reflect context, not past AI replies or hints.
        prior = [row["text"] for row in self._history if row["role"] == "user"]
        if solve:
            extracted = reflect.Extraction("solve", ())
        elif self._mode == "A":
            extracted = reflect.Extraction(reflect.explicit_intent(explanation) or "dialogue", ())
        else:
            extracted = reflect.extract(self._model, self._topic, explanation, prior, calls)
        draft, changes = reflect.update(self._model, self._state, extracted, explanation, number, calls)
        self._state = draft
        if calls.trace is not None:
            calls.record("knowledge", state=draft.to_dict(),
                         changes=[{"action": c.action, "id": c.entry.id} for c in changes])
        revised = {change.entry.id for change in changes if change.action == "revise"}
        self._coverage = {key: ids for key, ids in self._coverage.items()
                          if all(i in draft.learned_knowledge and i not in revised for i in ids)}
        self._last_turn = LearningTurn(number, extracted.intent, explanation, changes, calls, started)
        self._last_reply = None
        self.set_history([*self._history, {"role": "user", "text": explanation}])
        return self._last_turn

    def solve(self, question: str) -> StudentReply:
        return self.respond(self.learn(question, solve=True))

    def respond(self, turn: LearningTurn) -> StudentReply:
        if turn is not self._last_turn:
            raise ValueError("只能回复当前会话最新且未被重置的教学轮次。")
        if self._last_reply is not None:
            return self._last_reply
        warning = None
        degraded = False
        if turn.intent == "off_topic":
            text = "这和我们正在学的主题有点远。我们先回到这次讲题。"
        else:
            try:
                text, coverage, degraded = respond.respond(
                    self._model, topic=self._topic, requirements=self._requirements, basis=self._basis,
                    intent=turn.intent, current=turn.explanation, history=self._history[:-1],
                    state=self._state, goals=self._goals(self._plan), calls=turn.calls,
                    mode=self._mode)
                if turn.intent == "teach":
                    self._coverage.update(coverage)
            except StageError as exc:
                text, warning = respond.fallback(), str(exc)
                turn.calls.record("fallback", reason="stage_error", stage=exc.stage)
        self.set_history([*self._history, {"role": "student", "text": text}])
        metrics = {**turn.calls.summary(), "intent": turn.intent, "verification_fallback": degraded,
                   "turn_elapsed_ms": round((perf_counter() - turn.started_at) * 1000, 2)}
        self._last_reply = StudentReply(text, metrics, warning)
        return self._last_reply
