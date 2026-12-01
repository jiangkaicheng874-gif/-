CREATE TABLE IF NOT EXISTS assignment_experiments (
    assignment_id INTEGER PRIMARY KEY REFERENCES assignments(id),
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS experiment_groups (
    assignment_id INTEGER NOT NULL REFERENCES assignment_experiments(assignment_id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    mode TEXT NOT NULL CHECK (mode IN ('regular', 'teaching')),
    assigned_at TEXT NOT NULL,
    PRIMARY KEY (assignment_id, student_id)
);

CREATE TABLE IF NOT EXISTS regular_work (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    started_at TEXT NOT NULL,
    completed_at TEXT,
    content TEXT,
    PRIMARY KEY (assignment_id, student_id),
    CHECK ((completed_at IS NULL) = (content IS NULL))
);

CREATE TABLE IF NOT EXISTS quiz_questions (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    question_id INTEGER NOT NULL,
    prompt TEXT NOT NULL,
    options_json TEXT NOT NULL,
    correct_option INTEGER NOT NULL CHECK (correct_option >= 0),
    PRIMARY KEY (assignment_id, question_id)
);

CREATE TABLE IF NOT EXISTS quiz_attempts (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    mode TEXT NOT NULL CHECK (mode IN ('regular', 'teaching')),
    started_at TEXT NOT NULL,
    completed_at TEXT,
    question_count INTEGER NOT NULL CHECK (question_count > 0),
    correct_count INTEGER CHECK (correct_count BETWEEN 0 AND question_count),
    PRIMARY KEY (assignment_id, student_id),
    CHECK ((completed_at IS NULL) = (correct_count IS NULL))
);

CREATE TABLE IF NOT EXISTS quiz_answers (
    assignment_id INTEGER NOT NULL,
    student_id INTEGER NOT NULL,
    question_id INTEGER NOT NULL,
    selected_option INTEGER NOT NULL CHECK (selected_option >= 0),
    is_correct INTEGER NOT NULL CHECK (is_correct IN (0, 1)),
    PRIMARY KEY (assignment_id, student_id, question_id),
    FOREIGN KEY (assignment_id, student_id) REFERENCES quiz_attempts(assignment_id, student_id),
    FOREIGN KEY (assignment_id, question_id) REFERENCES quiz_questions(assignment_id, question_id)
);

CREATE TABLE IF NOT EXISTS teaching_evaluations (
    session_id INTEGER PRIMARY KEY REFERENCES teaching_sessions(id),
    text TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('mock', 'model', 'agent')),
    created_at TEXT NOT NULL
);
