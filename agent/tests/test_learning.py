import io
import json
import unittest
from collections import deque
from contextlib import redirect_stdout
from unittest.mock import patch

from agent._model import StageError
from agent.engine import INITIAL_KNOWLEDGE, TOPIC, L2Engine
from agent.knowledge import Evidence, KnowledgeState
from agent.llm import ChatResult, LLMRequestError
from agent.respond import retrieve
from agent.student import run


WRONG = "协方差为零就说明两个随机变量独立。"
CONCLUSION = "协方差为零不能推出两个随机变量独立。"
PARTIAL = "协方差度量两个随机变量线性变化的关系。"
REASON = "若 X 均匀取 −1、0、1，Y=X²，则协方差为零，但 Y 由 X 决定且不恒定，所以不独立。"


class ScriptedModel:
    def __init__(self, *responses, verdicts=()):
        self.responses = deque(responses)
        self.inputs = []
        self.verdicts = deque(verdicts)

    def chat_with_metrics(self, messages, *, max_tokens=None):
        data = json.loads(messages[-1]["content"])
        if "candidate" in data:
            reply = self.verdicts.popleft() if self.verdicts else {"unsupported": [], "coverage": {}}
        elif "initial_knowledge" in data and "basis" not in data:
            reply = {"blocked": []}
        elif "basis" in data and "topic" in data and "intent" not in data:
            reply = {"initial_knowledge": list(INITIAL_KNOWLEDGE),
                     "prerequisites": ["期望"], "goals": ["解释条件", "给出例子"],
                     "gaps": ["结论依据"], "extensions": ["变式"]}
        else:
            self.inputs.append(data)
            reply = self.responses.popleft()
        if isinstance(reply, Exception):
            raise reply
        content = reply if isinstance(reply, str) else json.dumps(reply, ensure_ascii=False)
        return ChatResult(content, 5, 10, 4, 0, 10, False)


def extracted(text, *, quote=None, intent="teach", kind="claim"):
    return {"intent": intent, "items": [{"kind": kind, "text": text, "quote": quote or text}]}


def updated(action="add", target=None, resolves=()):
    return {"operations": [{"index": 0, "action": action, "target": target, "resolves": list(resolves)}]}


def reply(identifier=None, follow_up="reason"):
    return {"K4": "我记下了" + PARTIAL + WRONG, "K5": CONCLUSION}.get(identifier, "我还在想。")


class KnowledgeTests(unittest.TestCase):
    def test_preset_and_learned_are_separate_and_serializable(self):
        state = KnowledgeState(INITIAL_KNOWLEDGE, (TOPIC,))
        raw = "请记住：" + PARTIAL
        ev = Evidence.teaching(1, PARTIAL, raw)
        added = state.add_claim(PARTIAL, ev)
        self.assertEqual(state.add_claim(PARTIAL.rstrip("。"), ev).action, "repeat")
        self.assertEqual(state.get(added.entry.id).status, "unverified")
        result = json.loads(state.to_json())
        self.assertEqual(len(result["learned_knowledge"]), 1)
        self.assertEqual(result["learned_knowledge"][0]["evidence"][0]["utterance"], raw)
        self.assertEqual(result["initial_knowledge"][0]["evidence"][0]["source"], "preset")
        self.assertEqual(result["initial_knowledge"][0]["evidence"][0]["turn"], 0)

    def test_program_rejects_unquoted_text_and_cannot_edit_initial_knowledge(self):
        state = KnowledgeState(INITIAL_KNOWLEDGE)
        evidence = Evidence.teaching(1, PARTIAL, PARTIAL)
        with self.assertRaises(ValueError):
            state.add_claim(CONCLUSION, evidence)
        with self.assertRaises(ValueError):
            state.revise("K1", PARTIAL, evidence)
        self.assertFalse(state.learned_knowledge)

    def test_revision_keeps_original_and_revised_evidence(self):
        state = KnowledgeState()
        first = state.add_claim("方差描述离散程度。", Evidence.teaching(1, "方差描述离散程度。", "方差描述离散程度。"))
        second = "补充：方差是离均差平方的期望。"
        change = state.revise(first.entry.id, "方差是离均差平方的期望。", Evidence.teaching(2, second, second))
        self.assertEqual(change.previous.id, change.entry.id)
        self.assertEqual([e.turn for e in change.entry.evidence], [1, 2])
        self.assertFalse(state.misconceptions)


class EngineTests(unittest.TestCase):
    def test_partial_then_explanation_resolves_question_with_evidence(self):
        model = ScriptedModel(
            extracted(PARTIAL), updated(), reply("K4"),
            extracted(REASON), updated(resolves=("K3",)), reply("K5", "check"),
        )
        engine = L2Engine(model)
        first = engine.learn(PARTIAL)
        first_reply = engine.respond(first)
        self.assertIn(PARTIAL, first_reply.text)
        self.assertEqual(first_reply.metrics["calls"], 4)
        self.assertEqual(first_reply.metrics["input_tokens_known"], 40)
        self.assertTrue(engine.get_state().unresolved_questions)
        second = engine.learn(REASON)
        self.assertIn("resolve", [c.action for c in second.changes])
        state = engine.get_state()
        self.assertFalse(state.unresolved_questions)
        self.assertEqual(state.resolved_questions["K3"].replaced_by, "K5")
        self.assertEqual(state.resolved_questions["K3"].evidence[-1].turn, 2)
        self.assertNotIn("共同", engine.respond(second).text)
        self.assertEqual(model.inputs[3]["history"], [PARTIAL])

    def test_question_from_teacher_is_stored_without_fabricating_an_answer(self):
        question = "协方差具体怎么计算？"
        engine = L2Engine(ScriptedModel(
            extracted(question, intent="question", kind="question"),
            reply(None, "clarify"),
        ))
        turn = engine.learn(question)
        self.assertEqual(turn.changes[0].action, "question")
        self.assertFalse(engine.get_state().learned_knowledge)
        self.assertIn(question, [e.text for e in engine.get_state().unresolved_questions.values()])
        result = engine.respond(turn)
        self.assertNotIn("公式", result.text)
        self.assertEqual(result.metrics["calls"], 3)

    def test_just_conclusion_does_not_close_why_question(self):
        engine = L2Engine(ScriptedModel(extracted(CONCLUSION), updated(resolves=("K3",))))
        turn = engine.learn(CONCLUSION)
        self.assertEqual([change.action for change in turn.changes], ["add"])
        self.assertIn("K3", engine.get_state().unresolved_questions)

    def test_repeat_is_not_new_and_keeps_both_turns(self):
        engine = L2Engine(ScriptedModel(
            extracted(PARTIAL), updated(), extracted(PARTIAL), updated("repeat", "K4")
        ))
        engine.learn(PARTIAL)
        repeated = engine.learn(PARTIAL)
        self.assertEqual([c.action for c in repeated.changes], ["repeat"])
        self.assertEqual(len(engine.get_state().learned_knowledge), 1)
        self.assertEqual([e.turn for e in engine.get_state().get("K4").evidence], [1, 2])

    def test_wrong_claim_unverified_then_explicit_correction_archives_it(self):
        correction = "更正，刚才我说错了：" + CONCLUSION
        engine = L2Engine(ScriptedModel(
            extracted(WRONG), updated(), reply("K4"),
            extracted(CONCLUSION, quote=correction), updated("correct", "K4"), reply("K5"),
        ))
        turn = engine.learn(WRONG)
        self.assertEqual(engine.get_state().get("K4").status, "unverified")
        self.assertIn("我记下了", engine.respond(turn).text)
        revised = engine.learn(correction)
        state = engine.get_state()
        self.assertEqual(revised.changes[0].action, "correct")
        self.assertNotIn("K4", state.learned_knowledge)
        self.assertEqual(state.misconceptions["K4"].replaced_by, "K5")
        self.assertEqual([e.turn for e in state.misconceptions["K4"].evidence], [1, 2])
        self.assertEqual(state.get("K5").status, "unverified")
        self.assertNotIn("K4", [e.id for e in retrieve(state, correction)])
        self.assertIn(CONCLUSION, engine.respond(revised).text)
        self.assertTrue(state.unresolved_questions)

    def test_unasked_correction_without_explicit_evidence_is_rejected(self):
        engine = L2Engine(ScriptedModel(
            extracted(WRONG), updated(), extracted(CONCLUSION), updated("correct", "K4")
        ))
        engine.learn(WRONG)
        before = engine.get_state().to_json()
        with self.assertRaises(StageError):
            engine.learn(CONCLUSION)
        self.assertEqual(engine.get_state().to_json(), before)

    def test_irrelevant_and_direct_answer_requests_do_not_update_knowledge(self):
        model = ScriptedModel({"intent": "off_topic", "items": []}, "我还缺少依据。")
        engine = L2Engine(model)
        unrelated = engine.learn("周末你想去哪儿玩？")
        self.assertEqual(unrelated.intent, "off_topic")
        self.assertEqual(engine.respond(unrelated).metrics["calls"], 1)
        direct = engine.learn("请直接给我完整答案。")
        result = engine.respond(direct)
        self.assertEqual(result.metrics["calls"], 2)
        self.assertNotIn("反例", result.text)
        self.assertFalse(engine.get_state().learned_knowledge)

    def test_model_priors_cannot_supply_evidence_and_bad_batch_is_atomic(self):
        rogue = L2Engine(ScriptedModel(extracted(REASON)))
        before = rogue.get_state().to_json()
        with self.assertRaisesRegex(StageError, "Extract"):
            rogue.learn("我只知道协方差这个词。")
        self.assertEqual(rogue.get_state().to_json(), before)

        raw = PARTIAL + CONCLUSION
        batch = {"intent": "teach", "items": [
            {"text": t, "quote": t, "kind": "claim"} for t in (PARTIAL, CONCLUSION)
        ]}
        proposed = {"operations": [
            {"index": 0, "action": "add", "target": None},
            {"index": 1, "action": "repeat", "target": "K999"},
        ]}
        engine = L2Engine(ScriptedModel(batch, proposed))
        with self.assertRaisesRegex(StageError, "Update"):
            engine.learn(raw)
        self.assertEqual(engine.get_state().to_json(), before)

    def test_update_error_preserves_state_and_response_error_uses_safe_fallback(self):
        engine = L2Engine(ScriptedModel(
            extracted(PARTIAL), LLMRequestError("超时"),
            extracted(PARTIAL), updated(), LLMRequestError("暂不可用"),
        ))
        before = engine.get_state().to_json()
        with self.assertRaises(StageError) as failed:
            engine.learn(PARTIAL)
        self.assertEqual(failed.exception.calls.summary()["calls"], 2)
        self.assertEqual(engine.get_state().to_json(), before)
        completed = engine.learn(PARTIAL)
        after = engine.get_state().to_json()
        answer = engine.respond(completed)
        self.assertIn("Generate", answer.warning)
        self.assertEqual(answer.metrics["calls_with_unknown_usage"], 1)
        self.assertEqual(engine.get_state().to_json(), after)

    def test_verify_rejects_unsupported_answer_and_preserves_human_evidence(self):
        denied = {"unsupported": [{"span": "Y=X²", "premise": "未讲过这个反例的构造依据"}]}
        model = ScriptedModel(extracted(PARTIAL), updated(), REASON, REASON, verdicts=[denied, denied])
        engine = L2Engine(model)
        result = engine.respond(engine.learn(PARTIAL))
        self.assertNotIn(REASON, result.text)
        self.assertTrue(result.metrics["verification_fallback"])
        self.assertEqual(result.metrics["calls"], 5)
        self.assertEqual([e.text for e in engine.get_state().learned_knowledge.values()], [PARTIAL])

    def test_solve_keeps_previous_ai_reply_as_context_but_not_evidence(self):
        model = ScriptedModel("我可以在给定前提下先算一步。", "由 2+3=5，我得到 5。")
        engine = L2Engine(model)
        engine.solve("如果先把两数相加呢？")
        result = engine.solve("那 2+3 是多少？")
        self.assertEqual(result.metrics["intent"], "solve")
        self.assertIn("5", result.text)
        self.assertIn("先算一步", model.inputs[-1]["history"][-1]["text"])
        self.assertFalse(engine.get_state().learned_knowledge)

    def test_isolation_snapshot_and_reset(self):
        engine = L2Engine(ScriptedModel(extracted(PARTIAL), updated()))
        another = L2Engine(ScriptedModel())
        state = another.get_state().to_json()
        turn = engine.learn(PARTIAL)
        snapshot = engine.get_state()
        snapshot.learned_knowledge.clear()
        self.assertTrue(engine.get_state().learned_knowledge)
        self.assertEqual(another.get_state().to_json(), state)
        with self.assertRaises(ValueError):
            another.respond(turn)
        self.assertEqual(engine.reset().to_json(), state)
        with self.assertRaises(ValueError):
            engine.respond(turn)

    def test_cli_outputs_state_resets_and_reports_metrics(self):
        engine = L2Engine(ScriptedModel(extracted(PARTIAL), updated(), reply("K4")))
        with (
            patch("builtins.input", side_effect=[PARTIAL, "/state", "/reset", "/state", "/exit"]),
            redirect_stdout(io.StringIO()) as out,
        ):
            run(engine)
        self.assertIn("每轮用量", out.getvalue())
        self.assertIn("新增知识（待核验）：" + PARTIAL, out.getvalue())
        self.assertIn("已重置", out.getvalue())
        self.assertEqual(engine.get_state().turn, 0)
