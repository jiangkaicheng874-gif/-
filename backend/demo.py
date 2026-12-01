"""Run the week-one demo against a running, seeded development server."""
import argparse
import json
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from uuid import uuid4


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base-url', default='http://127.0.0.1:8000/api/v1')
    args = parser.parse_args()

    def call(method, path, label, *, token=None, payload=None, expected=200):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        body = None
        if payload is not None:
            headers['Content-Type'] = 'application/json'
            body = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        request = Request(args.base_url.rstrip('/') + path, data=body, headers=headers, method=method)
        try:
            result = urlopen(request, timeout=15)
        except HTTPError as error:
            result = error
        with result:
            content = json.load(result)
            if result.status != expected:
                raise RuntimeError(f'{method} {path}: {result.status}, {content}')
            print(f'{expected} {method} {path}  {label}', flush=True)
            return content['data'] if expected < 400 else content['error']

    health = call('GET', '/health', '服务及数据库可用')
    print(f'讲题模式：{health["ai_mode"]}')
    tokens = {}
    for username, role in [('demo_teacher', 'teacher'), ('demo_student', 'student'), ('demo_other', 'student')]:
        result = call('POST', '/auth/login', f'{username} 登录', payload={'username': username, 'password': 'Demo123456'})
        if result['user']['role'] != role:
            raise RuntimeError('登录身份不匹配')
        tokens[username] = result['access_token']
    teacher, student, other = (tokens[name] for name in ('demo_teacher', 'demo_student', 'demo_other'))
    courses = call('GET', '/courses', '教师查看课程', token=teacher)
    course = next(row for row in courses if row['title'] == '概率论与数理统计')
    classes = call('GET', f'/courses/{course["id"]}/classes', '教师查看班级', token=teacher)
    group = next(row for row in classes if row['name'] == '统计一班')
    assignment = call('POST', '/assignments', '教师发布作业', token=teacher, expected=201, payload={
        'class_id': group['id'], 'title': f'协方差讲题演示 {uuid4().hex[:8]}',
        'question': '为什么协方差为零，不一定代表两个随机变量独立？',
        'requirements': '保存教案，讲解定义并举例。', 'knowledge_point_id': 'cov-indep',
    })
    found = call('GET', f'/assignments?class_id={group["id"]}', '学生查看班级作业', token=student)
    if assignment not in found:
        raise RuntimeError('学生未看到刚发布的作业')
    task = f'/assignments/{assignment["id"]}'
    call('GET', task, '其他班级学生无法读取该作业', token=other, expected=404)
    plan_text = '先解释定义，再举 X 关于零对称、Y = X² 的反例。'
    call('PUT', task + '/lesson-plan', '学生保存教案', token=student, payload={'content': plan_text})
    plan = call('GET', task + '/lesson-plan', '学生读取已保存的教案', token=student)
    if plan['content'] != plan_text:
        raise RuntimeError('读取的教案与保存内容不同')
    session = call('POST', task + '/sessions', '开启讲题会话', token=student, expected=201, payload={'basis': 'normal'})
    path = f'/sessions/{session["id"]}'
    for i, explanation in enumerate([
        '协方差为零意味着乘积的期望等于期望的乘积，只表示线性相关程度为零。',
        '取关于零对称的随机变量 X，令 Y = X²，两者协方差为零，但 Y 完全由 X 决定。',
    ], start=1):
        turn = call('POST', path + '/messages', f'保存第 {i} 轮讲题及回复', token=student, expected=201,
                    payload={'request_id': f'turn-{i}', 'text': explanation})
        print(f'  小知（{turn[1]["source"]}）：{turn[1]["text"]}')
    hint = call('POST', path + '/hints', '保存大老师提示', token=student, expected=201, payload={'request_id': 'hint-1'})
    print(f'  大老师：{hint["text"]}')
    call('POST', path + '/finish', '结束讲题会话', token=student)
    messages = call('GET', path + '/messages', '回查已存储的对话', token=student)
    progress = call('GET', task + '/progress', '教师查询完成进度', token=teacher)
    if len(messages) != 6 or {row['status'] for row in progress} != {'completed', 'not_started'}:
        raise RuntimeError('历史消息数量或完成状态不符合预期')
    print(f'演示通过：保存 {len(messages)} 条消息，教师端显示小陈已完成。')


if __name__ == '__main__':
    main()
