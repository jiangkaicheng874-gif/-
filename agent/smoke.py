"""执行 DeepSeek 官方 API 的单轮和两轮实测，输出 JSON Lines。"""

from __future__ import annotations

import json
import secrets
import sys
from typing import Optional, Sequence

from .llm import LLMClient, LLMConfig, LLMConfigError, LLMError, Message


def _record(event: dict) -> None:
    print(json.dumps(event, ensure_ascii=False), flush=True)


def _probe(
    client: LLMClient, name: str, messages: Sequence[Message], expected: str
) -> Optional[str]:
    try:
        result = client.chat_with_metrics(messages, max_tokens=32)
    except LLMError as exc:
        _record({"test": name, "passed": False, "error": str(exc)})
        return None

    content_matches = result.content.strip() == expected
    passed = content_matches and not result.reasoning_returned
    _record({
        "test": name,
        "passed": passed,
        "content_matches": content_matches,
        "reasoning_returned": result.reasoning_returned,
        "elapsed_ms": round(result.elapsed_ms, 2),
        "input_tokens": result.prompt_tokens,
        "output_tokens": result.completion_tokens,
        "cache_hit": None if result.cache_hit_tokens is None else result.cache_hit_tokens > 0,
        "cache_hit_tokens": result.cache_hit_tokens,
        "cache_miss_tokens": result.cache_miss_tokens,
    })
    return result.content if passed else None


def main() -> int:
    try:
        config = LLMConfig.from_env()
        if (config.base_url, config.model, config.thinking) != (
            "https://api.deepseek.com", "deepseek-flash", "disabled"
        ):
            raise LLMConfigError("本实测命令仅使用 DeepSeek 官方地址、deepseek-flash 和 disabled 模式。")
    except LLMError as exc:
        print(f"未发起实测：{exc}", file=sys.stderr)
        return 1

    client = LLMClient(config)
    _record({"provider": "DeepSeek", "model": config.model, "thinking": config.thinking})
    if _probe(
        client, "single_turn", [{"role": "user", "content": "请只回复 READY，不加标点。"}], "READY"
    ) is None:
        return 1

    # 每次使用随机测试词；后续问题不重复它，以验证是否真的传入了上下文。
    marker = "M" + secrets.token_hex(4)
    initial: Message = {
        "role": "user",
        "content": f"这次对话的测试词是 {marker}。记住它，现在只回复 OK，不加标点。",
    }
    reply = _probe(client, "multi_turn_1", [initial], "OK")
    if reply is None:
        return 1
    answer = _probe(
        client,
        "multi_turn_2",
        [
            initial,
            {"role": "assistant", "content": reply},
            {"role": "user", "content": "刚才的测试词是什么？只回复测试词，不加标点。"},
        ],
        marker,
    )
    return 0 if answer is not None else 1


if __name__ == "__main__":
    raise SystemExit(main())
