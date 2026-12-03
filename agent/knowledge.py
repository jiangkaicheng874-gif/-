"""会话内知识与讲解证据，不依赖模型。"""

from __future__ import annotations

import json
import re
import unicodedata
from dataclasses import asdict, dataclass, replace
from typing import Optional, Sequence


def normalized(text: str) -> str:
    # 保留不等号、负号等数学符号，避免把不同断言合并。
    return re.sub(r"[\s。！？!?，,、；;：:]+", "", unicodedata.normalize("NFKC", text)).casefold()


@dataclass(frozen=True)
class Evidence:
    source: str
    turn: int
    quote: str
    utterance: str

    @classmethod
    def teaching(cls, turn: int, quote: str, utterance: str) -> Evidence:
        if turn < 1 or not quote.strip() or quote not in utterance:
            raise ValueError("新增知识必须能回指当前轮的讲解原文。")
        return cls("human", turn, quote, utterance)


@dataclass(frozen=True)
class Entry:
    id: str
    text: str
    status: str
    evidence: tuple[Evidence, ...]
    replaced_by: Optional[str] = None


@dataclass(frozen=True)
class Change:
    action: str
    entry: Entry
    previous: Optional[Entry] = None


class KnowledgeState:
    buckets = (
        "initial_knowledge", "learned_knowledge", "misconceptions",
        "unresolved_questions", "resolved_questions",
    )

    def __init__(self, initial: Sequence[str] = (), questions: Sequence[str] = ()):
        self.initial_knowledge: dict[str, Entry] = {}
        self.learned_knowledge: dict[str, Entry] = {}
        self.misconceptions: dict[str, Entry] = {}
        self.unresolved_questions: dict[str, Entry] = {}
        self.resolved_questions: dict[str, Entry] = {}
        self.turn = 0
        self._next_id = 1
        for text in initial:
            self._insert(self.initial_knowledge, text, "preset", self._preset(text))
        for text in questions:
            self._insert(self.unresolved_questions, text, "open", self._preset(text))

    @staticmethod
    def _preset(text: str) -> Evidence:
        return Evidence("preset", 0, text, text)

    def _insert(self, bucket: dict[str, Entry], text: str, status: str, evidence: Evidence) -> Entry:
        if not normalized(text):
            raise ValueError("知识或问题不能为空。")
        for item in bucket.values():
            if normalized(item.text) == normalized(text):
                return self._attach(bucket, item, evidence)
        identifier = f"K{self._next_id}"
        self._next_id += 1
        entry = Entry(identifier, text, status, (evidence,))
        bucket[identifier] = entry
        return entry

    @staticmethod
    def _attach(bucket: dict[str, Entry], entry: Entry, evidence: Evidence) -> Entry:
        entry = replace(entry, evidence=(*entry.evidence, evidence)) if evidence not in entry.evidence else entry
        bucket[entry.id] = entry
        return entry

    @staticmethod
    def _require_grounded(text: str, evidence: Evidence) -> None:
        if (evidence.source != "human" or evidence.turn < 1 or not normalized(text)
                or not evidence.quote or evidence.quote not in evidence.utterance or text not in evidence.quote):
            raise ValueError("条目必须是当前讲解证据中的原文。")

    @staticmethod
    def _find_text(bucket: dict[str, Entry], text: str) -> Optional[Entry]:
        return next((entry for entry in bucket.values() if normalized(entry.text) == normalized(text)), None)

    def get(self, identifier: str) -> Optional[Entry]:
        for name in self.buckets:
            entry = getattr(self, name).get(identifier)
            if entry is not None:
                return entry
        return None

    def add_claim(self, text: str, evidence: Evidence) -> Change:
        self._require_grounded(text, evidence)
        preset = self._find_text(self.initial_knowledge, text)
        if preset is not None:
            return self.repeat(preset.id, evidence)
        prior = self._find_text(self.learned_knowledge, text)
        entry = self._insert(self.learned_knowledge, text, "unverified", evidence)
        return Change("repeat" if prior else "add", entry)

    def repeat(self, identifier: str, evidence: Evidence) -> Change:
        for bucket in (self.initial_knowledge, self.learned_knowledge):
            if identifier in bucket:
                if evidence.source != "human" or not evidence.quote.strip():
                    raise ValueError("复述缺少讲解证据。")
                return Change("repeat", self._attach(bucket, bucket[identifier], evidence))
        raise ValueError("只能复述已有的初始或习得知识。")

    def revise(self, identifier: str, text: str, evidence: Evidence, *, correction: bool = False) -> Change:
        self._require_grounded(text, evidence)
        previous = self.learned_knowledge.get(identifier)
        if previous is None:
            raise ValueError("只能修改或纠正已经习得的知识。")
        if normalized(previous.text) == normalized(text):
            return self.repeat(identifier, evidence)
        existing = self._find_text(self.learned_knowledge, text)
        if correction:
            del self.learned_knowledge[identifier]
            next_entry = self.add_claim(text, evidence).entry
            self.misconceptions[identifier] = replace(
                previous, status="corrected_by_teacher", replaced_by=next_entry.id,
                evidence=(*previous.evidence, evidence),
            )
        elif existing is not None:
            raise ValueError("修改不能覆盖另一条习得知识。")
        elif self._find_text(self.initial_knowledge, text) is not None:
            raise ValueError("修改不能覆盖初始知识。")
        else:
            next_entry = replace(previous, text=text, evidence=(*previous.evidence, evidence))
            self.learned_knowledge[identifier] = next_entry
        return Change("correct" if correction else "revise", next_entry, previous)

    def add_question(self, text: str, evidence: Evidence) -> Change:
        self._require_grounded(text, evidence)
        prior = self._find_text(self.unresolved_questions, text)
        entry = self._insert(self.unresolved_questions, text, "open", evidence)
        return Change("repeat_question" if prior else "question", entry)

    def resolve(self, identifier: str, claim: Entry, evidence: Evidence) -> Change:
        if identifier not in self.unresolved_questions or self.learned_knowledge.get(claim.id) != claim:
            raise ValueError("结案必须关联已有问题和有效的习得知识。")
        if evidence not in claim.evidence:
            raise ValueError("结案证据必须与本轮习得知识一致。")
        previous = self.unresolved_questions.pop(identifier)
        result = replace(previous, status="addressed_by_teacher",
                         replaced_by=claim.id, evidence=(*previous.evidence, evidence))
        self.resolved_questions[identifier] = result
        return Change("resolve", result, previous)

    def summary(self) -> dict:
        return {
            name: [{"id": e.id, "text": e.text, "status": e.status} for e in getattr(self, name).values()]
            for name in self.buckets
        }

    def to_dict(self) -> dict:
        output = {"turn": self.turn}
        for name in self.buckets:
            output[name] = [{**asdict(e), "evidence": [asdict(ev) for ev in e.evidence]}
                            for e in getattr(self, name).values()]
        return output

    def to_json(self) -> str:
        return json.dumps(self.to_dict(), ensure_ascii=False, indent=2)
