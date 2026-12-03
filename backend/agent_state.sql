CREATE TABLE IF NOT EXISTS teaching_agent_states (
    session_id INTEGER PRIMARY KEY REFERENCES teaching_sessions(id) ON DELETE CASCADE,
    message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    state_json TEXT NOT NULL
);

-- Private topics reuse the assignment/session foreign keys without joining a classroom roster.
CREATE TABLE IF NOT EXISTS private_teaching_topics (
    assignment_id INTEGER PRIMARY KEY REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    request_id TEXT NOT NULL,
    UNIQUE (student_id, request_id)
);
