"""Owner-scoped board attachments. Only confirmed transcription goes into chat."""
import base64
import binascii
import hashlib
import json
import math
import re
import secrets
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

from flask import Blueprint, current_app, request

from app import ApiError, authenticated, own_session, response
from board_vision import MAX_PNG, checked_png, normalize_blocks
from db import get_db, utc_now, write_transaction

MAX_INK = 700_000
MAX_MESSAGE = 2_300_000
ASSET_NAME = re.compile(r'([0-9a-f]{32})\.(?:png|json)(?:\.tmp)?')


def encoded(data):
    return json.dumps(data, ensure_ascii=False, separators=(',', ':'), sort_keys=True).encode('utf-8')


@dataclass(frozen=True)
class Board:
    image: bytes
    ink: bytes
    blocks: list
    mode: str
    voice_text: str
    fingerprint: str


def check_ink(ink):
    try:
        if (not isinstance(ink, dict) or ink.get('version') != 1 or ink.get('width') != 1000
                or ink.get('height') != 680):
            raise ValueError
        strokes = ink['strokes']
        if not isinstance(strokes, list) or not 1 <= len(strokes) <= 1000:
            raise ValueError
        count = 0
        for stroke in strokes:
            if not isinstance(stroke, dict) or set(stroke) != {'color', 'width', 'points'}:
                raise ValueError
            color, width, points = stroke['color'], stroke['width'], stroke['points']
            if (type(color) is not int or not 0 <= color <= 0xffffffff
                    or type(width) not in (int, float) or not 1 <= width <= 20
                    or not isinstance(points, list) or not points):
                raise ValueError
            count += len(points)
            if count > 24000:
                raise ValueError
            for point in points:
                if not isinstance(point, list) or len(point) != 3:
                    raise ValueError
                x, y, pressure = point
                if (type(x) not in (int, float) or type(y) not in (int, float)
                        or not 0 <= x <= 1000 or not 0 <= y <= 680
                        or (pressure is not None and
                            (type(pressure) not in (int, float) or not math.isfinite(pressure) or not 0 <= pressure <= 1))):
                    raise ValueError
        if set(ink) != {'version', 'width', 'height', 'strokes'}:
            raise ValueError
        data = encoded(ink)
        if len(data) <= MAX_INK:
            return data
    except (KeyError, ValueError, OverflowError):
        pass
    raise ApiError(400, 'board_invalid_ink', '笔迹不完整、格式无效或超过保存上限。')


def parse_board(value, explanation):
    if value is None:
        return None
    if not isinstance(value, dict) or value.get('confirmed') is not True:
        raise ApiError(400, 'board_confirmation_required', '请先核对并确认板书。')
    photo = value.get('png')
    if not isinstance(photo, str) or len(photo) > (MAX_PNG + 2) // 3 * 4:
        raise ApiError(400, 'board_invalid_png', '没有有效的板书图片。')
    try:
        image = checked_png(base64.b64decode(photo, validate=True))
        blocks = normalize_blocks(value.get('blocks'))
        if not any(block['kind'] != 'uncertain' for block in blocks):
            raise ValueError
    except (ValueError, binascii.Error, UnicodeError):
        raise ApiError(400, 'board_invalid_transcript', '请核对板书图片及转录内容。') from None
    mode = value.get('mode')
    if mode not in ('reference', 'teaching'):
        raise ApiError(400, 'board_invalid_mode', '请选择板书用途。')
    voice = value.get('voice_text', '')
    if not isinstance(voice, str) or (voice and not (explanation == voice or explanation.endswith('\n' + voice))):
        raise ApiError(400, 'board_invalid_voice', '语音转写必须来自本轮确认的讲解。')
    ink = check_ink(value.get('ink'))
    fingerprint = hashlib.sha256(image + b'\x00' + ink + b'\x00' +
                                 encoded([blocks, mode, voice])).hexdigest()
    return Board(image, ink, blocks, mode, voice, fingerprint)


def render_confirmed(blocks):
    parts = []
    for block in blocks:
        kind, text = block['kind'], block['content']
        if kind == 'latex':
            parts.append('$$' + text + '$$')
        elif kind == 'diagram':
            parts.append('图形描述：' + text)
        elif kind == 'text':
            parts.append(text)
        # An uncertain region is displayed to the user and does not become evidence.
    return '\n'.join(parts)


def teaching_text(explanation, blocks):
    return ('学生的文字或语音讲解：\n' + explanation +
            '\n学生已核对并确认用于讲解的板书：\n' + render_confirmed(blocks))


def context_for_turn(explanation, board, quoted):
    if board is None:
        return explanation, quoted
    if board.mode == 'teaching':
        text = teaching_text(explanation, board.blocks)
        if len(text) > 4000:
            raise ApiError(400, 'board_turn_too_long', '讲解和板书合计过长，请分次讲解。')
        return text, quoted
    reference = '用户确认的板书用作题设或提问，仅为参考：\n' + render_confirmed(board.blocks)
    if len(reference) > 1240:
        raise ApiError(400, 'board_reference_too_long', '这段题设板书过长，请分次发送。')
    if quoted:
        reference += '\n既有引用：' + quoted[:max(0, 1300 - len(reference) - 6)]
    return explanation or '请根据我确认的题设或问题讨论这张板书。', reference


def contextual_history(session_id, history):
    if not any(item.get('has_board') for item in history):
        return history
    ids = [item['id'] for item in history[-32:] if item.get('has_board')]
    if not ids:
        return history
    marks = ','.join('?' for _ in ids)
    boards = get_db().execute(
        f'SELECT message_id, transcript FROM teaching_boards WHERE session_id=? AND mode=? AND message_id IN ({marks})',
        (session_id, 'teaching', *ids),
    ).fetchall()
    lookup = {row['message_id']: json.loads(row['transcript']) for row in boards}
    return [{**item, 'text': teaching_text(item['text'], lookup[item['id']])}
            if item['id'] in lookup else item for item in history]


def asset_directory():
    database = Path(current_app.config['DATABASE'])
    return database.with_name(database.name + '.board-files')


@contextmanager
def deferred_assets():
    created = []

    def write(key, image, ink):
        root = asset_directory()
        try:
            root.mkdir(mode=0o700, parents=True, exist_ok=True)
            for extension, body in (('png', image), ('json', ink)):
                dest = root / f'{key}.{extension}'
                temp = dest.with_suffix(dest.suffix + '.tmp')
                with temp.open('xb') as file:
                    created.append(temp)
                    file.write(body)
                temp.replace(dest)
                created[-1] = dest
        except OSError:
            raise ApiError(503, 'board_storage_failed', '板书暂时无法保存，请重试。') from None

    try:
        yield write
    except BaseException:
        for path in created:
            try:
                path.unlink(missing_ok=True)
            except OSError:
                current_app.logger.warning('Could not remove a temporary board asset')
        raise


def insert_board(db, write, session, message_id, board):
    key = secrets.token_hex(16)
    write(key, board.image, board.ink)
    db.execute('''INSERT INTO teaching_boards
                  (message_id,session_id,student_id,asset_key,fingerprint,transcript,mode,voice_text,created_at)
                  VALUES (?,?,?,?,?,?,?,?,?)''',
               (message_id, session['id'], session['student_id'], key, board.fingerprint,
                encoded(board.blocks).decode('utf-8'), board.mode, board.voice_text, utc_now()))


def clean_orphans():
    root = asset_directory()
    if not root.is_dir():
        return
    with write_transaction() as db:
        assets = {row[0] for row in db.execute('SELECT asset_key FROM teaching_boards')}
        for path in root.iterdir():
            match = ASSET_NAME.fullmatch(path.name)
            if match and (match[1] not in assets or path.suffix == '.tmp'):
                try:
                    path.unlink()
                except OSError:
                    current_app.logger.warning('Could not clean an orphan board asset')


board_api = Blueprint('board_assets', __name__, url_prefix='/api/v1')


@board_api.get('/sessions/<id:session_id>/messages/<id:message_id>/board')
@authenticated('student')
def fetch_board(session_id, message_id):
    session = own_session(session_id)
    row = get_db().execute(
        'SELECT * FROM teaching_boards WHERE session_id=? AND message_id=? AND student_id=?',
        (session_id, message_id, session['student_id']),
    ).fetchone()
    if row is None or not re.fullmatch(r'[0-9a-f]{32}', row['asset_key']):
        raise ApiError(404, 'board_not_found', '找不到本会话中的板书。')
    root, key = asset_directory(), row['asset_key']
    try:
        png = (root / f'{key}.png').read_bytes()
        data = {'png': base64.b64encode(png).decode('ascii'),
                'blocks': json.loads(row['transcript']), 'mode': row['mode'],
                'voice_text': row['voice_text'], 'created_at': row['created_at']}
        if request.args.get('preview') != '1':
            data['ink'] = json.loads((root / f'{key}.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        raise ApiError(404, 'board_missing_asset', '板书文件暂不可用。') from None
    return response(data)
