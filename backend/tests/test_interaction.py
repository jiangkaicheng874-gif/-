import unittest
from unittest.mock import patch

import test_week2
from edge_tts.exceptions import NoAudioReceived
from speech import PREVIEW, narration


class Provider:
    def __init__(self):
        self.calls = []
        self.fail = False

    async def voices(self):
        return [{'ShortName': 'zh-CN-XiaoxiaoNeural', 'Locale': 'zh-CN', 'Gender': 'Female'}]

    async def synthesize(self, text, voice, rate, pitch):
        self.calls.append((text, voice, rate, pitch))
        if self.fail:
            raise OSError('offline')
        return b'ID3-test-audio'


class InteractionTest(unittest.TestCase):
    def setUp(self):
        self.f = test_week2.WeekTwoTest('test_agent_adapter_retry_and_evaluation_storage')
        self.addCleanup(self.f.doCleanups)
        self.f.setUp()
        self.provider = Provider()
        self.f.restart(AI_MODE='agent', AI_AGENT_URL='https://agent.example.test/teaching',
                       AI_AGENT_API_KEY='test-only', AI_AGENT_STATEFUL=True, SPEECH_PROVIDER=self.provider)

    def fake_agent(self, _url, _key, payload, **_kwargs):
        previous = payload['snapshot']
        return {'text': '按规则算出 $x^2=4$。', 'verified_for_speech': True, 'snapshot': {
            'version': 1, 'topic': payload['assignment']['question'],
            'state': {'turn': previous['state']['turn'] + 1 if previous else 1},
        }}

    def audio(self, path, token, body=None):
        return self.f.client.post('/api/v1' + path, json=body or {},
                                  headers={'Authorization': f'Bearer {token}'})

    def test_verified_audio_cache_privacy_and_failure(self):
        f = self.f
        session = f.session(f.student)
        first = f.call('GET', session + '/messages', f.student)[0]
        self.assertEqual(self.audio(session + f"/messages/{first['id']}/speech", f.student).status_code, 404)
        with patch('tutor.request_json', side_effect=self.fake_agent):
            pair = f.call('POST', session + '/messages', f.student, {'request_id': 'sample', 'text': '试算。'}, expected=201)
        path = session + f"/messages/{pair[-1]['id']}/speech"
        self.assertEqual(self.audio(path, f.peer).status_code, 404)
        self.assertEqual(self.audio('/speech/preview', f.student, {'text': '任意请求'}).status_code, 400)
        self.assertEqual(self.audio('/speech/preview', f.student, {'pitch': 50}).status_code, 400)
        self.assertEqual(self.audio('/speech/preview', f.student).status_code, 200)
        self.assertEqual(self.provider.calls[0][0], PREVIEW)
        one = self.audio(path, f.student, {'rate': 15, 'pitch': -20})
        two = self.audio(path, f.student, {'rate': 15, 'pitch': -20})
        self.assertEqual((one.status_code, two.status_code), (200, 200))
        self.assertEqual(two.headers['X-Speech-Cache'], 'hit')
        self.assertEqual(self.provider.calls[-1][2:], (15, -20))
        self.provider.fail = True
        self.assertEqual(self.audio(path, f.student, {'rate': 5}).status_code, 502)
        with patch('tutor.request_json', side_effect=self.fake_agent):
            f.call('POST', session + '/messages', f.student, {'request_id': 'after', 'text': '继续。'}, expected=201)
        self.assertEqual(len(f.call('GET', session + '/messages', f.student)), 5)

    def test_transient_speech_failure_recovers_with_same_voice_without_catalog(self):
        provider = self.f.app.extensions['teaching_speech'].provider
        calls = []

        async def interrupted(text, voice, rate, pitch):
            calls.append((voice, rate, pitch))
            if len(calls) == 1:
                raise NoAudioReceived('first stream empty')
            return b'ID3-test-audio'

        async def no_catalog():
            raise AssertionError('Cached built-in voice should not need a catalog')

        provider.voices = no_catalog
        provider.synthesize = interrupted
        options = {'voice': 'zh-CN-YunxiNeural', 'rate': 0, 'pitch': 0}
        first = self.audio('/speech/preview', self.f.student, options)
        repeated = self.audio('/speech/preview', self.f.student, options)
        self.assertEqual((first.status_code, repeated.status_code), (200, 200))
        self.assertEqual(first.headers['X-Speech-Cache'], 'miss')
        self.assertEqual(repeated.headers['X-Speech-Cache'], 'hit')
        self.assertIn('X-Speech-Time-Ms', first.headers)
        self.assertEqual(calls, [('zh-CN-YunxiNeural', 0, 0)] * 2)

    def test_quote_retry_and_reference(self):
        f = self.f
        session = f.session(f.student)
        other = f.session(f.peer)
        quote = f.call('GET', session + '/messages', f.student)[0]
        non_owned = f.call('GET', other + '/messages', f.peer)[0]
        body = {'request_id': 'quote-one', 'text': '请总结一下目前的讲解。', 'quote_message_id': quote['id']}
        with patch('tutor.request_json', side_effect=self.fake_agent) as fake:
            first = f.call('POST', session + '/messages', f.student, body, expected=201)
            repeated = f.call('POST', session + '/messages', f.student, body)
            self.assertEqual(first, repeated)
            self.assertEqual(fake.call_count, 1)
            self.assertEqual(fake.call_args.args[2]['text'], body['text'])
            self.assertEqual(fake.call_args.args[2]['quoted_context'], quote['text'])
            f.call('POST', session + '/messages', f.student, {**body, 'quote_message_id': None}, expected=409)
            f.call('POST', session + '/messages', f.student,
                   {**body, 'request_id': 'quote-two', 'quote_message_id': non_owned['id']}, expected=404)
        self.assertEqual(f.call('GET', session + '/messages', f.student)[1]['quote_message_id'], quote['id'])
        f.call('GET', session + '/reference', f.peer, expected=404)
        session = f.call('POST', '/practice/sessions', f.student, {
            'topic': '缓存命中率', 'requirements': '举例说明', 'lesson_plan': '先给地址序列再算命中率。',
            'request_id': 'private-outline'}, expected=201)
        ref = f.call('GET', f"/sessions/{session['id']}/reference", f.student)
        self.assertEqual(ref['lesson_plan'], '先给地址序列再算命中率。')

    def test_formula_narration_skips_code(self):
        read = narration('结果 $\\frac{1}{2}$。\n```python\nprint(123)\n```\n $x^2=4$')
        self.assertIn('2 分之 1', read)
        self.assertIn('请在屏幕上查看', read)
        self.assertNotIn('print(123)', read)
