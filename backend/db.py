import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

import click
from flask import current_app, g
from werkzeug.security import generate_password_hash


def utc_now():
    return datetime.now(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')


def get_db():
    if 'db' not in g:
        path = Path(current_app.config['DATABASE'])
        path.parent.mkdir(parents=True, exist_ok=True)
        db = sqlite3.connect(path, isolation_level=None, timeout=5)
        db.row_factory = sqlite3.Row
        db.execute('PRAGMA foreign_keys = ON')
        g.db = db
    return g.db


@contextmanager
def write_transaction():
    db = get_db()
    db.execute('BEGIN IMMEDIATE')
    try:
        yield db
        db.commit()
    except BaseException:
        db.rollback()
        raise


def initialize():
    schema = '\n'.join(
        Path(__file__).with_name(filename).read_text(encoding='utf-8')
        for filename in ('schema.sql', 'week2.sql', 'agent_state.sql', 'interaction.sql', 'board.sql')
    )
    db = get_db()
    db.execute('PRAGMA journal_mode = WAL')
    db.executescript('BEGIN IMMEDIATE;\n' + schema + '\nCOMMIT;')


def register(app):
    @app.teardown_appcontext
    def close_db(_error):
        db = g.pop('db', None)
        if db is not None:
            db.close()

    @app.cli.command('create-user')
    @click.argument('username')
    @click.option('--name', required=True, help='Name shown in the app.')
    @click.option('--role', type=click.Choice(['teacher', 'student']), required=True)
    @click.password_option()
    def create_user(username, name, role, password):
        username, name = username.strip(), name.strip()
        if not 1 <= len(username) <= 64 or not 1 <= len(name) <= 100:
            raise click.ClickException('Username (1–64) and name (1–100) are required.')
        if not 8 <= len(password) <= 256:
            raise click.ClickException('Password must contain 8–256 characters.')
        password_hash = generate_password_hash(password)
        try:
            get_db().execute(
                'INSERT INTO users (username, display_name, role, password_hash) VALUES (?, ?, ?, ?)',
                (username, name, role, password_hash),
            )
        except sqlite3.IntegrityError as error:
            raise click.ClickException('Username already exists.') from error
        click.echo(f'Created {role} account {username}.')

    @app.cli.command('seed-demo')
    def seed_demo_command():
        click.echo('Created demo data.' if seed_demo() else 'Demo data already exists.')


def seed_demo():
    usernames = ('demo_teacher', 'demo_student', 'demo_classmate', 'demo_other')
    password_hash = generate_password_hash('Demo123456')
    with write_transaction() as db:
        existing = db.execute(
            'SELECT username FROM users WHERE username IN (?, ?, ?, ?)', usernames,
        ).fetchall()
        if len(existing) == len(usernames):
            return False
        if existing:
            raise click.ClickException('Demo usernames conflict with existing accounts.')
        ids = []
        for index, (username, name) in enumerate(zip(usernames, ('演示教师', '小陈', '小林', '其他班学生'))):
            role = 'teacher' if index == 0 else 'student'
            ids.append(db.execute(
                'INSERT INTO users (username, display_name, role, password_hash) VALUES (?, ?, ?, ?)',
                (username, name, role, password_hash),
            ).lastrowid)
        teacher, student, classmate, other = ids
        course = db.execute(
            'INSERT INTO courses (teacher_id, title) VALUES (?, ?)', (teacher, '概率论与数理统计'),
        ).lastrowid
        first_class = db.execute(
            'INSERT INTO classes (course_id, name) VALUES (?, ?)', (course, '统计一班'),
        ).lastrowid
        second_class = db.execute(
            'INSERT INTO classes (course_id, name) VALUES (?, ?)', (course, '统计二班'),
        ).lastrowid
        db.executemany('INSERT INTO enrollments VALUES (?, ?)', (
            (first_class, student), (first_class, classmate), (second_class, other),
        ))
        db.execute(
            '''INSERT INTO assignments
               (class_id, title, question, requirements, knowledge_point_id, published_at)
               VALUES (?, ?, ?, ?, ?, ?)''',
            (first_class, '协方差为零与独立性', '为什么协方差为零，不一定代表两个随机变量独立？',
             '保存一份教案，讲清协方差与独立的关系，并举出一个具体反例。', 'cov-indep', utc_now()),
        )
    return True
