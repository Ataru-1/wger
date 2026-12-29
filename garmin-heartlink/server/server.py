"""Heart Link relay: a mailbox where two watches swap sealed messages.

The watches encrypt everything (watch/source/Envelope.mc). This server has no key: it sees a room,
two random device ids and blobs that always have the same size.

Standard library only. Only the latest blob of each watch is kept, in memory, and expires within
seconds; nothing is written to disk or logged. Run exactly one instance (two would not see each
other's data).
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
MAX_BODY = 512
MAX_ROOMS = 200

FIELDS = {
    'room': re.compile(r'[0-9a-f]{32}'),
    'id': re.compile(r'[0-9a-f]{16}'),
    'blob': re.compile(r'[0-9a-f]{320}'),
}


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
    def __init__(self, now):
        self.bucket = Bucket(rate=2, burst=10, now=now)
        self.seen = now
        self.blob = None


def parse(data):
    """Check the shape of one request. Exactly these fields: nothing readable gets in by mistake."""
    if not isinstance(data, dict) or data.keys() != FIELDS.keys():
        raise ApiError(400, 'bad fields')
    for name, regex in FIELDS.items():
        if not isinstance(data[name], str) or not regex.fullmatch(data[name]):
            raise ApiError(400, f'bad {name}')
    return data


class Relay:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.rooms = {}  # room -> {device id: Device}
        self.bucket = Bucket(rate=20, burst=60, now=clock())

    def sweep(self):
        with self.lock:
            self._sweep(self.clock())

    def _sweep(self, now):
        for key, room in list(self.rooms.items()):
            for device_id, device in list(room.items()):
                if now - device.seen > DEVICE_TTL:
                    del room[device_id]
            if not room:
                del self.rooms[key]

    def check_global_rate(self):
        with self.lock:
            if not self.bucket.take(self.clock()):
                raise ApiError(429, 'slow down')

    def sync(self, data):
        req = parse(data)
        with self.lock:
            now = self.clock()
            self._sweep(now)
            room = self.rooms.get(req['room'])
            if room is None:
                if len(self.rooms) >= MAX_ROOMS:
                    raise ApiError(503, 'server full')
                room = self.rooms[req['room']] = {}
            me = room.get(req['id'])
            if me is None:
                if len(room) >= 2:
                    raise ApiError(409, 'room already used by two watches')
                me = room[req['id']] = Device(now)
            if not me.bucket.take(now):
                raise ApiError(429, 'slow down')

            me.seen, me.blob = now, req['blob']
            for device_id, friend in room.items():
                if device_id != req['id'] and friend.blob:
                    age = int(now - friend.seen)
                    return {'friend': {'id': device_id, 'age': age, 'blob': friend.blob}}
            return {'friend': None}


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
