"""Heart Link relay: passes the latest heart rate and "pulse" taps between two watches.

Standard library only. Everything lives in memory and expires within seconds; nothing is
written to disk or logged. Run exactly one instance (two would not see each other's data).
Put it behind HTTPS (any free web host does this for you).
"""

# Standard Library
import hashlib
import json
import os
import re
import secrets
import threading
import time
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


DEVICE_TTL = 45  # seconds without a request until a watch loses its slot
PULSE_TTL = 30  # seconds an undelivered tap is kept
MAX_BODY = 1024
MAX_ROOMS = 200
MIN_BPM, MAX_BPM = 25, 250
MIN_BEAT_MS, MAX_BEAT_MS = 240, 2400
MAX_BEATS = 12
MAX_INT = 2**31 - 1  # watch integers are 32 bit

CODE_RE = re.compile(r'[A-Za-z0-9_-]{16,64}')
ID_RE = re.compile(r'[a-z0-9]{8,32}')
# No 0/o/1/l/i: the code may have to be typed by hand
CODE_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789'


class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


class Bucket:
    """Token bucket rate limiter."""

    def __init__(self, rate, burst, now):
        self.rate, self.burst = rate, burst
        self.tokens, self.at = burst, now

    def take(self, now):
        self.tokens = min(self.burst, self.tokens + (now - self.at) * self.rate)
        self.at = now
        if self.tokens < 1:
            return False
        self.tokens -= 1
        return True


class Pulse:
    def __init__(self, pulse_id, hr, beats, now):
        self.id, self.hr, self.beats, self.at = pulse_id, hr, beats, now
        self.state = 'queued'  # queued -> felt | missed; or nofriend


class Device:
    def __init__(self, now):
        self.bucket = Bucket(rate=2, burst=10, now=now)
        self.seen = now
        self.name = ''
        self.hr = None
        self.inbox = None  # Pulse waiting for this device
        self.tap = None  # latest Pulse sent by this device
        self.tap_ids = deque(maxlen=8)


def _int(value, low, high, field):
    # bool is a subclass of int in Python
    if type(value) is not int or not low <= value <= high:
        raise ApiError(400, f'bad {field}')
    return value


def _match(regex, value, field):
    if not isinstance(value, str) or not regex.fullmatch(value):
        raise ApiError(400, f'bad {field}')
    return value


def parse(data):
    """Validate one request body and return only the known fields."""
    if not isinstance(data, dict):
        raise ApiError(400, 'bad body')
    code = _match(CODE_RE, data.get('code'), 'code')
    if len(set(code)) < 6:
        raise ApiError(400, 'code too simple')
    name = data.get('name', '')
    if not isinstance(name, str) or len(name) > 12 or not (name == '' or name.isprintable()):
        raise ApiError(400, 'bad name')
    hr = data.get('hr')
    ack = data.get('ack')
    tap = data.get('tap')
    if tap is not None:
        if not isinstance(tap, dict):
            raise ApiError(400, 'bad tap')
        beats = tap.get('beats', [])
        if not isinstance(beats, list) or len(beats) > MAX_BEATS:
            raise ApiError(400, 'bad beats')
        tap = {
            'id': _int(tap.get('id'), 1, MAX_INT, 'tap id'),
            'hr': _int(tap.get('hr'), MIN_BPM, MAX_BPM, 'tap hr'),
            'beats': [_int(b, MIN_BEAT_MS, MAX_BEAT_MS, 'beats') for b in beats],
        }
    return {
        'code': code,
        'id': _match(ID_RE, data.get('id'), 'id'),
        'name': name,
        'hr': None if hr is None else _int(hr, MIN_BPM, MAX_BPM, 'hr'),
        'ack': None if ack is None else _int(ack, 1, MAX_INT, 'ack'),
        'tap': tap,
    }


class Relay:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.rooms = {}  # sha256(pair code) -> {device id: Device}
        self.bucket = Bucket(rate=20, burst=60, now=clock())

    def sweep(self):
        with self.lock:
            self._sweep(self.clock())

    def _sweep(self, now):
        for key, room in list(self.rooms.items()):
            for device_id, device in list(room.items()):
                pulse = device.inbox
                gone = now - device.seen > DEVICE_TTL
                if pulse and (gone or now - pulse.at > PULSE_TTL):
                    pulse.state = 'missed'
                    device.inbox = None
                if gone:
                    del room[device_id]
            if not room:
                del self.rooms[key]

    def check_global_rate(self):
        with self.lock:
            if not self.bucket.take(self.clock()):
                raise ApiError(429, 'slow down')

    def sync(self, data):
        req = parse(data)
        key = hashlib.sha256(req['code'].encode()).digest()
        with self.lock:
            now = self.clock()
            self._sweep(now)
            room = self.rooms.get(key)
            if room is None:
                if len(self.rooms) >= MAX_ROOMS:
                    raise ApiError(503, 'server full')
                room = self.rooms[key] = {}
            me = room.get(req['id'])
            if me is None:
                if len(room) >= 2:
                    raise ApiError(409, 'pair code already used by two watches')
                me = room[req['id']] = Device(now)
            if not me.bucket.take(now):
                raise ApiError(429, 'slow down')

            me.seen, me.name, me.hr = now, req['name'], req['hr']
            friend = next((d for i, d in room.items() if i != req['id']), None)

            # The watch acknowledges a tap once it plays it. Until then it is offered again, so
            # a lost response does not lose the tap. The watch skips an id it already played.
            if me.inbox and req['ack'] == me.inbox.id:
                me.inbox.state = 'felt'
                me.inbox = None

            # A retried request carries the same tap id and must not create a second tap
            tap = req['tap']
            if tap and tap['id'] not in me.tap_ids:
                me.tap_ids.append(tap['id'])
                me.tap = Pulse(tap['id'], tap['hr'], tap['beats'], now)
                if friend:
                    friend.inbox = me.tap
                else:
                    me.tap.state = 'nofriend'

            return {
                'friend': friend
                and {
                    'name': friend.name,
                    'hr': friend.hr,
                    'age': int(now - friend.seen),
                },
                'pulse': me.inbox
                and {'id': me.inbox.id, 'hr': me.inbox.hr, 'beats': me.inbox.beats},
                'tap': me.tap and {'id': me.tap.id, 'state': me.tap.state},
            }


def make_handler(relay):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'
        server_version = 'heartlink'
        sys_version = ''
        timeout = 10

        def log_message(self, *args):
            """Heart rate is health data: log nothing about requests."""

        def _reply(self, status, body, content_type):
            self.send_response(status)
            self.send_header('Content-Type', content_type)
            self.send_header('Content-Length', str(len(body)))
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Connection', 'close')
            self.end_headers()
            if self.command != 'HEAD':
                self.wfile.write(body)

        def do_GET(self):
            """Setup help: shows that the server works and suggests a pair code."""
            if self.path != '/':
                return self._reply(404, b'not found', 'text/plain')
            code = ''.join(secrets.choice(CODE_ALPHABET) for _ in range(20))
            text = (
                'Heart Link relay is running.\n\n'
                f'A new random pair code you can use on both watches:\n\n    {code}\n\n'
                'It is not stored here. Reload for another one.\n'
            )
            self._reply(200, text.encode(), 'text/plain; charset=utf-8')

        do_HEAD = do_GET

        def do_POST(self):
            try:
                relay.check_global_rate()
                if self.path != '/v1/sync':
                    raise ApiError(404, 'not found')
                length = self.headers.get('Content-Length', '')
                if not re.fullmatch(r'[0-9]{1,9}', length):
                    raise ApiError(411, 'length required')
                if int(length) > MAX_BODY:
                    raise ApiError(413, 'too large')
                try:
                    data = json.loads(self.rfile.read(int(length)))
                except (ValueError, RecursionError):
                    raise ApiError(400, 'bad json') from None
                status, result = 200, relay.sync(data)
            except ApiError as error:
                status, result = error.status, {'error': error.message}
            self._reply(status, json.dumps(result).encode(), 'application/json')

    return Handler


def make_server(host, port, relay):
    server = ThreadingHTTPServer((host, port), make_handler(relay))
    server.daemon_threads = True
    return server


def _sweep_forever(relay):
    while True:
        time.sleep(10)
        relay.sweep()


if __name__ == '__main__':
    main_relay = Relay()
    threading.Thread(target=_sweep_forever, args=(main_relay,), daemon=True).start()
    main_port = int(os.environ.get('PORT', '8080'))
    print(f'Heart Link relay listening on port {main_port}', flush=True)
    make_server('0.0.0.0', main_port, main_relay).serve_forever()
