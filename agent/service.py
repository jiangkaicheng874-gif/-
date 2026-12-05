"""HTTP boundary for the team's existing reply/evaluate Agent contract."""

from __future__ import annotations

import argparse
import hmac
import json
import os
import socket
import sys
from collections import OrderedDict
from concurrent.futures import Future
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Lock
from time import perf_counter

from ._model import Calls
from .engine import L2Engine
from .respond import fallback
from .llm import LLMClient, LLMConfig, LLMError, _read_env
from .respond import MODES, Mode
from .snapshot import LIMIT

PATH = "/teaching"


class Problem(Exception):
    def __init__(self, status, code):
        self.status, self.code = status, code


def encoded(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"),
                      sort_keys=True, allow_nan=False).encode("utf-8")


def bounded_text(value, limit):
    return isinstance(value, str) and bool(value.strip()) and len(value) <= limit and "\x00" not in value


class TeachingService:
    def __init__(self, model, cache_size=64, max_inflight=12, *, mode: Mode = "C"):
        self.model = model
        self.mode = mode
        self.cache_size, self.max_inflight = cache_size, max_inflight
        self.lock = Lock()
        self.pending = {}
        self.cache = OrderedDict()

    def handle(self, body):
        if not isinstance(body, dict):
            raise Problem(400, "invalid_request")
        operation, session, key, version = (
            body.get(name) for name in ("operation", "session_id", "request_id", "history_version")
        )
        assignment, history = body.get("assignment"), body.get("history")
        if (operation not in ("reply", "evaluate", "prepare") or type(session) is not int or session < 1
                or not bounded_text(key, 64) or type(version) is not int or version < 0
                or not isinstance(assignment, dict) or not bounded_text(assignment.get("question"), 4000)
                or body.get("basis") not in ("weak", "normal", "strong")
                or not isinstance(history, list) or len(history) > 32
                or any(not isinstance(m, dict) or m.get("role") not in ("user", "student", "teacher")
                       or not bounded_text(m.get("text"), 10000) for m in history)
                or (operation == "reply" and not bounded_text(body.get("text"), 4000))):
            raise Problem(400, "invalid_request")

        ident = (operation, session, key, version)
        digest = sha256(encoded(body)).digest()
        with self.lock:
            if ident in self.cache:
                recorded, result = self.cache[ident]
                if digest != recorded:
                    raise Problem(409, "request_id_conflict")
                self.cache.move_to_end(ident)
                return result
            if ident in self.pending:
                recorded, result = self.pending[ident]
                if digest != recorded:
                    raise Problem(409, "request_id_conflict")
                owner = False
            else:
                if len(self.pending) >= self.max_inflight:
                    raise Problem(503, "agent_busy")
                result = Future()
                self.pending[ident] = (digest, result)
                owner = True
        if not owner:
            return result.result()

        try:
            value = self._run(body)
        except BaseException as exc:
            with self.lock:
                del self.pending[ident]
                result.set_exception(exc)
            raise
        with self.lock:
            del self.pending[ident]
            self.cache[ident] = (digest, value)
            if len(self.cache) > self.cache_size:
                self.cache.popitem(last=False)
            result.set_result(value)
        return value

    def _run(self, body):
        assignment = body["assignment"]
        engine = L2Engine(self.model, mode=self.mode)
        engine.initialize(assignment["question"], requirements=assignment.get("requirements", ""),
                          basis=body["basis"])
        history = body["history"]
        quoted = body.get("quoted_context")
        if isinstance(quoted, str) and quoted.strip() and len(quoted) <= 1300:
            # Only generation sees the reference as non-teacher dialogue context.
            history = [*history, {"role": "student", "text": f"引用的既有消息（仅供对话指代，不是新讲授）：{quoted}"}]
        engine.set_history(history)
        snapshot = body.get("snapshot")
        if snapshot is not None:
            if len(encoded(snapshot)) > LIMIT:
                raise Problem(413, "state_too_large")
            try:
                engine.restore_snapshot(snapshot)
            except ValueError:
                raise Problem(422, "invalid_snapshot") from None
        if body["operation"] == "evaluate":
            knowledge = engine.get_state()
            if snapshot is None:
                return {"text": "当前没有已保存的讲题知识快照，暂不能评价讲解质量。"}
            return {"text": f"本次讲题记录了 {knowledge.turn} 轮，当前有 "
                    f"{len(knowledge.learned_knowledge)} 条待核验的讲解内容，"
                    f"{len(knowledge.unresolved_questions)} 个待回应的问题。"
                    "这份记录仅供复盘，掌握情况请以独立测验和教师复核为准。"}
        calls = Calls()
        started = perf_counter()
        engine.prepare(calls)
        if body["operation"] == "prepare":
            return {"snapshot": engine.export_snapshot(), "metrics": calls.summary()}
        interaction_prompts = {
            "请用自己的话复述目前听到的讲解。", "你自己算算当前题目。",
            "请说说哪里没听懂。", "请总结一下目前的讲解。",
        }
        update = engine.learn(body["text"], calls=calls, started=started,
                              solve=body["text"] in interaction_prompts)
        reply = engine.respond(update)
        if reply.warning:
            # 与 Flask 的承诺一致：Respond 失败时也不提交这一轮。
            raise Problem(502, "agent_reply_failed")
        # Presentation metadata only. The verification and all learning modes stay unchanged.
        value = {"text": reply.text, "metrics": reply.metrics,
                 "verified_for_speech": self.mode == "C" and reply.text != fallback()
                 and any(call.stage == "Verify" for call in calls.calls)}
        if "snapshot" in body:
            value["snapshot"] = engine.export_snapshot()
            if len(encoded(value["snapshot"])) > LIMIT:
                raise Problem(413, "state_too_large")
        return value


def handler_for(service, key):
    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            super().setup()
            self.connection.settimeout(10)

        def log_message(self, *_args):
            pass

        def send_json(self, status, payload):
            raw = encoded(payload)
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def do_POST(self):
            try:
                if self.path != PATH:
                    raise Problem(404, "not_found")
                supplied = self.headers.get("Authorization", "").encode("latin-1")
                if not hmac.compare_digest(supplied, b"Bearer " + key):
                    raise Problem(401, "unauthorized")
                if self.headers.get_content_type() != "application/json" or self.headers.get("Transfer-Encoding"):
                    raise Problem(415, "expected_json")
                size = self.headers.get("Content-Length", "")
                if not size.isdecimal() or len(size) > 7 or not 0 < int(size) <= 4 * LIMIT:
                    raise Problem(413, "invalid_size")
                data = json.loads(self.rfile.read(int(size)))
                answer = service.handle(data)
                self.send_json(200, answer)
            except Problem as error:
                self.send_json(error.status, {"error": {"code": error.code}})
            except (ValueError, RecursionError):
                self.send_json(400, {"error": {"code": "invalid_json"}})
            except LLMError:
                self.send_json(502, {"error": {"code": "model_unavailable"}})
            except (socket.timeout, BrokenPipeError, ConnectionResetError):
                self.close_connection = True

    return Handler


def main():
    from pathlib import Path

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8001)
    parser.add_argument("--mode", choices=MODES, default="C", help="Agent 对照模式，默认 C")
    args = parser.parse_args()
    try:
        env = {**_read_env(Path(__file__).with_name(".env")), **os.environ}
        key = env.get("AI_AGENT_API_KEY", "")
        if not key.isascii() or not key or not all(33 <= ord(c) <= 126 for c in key):
            raise ValueError("请配置单独的 AI_AGENT_API_KEY。")
        config = LLMConfig.from_env()
    except (ValueError, LLMError) as error:
        print(f"启动失败：{error}", file=sys.stderr)
        return 1
    service = TeachingService(LLMClient(config), mode=args.mode)
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler_for(service, key.encode())) as server:
        print(f"Agent HTTP 已监听 http://127.0.0.1:{server.server_port}{PATH}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
