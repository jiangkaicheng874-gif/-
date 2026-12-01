"""Run the teaching demo against a running, seeded development server."""
import argparse
import json
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from uuid import uuid4


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base-url', default='http://127.0.0.1:8000/api/v1')
    parser.add_argument('--week2', action='store_true', help='Continue through both learning modes, quizzes and reports.')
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
    user_ids = {}
    for username, role in [('demo_teacher', 'teacher'), ('demo_student', 'student'), ('demo_other', 'student')]:
        result = call('POST', '/auth/login', f'{username} 登录', payload={'username': username, 'password': 'Demo123456'})
        if result['user']['role'] != role:
            raise RuntimeError('登录身份不匹配')
        tokens[username] = result['access_token']
        user_ids[username] = result['user']['id']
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
    if args.week2:
        members = call('GET', f'/classes/{group["id"]}/students', '教师读取班级名单', token=teacher)
        ids = {row['username']: row['id'] for row in members}
        call('PUT', task + '/experiment', '分配常规组和讲题组', token=teacher, expected=201, payload={
            'groups': {'regular': [ids['demo_classmate']],
                       'teaching': [row['id'] for row in members if row['username'] != 'demo_classmate']},
        })
        call('PUT', task + '/quiz/questions', '发布两组共用的独立测验', token=teacher, payload={'questions': [
            {'prompt': '协方差为零一般能推出独立吗？', 'options': ['能', '不能'], 'correct_option': 1},
            {'prompt': '哪个是可能的反例？', 'options': ['对称 X 与 X²', '两个独立变量'], 'correct_option': 0},
        ]})
        call('POST', task + '/quiz/start', '完成学习前无法开始测验', token=student, expected=409)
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
    student_status = next(row['status'] for row in progress if row['student_id'] == user_ids['demo_student'])
    if len(messages) != 6 or student_status != 'completed':
        raise RuntimeError('历史消息数量或完成状态不符合预期')
    print(f'演示通过：保存 {len(messages)} 条消息，教师端显示小陈已完成。')
    if args.week2:
        call('POST', path + '/evaluation', '生成并保存教学评价', token=student, expected=201)
        peer = call('POST', '/auth/login', '常规组学生登录', payload={
            'username': 'demo_classmate', 'password': 'Demo123456',
        })['access_token']
        call('POST', task + '/regular-work/start', '开始常规作业', token=peer, expected=201)
        call('PUT', task + '/regular-work', '提交常规作业', token=peer, payload={'content': '对称 X 与 X²。'})
        for learner, choice in ((student, 1), (peer, 0)):
            quiz = call('POST', task + '/quiz/start', '进入独立测验', token=learner, expected=201)
            if any('correct_option' in question for question in quiz['questions']):
                raise RuntimeError('试题返回了答案')
            score = call('POST', task + '/quiz/submit', '提交独立测验并评分', token=learner, payload={
                'answers': [{'question_id': 1, 'selected_option': choice}, {'question_id': 2, 'selected_option': 0}],
            })['attempt']
            print(f'  {score["mode"]} 组正确率：{score["accuracy_percent"]:.0f}%')
        report = call('GET', task + '/report', '学生读取个人报告', token=student)
        summary = call('GET', f'/classes/{group["id"]}/reports', '教师读取班级汇总', token=teacher)
        experiment = call('GET', task + '/experiment', '教师比较两组测验结果', token=teacher)
        comparison = experiment['teaching_minus_regular_percentage_points']
        assignment_summary = next(row['summary'] for row in summary['assignments'] if row['assignment_id'] == assignment['id'])
        if report['teaching_turns'] != 2 or report['hint_count'] != 1 or report['evaluation'] is None:
            raise RuntimeError('个人报告内容不符合预期')
        if comparison != 50 or assignment_summary['average_accuracy_percent'] != 75:
            raise RuntimeError('班级汇总或分组统计不符合预期')
        print('第二周演示通过：班级测验平均正确率 75%，该组演示数据的正确率差为 50 个百分点。')


if __name__ == '__main__':
    main()
