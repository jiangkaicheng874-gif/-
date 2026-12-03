"""Versioned exchange format for committed session state."""

import re

from .knowledge import Entry, Evidence, KnowledgeState

VERSION = 2
LIMIT = 512 * 1024
_STATUSES = ("preset", "unverified", "corrected_by_teacher", "open", "addressed_by_teacher")


def restore_knowledge(data):
    try:
        turn = data["turn"]
        if type(turn) is not int or turn < 0:
            raise ValueError
        state = KnowledgeState()
        state.turn = turn
        ids = set()
        for name, status in zip(state.buckets, _STATUSES):
            if not isinstance(data[name], list):
                raise ValueError
            bucket = getattr(state, name)
            for raw in data[name]:
                key, text, reference = raw["id"], raw["text"], raw["replaced_by"]
                if (not isinstance(key, str) or not re.fullmatch(r"K[1-9][0-9]{0,8}", key)
                        or key in ids or not isinstance(text, str) or not text.strip()
                        or raw["status"] != status or not isinstance(raw["evidence"], list)
                        or not raw["evidence"] or (reference is not None and not isinstance(reference, str))):
                    raise ValueError
                evidence = []
                for item in raw["evidence"]:
                    source, n = item["source"], item["turn"]
                    quote, utterance = item["quote"], item["utterance"]
                    if (type(n) is not int or not 0 <= n <= turn
                            or source != ("preset" if n == 0 else "human")
                            or not isinstance(quote, str) or not quote.strip()
                            or not isinstance(utterance, str) or quote not in utterance):
                        raise ValueError
                    evidence.append(Evidence(source, n, quote, utterance))
                ids.add(key)
                bucket[key] = Entry(key, text, status, tuple(evidence), reference)
        for name in state.buckets:
            for entry in getattr(state, name).values():
                if entry.replaced_by is not None and entry.replaced_by not in ids:
                    raise ValueError
        state._next_id = max((int(key[1:]) for key in ids), default=0) + 1
        return state
    except (AttributeError, KeyError, TypeError, ValueError):
        raise ValueError("无效的知识快照。") from None
