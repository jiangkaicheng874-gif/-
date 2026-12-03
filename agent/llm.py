"""OpenAI 兼容 Chat Completions 文本客户端。"""

from __future__ import annotations

import json
import math
import os
from dataclasses import dataclass, field
from http.client import HTTPException
from pathlib import Path
from time import perf_counter
from typing import Literal, Optional, Sequence, TypedDict
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


class Message(TypedDict):
    role: Literal["system", "user", "assistant"]
    content: str


@dataclass(frozen=True)
class ChatResult:
    content: str
    elapsed_ms: float
    prompt_tokens: Optional[int]
    completion_tokens: Optional[int]
    cache_hit_tokens: Optional[int]
    cache_miss_tokens: Optional[int]
    reasoning_returned: bool


class LLMError(Exception):
    """可安全显示给调用者的错误。"""


class LLMConfigError(LLMError):
    """本地配置缺失或无效。"""


class LLMRequestError(LLMError):
    """模型请求未完成。"""

    def __init__(self, message: str, status_code: Optional[int] = None) -> None:
        super().__init__(message)
        self.status_code = status_code


class LLMResponseError(LLMError):
    """服务返回内容不符合文本响应约定。"""


def _read_env(path: Path) -> dict[str, str]:
    """读取本模块使用的简单 KEY=VALUE 格式，不执行 shell 展开。"""
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return {}
    except (OSError, UnicodeError):
        raise LLMConfigError("无法读取 agent/.env，请检查文件权限与 UTF-8 编码。") from None

    values: dict[str, str] = {}
    for number, raw in enumerate(lines, start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        key, value = key.strip(), value.strip()
        error = f"agent/.env 第 {number} 行格式无效，应为 KEY=VALUE。"
        if not sep or not key or not key.isidentifier():
            raise LLMConfigError(error)
        if value.startswith(("'", '"')):
            if len(value) < 2 or value[-1] != value[0]:
                raise LLMConfigError(error)
            value = value[1:-1]
        values[key] = value
    return values


@dataclass(frozen=True)
class LLMConfig:
    base_url: str
    model: str
    api_key: str = field(repr=False)
    timeout_seconds: float = 30
    thinking: Optional[Literal["enabled", "disabled"]] = None

    @classmethod
    def from_env(cls, env_file: Optional[Path] = None) -> LLMConfig:
        path = env_file if env_file is not None else Path(__file__).with_name(".env")
        values = {**_read_env(path), **os.environ}
        required = ("LLM_BASE_URL", "LLM_MODEL", "LLM_API_KEY")
        missing = [key for key in required if not values.get(key, "").strip()]
        if missing:
            raise LLMConfigError("缺少配置：" + "、".join(missing) + "。请填写 agent/.env 或设置环境变量。")

        base_url, model, api_key = (values[key].strip() for key in required)
        base_url = base_url.rstrip("/")
        error = "LLM_BASE_URL 应为 HTTPS 基础地址；本地服务可使用回环 HTTP 地址。"
        try:
            url = urlsplit(base_url)
            port = url.port
        except ValueError:
            raise LLMConfigError(error) from None
        is_loopback = url.hostname in {"localhost", "127.0.0.1", "::1"}
        if (
            not url.hostname
            or url.username is not None
            or url.password is not None
            or "?" in base_url
            or "#" in base_url
            or not all(33 <= ord(ch) <= 126 for ch in base_url)
            or port == 0
            or (url.scheme != "https" and not (url.scheme == "http" and is_loopback))
        ):
            raise LLMConfigError(error)
        if url.path.endswith("/chat/completions"):
            raise LLMConfigError("LLM_BASE_URL 请填写基础地址，去掉 /chat/completions。")
        if not all(33 <= ord(ch) <= 126 for ch in api_key):
            raise LLMConfigError("LLM_API_KEY 格式无效，请检查是否含空格或非 ASCII 字符。")
        try:
            timeout = float(values.get("LLM_TIMEOUT_SECONDS", "30"))
            if not math.isfinite(timeout) or timeout <= 0:
                raise ValueError
        except ValueError:
            raise LLMConfigError("LLM_TIMEOUT_SECONDS 应为有限的正数。") from None
        thinking_value = values.get("LLM_THINKING", "").strip().lower()
        if thinking_value == "disabled":
            thinking = "disabled"
        elif thinking_value == "enabled":
            thinking = "enabled"
        elif not thinking_value:
            thinking = None
        else:
            raise LLMConfigError("LLM_THINKING 只支持 enabled、disabled 或留空。")
        return cls(base_url, model, api_key, timeout, thinking)


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        # 不把带 Authorization 的请求跟随到其他地址。
        return None


def _http_message(status: int) -> str:
    if 300 <= status < 400:
        return "模型服务返回重定向，请核对基础地址。"
    if status in (401, 403):
        return "模型服务拒绝认证或访问，请检查密钥和模型权限。"
    if status == 402:
        return "模型服务账户余额不足，请检查账单。"
    if status == 404:
        return "模型或 API 路径不存在，请检查基础地址与模型名称。"
    if status == 429:
        return "模型服务触发限流或额度限制，请检查配额后重试。"
    if 500 <= status < 600:
        return "模型服务暂不可用，请稍后重试。"
    return "模型服务拒绝请求，请检查配置与请求格式。"


def _token_count(values: object, name: str) -> Optional[int]:
    if not isinstance(values, dict):
        return None
    value = values.get(name)
    return value if type(value) is int and value >= 0 else None


class LLMClient:
    def __init__(self, config: LLMConfig) -> None:
        self._config = config
        self._opener = build_opener(_NoRedirect())

    def chat(self, messages: Sequence[Message]) -> str:
        """发送本轮上下文并返回第一条文本回复；客户端不持有会话。"""
        return self.chat_with_metrics(messages).content

    def chat_with_metrics(
        self, messages: Sequence[Message], *, max_tokens: Optional[int] = None
    ) -> ChatResult:
        config = self._config
        fields = {"model": config.model, "messages": list(messages), "stream": False}
        if config.thinking is not None:
            fields["thinking"] = {"type": config.thinking}
        if max_tokens is not None:
            fields["max_tokens"] = max_tokens
        body = json.dumps(
            fields,
            ensure_ascii=False,
        ).encode("utf-8")
        request = Request(
            f"{config.base_url}/chat/completions",
            data=body,
            method="POST",
            headers={
                "Authorization": f"Bearer {config.api_key}",
                "Content-Type": "application/json",
                "Accept": "application/json",
            },
        )
        try:
            started = perf_counter()
            with self._opener.open(request, timeout=config.timeout_seconds) as response:
                data = response.read()
            elapsed_ms = (perf_counter() - started) * 1000
        except HTTPError as exc:
            status = exc.code
            exc.close()
            # 不输出上游响应体、请求头或原始异常。
            raise LLMRequestError(f"HTTP {status}：{_http_message(status)}", status) from None
        except TimeoutError:
            raise LLMRequestError("模型请求超时，请重试或调整 LLM_TIMEOUT_SECONDS。") from None
        except URLError as exc:
            if isinstance(exc.reason, TimeoutError):
                raise LLMRequestError("模型请求超时，请重试或调整 LLM_TIMEOUT_SECONDS。") from None
            raise LLMRequestError("无法连接模型服务，请检查网络与 API 地址。") from None
        except (OSError, HTTPException):
            raise LLMRequestError("模型连接中断或返回了无效的 HTTP 响应，请重试。") from None

        try:
            payload = json.loads(data)
            message = payload["choices"][0]["message"]
            content = message["content"]
        except (ValueError, KeyError, IndexError, TypeError):
            raise LLMResponseError("模型服务未返回有效的 Chat Completions 文本响应。") from None
        if not isinstance(content, str) or not content.strip():
            raise LLMResponseError("模型服务未返回非空文本，请确认模型支持文本对话。")
        usage = payload.get("usage")
        hit = _token_count(usage, "prompt_cache_hit_tokens")
        if hit is None and isinstance(usage, dict):
            hit = _token_count(usage.get("prompt_tokens_details"), "cached_tokens")
        return ChatResult(
            content=content,
            elapsed_ms=elapsed_ms,
            prompt_tokens=_token_count(usage, "prompt_tokens"),
            completion_tokens=_token_count(usage, "completion_tokens"),
            cache_hit_tokens=hit,
            cache_miss_tokens=_token_count(usage, "prompt_cache_miss_tokens"),
            reasoning_returned=bool(message.get("reasoning_content")),
        )
