"""学习引擎接口，以及以外部知识状态驱动的 L2 实现。"""

from __future__ import annotations

from copy import deepcopy
from dataclasses import dataclass
from time import perf_counter
from typing import Optional, Protocol

from . import reflect, respond
from ._model import Calls, Model, StageError
from .knowledge import Change, KnowledgeState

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
    def get_state(self) -> KnowledgeState: ...
    def reset(self) -> KnowledgeState: ...


class L2Engine:
    """用 DeepSeek 兼容客户端驱动提案；状态仅属于当前引擎实例。"""

    def __init__(self, model: Model):
        self._model = model
        self.initialize(TOPIC, INITIAL_KNOWLEDGE)

    def initialize(self, topic: str, initial_knowledge: tuple[str, ...]) -> KnowledgeState:
        if not topic.strip():
            raise ValueError("主题不能为空。")
        self._topic = topic
        self._initial = tuple(initial_knowledge)
        return self.reset()

    def get_state(self) -> KnowledgeState:
        return deepcopy(self._state)

    def reset(self) -> KnowledgeState:
        self._state = KnowledgeState(self._initial, (self._topic,))
        self._history: list[str] = []
        self._last_turn: Optional[LearningTurn] = None
        self._last_reply: Optional[StudentReply] = None
        return self.get_state()

    def export_snapshot(self) -> dict:
        from .snapshot import VERSION
        return {"version": VERSION, "topic": self._topic, "state": self._state.to_dict(),
                "context": list(self._history)}

    def restore_snapshot(self, snapshot: dict) -> None:
        from .snapshot import VERSION, restore_knowledge

        if (not isinstance(snapshot, dict) or type(snapshot.get("version")) is not int
                or snapshot["version"] != VERSION or snapshot.get("topic") != self._topic):
            raise ValueError("快照版本或题目不匹配。")
        context = snapshot.get("context")
        if (not isinstance(context, list) or len(context) > 2
                or any(not isinstance(line, str) or not 1 <= len(line) <= 4000 for line in context)):
            raise ValueError("无效的快照上下文。")
        state = restore_knowledge(snapshot.get("state"))
        if (tuple(item.text for item in state.initial_knowledge.values()) != self._initial
                or len(context) > state.turn):
            raise ValueError("快照初始知识或轮次不匹配。")
        self._state = state
        self._history = list(context)
        self._last_turn = self._last_reply = None

    def learn(self, explanation: str) -> LearningTurn:
        if not explanation.strip():
            raise ValueError("讲解不能为空。")
        started = perf_counter()
        number = self._state.turn + 1
        calls = Calls()
        extracted = reflect.extract(self._model, self._topic, explanation, self._history, calls)
        draft, changes = reflect.update(self._model, self._state, extracted, explanation, number, calls)
        # 两步都通过后才提交。验证或 API 抛错时保留原轮次、知识和上下文。
        self._state = draft
        if extracted.intent == "teach" and extracted.items:
            self._history = [*self._history[-1:], explanation]
        self._last_turn = LearningTurn(number, extracted.intent, explanation, changes, calls, started)
        self._last_reply = None
        return self._last_turn

    def respond(self, turn: LearningTurn) -> StudentReply:
        if turn is not self._last_turn:
            raise ValueError("只能回复当前会话最新且未被重置的教学轮次。")
        if self._last_reply is not None:
            return self._last_reply
        warning = None
        retrieved = respond.retrieve(self._state, turn.explanation)
        context = self._history
        if not context or context[-1] != turn.explanation:
            context = [*context, turn.explanation]
        try:
            text = respond.respond(
                self._model, self._topic, turn.intent, context,
                retrieved, turn.calls,
            )
        except StageError as exc:
            text = respond.fallback()
            warning = str(exc)
        metrics = {**turn.calls.summary(), "turn_elapsed_ms": round((perf_counter() - turn.started_at) * 1000, 2)}
        self._last_reply = StudentReply(text, metrics, warning)
        return self._last_reply
