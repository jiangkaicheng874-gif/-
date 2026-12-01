import io
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import URLError

from app import create_app
from db import get_db


QUESTIONS = {'questions': [
    {'prompt': '不相关能推出独立吗？', 'options': ['总能', '一般不能'], 'correct_option': 1},
    {'prompt': '哪个例子能反驳？', 'options': ['对称 X 与 X²', '两个独立变量'], 'correct_option': 0},
]}


class WeekTwoTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.config = {'TESTING': True, 'AI_MODE': 'mock', 'DATABASE': Path(temp.name) / 'week2.sqlite3'}
        self.restart()
        result = self.app.test_cli_runner().invoke(args=['seed-demo'])
        self.assertEqual(result.exit_code, 0, result.output)
        self.teacher = self.login('demo_teacher')
        self.student = self.login('demo_student')
        self.peer = self.login('demo_classmate')
        self.outside = self.login('demo_other')
        self.student_id = self.call('GET', '/auth/me', self.student)['id']
        self.peer_id = self.call('GET', '/auth/me', self.peer)['id']
        assignment, = self.call('GET', '/assignments', self.student)
        self.assignment_id = assignment['id']
        self.class_id = assignment['class_id']
        self.task = f'/assignments/{self.assignment_id}'

    def restart(self, **config):
        self.app = create_app({**self.config, **config})
        self.client = self.app.test_client()

    def call(self, method, path, token=None, payload=None, *, expected=200):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        result = self.client.open('/api/v1' + path, method=method, json=payload, headers=headers)
        self.assertEqual(result.status_code, expected, result.get_data(as_text=True))
        return result.get_json()['data' if expected < 400 else 'error']

    def login(self, username):
        return self.call('POST', '/auth/login', payload={'username': username, 'password': 'Demo123456'})['access_token']

    def session(self, token):
        record = self.call('POST', self.task + '/sessions', token, {}, expected=201)
        return f'/sessions/{record["id"]}'

    def groups(self, regular, teaching, expected=201):
        return self.call('PUT', self.task + '/experiment', self.teacher,
                         {'groups': {'regular': regular, 'teaching': teaching}}, expected=expected)

    def test_two_group_learning_to_quiz_and_class_report(self):
        self.groups([self.peer_id], [self.student_id])
        self.call('PUT', self.task + '/quiz/questions', self.teacher, QUESTIONS)
        self.assertEqual(self.call('GET', self.task + '/learning', self.peer)['mode'], 'regular')
        self.assertEqual(self.call('GET', self.task + '/learning', self.student)['mode'], 'teaching')
        self.call('POST', self.task + '/quiz/start', self.student, expected=409)
        self.call('POST', self.task + '/sessions', self.peer, {}, expected=409)
        self.call('PUT', self.task + '/lesson-plan', self.peer, {'content': '草稿'}, expected=409)
        self.call('POST', self.task + '/regular-work/start', self.student, expected=409)
        self.call('PUT', self.task + '/regular-work', self.peer, {'content': '先作答'}, expected=409)
        lesson = self.session(self.student)
        self.call('POST', lesson + '/messages', self.student,
                  {'request_id': 'turn1', 'text': '协方差为零只说明两个变量无线性相关。'}, expected=201)
        self.call('POST', lesson + '/hints', self.student, {'request_id': 'hint1'}, expected=201)
        self.call('POST', lesson + '/evaluation', self.student, expected=409)
        self.call('POST', lesson + '/finish', self.student)
        evaluation = self.call('POST', lesson + '/evaluation', self.student, expected=201)
        self.assertEqual(evaluation['source'], 'mock')
        self.assertEqual(self.call('POST', lesson + '/evaluation', self.student), evaluation)
        self.assertEqual(self.call('GET', lesson + '/evaluation', self.teacher), evaluation)
        self.call('GET', lesson + '/evaluation', self.peer, expected=404)
        self.call('POST', self.task + '/regular-work/start', self.peer, expected=201)
        self.call('POST', self.task + '/regular-work/start', self.peer)
        self.call('PUT', self.task + '/regular-work', self.peer, {'content': '对称的 X，令 Y = X²。'})
        self.call('PUT', self.task + '/regular-work', self.peer, {'content': '对称的 X，令 Y = X²。'})
        self.call('PUT', self.task + '/regular-work', self.peer, {'content': '改动'}, expected=409)
        with self.app.app_context():
            db = get_db()
            db.execute('UPDATE teaching_sessions SET created_at = ?, ended_at = ?',
                       ('2026-12-01T12:00:00Z', '2026-12-01T12:01:30Z'))
            db.execute('UPDATE regular_work SET started_at = ?, completed_at = ?',
                       ('2026-12-01T12:00:00Z', '2026-12-01T12:00:55Z'))
        for token, correct_answers in ((self.student, [1, 0]), (self.peer, [0, 0])):
            attempt = self.call('POST', self.task + '/quiz/start', token, expected=201)
            self.assertEqual(attempt['answers'], [])
            self.assertTrue(all('correct_option' not in question for question in attempt['questions']))
            self.assertEqual(self.call('POST', self.task + '/quiz/start', token), attempt)
            answers = {'answers': [{'question_id': i, 'selected_option': option}
                                   for i, option in enumerate(correct_answers, 1)]}
            self.call('POST', self.task + '/quiz/submit', token, {'answers': answers['answers'][:1]}, expected=400)
            result = self.call('POST', self.task + '/quiz/submit', token, answers)
            self.assertEqual(result['attempt']['correct_count'], 2 if token == self.student else 1)
            self.assertEqual(result['attempt']['accuracy_percent'], 100 if token == self.student else 50)
            self.assertEqual(self.call('POST', self.task + '/quiz/submit', token,
                                       {'answers': list(reversed(answers['answers']))}), result)
            answers['answers'][0]['selected_option'] ^= 1
            self.call('POST', self.task + '/quiz/submit', token, answers, expected=409)
        self.call('PUT', self.task + '/quiz/questions', self.teacher, {'questions': QUESTIONS['questions'][:1]}, expected=409)
        self.call('PUT', self.task + '/quiz/questions', self.teacher, QUESTIONS)
        self.restart()
        student = self.call('GET', self.task + '/report', self.student)
        self.assertEqual((student['teaching_turns'], student['hint_count'], student['learning_seconds']), (1, 1, 90))
        self.assertEqual(student['evaluation'], evaluation)
        self.assertEqual(self.call('GET', self.task + '/report', self.peer)['learning_seconds'], 55)
        self.assertEqual(self.call('GET', self.task + '/quiz', self.peer)['attempt']['accuracy_percent'], 50)
        experiment = self.call('GET', self.task + '/experiment', self.teacher)
        self.assertEqual(experiment['statistics']['regular']['quiz_completed'], 1)
        self.assertEqual(experiment['teaching_minus_regular_percentage_points'], 50)
        assignment = self.call('GET', self.task + '/reports', self.teacher)
        self.assertEqual(assignment['summary']['average_accuracy_percent'], 75)
        report = self.call('GET', f'/classes/{self.class_id}/reports', self.teacher)
        self.assertEqual(report['assignments'][0]['summary'], assignment['summary'])
        self.call('GET', self.task + '/report', self.outside, expected=404)
        self.call('GET', self.task + '/quiz/questions', self.student, expected=403)
        self.call('GET', self.task + '/reports', self.student, expected=403)
        self.call('GET', self.task + '/experiment', self.student, expected=403)

    def test_experiment_enrollment_and_permission_boundaries(self):
        self.groups([self.peer_id], [], expected=400)
        self.groups([self.peer_id], [self.peer_id, self.student_id], expected=400)
        self.groups([self.peer_id], [self.student_id])
        self.call('POST', self.task + '/regular-work/start', self.peer, expected=201)
        self.groups([self.student_id], [self.peer_id], expected=409)
        self.call('POST', f'/classes/{self.class_id}/students', self.teacher, {'username': 'demo_other'}, expected=201)
        other_id = self.call('GET', '/auth/me', self.outside)['id']
        self.assertIsNone(self.call('GET', self.task + '/learning', self.outside)['mode'])
        self.assertEqual(self.call('POST', self.task + '/quiz/start', self.outside, expected=409)['code'], 'group_not_assigned')
        latest = self.groups([self.peer_id], [self.student_id, other_id], expected=200)
        self.assertEqual(latest['unassigned_student_ids'], [])
        self.assertIsNone(latest['teaching_minus_regular_percentage_points'])
        self.call('POST', self.task + '/quiz/start', self.peer, expected=409)
        result = self.app.test_cli_runner().invoke(args=[
            'create-user', 'teacher2', '--role', 'teacher', '--name', '其他教师', '--password', 'Demo123456',
        ])
        self.assertEqual(result.exit_code, 0, result.output)
        other_teacher = self.login('teacher2')
        self.call('GET', self.task + '/reports', other_teacher, expected=404)
        self.call('PUT', self.task + '/quiz/questions', other_teacher, QUESTIONS, expected=404)
        self.call('GET', f'/classes/{self.class_id}/reports', other_teacher, expected=404)

    def test_agent_adapter_retry_and_evaluation_storage(self):
        self.restart(AI_MODE='agent', AI_AGENT_URL='https://agent.example.test/teaching', AI_AGENT_API_KEY='fake-key')
        session = self.session(self.student)
        message = {'request_id': 'agent-1', 'text': '协方差为零只描述线性相关。'}
        with patch('tutor.build_opener') as opener:
            send = opener.return_value.open
            send.side_effect = [URLError('offline'), io.BytesIO(json.dumps({'text': '能举个例子吗？'}).encode()),
                                io.BytesIO(b'{"unexpected":true}'),
                                io.BytesIO(json.dumps({'text': '建议加入具体反例。'}).encode())]
            self.assertEqual(self.call('POST', session + '/messages', self.student, message, expected=502)['code'],
                             'tutor_unavailable')
            self.assertEqual(len(self.call('GET', session + '/messages', self.student)), 1)
            self.call('POST', session + '/messages', self.student, message, expected=201)
            retry_payload = json.loads(send.call_args.args[0].data)
            self.assertEqual(retry_payload['operation'], 'reply')
            self.assertEqual(retry_payload['request_id'], 'agent-1')
            self.assertEqual(retry_payload['session_id'], int(session.split('/')[-1]))
            self.assertNotIn('student_id', retry_payload)
            self.call('POST', session + '/messages', self.student, message)
            self.call('POST', session + '/finish', self.student)
            self.call('POST', session + '/evaluation', self.student, expected=502)
            self.assertIsNone(self.call('GET', session + '/evaluation', self.student))
            saved = self.call('POST', session + '/evaluation', self.student, expected=201)
            self.assertEqual(saved['source'], 'agent')
            self.assertEqual(json.loads(send.call_args.args[0].data)['operation'], 'evaluate')
            self.call('POST', session + '/evaluation', self.student)
            self.assertEqual(send.call_count, 4)
        self.assertEqual(self.call('GET', session + '/evaluation', self.student), saved)

    def test_additive_upgrade_preserves_week_one_database(self):
        legacy = self.config['DATABASE'].with_name('legacy.sqlite3')
        with sqlite3.connect(legacy) as db:
            db.executescript(Path(__file__).resolve().parents[1].joinpath('schema.sql').read_text(encoding='utf-8'))
            db.execute("INSERT INTO users VALUES (13, 'existing', '历史账号', 'teacher', 'stored-hash')")
            db.execute("INSERT INTO courses VALUES (7, 13, '已有课程')")
        self.config['DATABASE'] = legacy
        for _ in range(2):
            self.restart()
            with self.app.app_context():
                db = get_db()
                self.assertEqual(db.execute('SELECT title FROM courses WHERE id = 7').fetchone()[0], '已有课程')
                self.assertEqual(db.execute('SELECT COUNT(*) FROM quiz_attempts').fetchone()[0], 0)
                self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])
