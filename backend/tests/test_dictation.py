from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
import struct
import unittest
import wave

import test_week2
from dictation import MacDictation


class DictationProvider:
    available = True

    def __init__(self):
        self.clips = []

    def transcribe(self, wav):
        self.clips.append(wav)
        return '協方差為零不能推出獨立。front == rear，E[X²] = 0.5。'


def make_wav(sample):
    buffer = BytesIO()
    with wave.open(buffer, 'wb') as file:
        file.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
        file.writeframes(struct.pack('<h', sample) * 48000)
    return buffer.getvalue()


class DictationTest(unittest.TestCase):
    def setUp(self):
        self.fixture = test_week2.WeekTwoTest()
        self.addCleanup(self.fixture.doCleanups)
        self.fixture.setUp()
        self.provider = DictationProvider()
        self.fixture.restart(DICTATION_PROVIDER=self.provider)
        self.session = self.fixture.session(self.fixture.student)
        self.route = '/api/v1' + self.session + '/dictation'

    def upload(self, clip, token=None, content_type='audio/wav'):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        return self.fixture.client.post(self.route, data=clip, content_type=content_type,
                                        headers=headers)

    def test_only_session_owner_can_transcribe_and_transcript_is_a_draft(self):
        f = self.fixture
        wav = make_wav(1000)
        before = f.call('GET', self.session + '/messages', f.student)
        self.assertTrue(f.call('GET', self.session + '/dictation', f.student)['available'])
        self.assertEqual(self.upload(wav).status_code, 401)
        self.assertEqual(self.upload(wav, f.peer).status_code, 404)
        result = self.upload(wav, f.student)
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.get_json()['data']['text'], '协方差为零不能推出独立。front == rear，E[X²] = 0.5。')
        self.assertEqual(self.provider.clips, [wav])
        self.assertEqual(f.call('GET', self.session + '/messages', f.student), before)

    def test_invalid_silent_oversized_and_unavailable_audio(self):
        student = self.fixture.student
        self.assertEqual(self.upload(b'bad', student).status_code, 400)
        self.assertEqual(self.upload(make_wav(0), student).status_code, 422)
        self.assertEqual(self.upload(make_wav(1000), student, 'application/json').status_code, 415)
        self.assertEqual(self.upload(b'x' * 2_000_000, student).status_code, 413)
        self.provider.available = False
        self.assertEqual(self.upload(make_wav(1000), student).status_code, 503)
        self.assertEqual(self.provider.clips, [])


class DictationModelTest(unittest.TestCase):
    def test_prefers_multilingual_small_and_accepts_existing_tiny_installation(self):
        with TemporaryDirectory() as root:
            service = MacDictation(root)
            self.assertIsNone(service.model)
            tiny = Path(root, 'ggml-tiny.bin')
            tiny.touch()
            self.assertEqual(service.model, tiny)
            small = Path(root, 'ggml-small-q5_1.bin')
            small.touch()
            self.assertEqual(service.model, small)
