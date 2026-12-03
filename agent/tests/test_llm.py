import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError, URLError

from agent.llm import (
    LLMClient,
    LLMConfig,
    LLMConfigError,
    LLMRequestError,
    LLMResponseError,
)


DUMMY_KEY = "test-only-dummy"
MESSAGES = [{"role": "user", "content": "请回复收到"}]
TEST_ENV = {
    "LLM_BASE_URL": "https://example.invalid/api/v1/",
    "LLM_MODEL": "test-model",
    "LLM_API_KEY": DUMMY_KEY,
}


class ConfigTests(unittest.TestCase):
    def setUp(self):
        tempdir = tempfile.TemporaryDirectory()
        self.addCleanup(tempdir.cleanup)
        self.env_file = Path(tempdir.name) / ".env"

    def test_env_overrides_local_file_and_key_is_hidden_in_repr(self):
        self.env_file.write_text(
            "# 本地配置\nLLM_BASE_URL=https://example.invalid/api/v1/\n"
            "LLM_MODEL='local-model'\nLLM_API_KEY='test-only-dummy'\n",
            encoding="utf-8",
        )
        with patch.dict(os.environ, {"LLM_MODEL": "env-model"}, clear=True):
            config = LLMConfig.from_env(self.env_file)
        self.assertEqual(config.base_url, "https://example.invalid/api/v1")
        self.assertEqual(config.model, "env-model")
        self.assertEqual(config.api_key, DUMMY_KEY)
        self.assertEqual(config.timeout_seconds, 30)
        self.assertNotIn(DUMMY_KEY, repr(config))

    def test_missing_key_is_reported(self):
        env = {**TEST_ENV, "LLM_API_KEY": ""}
        with patch.dict(os.environ, env, clear=True):
            with self.assertRaisesRegex(LLMConfigError, "LLM_API_KEY"):
                LLMConfig.from_env(self.env_file)

    def test_invalid_urls_are_rejected(self):
        for url in (
            "https://example.invalid/v1/chat/completions",
            "http://example.invalid/v1",
            "https://example.invalid:99999/v1",
            "https://user:test-only-dummy@example.invalid/v1",
        ):
            with self.subTest(url=url), patch.dict(
                os.environ, {**TEST_ENV, "LLM_BASE_URL": url}, clear=True
            ):
                with self.assertRaises(LLMConfigError) as error:
                    LLMConfig.from_env(self.env_file)
                self.assertNotIn(DUMMY_KEY, str(error.exception))

    def test_invalid_timeout_is_rejected(self):
        for timeout in ("NaN", "0", "abc"):
            with self.subTest(timeout=timeout), patch.dict(
                os.environ, {**TEST_ENV, "LLM_TIMEOUT_SECONDS": timeout}, clear=True
            ):
                with self.assertRaisesRegex(LLMConfigError, "LLM_TIMEOUT_SECONDS"):
                    LLMConfig.from_env(self.env_file)


class ClientTests(unittest.TestCase):
    def setUp(self):
        patcher = patch("agent.llm.build_opener")
        build = patcher.start()
        self.addCleanup(patcher.stop)
        self.open = build.return_value.open
        self.client = LLMClient(
            LLMConfig("https://example.invalid/api/v1", "test-model", DUMMY_KEY, 12)
        )

    def test_request_contract_and_reply(self):
        self.open.return_value = io.BytesIO(
            json.dumps({"choices": [{"message": {"content": "收到"}}]}).encode("utf-8")
        )
        self.assertEqual(self.client.chat(MESSAGES), "收到")
        request = self.open.call_args.args[0]
        self.assertEqual(request.full_url, "https://example.invalid/api/v1/chat/completions")
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.get_header("Authorization"), f"Bearer {DUMMY_KEY}")
        self.assertEqual(request.get_header("Content-type"), "application/json")
        self.assertEqual(
            json.loads(request.data),
            {"model": "test-model", "messages": MESSAGES, "stream": False},
        )
        self.assertEqual(self.open.call_args.kwargs["timeout"], 12)

    def test_http_errors_include_status_without_raw_provider_body(self):
        for status, detail in [(302, "重定向"), (401, "密钥"), (429, "限流"), (503, "暂不可用")]:
            with self.subTest(status=status):
                body = io.BytesIO(DUMMY_KEY.encode())
                self.open.side_effect = HTTPError(
                    "https://example.invalid", status, DUMMY_KEY, {}, body
                )
                with self.assertRaisesRegex(LLMRequestError, detail) as error:
                    self.client.chat(MESSAGES)
                self.assertEqual(error.exception.status_code, status)
                self.assertNotIn(DUMMY_KEY, str(error.exception))
                self.assertTrue(body.closed)

    def test_connection_failure_and_timeouts(self):
        for exc, message in (
            (URLError(DUMMY_KEY), "无法连接"),
            (URLError(TimeoutError(DUMMY_KEY)), "超时"),
            (TimeoutError(DUMMY_KEY), "超时"),
        ):
            with self.subTest(error=type(exc).__name__):
                self.open.side_effect = exc
                with self.assertRaisesRegex(LLMRequestError, message) as error:
                    self.client.chat(MESSAGES)
                self.assertNotIn(DUMMY_KEY, str(error.exception))

    def test_invalid_or_empty_response(self):
        for content in (b"not json", b'{"choices":[]}', b'{"choices":[{"message":{"content":null}}]}'):
            with self.subTest(content=content):
                self.open.return_value = io.BytesIO(content)
                with self.assertRaises(LLMResponseError):
                    self.client.chat(MESSAGES)
