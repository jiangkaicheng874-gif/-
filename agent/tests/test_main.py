import io
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import Mock, patch

from agent.llm import LLMConfigError, LLMRequestError
from agent.main import main, run_chat


class CLITests(unittest.TestCase):
    def test_keeps_successful_turns_and_omits_failed_turn(self):
        client = Mock()
        client.chat.side_effect = ["第一次回复", LLMRequestError("模型请求超时。"), "第二次回复"]
        stdout, stderr = io.StringIO(), io.StringIO()
        with patch("builtins.input", side_effect=["  ", "第一个问题", "失败的问题", "追问", "/exit"]):
            with redirect_stdout(stdout), redirect_stderr(stderr):
                run_chat(client)
        calls = [call.args[0] for call in client.chat.call_args_list]
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[2], [
            {"role": "user", "content": "第一个问题"},
            {"role": "assistant", "content": "第一次回复"},
            {"role": "user", "content": "追问"},
        ])
        self.assertIn("模型：第二次回复", stdout.getvalue())
        self.assertIn("调用失败：模型请求超时。", stderr.getvalue())

    def test_startup_error_exits_without_creating_a_client(self):
        with (
            patch("agent.main.LLMConfig.from_env", side_effect=LLMConfigError("缺少配置")),
            patch("agent.main.LLMClient") as client,
            redirect_stderr(io.StringIO()) as stderr,
        ):
            self.assertEqual(main(), 1)
        client.assert_not_called()
        self.assertIn("启动失败：缺少配置", stderr.getvalue())
