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
BLOB_A, BLOB_B = 'ab+' * 35 + 'ab=', 'c/D' * 35 + 'cd='
BLOB_C = 'E' * 107 + '='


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
        status, data = self.post({'id': device_id, 'mail': [room + blob]})
        return status, data['mail'][0] if status == 200 else data

    def test_exchanges_latest_blob(self):
        """Each watch gets the other's latest blob unchanged, never its own."""
        self.assertEqual(self.sync(A), (200, None))
        self.assertEqual(self.sync(B, BLOB_B), (200, A + '00' + BLOB_A))
        self.clock.now += 3
        self.assertEqual(self.sync(A), (200, B + '03' + BLOB_B))
        self.sync(B, BLOB_C)
        self.assertEqual(self.sync(A), (200, B + '00' + BLOB_C))

    def test_several_rooms_in_one_request(self):
        """The answers come in the order of the rooms, each only from its own room."""
        rooms = [f'{number:032x}' for number in range(4)]
        self.sync(B, BLOB_B, rooms[2])
        self.sync(C, BLOB_C, rooms[0])
        body = {'id': A, 'mail': [room + BLOB_A for room in rooms]}
        answer = [C + '00' + BLOB_C, None, B + '00' + BLOB_B, None]
        self.assertEqual(self.post(body), (200, {'mail': answer}))
        self.assertEqual(self.sync(C, BLOB_C, rooms[1]), (200, A + '00' + BLOB_A))

    def test_later_waits_a_quarter_of_an_hour(self):
        """Blobs for closed apps last 15 minutes and are apart from those of open apps."""

        def later(device_id, blob):
            body = json.dumps({'id': device_id, 'mail': [ROOM + blob]})
            status, data = self.raw(body, '/v1/later')
            return status, json.loads(data)['mail'][0]

        self.assertEqual(later(A, BLOB_A), (200, None))
        self.assertEqual(self.sync(B, BLOB_B), (200, None))
        self.clock.now += 899
        self.assertEqual(later(B, BLOB_B), (200, A + '99' + BLOB_A))
        self.assertEqual(later(C, BLOB_C), (200, 'full'))
        self.clock.now += 901
        self.relay.sweep()
        self.assertEqual((self.relay.later, self.relay.rooms), ({}, {}))

    def test_third_device_refused_until_slot_expires(self):
        """A reinstalled watch (new id) can join once the old id has expired."""
        self.sync(A)
        self.sync(B)
        self.assertEqual(self.sync(C), (200, 'full'))
        self.clock.now += server.DEVICE_TTL - 1
        self.sync(A)
        self.assertEqual(self.sync(C), (200, 'full'))
        self.clock.now += 2
        self.assertEqual(self.sync(C), (200, A + '02' + BLOB_A))

    def test_only_the_latest_blob_is_kept(self):
        """Nothing piles up while the watches talk, nothing is left after they leave."""
        self.sync(A)
        self.sync(A, BLOB_B)
        devices = self.relay.rooms[ROOM]
        self.assertEqual(vars(devices[A]).keys(), {'seen', 'blob'})
        self.assertEqual(devices[A].blob, BLOB_B)
        self.clock.now += server.DEVICE_TTL + 1
        self.relay.sweep()
        self.assertEqual((self.relay.rooms, self.relay.watches), ({}, {}))

    def test_rooms_are_separate(self):
        self.sync(A)
        self.assertEqual(self.sync(B, room=ROOM[::-1]), (200, None))

    def test_bad_input(self):
        """Every other shape is refused, plain text above all, and stores nothing."""
        good = {'id': A, 'mail': [ROOM + BLOB_A]}
        cases = [
            [],
            None,
            'text',
            {},
            {'id': A},
            {'room': ROOM, 'id': A, 'blob': 'ab' * 160},
            {'code': 'k7m2p9xw4tq8rb5nh3cd', 'id': A, 'name': 'Ana', 'hr': 80},
            {**good, 'hr': 80},
            {**good, 'name': 'Ana'},
            {**good, 'id': 'NO SPACES!'},
            {**good, 'id': 1234567890123456},
            {**good, 'mail': ROOM + BLOB_A},
            {**good, 'mail': []},
            {**good, 'mail': [f'{number:032x}' + BLOB_A for number in range(5)]},
            {**good, 'mail': [ROOM + BLOB_A, ROOM + BLOB_B]},
            {**good, 'mail': [ROOM + BLOB_A, None]},
            {**good, 'mail': [ROOM[1:] + BLOB_A]},
            {**good, 'mail': [ROOM.upper() + BLOB_A]},
            {**good, 'mail': [ROOM + BLOB_A + '\n']},
            {**good, 'mail': [ROOM + BLOB_A[4:]]},
            {**good, 'mail': [ROOM + '-' * 108]},
            {**good, 'mail': [ROOM + 'A' * 108]},
            {**good, 'mail': [[80]]},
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
            self.relay.rooms[f'{number:032x}'] = {B: server.Device()}
            self.relay.rooms[f'{number:032x}'][B].seen = self.clock.now
        self.assertEqual(self.sync(A)[0], 503)
        self.assertEqual(self.sync(A, room='0' * 32)[0], 200)
        self.assertEqual(len(self.relay.rooms), server.MAX_ROOMS)

    def test_nothing_is_logged(self):
        output = io.StringIO()
        with contextlib.redirect_stderr(output), contextlib.redirect_stdout(output):
            self.sync(A)
            self.post({'mail': 'bad'})
        self.assertEqual(output.getvalue(), '')

    def test_page_gives_no_code(self):
        """The server must not know the code of anybody, so it does not suggest one either."""
        first, second = (self.raw(None, path='/', method='GET') for _ in range(2))
        self.assertEqual(first[0], 200)
        self.assertEqual(first, second)


if __name__ == '__main__':
    unittest.main()
