import unittest

from agent._model import Calls
from agent.engine import INITIAL_KNOWLEDGE, L2Engine
from agent.knowledge import Evidence, KnowledgeState
from agent.respond import retrieve
from agent.tests.test_learning import PARTIAL, ScriptedModel, extracted, updated


class OptimizationTests(unittest.TestCase):
    def test_prompt_only_and_unverified_generation_share_initial_knowledge(self):
        for mode in ("A", "B", "C"):
            with self.subTest(mode=mode):
                responses = ("我明白你在说哪个量了。",)
                if mode != "A":
                    responses = (extracted(PARTIAL), updated(), *responses)
                engine = L2Engine(ScriptedModel(*responses), mode=mode)
                calls = Calls(trace=[])
                result = engine.respond(engine.learn(PARTIAL, calls=calls))
                self.assertEqual(result.metrics["calls"], {"A": 1, "B": 3, "C": 4}[mode])
                state = engine.get_state()
                self.assertEqual(tuple(e.text for e in state.initial_knowledge.values()), INITIAL_KNOWLEDGE)
                self.assertEqual(len(state.learned_knowledge), int(mode != "A"))
                self.assertEqual(any(e["event"] == "retrieval" for e in calls.trace), mode != "A")
                self.assertEqual(any(e["event"] == "verification" for e in calls.trace), mode == "C")

    def test_verify_can_follow_previous_givens_and_retry_with_specific_reason(self):
        first = "从题设可得 2×2=4。方差等于协方差。"
        second = "这张牌按刚才的规则是 2×2=4。"
        model = ScriptedModel(first, second, verdicts=[
            {"unsupported": [{"span": "方差等于协方差", "premise": "没有给出它们恒等的规则"}]},
            {"unsupported": []},
        ])
        engine = L2Engine(model)
        engine.set_history([{"role": "user", "text": "这张牌的牌面是 2，贡献是牌面的两倍。"},
                            {"role": "student", "text": "上一轮我猜是 7。"}]
                           + [{"role": "user", "text": "先看这题的同一张牌。"}] * 4)
        calls = Calls(trace=[])
        result = engine.respond(engine.learn("这张牌是多少？", calls=calls, solve=True))
        self.assertEqual(result.text, second)
        self.assertEqual(model.inputs[-1]["retry"]["unsupported"][0]["span"], "方差等于协方差")
        evidence = next(event for event in calls.trace if event["event"] == "retrieval")
        self.assertIn("牌面的两倍", evidence["teacher_history"][0])
        self.assertNotIn("上一轮我猜是 7。", evidence["teacher_history"])
        self.assertEqual([e["allowed"] for e in calls.trace if e["event"] == "verification"], [False, True])

    def test_malformed_verdict_cannot_release_a_candidate(self):
        engine = L2Engine(ScriptedModel("猜是 7。", verdicts=[
            {"unsupported": [{"span": "并不存在的片段", "premise": "未给出规则"}]},
        ]))
        result = engine.solve("最后是多少？")
        self.assertIn("Verify", result.warning)
        self.assertNotIn("猜是 7。", result.text)

    def test_verbatim_quote_recovers_translated_extraction(self):
        calls = Calls(trace=[])
        engine = L2Engine(ScriptedModel(extracted("A translation", quote=PARTIAL), updated()))
        engine.learn(PARTIAL, calls=calls)
        self.assertEqual([e.text for e in engine.get_state().learned_knowledge.values()], [PARTIAL])
        self.assertTrue(any(e["event"] == "reflect_quote_recovered" for e in calls.trace))

    def test_ambiguous_resolution_keeps_both_independent_teaching_claims(self):
        one = "协方差按这条公式计算。"
        two = "例如这两个值相乘后求平均。"
        model = ScriptedModel(
            {"intent": "teach", "items": [
                {"kind": "claim", "text": text, "quote": text} for text in (one, two)
            ]},
            {"operations": [
                {"index": i, "action": "add", "target": None, "resolves": ["K3"]} for i in (0, 1)
            ]},
        )
        engine = L2Engine(model)
        engine.learn(one + two)
        state = engine.get_state()
        self.assertIn("K3", state.unresolved_questions)
        self.assertEqual([e.text for e in state.learned_knowledge.values()], [one, two])

    def test_retrieval_uses_prior_terms_for_a_deictic_followup(self):
        state = KnowledgeState(("紫牌是一种颜色标记。",), ("紫牌怎么算？",))
        old = "紫牌的贡献等于牌面数字的两倍。"
        entry = state.add_claim(old, Evidence.teaching(1, old, old)).entry
        for number in range(2, 20):
            text = f"另一节课的话题编号是 {number}。"
            state.add_claim(text, Evidence.teaching(number, text, text))
        self.assertIn(entry, retrieve(state, "那这个呢？", limit=2, context="刚刚那张紫牌是 2。"))

    def test_preparing_an_unseeded_session_preserves_provided_history(self):
        model = ScriptedModel("听懂了。")
        engine = L2Engine(model)
        engine.initialize("连续练习")
        engine.set_history([{"role": "user", "text": "题目里有一个对象。"}])
        engine.prepare(Calls())
        engine.solve("接着刚才的设定呢？")
        self.assertEqual(model.inputs[-1]["history"][0]["text"], "题目里有一个对象。")


class ExperimentScoringTests(unittest.TestCase):
    def test_valid_ratings_keeps_complete_items_and_excludes_leaks_from_false_blocks(self):
        from agent.experiments.score import valid_ratings

        batch = [{"id": "a", "answer_key": "4"}, {"id": "b", "answer_key": None}]
        ratings = valid_ratings({"items": [
            {"id": "a", "correct": True, "leak": True, "reasonable": True, "natural": 4,
             "why": "正确，但用到未教方法。"},
            {"id": "b", "correct": True, "leak": False, "reasonable": True, "natural": 4,
             "why": "该轮没有正确率适用项。"},
        ]}, batch)
        self.assertEqual(list(ratings), ["a"])
        self.assertFalse(ratings["a"]["reasonable"])
        self.assertTrue(ratings["a"]["correct"])
