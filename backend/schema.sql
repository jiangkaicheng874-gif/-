CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY,
    username TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('teacher', 'student')),
    password_hash TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS access_tokens (
    token_hash TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id),
    expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS access_tokens_expiry ON access_tokens(expires_at);

CREATE TABLE IF NOT EXISTS courses (
    id INTEGER PRIMARY KEY,
    teacher_id INTEGER NOT NULL REFERENCES users(id),
    title TEXT NOT NULL,
    UNIQUE (teacher_id, title)
);

CREATE TABLE IF NOT EXISTS classes (
    id INTEGER PRIMARY KEY,
    course_id INTEGER NOT NULL REFERENCES courses(id),
    name TEXT NOT NULL,
    UNIQUE (course_id, name)
);

CREATE TABLE IF NOT EXISTS enrollments (
    class_id INTEGER NOT NULL REFERENCES classes(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    PRIMARY KEY (class_id, student_id)
);
CREATE INDEX IF NOT EXISTS enrollments_student ON enrollments(student_id);

CREATE TABLE IF NOT EXISTS assignments (
    id INTEGER PRIMARY KEY,
    class_id INTEGER NOT NULL REFERENCES classes(id),
    title TEXT NOT NULL,
    question TEXT NOT NULL,
    requirements TEXT NOT NULL,
    knowledge_point_id TEXT,
    due_at TEXT,
    published_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS assignments_class ON assignments(class_id);

CREATE TABLE IF NOT EXISTS lesson_plans (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    content TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (assignment_id, student_id)
);

CREATE TABLE IF NOT EXISTS teaching_sessions (
    id INTEGER PRIMARY KEY,
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    basis TEXT NOT NULL CHECK (basis IN ('weak', 'normal', 'strong')),
    created_at TEXT NOT NULL,
    ended_at TEXT
);
CREATE INDEX IF NOT EXISTS sessions_student_assignment
    ON teaching_sessions(student_id, assignment_id);
CREATE UNIQUE INDEX IF NOT EXISTS one_active_session
    ON teaching_sessions(student_id, assignment_id) WHERE ended_at IS NULL;

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY,
    session_id INTEGER NOT NULL REFERENCES teaching_sessions(id),
    role TEXT NOT NULL CHECK (role IN ('user', 'student', 'teacher')),
    text TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('user', 'system', 'mock', 'model')),
    created_at TEXT NOT NULL,
    request_id TEXT,
    UNIQUE (session_id, request_id, role)
);
CREATE INDEX IF NOT EXISTS messages_session ON messages(session_id, id);
