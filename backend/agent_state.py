"""Persist an Agent snapshot only as part of a committed teaching turn."""

import json

from db import get_db


LIMIT = 512 * 1024


def read_snapshot(session_id, history_version):
    row = get_db().execute(
        'SELECT message_id, state_json FROM teaching_agent_states WHERE session_id = ?',
        (session_id,),
    ).fetchone()
    if row is None:
        return None
    if row['message_id'] > history_version:
        raise ValueError('Snapshot is newer than the given history.')
    return json.loads(row['state_json'])


def checked_snapshot(result, previous, question, *, prepare=False):
    snapshot = result.get('snapshot')
    if (not isinstance(snapshot, dict) or type(snapshot.get('version')) is not int
            or snapshot['version'] not in (1, 2) or snapshot.get('topic') != question
            or not isinstance(snapshot.get('state'), dict)):
        raise ValueError('Invalid agent snapshot.')
    turn = snapshot['state'].get('turn')
    expected = 0 if prepare else 1 if previous is None else previous['state']['turn'] + 1
    if type(turn) is not int or turn != expected:
        raise ValueError('Invalid agent snapshot turn.')
    encoded = json.dumps(snapshot, ensure_ascii=False, separators=(',', ':'), allow_nan=False)
    if len(encoded.encode('utf-8')) > LIMIT:
        raise ValueError('Agent snapshot exceeds size limit.')
    return encoded


def save_snapshot(db, session_id, message_id, encoded):
    db.execute(
        '''INSERT INTO teaching_agent_states (session_id, message_id, state_json) VALUES (?, ?, ?)
           ON CONFLICT(session_id) DO UPDATE
           SET message_id = excluded.message_id, state_json = excluded.state_json''',
        (session_id, message_id, encoded),
    )
