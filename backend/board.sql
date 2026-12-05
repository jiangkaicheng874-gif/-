CREATE TABLE IF NOT EXISTS teaching_boards (
    message_id INTEGER PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
    session_id INTEGER NOT NULL REFERENCES teaching_sessions(id) ON DELETE CASCADE,
    student_id INTEGER NOT NULL REFERENCES users(id),
    asset_key TEXT NOT NULL UNIQUE,
    fingerprint TEXT NOT NULL,
    transcript TEXT NOT NULL,
    mode TEXT NOT NULL CHECK (mode IN ('reference','teaching')),
    voice_text TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
);
