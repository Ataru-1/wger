"""Run with: python3 -m unittest -v test_server"""

# Standard Library
import contextlib
import http.client
import io
import json
import threading
import unittest

# Third Party
import server


ROOM = '0123456789abcdef' * 2
A, B, C = 'a' * 16, 'b' * 16, 'c' * 16
BLOB_A, BLOB_B = 'ab' * 160, 'cd' * 160


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


class HttpCase(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.relay = server.Relay(self.clock)
        self.httpd = server.make_server('127.0.0.1', 0, self.relay)
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        self.addCleanup(self.httpd.server_close)
        self.addCleanup(self.httpd.shutdown)

    def raw(self, body, path='/v1/sync', method='POST'):
        conn = http.client.HTTPConnection('127.0.0.1', self.httpd.server_port, timeout=5)
        try:
            conn.request(method, path, body)
            response = conn.getresponse()
            return response.status, response.read()
        finally:
            conn.close()

    def post(self, body):
        status, data = self.raw(json.dumps(body))
        return status, json.loads(data)

    def sync(self, device_id, blob=BLOB_A, room=ROOM):
        return self.post({'room': room, 'id': device_id, 'blob': blob})

    def test_exchanges_latest_blob(self):
        """Each watch gets the other's latest blob unchanged, never its own."""
        self.assertEqual(self.sync(A), (200, {'friend': None}))
        self.assertEqual(self.sync(B, BLOB_B)[1]['friend'], {'id': A, 'age': 0, 'blob': BLOB_A})
        self.clock.now += 3
        self.assertEqual(self.sync(A)[1]['friend'], {'id': B, 'age': 3, 'blob': BLOB_B})
        self.sync(B, 'ef' * 160)
        self.assertEqual(self.sync(A)[1]['friend'], {'id': B, 'age': 0, 'blob': 'ef' * 160})

    def test_third_device_refused_until_slot_expires(self):
        """A reinstalled watch (new id) can join once the old id has expired."""
        self.sync(A)
        self.sync(B)
        self.assertEqual(self.sync(C)[0], 409)
        self.clock.now += server.DEVICE_TTL - 1
        self.sync(A)
        self.assertEqual(self.sync(C)[0], 409)
        self.clock.now += 2
        self.assertEqual(self.sync(C), (200, {'friend': {'id': A, 'age': 2, 'blob': BLOB_A}}))

    def test_only_the_latest_blob_is_kept(self):
        """Nothing piles up while the watches talk, nothing is left after they leave."""
        self.sync(A)
        self.sync(A, BLOB_B)
        devices = self.relay.rooms[ROOM]
        self.assertEqual(vars(devices[A]).keys(), {'bucket', 'seen', 'blob'})
        self.assertEqual(devices[A].blob, BLOB_B)
        self.clock.now += server.DEVICE_TTL + 1
        self.relay.sweep()
        self.assertEqual(self.relay.rooms, {})

    def test_rooms_are_separate(self):
        self.sync(A)
        self.assertEqual(self.sync(B, room=ROOM[::-1]), (200, {'friend': None}))

    def test_bad_input(self):
        """Every other shape is refused, plain text above all, and stores nothing."""
        good = {'room': ROOM, 'id': A, 'blob': BLOB_A}
        cases = [
            [],
            None,
            'text',
            {},
            {'room': ROOM, 'id': A},
            {'code': 'k7m2p9xw4tq8rb5nh3cd', 'id': A, 'name': 'Ana', 'hr': 80},
            {**good, 'hr': 80},
            {**good, 'name': 'Ana'},
            {**good, 'tap': {'id': 1, 'hr': 80, 'beats': [800]}},
            {**good, 'room': ROOM[1:]},
            {**good, 'room': ROOM + '\n'},
            {**good, 'room': 'k7m2p9xw4tq8rb5nh3cd'},
            {**good, 'id': 'NO SPACES!'},
            {**good, 'id': 1234567890123456},
            {**good, 'blob': None},
            {**good, 'blob': BLOB_A[2:]},
            {**good, 'blob': BLOB_A + '00'},
            {**good, 'blob': BLOB_A.upper()},
            {**good, 'blob': 'g' * 320},
            {**good, 'blob': [80]},
        ]
        for case in cases:
            with self.subTest(case=case):
                self.clock.now += 1
                self.assertEqual(self.post(case)[0], 400)
        self.assertEqual(self.relay.rooms, {})
        self.assertEqual(self.post(good)[0], 200)

    def test_bad_http(self):
        self.assertEqual(self.raw('{nope')[0], 400)
        self.assertEqual(self.raw('[' * 500)[0], 400)
        self.assertEqual(self.raw(b'\xff\xfe')[0], 400)
        self.assertEqual(self.raw('x' * (server.MAX_BODY + 1))[0], 413)
        self.assertEqual(self.raw('{}', path='/other')[0], 404)
        self.assertEqual(self.raw(None, path='/v1/sync', method='GET')[0], 404)

    def test_rate_limits(self):
        """Normal polling passes, hammering does not."""
        for _ in range(60):
            self.clock.now += 2
            self.assertEqual(self.sync(A)[0], 200)
        self.clock.now += 10
        statuses = [self.sync(A)[0] for _ in range(15)]
        self.assertEqual(statuses, [200] * 10 + [429] * 5)
        for _ in range(100):
            last = self.post({})[0]
        self.assertEqual(last, 429)

    def test_room_limit(self):
        for number in range(server.MAX_ROOMS):
            self.relay.sync({'room': f'{number:032x}', 'id': A, 'blob': BLOB_A})
        self.assertEqual(self.sync(A)[0], 503)

    def test_nothing_is_logged(self):
        output = io.StringIO()
        with contextlib.redirect_stderr(output), contextlib.redirect_stdout(output):
            self.sync(A)
            self.post({'room': 'bad'})
        self.assertEqual(output.getvalue(), '')

    def test_page_gives_no_code(self):
        """The server must not know the code of anybody, so it does not suggest one either."""
        first, second = (self.raw(None, path='/', method='GET') for _ in range(2))
        self.assertEqual(first[0], 200)
        self.assertEqual(first, second)


if __name__ == '__main__':
    unittest.main()
