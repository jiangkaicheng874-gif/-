"""Authenticated speech synthesis for verified replies and a fixed preview."""
import asyncio
from collections import OrderedDict, deque
from concurrent.futures import Future
from hashlib import sha256
import re
from threading import Lock
from time import monotonic

from aiohttp import ClientConnectionError, ClientResponseError
from edge_tts.exceptions import NoAudioReceived, WebSocketError
from flask import Blueprint, Response, current_app, g

from app import ApiError, authenticated, json_body, own_session, response
from db import get_db

PREVIEW = '哎，我好像有点明白了。你能再给我讲讲这一步为什么成立吗？'
DEFAULT_VOICE = 'zh-CN-XiaoxiaoNeural'
MAX_AUDIO = 2 * 1024 * 1024
CHINESE_NAMES = {
    'zh-CN-XiaoxiaoNeural': '晓晓', 'zh-CN-XiaoyiNeural': '晓伊',
    'zh-CN-YunxiNeural': '云希', 'zh-CN-YunyangNeural': '云扬',
}


def narration(text):
    text = re.sub(r'(?ms)^ {0,3}(?P<fence>`{3,}|~{3,})[^\n]*\n.*?^ {0,3}(?P=fence)[~`]*[ \t]*$', '。这里有代码，请在屏幕上查看。', text)
    text = re.sub(r'(?m)^ {0,3}[`~]{3,}[^\n]*\n[\s\S]*$', '。这里有代码，请在屏幕上查看。', text)
    text = re.sub(r'!?\[([^\]]+)\]\([^)]*\)', r'\1', text)
    text = re.sub(r'(?m)^\s*(?:#+|>+|[-*]\s|\|?\s*[-:]{2,}[ |:\-]*)\s*', '', text)
    text = re.sub(r'\\frac\{([^{}]+)\}\{([^{}]+)\}', r'\2 分之 \1', text)
    text = re.sub(r'\\sqrt\{([^{}]+)\}', r'根号 \1', text)
    text = text.replace('\\%', '百分号')
    for token, spoken in {
        r'\sum': '求和', r'\int': '积分', r'\leq': '小于等于', r'\geq': '大于等于',
        r'\le': '小于等于', r'\ge': '大于等于', r'\neq': '不等于', r'\ne': '不等于',
        r'\times': '乘以', r'\cdot': '乘以', r'\left': '', r'\right': '',
        '×': '乘以', '=': '等于', '≠': '不等于', '≤': '小于等于', '≥': '大于等于',
        '→': '得到', '²': '平方', '³': '立方', '^': '的幂次', '_': '下标',
    }.items():
        text = text.replace(token, f' {spoken} ')
    text = re.sub(r'\\(?:operatorname|mathrm|text|begin|end)\{([^{}]+)\}', r'\1', text)
    text = re.sub(r'\\[()\[\]]|\$\$|(?<!\$)\$(?=[A-Za-z\\])|(?<=[\w}])\$(?!\d)|[{`*}]', '', text)
    text = re.sub(r'[\t \r]+', ' ', text).strip()
    if len(text) > 1200:
        text = text[:1180].rstrip() + '。其余内容请查看原文。'
    return text


class EdgeProvider:
    async def voices(self):
        from edge_tts import list_voices
        return await list_voices()

    async def synthesize(self, text, voice, rate, pitch):
        from edge_tts import Communicate
        audio = bytearray()
        stream = Communicate(text, voice, rate=f'{rate:+d}%', pitch=f'{pitch:+d}Hz',
                             connect_timeout=5, receive_timeout=12)
        async for part in stream.stream():
            if part['type'] == 'audio':
                audio.extend(part['data'])
                if len(audio) > MAX_AUDIO:
                    raise ValueError('Audio limit exceeded')
        if not audio:
            raise ValueError('Empty audio')
        return bytes(audio)


class SpeechService:
    def __init__(self, provider=None, *, max_bytes=24 * 1024 * 1024):
        self.provider = provider or EdgeProvider()
        self.max_bytes = max_bytes
        self.lock = Lock()
        self.catalog = None
        self.hits = OrderedDict()
        self.cache = OrderedDict()
        self.pending = {}
        self.bytes_used = 0

    def voices(self):
        with self.lock:
            cached = self.catalog
        if cached and cached[0] > monotonic():
            return cached[1]
        try:
            entries = asyncio.run(asyncio.wait_for(self.provider.voices(), 8))
            listed = [
                {'id': row['ShortName'], 'name': CHINESE_NAMES.get(row['ShortName'], row['ShortName']),
                 'locale': row['Locale'], 'gender': row['Gender']}
                for row in entries if re.fullmatch(r'[\w-]{4,90}', row['ShortName'])
            ]
            if not listed:
                raise ValueError('Empty voice catalog')
        except Exception as exc:
            if cached:
                return cached[1]
            current_app.logger.warning('speech stage=catalog cause=%s', type(exc).__name__)
            raise ApiError(503, 'speech_catalog_unavailable', '暂时无法获取微软音色，请稍后重试。') from None
        listed.sort(key=lambda item: (item['id'] not in CHINESE_NAMES, item['locale'], item['name']))
        with self.lock:
            self.catalog = (monotonic() + 3600, listed)
        return listed

    def rate_limit(self, user):
        with self.lock:
            now = monotonic()
            history = self.hits.setdefault(user, deque())
            self.hits.move_to_end(user)
            while history and history[0] <= now - 60:
                history.popleft()
            if len(history) >= 16:
                raise ApiError(429, 'speech_rate_limit', '语音请求过于频繁，请稍后再试。')
            history.append(now)
            if len(self.hits) > 512:
                self.hits.popitem(last=False)

    def render(self, user, text, voice, rate, pitch):
        self.rate_limit(user)
        key = (user, sha256(text.encode()).digest(), voice, rate, pitch)
        with self.lock:
            cached = self.cache.get(key)
            if cached and cached[0] > monotonic():
                self.cache.move_to_end(key)
                return cached[1], True
            if cached:
                self.bytes_used -= len(self.cache.pop(key)[1])
            job = self.pending.get(key)
            owner = job is None
            if owner:
                if len(self.pending) >= 3:
                    raise ApiError(503, 'speech_busy', '语音服务繁忙，请稍后再试。')
                job = self.pending[key] = Future()
        if not owner:
            try:
                return job.result(timeout=26), True
            except TimeoutError:
                raise ApiError(503, 'speech_busy', '同一段语音仍在合成，请稍后重试。') from None
        try:
            # Common built-in voices can be synthesized even when the separate
            # voice-list endpoint is unavailable. Other IDs still use the catalog.
            if voice not in CHINESE_NAMES and not any(row['id'] == voice for row in self.voices()):
                raise ApiError(400, 'unknown_voice', '该音色当前不可用。')
            audio = asyncio.run(self._synthesize(text, voice, rate, pitch))
            with self.lock:
                if len(audio) <= self.max_bytes:
                    self.cache[key] = (monotonic() + 3600, audio)
                    self.bytes_used += len(audio)
                while self.bytes_used > self.max_bytes or len(self.cache) > 128:
                    self.bytes_used -= len(self.cache.popitem(last=False)[1][1])
            job.set_result(audio)
            return audio, False
        except Exception as exc:
            if isinstance(exc, ApiError):
                problem = exc
            else:
                code = 'speech_upstream_timeout' if isinstance(exc, TimeoutError) else 'speech_upstream_failed'
                current_app.logger.warning(
                    'speech stage=upstream voice=%s cause=%s status=%s chars=%d',
                    voice, type(exc).__name__, getattr(exc, 'status', '-'), len(text),
                )
                problem = ApiError(502, code, '微软语音合成未完成，可以重试或试听另一种音色。')
            job.set_exception(problem)
            raise problem from None
        finally:
            with self.lock:
                self.pending.pop(key, None)


    async def _synthesize(self, text, voice, rate, pitch):
        started = monotonic()
        try:
            return await asyncio.wait_for(self.provider.synthesize(text, voice, rate, pitch), 13)
        except (NoAudioReceived, WebSocketError, ClientConnectionError, ClientResponseError, TimeoutError) as exc:
            status = getattr(exc, 'status', None)
            remaining = 17 - (monotonic() - started)
            if (status and status not in (403, 408, 429) and status < 500) or remaining < 4:
                raise
            current_app.logger.warning(
                'speech stage=retry voice=%s cause=%s status=%s',
                voice, type(exc).__name__, status,
            )
            await asyncio.sleep(0.2)
            return await asyncio.wait_for(
                self.provider.synthesize(text, voice, rate, pitch), remaining - 0.2,
            )


speech_api = Blueprint('speech', __name__, url_prefix='/api/v1')


def service():
    return current_app.extensions['teaching_speech']


@speech_api.get('/speech/voices')
@authenticated('student')
def available_voices():
    service().rate_limit(g.user['id'])
    return response(service().voices())


def synthesize(text):
    body = json_body(allow_empty=True)
    if set(body) - {'voice', 'rate', 'pitch'}:
        raise ApiError(400, 'invalid_speech_parameters', '只能设置音色、语速和音调。')
    voice, rate, pitch = body.get('voice', DEFAULT_VOICE), body.get('rate', 0), body.get('pitch', 0)
    if (not isinstance(voice, str) or not re.fullmatch(r'[\w-]{4,90}', voice)
            or type(rate) is not int or not -35 <= rate <= 35
            or type(pitch) is not int or not -40 <= pitch <= 40):
        raise ApiError(400, 'invalid_speech_parameters', '音色、语速或音调无效。')
    started = monotonic()
    try:
        audio, hit = service().render(g.user['id'], text, voice, rate, pitch)
    except ApiError as exc:
        current_app.logger.warning(
            'speech stage=failed voice=%s cause=%s elapsed_ms=%d',
            voice, exc.code, (monotonic() - started) * 1000,
        )
        raise
    elapsed = round((monotonic() - started) * 1000)
    cache = 'hit' if hit else 'miss'
    current_app.logger.info('speech stage=ready voice=%s cache=%s elapsed_ms=%d bytes=%d',
                            voice, cache, elapsed, len(audio))
    return Response(audio, mimetype='audio/mpeg',
                    headers={'X-Speech-Cache': cache, 'X-Speech-Time-Ms': str(elapsed)})


@speech_api.post('/speech/preview')
@authenticated('student')
def preview():
    return synthesize(PREVIEW)


@speech_api.post('/sessions/<id:session_id>/messages/<id:message_id>/speech')
@authenticated('student')
def reply_audio(session_id, message_id):
    own_session(session_id)
    row = get_db().execute(
        """SELECT m.text FROM messages m JOIN verified_speech_messages v ON v.message_id=m.id
           WHERE m.id=? AND m.session_id=? AND m.role='student' AND m.source='model'""",
        (message_id, session_id),
    ).fetchone()
    if row is None:
        raise ApiError(404, 'speech_reply_not_available', '这条消息没有可朗读的核验记录。')
    return synthesize(narration(row['text']) or '请在屏幕上查看这条回复。')
