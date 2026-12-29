"""Heart Link relay: mailboxes where pairs of watches swap sealed messages.

The watches encrypt everything (watch/source/Envelope.mc). This server has no key: it sees random
device ids, the rooms each of them uses, and blobs that always have the same size.

Two kinds of mailboxes: /v1/sync for open apps, where a blob expires within seconds, and /v1/later
for watches whose app is closed, where it waits up to 15 minutes.

Standard library only. Only the latest blob of each watch is kept, in memory; nothing is written to
disk or logged. Run exactly one instance (two would not see each other's data).
Put it behind HTTPS (any free web host does this for you).
"""

# Standard Library
import json
import os
import re
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


DEVICE_TTL = 45  # seconds without a request until a watch loses its slot
LATER_TTL = 900  # the same for /v1/later
MAX_BODY = 1024
MAX_MAIL = 4  # rooms in one request
MAX_ROOMS = 4000

DEVICE_ID = re.compile(r'[0-9a-f]{16}')
# Name of the room, then 80 bytes in base64
MAIL = re.compile(r'([0-9a-f]{32})([A-Za-z0-9+/]{107}=)')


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


class Device:
    """What one watch has left in one room."""

    def __init__(self):
        self.seen = 0
        self.blob = ''


class Watch:
    def __init__(self, now):
        self.bucket = Bucket(rate=2, burst=10, now=now)
        self.seen = now


def parse(data):
    """Returns device id and {room: blob}. Only this shape: nothing readable gets in by mistake."""
    if not isinstance(data, dict) or data.keys() != {'id', 'mail'}:
        raise ApiError(400, 'bad fields')
    device_id, mail = data['id'], data['mail']
    if not isinstance(device_id, str) or not DEVICE_ID.fullmatch(device_id):
        raise ApiError(400, 'bad id')
    if not isinstance(mail, list) or not 1 <= len(mail) <= MAX_MAIL:
        raise ApiError(400, 'bad mail')
    matches = [MAIL.fullmatch(item) if isinstance(item, str) else None for item in mail]
    if not all(matches):
        raise ApiError(400, 'bad mail')
    rooms = dict(match.groups() for match in matches)
    if len(rooms) != len(mail):
        raise ApiError(400, 'same room twice')
    return device_id, rooms


class Relay:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.rooms = {}  # room -> {device id: Device}
        self.later = {}  # the same, for closed apps
        self.watches = {}  # device id -> Watch
        self.bucket = Bucket(rate=20, burst=60, now=clock())

    def sweep(self):
        with self.lock:
            self._sweep(self.clock())

    def _sweep(self, now):
        for rooms, ttl in ((self.rooms, DEVICE_TTL), (self.later, LATER_TTL)):
            for key, room in list(rooms.items()):
                for device_id, device in list(room.items()):
                    if now - device.seen > ttl:
                        del room[device_id]
                if not room:
                    del rooms[key]
        for device_id, watch in list(self.watches.items()):
            if now - watch.seen > DEVICE_TTL:
                del self.watches[device_id]

    def check_global_rate(self):
        with self.lock:
            if not self.bucket.take(self.clock()):
                raise ApiError(429, 'slow down')

    def sync(self, data, later=False):
        """Leave one blob in each room and take the other watch's blobs, in the same order."""
        device_id, mail = parse(data)
        rooms = self.later if later else self.rooms
        with self.lock:
            now = self.clock()
            self._sweep(now)
            watch = self.watches.setdefault(device_id, Watch(now))
            watch.seen = now
            if not watch.bucket.take(now):
                raise ApiError(429, 'slow down')
            if len(rooms.keys() | mail.keys()) > MAX_ROOMS:
                raise ApiError(503, 'server full')
            return {'mail': [self._swap(rooms, key, device_id, mail[key], now) for key in mail]}

    @staticmethod
    def _swap(rooms, key, device_id, blob, now):
        """Id, age and blob of the other watch as one text, None if there is none, or 'full'."""
        room = rooms.setdefault(key, {})
        if device_id not in room and len(room) >= 2:
            return 'full'
        me = room.setdefault(device_id, Device())
        me.seen, me.blob = now, blob
        for other_id, other in room.items():
            if other_id != device_id:
                return f'{other_id}{min(int(now - other.seen), 99):02d}{other.blob}'
        return None


def make_handler(relay):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'
        server_version = 'heartlink'
        sys_version = ''
        timeout = 10

        def log_message(self, *args):
            """Who talks to whom and when is private too: log nothing about requests."""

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
            """Shows that the server works."""
            if self.path != '/':
                return self._reply(404, b'not found', 'text/plain')
            text = (
                'Heart Link relay is running.\n\n'
                'It passes sealed messages between two watches and cannot read them.\n'
            )
            self._reply(200, text.encode(), 'text/plain; charset=utf-8')

        do_HEAD = do_GET

        def do_POST(self):
            try:
                relay.check_global_rate()
                if self.path not in ('/v1/sync', '/v1/later'):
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
                status, result = 200, relay.sync(data, later=self.path == '/v1/later')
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
