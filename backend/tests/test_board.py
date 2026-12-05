import base64
from copy import deepcopy
from io import BytesIO
import unittest
from unittest.mock import patch

from PIL import Image, ImageDraw

import test_week2
from board_storage import asset_directory
from tutor import TutorUnavailable


def png():
    stream = BytesIO()
    image = Image.new('RGB', (320, 140), 'white')
    ImageDraw.Draw(image).line([(32, 50), (70, 39), (58, 83)], fill='black', width=4)
    image.save(stream, format='PNG')
    return stream.getvalue()


class Vision:
    def transcribe(self, raw):
        return ([{'kind': 'latex', 'content': 'x=7'}], {'total_tokens': 31})


class BoardTest(unittest.TestCase):
    def setUp(self):
        self.f = test_week2.WeekTwoTest()
        self.addCleanup(self.f.doCleanups)
        self.f.setUp()
        self.f.restart(AI_MODE='agent', AI_AGENT_URL='https://agent.example.test/teaching',
                       AI_AGENT_API_KEY='test-only', BOARD_VISION_PROVIDER=Vision())
        self.session = self.f.session(self.f.student)
        self.raw = png()
        self.image = base64.b64encode(self.raw).decode()
        self.body = {
            'request_id': 'board-turn',
            'text': '为什么？',
            'board': {
                'confirmed': True, 'mode': 'reference', 'png': self.image,
                'ink': {
                    'version': 1, 'width': 1000, 'height': 680,
                    'strokes': [{'color': 0xff151b23, 'width': 5, 'points': [[32, 50, None], [70, 40, None]]}],
                },
                'blocks': [{'kind': 'latex', 'content': 'x=7'}],
                'voice_text': '为什么？',
            },
        }

    def test_recognition_is_authenticated_validated_and_does_not_write_messages(self):
        headers = {'Authorization': 'Bearer ' + self.f.student}
        url = '/api/v1' + self.session + '/board/recognize'
        before = self.f.call('GET', self.session + '/messages', self.f.student)
        self.assertEqual(self.f.client.post(url, data=self.raw, content_type='image/png').status_code, 401)
        invalid = self.f.client.post(url, data=b'bad', content_type='image/png', headers=headers)
        self.assertEqual(invalid.status_code, 400)
        result = self.f.client.post(url, data=self.raw, content_type='image/png', headers=headers)
        self.assertEqual(result.get_json()['data']['blocks'][0]['content'], 'x=7')
        self.assertEqual(self.f.call('GET', self.session + '/messages', self.f.student), before)

    @patch('app.agent_reply', return_value='我看到了题设。')
    def test_idempotency_owners_assets_and_reference_text_is_not_a_lecture(self, agent):
        path = self.session + '/messages'
        first = self.f.call('POST', path, self.f.student, self.body, expected=201)
        self.assertEqual(agent.call_args.args[-1], '为什么？')
        self.assertIn('x=7', agent.call_args.kwargs['quoted_context'])
        self.assertEqual(first[0]['has_board'], 1)
        self.assertEqual(self.f.call('POST', path, self.f.student, self.body), first)
        self.assertEqual(agent.call_count, 1)
        change = deepcopy(self.body)
        change['board']['mode'] = 'teaching'
        self.f.call('POST', path, self.f.student, change, expected=409)
        board = f'{path}/{first[0]["id"]}/board'
        self.f.call('GET', board, self.f.peer, expected=404)
        data = self.f.call('GET', board, self.f.student)
        self.assertEqual(data['ink'], self.body['board']['ink'])
        self.assertEqual(data['png'], self.image)
        self.assertEqual(data['voice_text'], '为什么？')
        self.assertNotIn('ink', self.f.call('GET', board+'?preview=1', self.f.student))
        self.f.restart()
        self.assertEqual(self.f.call('GET', board, self.f.student), data)

    @patch('app.agent_reply', side_effect=TutorUnavailable)
    def test_unconfirmed_or_failed_turn_has_no_attachment_or_partial_chat(self, agent):
        path = self.session+'/messages'
        before = self.f.call('GET', path, self.f.student)
        change = deepcopy(self.body)
        change['board']['confirmed'] = False
        self.f.call('POST', path, self.f.student, change, expected=400)
        self.assertEqual(agent.call_count, 0)
        self.f.call('POST', path, self.f.student, self.body, expected=502)
        self.assertEqual(self.f.call('GET', path, self.f.student), before)
        with self.f.app.app_context():
            self.assertFalse(asset_directory().exists())
