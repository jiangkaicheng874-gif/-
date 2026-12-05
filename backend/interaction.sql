CREATE TABLE IF NOT EXISTS message_quotes (
    message_id INTEGER PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
    quoted_message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    CHECK (quoted_message_id < message_id)
);

CREATE TABLE IF NOT EXISTS verified_speech_messages (
    message_id INTEGER PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE
);
