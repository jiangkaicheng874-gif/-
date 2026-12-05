import hashlib
import json
import logging
import math
import os
import secrets
import time
from datetime import datetime, timezone
from functools import wraps
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlsplit

from flask import Blueprint, Flask, current_app, g, request
from werkzeug.exceptions import HTTPException
from werkzeug.routing import IntegerConverter
from werkzeug.security import check_password_hash, generate_password_hash

from agent_state import read_snapshot, save_snapshot
from db import get_db, initialize, register, utc_now, write_transaction
from tutor import TutorUnavailable, agent_reply, call_agent, mock_reply, model_reply, teaching_hint


api = Blueprint('api', __name__, url_prefix='/api/v1')
TOKEN_LIFETIME = 7 * 24 * 60 * 60
DUMMY_PASSWORD_HASH = generate_password_hash(secrets.token_hex(16))
ASSIGNMENT_FIELDS = '''a.id, a.class_id, c.course_id, a.title, a.question, a.requirements,
                       a.knowledge_point_id, a.due_at, a.published_at'''
MESSAGE_FIELDS = '''id, session_id, role, text, source, created_at,
    (SELECT quoted_message_id FROM message_quotes WHERE message_id=messages.id) AS quote_message_id,
    EXISTS (SELECT 1 FROM verified_speech_messages WHERE message_id=messages.id) AS speakable,
    EXISTS (SELECT 1 FROM teaching_boards WHERE message_id=messages.id) AS has_board'''


class ApiError(Exception):
    def __init__(self, status, code, message):
        self.status = status
        self.code = code
        self.message = message


def response(data, status=200):
    return {'data': data}, status


def json_body(*, allow_empty=False):
    if allow_empty and not request.get_data():
        return {}
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        raise ApiError(400, 'invalid_request', '请求体必须是 JSON 对象。')
    return body


def field(body, key, limit, *, default=None, allow_empty=False, trim=True):
    value = body.get(key, default)
    if isinstance(value, str) and trim:
        value = value.strip()
    if (not isinstance(value, str) or '\x00' in value or len(value) > limit
            or (not value and not allow_empty)):
        minimum = 0 if allow_empty else 1
        raise ApiError(400, 'invalid_request', f'{key} 必须是长度为 {minimum}–{limit} 的字符串。')
    try:
        value.encode('utf-8')
    except UnicodeEncodeError:
        raise ApiError(400, 'invalid_request', f'{key} 必须是有效的 UTF-8 文本。') from None
    return value


def id_field(body, key):
    value = body.get(key)
    if type(value) is not int or not 1 <= value <= 2**63 - 1:
        raise ApiError(400, 'invalid_request', f'{key} 必须是有效的正整数 ID。')
    return value


class RecordID(IntegerConverter):
    regex = r'[0-9]{1,19}'

    def __init__(self, url_map):
        super().__init__(url_map, min=1, max=2**63 - 1)


def parse_due_at(value):
    if value is None:
        return None
    if isinstance(value, str) and len(value) <= 40 and 'T' in value:
        try:
            time_value = datetime.fromisoformat(value)
            if time_value.utcoffset() is not None:
                return time_value.astimezone(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')
        except (ValueError, OverflowError):
            pass
    raise ApiError(400, 'invalid_request', 'due_at 必须是带时区的 ISO 8601 时间。')


def rows(sql, args=()):
    return [dict(row) for row in get_db().execute(sql, args)]


def require_row(row):
    if row is None:
        raise ApiError(404, 'not_found', '记录不存在。')
    return row


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def authenticated(role=None):
    def decorator(handler):
        @wraps(handler)
        def wrapped(*args, **kwargs):
            scheme, _, token = request.headers.get('Authorization', '').partition(' ')
            if scheme.lower() != 'bearer' or not token or len(token) > 128:
                raise ApiError(401, 'unauthenticated', '请先登录。')
            g.token_hash = token_hash(token)
            user = get_db().execute(
                '''SELECT u.id, u.username, u.display_name, u.role
                   FROM access_tokens t JOIN users u ON u.id = t.user_id
                   WHERE t.token_hash = ? AND t.expires_at > ?''',
                (g.token_hash, int(time.time())),
            ).fetchone()
            if user is None:
                raise ApiError(401, 'unauthenticated', '登录已失效。')
            if role is not None and user['role'] != role:
                raise ApiError(403, 'forbidden', '当前身份无法执行此操作。')
            g.user = dict(user)
            return handler(*args, **kwargs)
        return wrapped
    return decorator


@api.get('/health')
def health():
    get_db().execute('SELECT 1 FROM users LIMIT 1').fetchone()
    return response({'status': 'ok', 'ai_mode': current_app.config['AI_MODE']})


@api.post('/auth/login')
def login():
    body = json_body()
    username = field(body, 'username', 64)
    password = field(body, 'password', 256, trim=False)
    db = get_db()
    row = db.execute('SELECT * FROM users WHERE username = ?', (username,)).fetchone()
    password_hash = DUMMY_PASSWORD_HASH if row is None else row['password_hash']
    if not check_password_hash(password_hash, password) or row is None:
        raise ApiError(401, 'invalid_credentials', '用户名或密码错误。')
    token, now = secrets.token_urlsafe(32), int(time.time())
    with write_transaction() as db:
        db.execute('DELETE FROM access_tokens WHERE expires_at <= ?', (now,))
        db.execute(
            'INSERT INTO access_tokens VALUES (?, ?, ?)', (token_hash(token), row['id'], now + TOKEN_LIFETIME),
        )
    user = {key: row[key] for key in ('id', 'username', 'display_name', 'role')}
    return response({'access_token': token, 'token_type': 'Bearer', 'expires_in': TOKEN_LIFETIME, 'user': user})


@api.get('/auth/me')
@authenticated()
def me():
    return response(g.user)


@api.post('/auth/logout')
@authenticated()
def logout():
    get_db().execute('DELETE FROM access_tokens WHERE token_hash = ?', (g.token_hash,))
    return '', 204


@api.get('/courses')
@authenticated()
def list_courses():
    if g.user['role'] == 'teacher':
        return response(rows('SELECT * FROM courses WHERE teacher_id = ? ORDER BY id', (g.user['id'],)))
    return response(rows(
        '''SELECT DISTINCT c.* FROM courses c JOIN classes cl ON cl.course_id = c.id
           JOIN enrollments e ON e.class_id = cl.id WHERE e.student_id = ? ORDER BY c.id''',
        (g.user['id'],),
    ))


@api.post('/courses')
@authenticated('teacher')
def create_course():
    title = field(json_body(), 'title', 120)
    cursor = get_db().execute(
        'INSERT INTO courses (teacher_id, title) VALUES (?, ?) ON CONFLICT (teacher_id, title) DO NOTHING',
        (g.user['id'], title),
    )
    if cursor.rowcount == 0:
        raise ApiError(409, 'already_exists', '同名课程已存在。')
    return response({'id': cursor.lastrowid, 'title': title, 'teacher_id': g.user['id']}, 201)


def course_classes(course_id):
    if g.user['role'] == 'teacher':
        require_row(get_db().execute('SELECT 1 FROM courses WHERE id = ? AND teacher_id = ?',
                                     (course_id, g.user['id'])).fetchone())
        return rows('SELECT * FROM classes WHERE course_id = ? ORDER BY id', (course_id,))
    classes = rows(
        '''SELECT c.* FROM classes c JOIN enrollments e ON e.class_id = c.id
           WHERE c.course_id = ? AND e.student_id = ? ORDER BY c.id''', (course_id, g.user['id']),
    )
    return require_row(classes or None)


@api.get('/courses/<id:course_id>/classes')
@authenticated()
def list_classes(course_id):
    return response(course_classes(course_id))


@api.post('/courses/<id:course_id>/classes')
@authenticated('teacher')
def create_class(course_id):
    name = field(json_body(), 'name', 100)
    require_row(get_db().execute('SELECT 1 FROM courses WHERE id = ? AND teacher_id = ?',
                                 (course_id, g.user['id'])).fetchone())
    cursor = get_db().execute(
        'INSERT INTO classes (course_id, name) VALUES (?, ?) ON CONFLICT (course_id, name) DO NOTHING',
        (course_id, name),
    )
    if cursor.rowcount == 0:
        raise ApiError(409, 'already_exists', '同名班级已存在。')
    return response({'id': cursor.lastrowid, 'name': name, 'course_id': course_id}, 201)


def visible_class(class_id):
    if g.user['role'] == 'teacher':
        return require_row(get_db().execute(
            '''SELECT cl.* FROM classes cl JOIN courses c ON c.id = cl.course_id
               WHERE cl.id = ? AND c.teacher_id = ?''', (class_id, g.user['id']),
        ).fetchone())
    return require_row(get_db().execute(
        '''SELECT cl.* FROM classes cl JOIN enrollments e ON e.class_id = cl.id
           WHERE cl.id = ? AND e.student_id = ?''', (class_id, g.user['id']),
    ).fetchone())


@api.get('/classes/<id:class_id>/students')
@authenticated('teacher')
def list_students(class_id):
    visible_class(class_id)
    return response(rows(
        '''SELECT u.id, u.username, u.display_name, u.role FROM users u
           JOIN enrollments e ON e.student_id = u.id WHERE e.class_id = ? ORDER BY u.id''', (class_id,),
    ))


@api.post('/classes/<id:class_id>/students')
@authenticated('teacher')
def enroll_student(class_id):
    visible_class(class_id)
    username = field(json_body(), 'username', 64)
    db = get_db()
    student = require_row(db.execute(
        "SELECT id, username, display_name, role FROM users WHERE username = ? AND role = 'student'", (username,),
    ).fetchone())
    cursor = db.execute(
        'INSERT INTO enrollments VALUES (?, ?) ON CONFLICT (class_id, student_id) DO NOTHING', (class_id, student['id']),
    )
    return response(dict(student), 201 if cursor.rowcount else 200)


def visible_assignments(class_id=None, assignment_id=None):
    sql = f'SELECT {ASSIGNMENT_FIELDS} FROM assignments a JOIN classes c ON c.id = a.class_id'
    if g.user['role'] == 'teacher':
        sql += ' JOIN courses co ON co.id = c.course_id WHERE co.teacher_id = ?'
    else:
        sql += ' JOIN enrollments e ON e.class_id = c.id WHERE e.student_id = ?'
    params = [g.user['id']]
    if class_id is not None:
        sql += ' AND a.class_id = ?'
        params.append(class_id)
    if assignment_id is not None:
        sql += ' AND a.id = ?'
        params.append(assignment_id)
    return rows(sql + ' ORDER BY a.id DESC', params)


def visible_assignment(assignment_id):
    return require_row(next(iter(visible_assignments(assignment_id=assignment_id)), None))


@api.get('/assignments')
@authenticated()
def list_assignments():
    class_id = request.args.get('class_id')
    if class_id is not None:
        if not class_id.isascii() or not class_id.isdecimal() or len(class_id) > 19:
            raise ApiError(400, 'invalid_request', 'class_id 必须是有效的正整数 ID。')
        class_id = id_field({'class_id': int(class_id)}, 'class_id')
        visible_class(class_id)
    return response(visible_assignments(class_id=class_id))


@api.post('/assignments')
@authenticated('teacher')
def publish_assignment():
    body = json_body()
    class_id = id_field(body, 'class_id')
    visible_class(class_id)
    title = field(body, 'title', 120)
    question = field(body, 'question', 2000)
    requirements = field(body, 'requirements', 2000, default='', allow_empty=True)
    knowledge_point_id = field(body, 'knowledge_point_id', 80) if body.get('knowledge_point_id') is not None else None
    due_at = parse_due_at(body.get('due_at'))
    cursor = get_db().execute(
        '''INSERT INTO assignments
           (class_id, title, question, requirements, knowledge_point_id, due_at, published_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)''',
        (class_id, title, question, requirements, knowledge_point_id, due_at, utc_now()),
    )
    return response(visible_assignment(cursor.lastrowid), 201)


@api.get('/assignments/<id:assignment_id>')
@authenticated()
def assignment_details(assignment_id):
    return response(visible_assignment(assignment_id))


@api.get('/assignments/<id:assignment_id>/progress')
@authenticated('teacher')
def assignment_progress(assignment_id):
    assignment = visible_assignment(assignment_id)
    return response(rows(
        '''SELECT u.id AS student_id, u.display_name, p.updated_at AS plan_updated_at,
                  CASE WHEN r.completed_at IS NOT NULL OR EXISTS (SELECT 1 FROM teaching_sessions s
                                   WHERE s.student_id = u.id AND s.assignment_id = ? AND s.ended_at IS NOT NULL)
                          THEN 'completed'
                       WHEN r.started_at IS NOT NULL OR EXISTS (SELECT 1 FROM teaching_sessions s
                                    WHERE s.student_id = u.id AND s.assignment_id = ?)
                          THEN 'in_progress'
                       WHEN p.updated_at IS NOT NULL THEN 'plan_saved'
                       ELSE 'not_started' END AS status
           FROM enrollments e JOIN users u ON u.id = e.student_id
           LEFT JOIN lesson_plans p ON p.student_id = u.id AND p.assignment_id = ?
           LEFT JOIN regular_work r ON r.student_id = u.id AND r.assignment_id = ?
           WHERE e.class_id = ? ORDER BY u.id''',
        (assignment_id, assignment_id, assignment_id, assignment_id, assignment['class_id']),
    ))


def learning_mode(assignment_id, student_id):
    group = get_db().execute(
        '''SELECT g.mode FROM assignment_experiments e LEFT JOIN experiment_groups g
           ON g.assignment_id = e.assignment_id AND g.student_id = ? WHERE e.assignment_id = ?''',
        (student_id, assignment_id),
    ).fetchone()
    return 'teaching' if group is None else group['mode']


def require_mode(assignment_id, student_id, expected=None):
    mode = learning_mode(assignment_id, student_id)
    if mode is None:
        raise ApiError(409, 'group_not_assigned', '教师尚未为你设置实验分组。')
    if expected is not None and mode != expected:
        raise ApiError(409, 'wrong_learning_mode', '当前学习模式不支持此操作。')
    return mode


@api.get('/assignments/<id:assignment_id>/lesson-plan')
@authenticated('student')
def lesson_plan(assignment_id):
    visible_assignment(assignment_id)
    require_mode(assignment_id, g.user['id'], 'teaching')
    row = get_db().execute(
        'SELECT * FROM lesson_plans WHERE assignment_id = ? AND student_id = ?', (assignment_id, g.user['id']),
    ).fetchone()
    return response(dict(row) if row is not None else None)


@api.put('/assignments/<id:assignment_id>/lesson-plan')
@authenticated('student')
def save_lesson_plan(assignment_id):
    visible_assignment(assignment_id)
    content = field(json_body(), 'content', 8000, allow_empty=True, trim=False)
    fields = (assignment_id, g.user['id'], content, utc_now())
    with write_transaction() as db:
        require_mode(assignment_id, g.user['id'], 'teaching')
        db.execute(
            '''INSERT INTO lesson_plans VALUES (?, ?, ?, ?)
               ON CONFLICT (assignment_id, student_id) DO UPDATE
               SET content = excluded.content, updated_at = excluded.updated_at''', fields,
        )
    return response(dict(zip(('assignment_id', 'student_id', 'content', 'updated_at'), fields)))


def public_session(row):
    return {**dict(row), 'status': 'completed' if row['ended_at'] else 'active'}


def own_session(session_id):
    return require_row(get_db().execute(
        'SELECT * FROM teaching_sessions WHERE id = ? AND student_id = ?', (session_id, g.user['id']),
    ).fetchone())


def active_session(row):
    if row['ended_at'] is not None:
        raise ApiError(409, 'session_completed', '讲题会话已结束。')


def session_assignment(session):
    private = get_db().execute(
        """SELECT a.* FROM private_teaching_topics p JOIN assignments a ON a.id=p.assignment_id
           WHERE p.assignment_id=? AND p.student_id=?""",
        (session['assignment_id'], session['student_id']),
    ).fetchone()
    return dict(private) if private is not None else visible_assignment(session['assignment_id'])


def create_teaching_session(db, assignment, basis):
    now = utc_now()
    session_id = db.execute(
        'INSERT INTO teaching_sessions (assignment_id, student_id, basis, created_at) VALUES (?, ?, ?, ?)',
        (assignment['id'], g.user['id'], basis, now),
    ).lastrowid
    add_message(db, session_id, 'student', f'老师好！今天想听你讲：{assignment["question"]}', 'system', None)
    return public_session(own_session(session_id))


def teaching_basis(body):
    basis = field(body, 'basis', 6, default='normal')
    if basis not in {'weak', 'normal', 'strong'}:
        raise ApiError(400, 'invalid_request', 'basis 必须是 weak、normal 或 strong。')
    return basis


@api.post('/practice/sessions')
@authenticated('student')
def start_practice():
    config = current_app.config
    if config['AI_MODE'] != 'agent' or not config['AI_AGENT_STATEFUL']:
        raise ApiError(409, 'agent_required', '自由讲题需要启用有状态 Agent。')
    body = json_body()
    topic = field(body, 'topic', 500)
    requirements = field(body, 'requirements', 1200, default='', allow_empty=True)
    outline = field(body, 'lesson_plan', 4000, default='', allow_empty=True)
    basis = teaching_basis(body)
    request_id = field(body, 'request_id', 64)
    student_id = g.user['id']
    with write_transaction() as db:
        existing = db.execute(
            """SELECT s.*, a.question, a.requirements, COALESCE(lp.content, '') AS outline FROM private_teaching_topics p
               JOIN teaching_sessions s ON s.assignment_id=p.assignment_id
               JOIN assignments a ON a.id=p.assignment_id
               LEFT JOIN lesson_plans lp ON lp.assignment_id=p.assignment_id AND lp.student_id=p.student_id
               WHERE p.student_id=? AND p.request_id=?""", (student_id, request_id),
        ).fetchone()
        if existing is not None:
            if (existing['question'], existing['requirements'], existing['basis'], existing['outline']) != (topic, requirements, basis, outline):
                raise ApiError(409, 'request_id_conflict', '此请求编号已对应另一个主题。')
            return response(public_session(own_session(existing['id'])))
        # Negative IDs reserve an internal course/class owned by an account with no usable password.
        db.execute("INSERT OR IGNORE INTO users VALUES (-1, '~private-practice', '自由讲题', 'teacher', '!')")
        db.execute("INSERT OR IGNORE INTO courses VALUES (-1, -1, '自由讲题')")
        db.execute("INSERT OR IGNORE INTO classes VALUES (-1, -1, '自由讲题')")
        assignment_id = db.execute(
            """INSERT INTO assignments (class_id, title, question, requirements, published_at)
               VALUES (-1, ?, ?, ?, ?)""", (topic, topic, requirements, utc_now()),
        ).lastrowid
        db.execute('INSERT INTO private_teaching_topics VALUES (?, ?, ?)', (assignment_id, student_id, request_id))
        if outline:
            db.execute('INSERT INTO lesson_plans VALUES (?, ?, ?, ?)',
                       (assignment_id, student_id, outline, utc_now()))
        return response(create_teaching_session(db, {'id': assignment_id, 'question': topic}, basis), 201)


@api.get('/assignments/<id:assignment_id>/sessions')
@authenticated('student')
def list_sessions(assignment_id):
    visible_assignment(assignment_id)
    records = rows(
        'SELECT * FROM teaching_sessions WHERE assignment_id = ? AND student_id = ? ORDER BY id DESC',
        (assignment_id, g.user['id']),
    )
    return response([public_session(row) for row in records])


@api.post('/assignments/<id:assignment_id>/sessions')
@authenticated('student')
def start_session(assignment_id):
    assignment = visible_assignment(assignment_id)
    basis = teaching_basis(json_body(allow_empty=True))
    with write_transaction() as db:
        require_mode(assignment_id, g.user['id'], 'teaching')
        existing = db.execute(
            '''SELECT * FROM teaching_sessions
               WHERE assignment_id = ? AND student_id = ? AND ended_at IS NULL''',
            (assignment_id, g.user['id']),
        ).fetchone()
        if existing is not None:
            return response(public_session(existing))
        return response(create_teaching_session(db, assignment, basis), 201)


@api.get('/sessions')
@authenticated('student')
def own_sessions():
    status = request.args.get('status')
    filters = {'active': 'AND s.ended_at IS NULL', 'completed': 'AND s.ended_at IS NOT NULL'}
    if status not in (None, *filters):
        raise ApiError(400, 'invalid_request', 'status 必须是 active 或 completed。')
    records = rows(
        f"""SELECT s.*, a.title FROM teaching_sessions s JOIN assignments a ON a.id=s.assignment_id
            WHERE s.student_id=? {filters.get(status, '')}
            ORDER BY s.id DESC LIMIT 50""",
        (g.user['id'],),
    )
    return response([public_session(row) for row in records])


@api.get('/sessions/<id:session_id>')
@authenticated('student')
def session_details(session_id):
    return response(public_session(own_session(session_id)))


@api.post('/sessions/<id:session_id>/finish')
@authenticated('student')
def finish_session(session_id):
    with write_transaction() as db:
        session = own_session(session_id)
        if session['ended_at'] is None:
            db.execute('UPDATE teaching_sessions SET ended_at = ? WHERE id = ?', (utc_now(), session_id))
            session = own_session(session_id)
        return response(public_session(session))


def session_messages(session_id):
    return rows(f'SELECT {MESSAGE_FIELDS} FROM messages WHERE session_id = ? ORDER BY id', (session_id,))


def request_messages(session_id, request_id, roles):
    return rows(
        f'''SELECT {MESSAGE_FIELDS} FROM messages WHERE session_id = ? AND request_id = ?
            AND role IN (?, ?) ORDER BY id''', (session_id, request_id, *roles),
    )


def add_message(db, session_id, role, text, source, request_id):
    cursor = db.execute(
        'INSERT INTO messages (session_id, role, text, source, created_at, request_id) VALUES (?, ?, ?, ?, ?, ?)',
        (session_id, role, text, source, utc_now(), request_id),
    )
    return dict(db.execute(f'SELECT {MESSAGE_FIELDS} FROM messages WHERE id = ?', (cursor.lastrowid,)).fetchone())


@api.get('/sessions/<id:session_id>/messages')
@authenticated('student')
def list_messages(session_id):
    own_session(session_id)
    return response(session_messages(session_id))


def previous_turn(session_id, request_id, explanation, quote_id, board=None):
    saved = request_messages(session_id, request_id, ('user', 'student'))
    if saved:
        attached = get_db().execute('SELECT fingerprint FROM teaching_boards WHERE message_id=?',
                                    (saved[0]['id'],)).fetchone() if saved[0]['has_board'] else None
        original = (saved[0]['text'], saved[0]['quote_message_id'], attached[0] if attached else None)
        retry = (explanation, quote_id, board.fingerprint if board else None)
        if original != retry:
            raise ApiError(409, 'request_id_conflict', '此 request_id 已对应另一条讲解。')
    return saved


@api.route('/sessions/<id:session_id>/knowledge', methods=['GET', 'POST'])
@authenticated('student')
def session_knowledge(session_id):
    session = own_session(session_id)
    history = session_messages(session_id)
    version = history[-1]['id']
    try:
        snapshot = read_snapshot(session_id, version)
    except ValueError:
        raise ApiError(409, 'session_changed', '会话刚刚更新，请重试。') from None
    config = current_app.config
    if (snapshot is None and request.method == 'POST' and session['ended_at'] is None
            and config['AI_MODE'] == 'agent' and config['AI_AGENT_STATEFUL']):
        try:
            encoded = call_agent(config, 'prepare', session_assignment(session),
                                 session, history, f'prepare-{session_id}')
        except TutorUnavailable:
            raise ApiError(502, 'tutor_unavailable', '知识规划暂未完成，请重试。') from None
        with write_transaction() as db:
            session = own_session(session_id)
            latest = db.execute('SELECT MAX(id) FROM messages WHERE session_id=?', (session_id,)).fetchone()[0]
            snapshot = read_snapshot(session_id, latest)
            if snapshot is None and session['ended_at'] is None:
                if latest != version:
                    raise ApiError(409, 'session_changed', '会话刚刚更新，请重试。')
                save_snapshot(db, session_id, version, encoded)
                snapshot = read_snapshot(session_id, version)
    if snapshot is None:
        return response(None)
    plan = snapshot.get('plan')
    return response({'basis': session['basis'], 'state': snapshot['state'],
                     'goals': plan['goals'] if plan else [], 'coverage': snapshot.get('coverage', {})})


@api.get('/sessions/<id:session_id>/reference')
@authenticated('student')
def teaching_reference(session_id):
    session = own_session(session_id)
    assignment = session_assignment(session)
    db = get_db()
    saved = db.execute('SELECT content FROM lesson_plans WHERE assignment_id=? AND student_id=?',
                       (assignment['id'], session['student_id'])).fetchone()
    latest = db.execute('SELECT MAX(id) FROM messages WHERE session_id=?', (session_id,)).fetchone()[0]
    try:
        snapshot = read_snapshot(session_id, latest)
    except ValueError:
        raise ApiError(409, 'session_changed', '知识状态正在更新，请重试。') from None
    plan = (snapshot or {}).get('plan') or {}
    return response({'question': assignment['question'], 'requirements': assignment['requirements'],
                     'lesson_plan': saved['content'] if saved else None, 'goals': plan.get('goals', [])})


@api.post('/sessions/<id:session_id>/messages')
@authenticated('student')
def send_explanation(session_id):
    from board_storage import (MAX_MESSAGE, context_for_turn, contextual_history, deferred_assets,
                               insert_board, parse_board, render_confirmed)

    session = own_session(session_id)
    request.max_content_length = MAX_MESSAGE
    body = json_body()
    if body.get('board') is None and len(request.get_data()) > current_app.config['MAX_CONTENT_LENGTH']:
        raise ApiError(413, 'turn_too_large', '讲解内容过长。')
    request_id = field(body, 'request_id', 64)
    explanation = field(body, 'text', 4000, allow_empty=body.get('board') is not None)
    board = parse_board(body.get('board'), explanation)
    quote_id = body.get('quote_message_id')
    if quote_id is not None and (type(quote_id) is not int or not 0 < quote_id < 2**63):
        raise ApiError(400, 'invalid_quote', '引用的消息编号无效。')
    saved = previous_turn(session_id, request_id, explanation, quote_id, board)
    if saved:
        return response(saved)
    active_session(session)
    assignment = session_assignment(session)
    history = session_messages(session_id)
    quoted_context = None
    if quote_id is not None:
        quoted = next((item for item in history if item['id'] == quote_id), None)
        if quoted is None:
            raise ApiError(404, 'quote_not_found', '本会话没有这条引用消息。')
        quoted_context = quoted['text']
        if quoted['has_board']:
            attached = get_db().execute(
                'SELECT transcript FROM teaching_boards WHERE message_id=? AND session_id=?',
                (quote_id, session_id),
            ).fetchone()
            if attached:
                quoted_context += '\n引用的既有板书：' + render_confirmed(json.loads(attached['transcript']))
        quoted_context = quoted_context[:1200]
    agent_text, quoted_context = context_for_turn(explanation, board, quoted_context)
    model_history = contextual_history(session_id, history)
    verified = False
    config = current_app.config
    mode = config['AI_MODE']
    source = 'mock' if mode == 'mock' else 'model'
    snapshot = proposed_state = None
    stateful = mode == 'agent' and config['AI_AGENT_STATEFUL']
    if stateful:
        try:
            snapshot = read_snapshot(session_id, history[-1]['id'])
        except ValueError:
            raise ApiError(409, 'session_changed', '会话在回复生成前已更新，请重试。') from None
    try:
        if mode == 'agent':
            reply = agent_reply(config, assignment, session, model_history, request_id, agent_text, snapshot=snapshot, quoted_context=quoted_context)
            if stateful:
                reply, proposed_state, verified = reply
        elif mode == 'model':
            reply = model_reply(config, assignment, session['basis'], model_history, agent_text)
        else:
            reply = mock_reply(assignment, model_history, agent_text)
    except TutorUnavailable as exc:
        cause = exc.__cause__
        error_type = type(cause).__name__
        if isinstance(cause, HTTPError):
            try:
                code = json.loads(cause.read(2048)).get('error')
                if isinstance(code, str) and code.replace('_', '').isalnum():
                    error_type = code[:80]
            except (ValueError, AttributeError, OSError):
                pass
        current_app.logger.warning('teaching turn failed cause=%s upstream_http=%s', error_type,
                                   getattr(cause, 'code', '-'))
        saved = previous_turn(session_id, request_id, explanation, quote_id, board)
        if saved:
            return response(saved)
        raise ApiError(502, 'tutor_unavailable', '讲题服务暂时不可用，请重试。') from None

    with deferred_assets() as write, write_transaction() as db:
        saved = previous_turn(session_id, request_id, explanation, quote_id, board)
        if saved:
            return response(saved)
        active_session(own_session(session_id))
        latest = db.execute('SELECT MAX(id) FROM messages WHERE session_id = ?', (session_id,)).fetchone()[0]
        if latest != history[-1]['id']:
            raise ApiError(409, 'session_changed', '会话在回复生成期间已更新，请重试。')
        if stateful and snapshot is None and read_snapshot(session_id, latest) is not None:
            raise ApiError(409, 'session_changed', '知识规划已更新，请重试本轮讲解。')
        user = add_message(db, session_id, 'user', explanation, 'user', request_id)
        student = add_message(db, session_id, 'student', reply, source, request_id)
        if quote_id is not None:
            db.execute('INSERT INTO message_quotes VALUES (?, ?)', (user['id'], quote_id))
            user['quote_message_id'] = quote_id
        if board is not None:
            insert_board(db, write, session, user['id'], board)
            user['has_board'] = 1
        if verified:
            db.execute('INSERT INTO verified_speech_messages VALUES (?)', (student['id'],))
            student['speakable'] = 1
        if proposed_state is not None:
            save_snapshot(db, session_id, student['id'], proposed_state)
        return response([user, student], 201)


@api.post('/sessions/<id:session_id>/hints')
@authenticated('student')
def request_hint(session_id):
    request_id = field(json_body(), 'request_id', 64)
    with write_transaction() as db:
        session = own_session(session_id)
        saved = db.execute(
            f"SELECT {MESSAGE_FIELDS} FROM messages WHERE session_id = ? AND request_id = ? AND role = 'teacher'",
            (session_id, request_id),
        ).fetchone()
        if saved is not None:
            return response(dict(saved))
        active_session(session)
        assignment = session_assignment(session)
        text = teaching_hint(assignment, session_messages(session_id))
        return response(add_message(db, session_id, 'teacher', text, 'mock', request_id), 201)


def create_app(config=None):
    app = Flask(__name__)
    app.logger.setLevel(logging.INFO)
    app.url_map.converters['id'] = RecordID
    app.config.from_mapping(
        DATABASE=os.getenv('APP_DB') or Path(app.instance_path) / 'classmate.sqlite3',
        AI_MODE=os.getenv('AI_MODE', 'mock'),
        AI_CHAT_URL=os.getenv('AI_CHAT_URL', ''),
        AI_API_KEY=os.getenv('AI_API_KEY', ''),
        AI_MODEL=os.getenv('AI_MODEL', ''),
        AI_AGENT_URL=os.getenv('AI_AGENT_URL', ''),
        AI_AGENT_API_KEY=os.getenv('AI_AGENT_API_KEY', ''),
        AI_AGENT_STATEFUL=os.getenv('AI_AGENT_STATEFUL', '') == '1',
        AI_AGENT_TIMEOUT_SECONDS=os.getenv('AI_AGENT_TIMEOUT_SECONDS', '30'),
        CORS_ORIGINS={item.strip() for item in os.getenv('APP_CORS_ORIGINS', '').split(',') if item.strip()},
        MAX_CONTENT_LENGTH=64 * 1024,
    )
    if config:
        app.config.update(config)
    app.json.ensure_ascii = False
    mode = app.config['AI_MODE']
    if mode not in {'mock', 'model', 'agent'}:
        raise ValueError('AI_MODE must be mock, model or agent.')
    if mode == 'model' and not app.config['AI_MODEL']:
        raise ValueError('Model mode requires AI_MODEL.')
    if mode == 'agent':
        timeout = float(app.config['AI_AGENT_TIMEOUT_SECONDS'])
        if not math.isfinite(timeout) or not 0 < timeout <= 120:
            raise ValueError('AI_AGENT_TIMEOUT_SECONDS must be between 0 and 120.')
        app.config['AI_AGENT_TIMEOUT_SECONDS'] = timeout
    if mode != 'mock':
        url_key, secret_key = ('AI_AGENT_URL', 'AI_AGENT_API_KEY') if mode == 'agent' else ('AI_CHAT_URL', 'AI_API_KEY')
        url = urlsplit(app.config[url_key])
        secure_url = url.scheme == 'https' or (url.scheme == 'http' and url.hostname in {'localhost', '127.0.0.1', '::1'})
        if not secure_url or not url.hostname or url.username or url.password or not app.config[secret_key]:
            raise ValueError(f'{mode} mode requires {url_key} (HTTPS or local HTTP) and {secret_key}.')

    @app.errorhandler(ApiError)
    def api_error(error):
        return {'error': {'code': error.code, 'message': error.message}}, error.status

    @app.errorhandler(HTTPException)
    def http_error(error):
        # Keep headers such as Allow on 405 responses.
        result = error.get_response()
        result.set_data(app.json.dumps({'error': {'code': error.name.lower().replace(' ', '_'), 'message': error.description}}))
        result.content_type = 'application/json'
        return result

    @app.after_request
    def response_headers(result):
        if request.path.startswith('/api/'):
            result.headers['Cache-Control'] = 'no-store'
            origin = request.headers.get('Origin')
            if app.config['CORS_ORIGINS']:
                result.vary.add('Origin')
            if origin in app.config['CORS_ORIGINS']:
                result.headers['Access-Control-Allow-Origin'] = origin
                result.headers['Access-Control-Allow-Headers'] = 'Authorization, Content-Type'
                result.headers['Access-Control-Allow-Methods'] = 'GET, POST, PUT, OPTIONS'
        return result

    from board_storage import board_api, clean_orphans
    from board_vision import BoardVision, vision_api
    from dictation import MacDictation, dictation_api
    from learning import learning_api
    from speech import SpeechService, speech_api

    app.extensions['board_vision'] = BoardVision(app.config.get('BOARD_VISION_PROVIDER'))
    app.extensions['teaching_speech'] = SpeechService(app.config.get('SPEECH_PROVIDER'))
    app.extensions['teaching_dictation'] = app.config.get('DICTATION_PROVIDER') or MacDictation(
        Path(app.instance_path) / 'dictation',
    )

    app.register_blueprint(api)
    app.register_blueprint(learning_api)
    app.register_blueprint(speech_api)
    app.register_blueprint(dictation_api)
    app.register_blueprint(vision_api)
    app.register_blueprint(board_api)
    register(app)
    with app.app_context():
        initialize()
        clean_orphans()
    return app
