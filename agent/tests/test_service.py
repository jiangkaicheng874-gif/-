import copy
import unittest
from concurrent.futures import ThreadPoolExecutor
from threading import Event

from agent.llm import LLMRequestError
from agent.service import Problem, TeachingService
from agent.tests.test_learning import PARTIAL, ScriptedModel, extracted, updated, reply


def request(session=1, snapshot=None, key="r1", version=1):
    return {"operation": "reply", "session_id": session, "request_id": key,
            "history_version": version, "basis": "normal", "history": [],
            "assignment": {"question": "为什么协方差为零不能推出独立？",
                           "knowledge_point_id": "cov-indep", "requirements": ""},
            "text": PARTIAL, "snapshot": snapshot}


class ServiceTests(unittest.TestCase):
    def test_retry_restart_and_session_isolation(self):
        model = ScriptedModel(extracted(PARTIAL), updated(), reply("K4"),
                              extracted(PARTIAL), updated(), reply("K4"))
        service = TeachingService(model)
        first = service.handle(request())
        self.assertEqual(service.handle(request()), first)
        with self.assertRaises(Problem) as conflict:
            service.handle({**request(), "text": "不同的内容"})
        self.assertEqual(conflict.exception.status, 409)
        other = service.handle(request(session=2))
        self.assertEqual(other["snapshot"]["state"]["turn"], 1)
        self.assertEqual(len(model.inputs), 6)

        model2 = ScriptedModel(extracted(PARTIAL), updated("repeat", "K4"), reply("K4"))
        restarted = TeachingService(model2)
        next_reply = restarted.handle(request(snapshot=first["snapshot"], key="r2", version=3))
        state = next_reply["snapshot"]["state"]
        self.assertEqual(state["turn"], 2)
        self.assertEqual([e["turn"] for e in state["learned_knowledge"][0]["evidence"]], [1, 2])
        evaluation = request(snapshot=next_reply["snapshot"], key="e1", version=5)
        evaluation["operation"] = "evaluate"
        del evaluation["text"]
        self.assertIn("2 轮", restarted.handle(evaluation)["text"])
        self.assertEqual(len(model2.inputs), 3)

    def test_concurrent_duplicates_only_compute_once(self):
        started, release = Event(), Event()
        scripted = ScriptedModel(extracted(PARTIAL), updated(), reply("K4"))

        class BlockFirst:
            def chat_with_metrics(self, *args, **kwargs):
                if not scripted.inputs:
                    started.set()
                    if not release.wait(2):
                        raise RuntimeError("test timed out")
                return scripted.chat_with_metrics(*args, **kwargs)

        service = TeachingService(BlockFirst())
        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(service.handle, request())
            self.assertTrue(started.wait(2))
            duplicate = pool.submit(service.handle, request())
            release.set()
            self.assertEqual(first.result(3), duplicate.result(3))
        self.assertEqual(len(scripted.inputs), 3)

    def test_reply_failure_allows_same_request_to_retry_with_no_commit(self):
        model = ScriptedModel(extracted(PARTIAL), updated(), LLMRequestError("超时"),
                              extracted(PARTIAL), updated(), reply("K4"))
        service = TeachingService(model)
        with self.assertRaises(Problem) as failed:
            service.handle(request())
        self.assertEqual(failed.exception.status, 502)
        state = service.handle(request())["snapshot"]["state"]
        self.assertEqual(state["turn"], 1)
        self.assertEqual(len(state["learned_knowledge"][0]["evidence"]), 1)

    def test_invalid_snapshot_and_legacy_text_contract(self):
        service = TeachingService(ScriptedModel(extracted(PARTIAL), updated(), reply("K4")))
        legacy = request()
        del legacy["snapshot"]
        self.assertIn("text", service.handle(legacy))
        self.assertNotIn("snapshot", service.handle(legacy))
        invalid = copy.deepcopy(request(key="bad"))
        invalid["snapshot"] = {"version": 2}
        with self.assertRaises(Problem) as error:
            service.handle(invalid)
        self.assertEqual(error.exception.status, 422)
