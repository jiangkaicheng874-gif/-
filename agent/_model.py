"""原型内部的结构化模型调用和每轮计量。"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from time import perf_counter
from typing import Optional, Protocol, Sequence

from .llm import ChatResult, LLMError, Message


class Model(Protocol):
    def chat_with_metrics(
        self, messages: Sequence[Message], *, max_tokens: Optional[int] = None
    ) -> ChatResult: ...


@dataclass(frozen=True)
class Call:
    stage: str
    elapsed_ms: float
    input_tokens: Optional[int]
    output_tokens: Optional[int]
    response_received: bool


@dataclass
class Calls:
    calls: list[Call] = field(default_factory=list)

    trace: list[dict] | None = None

    def record(self, event: str, **data) -> None:
        if self.trace is not None:
            self.trace.append({"event": event, **data})

    def summary(self) -> dict:
        return {
            "calls": len(self.calls),
            "input_tokens_known": sum(c.input_tokens or 0 for c in self.calls),
            "output_tokens_known": sum(c.output_tokens or 0 for c in self.calls),
            "calls_with_unknown_usage": sum(
                c.input_tokens is None or c.output_tokens is None for c in self.calls
            ),
            "model_elapsed_ms": round(sum(c.elapsed_ms for c in self.calls), 2),
        }


class StageError(LLMError):
    def __init__(self, stage: str, message: str, calls: Calls):
        super().__init__(f"{stage}：{message}")
        self.stage = stage
        self.calls = calls


def invalid(stage: str, calls: Calls) -> StageError:
    return StageError(stage, "模型输出不符合当前步骤的约定。", calls)


def request_text(model: Model, calls: Calls, stage: str, prompt: str,
                 data: dict, max_tokens: int) -> str:
    messages: list[Message] = [
        {"role": "system", "content": prompt},
        {"role": "user", "content": json.dumps(data, ensure_ascii=False)},
    ]
    start = perf_counter()
    try:
        result = model.chat_with_metrics(messages, max_tokens=max_tokens)
    except LLMError as exc:
        calls.calls.append(Call(stage, (perf_counter() - start) * 1000, None, None, False))
        calls.record("model_error", stage=stage, error=str(exc))
        raise StageError(stage, str(exc), calls) from None
    calls.calls.append(Call(stage, result.elapsed_ms, result.prompt_tokens, result.completion_tokens, True))
    calls.record("model_result", stage=stage, content=result.content)
    return result.content.strip()


def request_json(model: Model, calls: Calls, stage: str, prompt: str,
                 data: dict, max_tokens: int) -> dict:
    content = request_text(model, calls, stage, prompt, data, max_tokens)
    if content.startswith("```") and content.endswith("```"):
        content = content.partition("\n")[2][:-3].strip()
    try:
        value = json.loads(content)
    except ValueError:
        raise invalid(stage, calls) from None
    if not isinstance(value, dict):
        raise invalid(stage, calls)
    return value
