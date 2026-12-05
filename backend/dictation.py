"""Private, session-scoped Mandarin transcription on the Mac."""
from array import array
from collections import deque
from io import BytesIO
from pathlib import Path
from subprocess import DEVNULL, TimeoutExpired, run
from tempfile import TemporaryDirectory
from threading import Lock
from time import monotonic
import os
import sys
import wave

from flask import Blueprint, current_app, g, request
from opencc import OpenCC

from app import ApiError, active_session, authenticated, own_session, response


RATE = 16000
MAX_SECONDS = 60
MAX_WAV = RATE * 2 * MAX_SECONDS + 44
MODEL_FILENAMES = ('ggml-small-q5_1.bin', 'ggml-tiny.bin')


class MacDictation:
    def __init__(self, directory):
        self.directory = Path(directory)
        self.executable = self.directory / 'whisper-cli'
        self.inference = Lock()
        self.rate_lock = Lock()
        self.requests = deque()

    @property
    def model(self):
        for name in MODEL_FILENAMES:
            path = self.directory / name
            if path.is_file():
                return path
        return None

    @property
    def available(self):
        return os.access(self.executable, os.X_OK) and self.model is not None

    def transcribe(self, wav):
        model = self.model
        if model is None or not os.access(self.executable, os.X_OK):
            raise ApiError(503, 'dictation_unavailable', 'Mac 普通话识别未启用。')
        if not self.inference.acquire(blocking=False):
            raise ApiError(429, 'dictation_busy', 'Mac 正在转写另一段录音，请稍后再试。')
        try:
            now = monotonic()
            with self.rate_lock:
                while self.requests and self.requests[0][0] < now - 60:
                    self.requests.popleft()
                if sum(user == g.user['id'] for _, user in self.requests) >= 8:
                    raise ApiError(429, 'dictation_rate_limit', '录音转写次数过多，请稍后再试。')
                self.requests.append((now, g.user['id']))
            with TemporaryDirectory(prefix='budong-dictation-') as temp:
                audio = Path(temp) / 'speech.wav'
                output = Path(temp) / 'result'
                audio.write_bytes(wav)
                result = run([
                    str(self.executable.resolve()),
                    '-m', str(model.resolve()),
                    '-f', str(audio), '-l', 'zh',
                    '-t', '4', '-ng', '-nt', '-otxt', '-of', str(output),
                ], stdout=DEVNULL, stderr=DEVNULL, timeout=25, check=False)
                if result.returncode != 0:
                    current_app.logger.warning('dictation stage=whisper exit=%d', result.returncode)
                    raise ApiError(502, 'dictation_worker_failed', 'Mac 无法转写这段录音。')
                text = output.with_suffix('.txt').read_text(encoding='utf-8').strip()
                if not text:
                    raise ApiError(422, 'dictation_no_words', '录音里没有识别出文字，请靠近麦克风重试。')
                return text[:4000]
        except TimeoutExpired:
            current_app.logger.warning('dictation stage=whisper timeout')
            raise ApiError(504, 'dictation_timeout', 'Mac 转写超时，请用较短的一段录音重试。') from None
        except (OSError, UnicodeError) as exc:
            current_app.logger.warning('dictation stage=worker cause=%s', type(exc).__name__)
            raise ApiError(502, 'dictation_worker_failed', 'Mac 无法转写这段录音。') from None
        finally:
            self.inference.release()


def validate_wav(raw):
    try:
        with wave.open(BytesIO(raw), 'rb') as audio:
            frames = audio.getnframes()
            if (audio.getnchannels() != 1 or audio.getsampwidth() != 2 or
                    audio.getframerate() != RATE or not RATE // 5 <= frames <= RATE * MAX_SECONDS):
                raise ValueError
            data = audio.readframes(frames)
            if len(data) != frames * 2:
                raise ValueError
    except (ValueError, EOFError, wave.Error):
        raise ApiError(400, 'dictation_audio_invalid', '录音格式无效或太短，请说完一句后再完成识别。') from None
    pcm = array('h')
    pcm.frombytes(data)
    if sys.byteorder != 'little':
        pcm.byteswap()
    if max(abs(sample) for sample in pcm) < 120:
        raise ApiError(422, 'dictation_silent', '录音几乎没有声音，请检查麦克风权限和音量。')


simplify_chinese = OpenCC('t2s.json')
dictation_api = Blueprint('dictation', __name__, url_prefix='/api/v1')


@dictation_api.route('/sessions/<id:session_id>/dictation', methods=('GET', 'POST'))
@authenticated('student')
def dictation(session_id):
    active_session(own_session(session_id))
    service = current_app.extensions['teaching_dictation']
    if request.method == 'GET':
        return response({'available': service.available, 'max_seconds': MAX_SECONDS})
    if not service.available:
        raise ApiError(503, 'dictation_unavailable', 'Mac 普通话识别未启用。')
    if request.mimetype not in {'audio/wav', 'audio/x-wav'}:
        raise ApiError(415, 'dictation_audio_required', '请上传普通话 WAV 录音。')
    request.max_content_length = MAX_WAV
    raw = request.get_data(cache=False)
    validate_wav(raw)
    started = monotonic()
    text = simplify_chinese.convert(service.transcribe(raw))
    elapsed = round((monotonic() - started) * 1000)
    return response({'text': text, 'elapsed_ms': elapsed})
