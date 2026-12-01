import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import URLError

from app import create_app, mock_reply


class BackendTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.config = {'TESTING': True, 'DATABASE': Path(temp.name) / 'test.sqlite3', 'AI_MODE': 'mock',
                       'CORS_ORIGINS': {'http://localhost:3000'}}
        self.app = create_app(self.config)
        runner = self.app.test_cli_runner()
        for _ in range(2):
            result = runner.invoke(args=['seed-demo'])
            self.assertEqual(result.exit_code, 0, result.output)
        self.client = self.app.test_client()

    def call(self, method, path, status=200, token=None, payload=None):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        result = self.client.open('/api/v1' + path, method=method, json=payload, headers=headers)
        self.assertEqual(result.status_code, status, result.get_data(as_text=True))
        if status == 204:
            return None
        content = result.get_json()
        return content['data'] if status < 400 else content['error']

    def login(self, username):
        return self.call('POST', '/auth/login', payload={'username': username, 'password': 'Demo123456'})['access_token']

    def test_login_role_logout_and_cors(self):
        self.call('GET', '/courses', 401)
        self.call('POST', '/auth/login', 401, payload={'username': 'demo_student', 'password': 'wrong'})
        token = self.login('demo_student')
        self.assertEqual(self.call('GET', '/auth/me', token=token)['role'], 'student')
        self.call('POST', '/courses', 403, token, {'title': '统计'})
        self.call('POST', '/auth/logout', 204, token)
        self.call('GET', '/auth/me', 401, token)
        for origin, allowed in [('http://localhost:3000', 'http://localhost:3000'), ('https://elsewhere.test', None)]:
            result = self.client.options('/api/v1/assignments', headers={'Origin': origin})
            self.assertEqual(result.headers.get('Access-Control-Allow-Origin'), allowed)

    def test_teacher_crud_and_class_permissions(self):
        teacher = self.login('demo_teacher')
        student = self.login('demo_student')
        outside = self.login('demo_other')
        course = self.call('POST', '/courses', 201, teacher, {'title': '线性代数'})
        self.call('POST', '/courses', 409, teacher, {'title': '线性代数'})
        course_classes = f'/courses/{course["id"]}/classes'
        group = self.call('POST', course_classes, 201, teacher, {'name': '一班'})
        enrollment_path = f'/classes/{group["id"]}/students'
        self.call('POST', enrollment_path, 404, teacher, {'username': 'demo_teacher'})
        self.call('POST', enrollment_path, 201, teacher, {'username': 'demo_student'})
        self.call('POST', enrollment_path, 200, teacher, {'username': 'demo_student'})
        self.assertEqual(len(self.call('GET', enrollment_path, token=teacher)), 1)
        self.assertEqual(self.call('GET', course_classes, token=student), [group])
        self.call('GET', course_classes, 404, outside)
        published = self.call('POST', '/assignments', 201, teacher,
                              {'class_id': group['id'], 'title': '向量', 'question': '什么是线性相关？',
                               'due_at': '2026-12-07T22:00:00+08:00'})
        self.assertEqual(published['due_at'], '2026-12-07T14:00:00Z')
        self.assertEqual(self.call('GET', f'/assignments?class_id={group["id"]}', token=student), [published])
        self.call('GET', f'/assignments/{published["id"]}', 404, outside)
        self.call('GET', '/assignments/9999999999999999999', 404, student)

        result = self.app.test_cli_runner().invoke(args=[
            'create-user', 'teacher2', '--name', '其他教师', '--role', 'teacher', '--password', 'demo-password',
        ])
        self.assertEqual(result.exit_code, 0, result.output)
        other_teacher = self.call('POST', '/auth/login', payload={
            'username': 'teacher2', 'password': 'demo-password',
        })['access_token']
        self.assertEqual(self.call('GET', '/courses', token=other_teacher), [])
        self.call('GET', f'/assignments/{published["id"]}/progress', 404, other_teacher)
        self.call('POST', '/assignments', 404, other_teacher,
                  {'class_id': group['id'], 'title': '向量', 'question': '什么是线性相关？'})

    def test_session_plan_history_and_restart(self):
        teacher = self.login('demo_teacher')
        student = self.login('demo_student')
        peer = self.login('demo_classmate')
        assignment, = self.call('GET', '/assignments', token=student)
        assignment_path = f'/assignments/{assignment["id"]}'
        plan = assignment_path + '/lesson-plan'
        self.assertIsNone(self.call('GET', plan, token=student))
        self.call('PUT', plan, token=student, payload={'content': '初稿'})
        expected = self.call('PUT', plan, token=student, payload={'content': '  定义\n  对称反例\n'})
        self.assertIsNone(self.call('GET', plan, token=peer))
        self.assertEqual(self.call('GET', assignment_path + '/progress', token=teacher)[0]['status'], 'plan_saved')
        session = self.call('POST', assignment_path + '/sessions', 201, student, {'basis': 'normal'})
        self.assertEqual(self.call('POST', assignment_path + '/sessions', 200, student, {}), session)
        path = f'/sessions/{session["id"]}'
        self.call('GET', path + '/messages', 404, peer)
        self.call('GET', path + '/messages', 403, teacher)
        self.assertEqual(self.call('GET', assignment_path + '/progress', token=teacher)[0]['status'], 'in_progress')
        msg = {'request_id': 'turn-1', 'text': '协方差为零只说明这两个变量之间缺少线性相关。'}
        turn = self.call('POST', path + '/messages', 201, student, msg)
        self.assertEqual([m['role'] for m in turn], ['user', 'student'])
        self.assertEqual(self.call('POST', path + '/messages', 200, student, msg), turn)
        error = self.call('POST', path + '/messages', 409, student, {**msg, 'text': '另一条讲解'})
        self.assertEqual(error['code'], 'request_id_conflict')
        hint = self.call('POST', path + '/hints', 201, student, {'request_id': 'hint-1'})
        next_hint = self.call('POST', path + '/hints', 201, student, {'request_id': 'hint-2'})
        self.assertEqual(hint['role'], 'teacher')
        self.assertIn('关键提示', next_hint['text'])
        self.assertEqual(self.call('POST', path + '/hints', 200, student, {'request_id': 'hint-2'}), next_hint)
        completed = self.call('POST', path + '/finish', token=student)
        self.assertEqual(completed['status'], 'completed')
        self.assertEqual(self.call('POST', path + '/finish', token=student), completed)
        self.call('POST', path + '/messages', 409, student, {**msg, 'request_id': 'turn-2'})
        self.assertEqual(self.call('POST', path + '/messages', 200, student, msg), turn)
        self.app = create_app(self.config)
        self.client = self.app.test_client()
        self.assertEqual(self.call('GET', plan, token=student), expected)
        history = self.call('GET', path + '/messages', token=student)
        self.assertEqual(history[1:], turn + [hint, next_hint])
        self.assertEqual(self.call('GET', assignment_path + '/progress', token=teacher)[0]['status'], 'completed')

    def test_model_success_and_failure(self):
        self.app = create_app({**self.config, 'AI_MODE': 'model', 'AI_CHAT_URL': 'https://provider.test/v1/chat/completions',
                               'AI_API_KEY': 'test-key', 'AI_MODEL': 'test-model'})
        self.client = self.app.test_client()
        student = self.login('demo_student')
        assignment = self.call('GET', '/assignments', token=student)[0]['id']
        session = self.call('POST', f'/assignments/{assignment}/sessions', 201, student, {})
        path = f'/sessions/{session["id"]}/messages'
        msg = {'request_id': 'model-1', 'text': '协方差为零时，乘积的期望等于期望的乘积。'}
        with patch('tutor.build_opener') as opener:
            opener.return_value.open.side_effect = URLError('test timeout')
            error = self.call('POST', path, 502, student, msg)
            self.assertEqual(error['code'], 'tutor_unavailable')
            self.assertEqual(len(self.call('GET', path, token=student)), 1)
            opener.return_value.open.side_effect = None
            opener.return_value.open.return_value = io.BytesIO(json.dumps({
                'choices': [{'message': {'content': '那独立需要什么条件？'}}],
            }).encode())
            turn = self.call('POST', path, 201, student, msg)
            self.assertEqual(turn[1]['source'], 'model')
            self.assertEqual(turn[1]['text'], '那独立需要什么条件？')
            req = opener.return_value.open.call_args.args[0]
            payload = json.loads(req.data)
            self.assertEqual(payload['model'], 'test-model')
            self.assertEqual(payload['messages'][-1], {'role': 'user', 'content': msg['text']})
            self.assertEqual(opener.return_value.open.call_count, 2)

    def test_turn_detects_changes_during_reply_generation(self):
        student = self.login('demo_student')
        assignment = self.call('GET', '/assignments', token=student)[0]['id']
        session = self.call('POST', f'/assignments/{assignment}/sessions', 201, student, {})
        path = f'/sessions/{session["id"]}'
        message = {'request_id': 'round-1', 'text': '协方差为零只意味着没有线性相关。'}

        def reply_after_hint(assignment, history, explanation):
            self.call('POST', path + '/hints', 201, student, {'request_id': 'hint-during-reply'})
            return mock_reply(assignment, history, explanation)

        with patch('app.mock_reply', side_effect=reply_after_hint):
            error = self.call('POST', path + '/messages', 409, student, message)
        self.assertEqual(error['code'], 'session_changed')
        before_retry = self.call('GET', path + '/messages', token=student)
        self.assertEqual([row['role'] for row in before_retry], ['student', 'teacher'])
        self.call('POST', path + '/messages', 201, student, message)
