CREATE TABLE IF NOT EXISTS teaching_agent_states (
    session_id INTEGER PRIMARY KEY REFERENCES teaching_sessions(id) ON DELETE CASCADE,
    message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    state_json TEXT NOT NULL
);
