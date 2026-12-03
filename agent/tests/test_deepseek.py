import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from agent.llm import ChatResult, LLMClient, LLMConfig, LLMConfigError
from agent.smoke import main


TEST_CONFIG = LLMConfig("https://api.deepseek.com", "deepseek-flash", "test-only-dummy", thinking="disabled")


class DeepSeekTests(unittest.TestCase):
    def test_reads_thinking_mode_from_env_file_and_rejects_invalid_value(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / ".env"
            path.write_text(
                "LLM_BASE_URL=https://api.deepseek.com\nLLM_MODEL=deepseek-flash\n"
                "LLM_API_KEY=test-only-dummy\nLLM_THINKING=disabled\n",
                encoding="utf-8",
            )
            with patch.dict(os.environ, {}, clear=True):
                self.assertEqual(LLMConfig.from_env(path), TEST_CONFIG)
            with patch.dict(os.environ, {"LLM_THINKING": "off"}, clear=True):
                with self.assertRaisesRegex(LLMConfigError, "LLM_THINKING"):
                    LLMConfig.from_env(path)

    def test_posts_thinking_disabled_and_reads_deepseek_usage(self):
        raw = {
            "choices": [{"message": {"content": "READY", "reasoning_content": None}}],
            "usage": {
                "prompt_tokens": 183,
                "completion_tokens": 2,
                "prompt_cache_hit_tokens": 128,
                "prompt_cache_miss_tokens": 55,
            },
        }
        with patch("agent.llm.build_opener") as build:
            opener = build.return_value.open
            opener.return_value = io.BytesIO(json.dumps(raw).encode())
            result = LLMClient(TEST_CONFIG).chat_with_metrics(
                [{"role": "user", "content": "test"}], max_tokens=32
            )
        request = opener.call_args.args[0]
        self.assertEqual(request.full_url, "https://api.deepseek.com/chat/completions")
        self.assertEqual(json.loads(request.data)["thinking"], {"type": "disabled"})
        self.assertEqual(json.loads(request.data)["max_tokens"], 32)
        self.assertEqual(
            (result.prompt_tokens, result.completion_tokens, result.cache_hit_tokens, result.cache_miss_tokens),
            (183, 2, 128, 55),
        )
        self.assertFalse(result.reasoning_returned)
        self.assertGreaterEqual(result.elapsed_ms, 0)

    def test_missing_cache_count_differs_from_zero(self):
        payload = {"choices": [{"message": {"content": "OK"}}]}
        with patch("agent.llm.build_opener") as build:
            build.return_value.open.side_effect = [
                io.BytesIO(json.dumps(payload).encode()),
                io.BytesIO(json.dumps({
                    **payload, "usage": {"prompt_tokens_details": {"cached_tokens": 0}}
                }).encode()),
            ]
            client = LLMClient(TEST_CONFIG)
            messages = [{"role": "user", "content": "test"}]
            self.assertIsNone(client.chat_with_metrics(messages).cache_hit_tokens)
            self.assertEqual(client.chat_with_metrics(messages).cache_hit_tokens, 0)

    def test_smoke_checks_two_turns_and_emits_per_request_metrics(self):
        def result(content):
            return ChatResult(content, 12, 10, 2, 0, 10, False)

        with (
            patch("agent.smoke.LLMConfig.from_env", return_value=TEST_CONFIG),
            patch("agent.smoke.LLMClient") as client,
            patch("agent.smoke.secrets.token_hex", return_value="1234abcd"),
            redirect_stdout(io.StringIO()) as output,
        ):
            invoke = client.return_value.chat_with_metrics
            invoke.side_effect = [result("READY"), result("OK"), result("M1234abcd")]
            self.assertEqual(main(), 0)
        followup = invoke.call_args_list[2].args[0]
        self.assertEqual([msg["role"] for msg in followup], ["user", "assistant", "user"])
        self.assertNotIn("M1234abcd", followup[-1]["content"])
        events = [json.loads(row) for row in output.getvalue().splitlines()]
        self.assertEqual([event["test"] for event in events[1:]], [
            "single_turn", "multi_turn_1", "multi_turn_2"
        ])
        self.assertTrue(all(event["passed"] for event in events[1:]))
        self.assertTrue(all(event["cache_hit"] is False for event in events[1:]))
