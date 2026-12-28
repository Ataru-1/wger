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


CODE = 'k7m2p9xw4tq8rb5nh3cd'
A, B, C = 'aaaaaaaa11111111', 'bbbbbbbb22222222', 'cccccccc33333333'


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


class FakeWatch:
    """Follows the same rules as watch/source/Link.mc: resend until answered, play an id once."""

    def __init__(self, post, device_id, name):
        self.post, self.id, self.name = post, device_id, name
        self.hr = None
        self.pending, self.ack = None, None
        self.played = []
        self.last = None

    def sync(self, lose_response=False):
        body = {'code': CODE, 'id': self.id, 'name': self.name}
        for key, value in (('hr', self.hr), ('ack', self.ack), ('tap', self.pending)):
            if value is not None:
                body[key] = value
        status, data = self.post(body)
        if lose_response or status != 200:
            return status
        self.last = data
        if self.pending and data['tap'] and data['tap']['id'] == self.pending['id']:
            self.pending = None
        pulse = data['pulse']
        if pulse and pulse['id'] != self.ack:
            self.played.append(pulse)
            self.ack = pulse['id']
        return status


class HttpCase(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.relay = server.Relay(self.clock)
        self.httpd = server.make_server('127.0.0.1', 0, self.relay)
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        self.addCleanup(self.httpd.server_close)
        self.addCleanup(self.httpd.shutdown)
        self.a = FakeWatch(self.post, A, 'Ana')
        self.b = FakeWatch(self.post, B, 'Ben')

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

    def test_exchanges_heart_rate_both_ways(self):
        """Each watch sees the other's latest value, never its own."""
        self.a.hr, self.b.hr = 141, 88
        self.a.sync()
        self.assertIsNone(self.a.last['friend'])
        self.b.sync()
        self.clock.now += 3
        self.a.sync()
        self.assertEqual(self.b.last['friend'], {'name': 'Ana', 'hr': 141, 'age': 0})
        self.assertEqual(self.a.last['friend'], {'name': 'Ben', 'hr': 88, 'age': 3})

    def test_missing_heart_rate_replaces_old_value(self):
        """A watch taken off the wrist reports no heart rate, not the previous one."""
        self.a.hr = 90
        self.a.sync()
        self.a.hr = None
        self.a.sync()
        self.b.sync()
        self.assertIsNone(self.b.last['friend']['hr'])

    def test_tap_delivered_once_and_not_echoed(self):
        """The friend gets the tap with its rhythm once; the sender never does."""
        self.a.sync()
        self.b.sync()
        self.a.pending = {'id': 7, 'hr': 72, 'beats': [820, 840, 835]}
        self.a.sync()
        self.assertEqual(self.a.last['tap'], {'id': 7, 'state': 'queued'})
        for _ in range(4):
            self.b.sync()
            self.a.sync()
        self.assertEqual(self.b.played, [{'id': 7, 'hr': 72, 'beats': [820, 840, 835]}])
        self.assertIsNone(self.b.last['pulse'])
        self.assertEqual(self.a.played, [])
        self.assertEqual(self.a.last['tap'], {'id': 7, 'state': 'felt'})

    def test_lost_responses_neither_lose_nor_repeat_a_tap(self):
        """Lost answers on either side still give exactly one playback."""
        self.a.sync()
        self.b.sync()
        self.a.pending = {'id': 9, 'hr': 72}
        self.a.sync(lose_response=True)
        self.b.sync(lose_response=True)
        self.b.sync()
        self.b.sync()
        self.a.sync()  # still has the tap pending and sends it again
        self.assertEqual(self.a.last['tap'], {'id': 9, 'state': 'felt'})
        self.b.sync()
        self.assertEqual([p['id'] for p in self.b.played], [9])

    def test_tap_without_friend_is_reported(self):
        """A tap into an empty room is not kept for whoever joins later."""
        self.a.pending = {'id': 3, 'hr': 72}
        self.a.sync()
        self.assertEqual(self.a.last['tap']['state'], 'nofriend')
        self.b.sync()
        self.assertEqual(self.b.played, [])

    def test_undelivered_tap_expires(self):
        """The friend does not get an old tap, and the sender learns it was missed."""
        self.a.sync()
        self.b.sync()
        self.a.pending = {'id': 4, 'hr': 72}
        self.a.sync()
        self.clock.now += server.PULSE_TTL + 1
        self.b.sync()
        self.a.sync()
        self.assertEqual(self.b.played, [])
        self.assertEqual(self.a.last['tap']['state'], 'missed')

    def test_third_device_refused_until_slot_expires(self):
        """A reinstalled watch (new id) can join once the old id has expired."""
        self.a.sync()
        self.b.sync()
        c = FakeWatch(self.post, C, 'Cat')
        self.assertEqual(c.sync(), 409)
        self.clock.now += server.DEVICE_TTL - 1
        self.a.sync()
        self.assertEqual(c.sync(), 409)
        self.clock.now += 2
        self.assertEqual(c.sync(), 200)
        self.assertEqual(c.last['friend']['name'], 'Ana')

    def test_sweep_removes_everything(self):
        """No heart rate stays in memory after both watches leave."""
        self.a.hr = 100
        self.a.sync()
        self.b.sync()
        self.clock.now += server.DEVICE_TTL + 1
        self.relay.sweep()
        self.assertEqual(self.relay.rooms, {})

    def test_rooms_are_separate(self):
        self.a.sync()
        status, data = self.post({'code': CODE[::-1], 'id': B})
        self.assertEqual((status, data['friend']), (200, None))

    def test_bad_input(self):
        """Every malformed field is refused and stores nothing."""
        good = {'code': CODE, 'id': A}
        cases = [
            [],
            None,
            'text',
            {'id': A},
            {'code': CODE},
            {**good, 'code': 'short'},
            {**good, 'code': 'a' * 20},
            {**good, 'code': CODE + '\n'},
            {**good, 'code': 12345678901234567890},
            {**good, 'id': 'NO SPACES!'},
            {**good, 'name': 'x' * 13},
            {**good, 'name': 'a\nb'},
            {**good, 'hr': '80'},
            {**good, 'hr': 80.5},
            {**good, 'hr': True},
            {**good, 'hr': 24},
            {**good, 'hr': 251},
            {**good, 'ack': 0},
            {**good, 'ack': 2**31},
            {**good, 'tap': 5},
            {**good, 'tap': {'id': 1}},
            {**good, 'tap': {'id': 1, 'hr': 999}},
            {**good, 'tap': {'id': 1, 'hr': 80, 'beats': 'x'}},
            {**good, 'tap': {'id': 1, 'hr': 80, 'beats': [800] * 13}},
            {**good, 'tap': {'id': 1, 'hr': 80, 'beats': [10]}},
        ]
        for case in cases:
            with self.subTest(case=case):
                self.clock.now += 1
                self.assertEqual(self.post(case)[0], 400)
        self.assertEqual(self.relay.rooms, {})

    def test_bad_http(self):
        self.assertEqual(self.raw('{nope')[0], 400)
        self.assertEqual(self.raw('[' * 1000)[0], 400)
        self.assertEqual(self.raw(b'\xff\xfe')[0], 400)
        self.assertEqual(self.raw('x' * (server.MAX_BODY + 1))[0], 413)
        self.assertEqual(self.raw('{}', path='/other')[0], 404)
        self.assertEqual(self.raw(None, path='/v1/sync', method='GET')[0], 404)

    def test_rate_limits(self):
        """Normal polling passes, hammering does not."""
        for _ in range(60):
            self.clock.now += 2
            self.assertEqual(self.a.sync(), 200)
        self.clock.now += 10
        statuses = [self.a.sync() for _ in range(15)]
        self.assertEqual(statuses, [200] * 10 + [429] * 5)
        for _ in range(100):
            last = self.post({})[0]
        self.assertEqual(last, 429)

    def test_room_limit(self):
        for number in range(server.MAX_ROOMS):
            self.relay.sync({'code': f'{CODE}{number:04}', 'id': A})
        self.assertEqual(self.a.sync(), 503)

    def test_nothing_is_logged(self):
        output = io.StringIO()
        with contextlib.redirect_stderr(output), contextlib.redirect_stdout(output):
            self.a.hr = 123
            self.a.sync()
            self.post({'code': 'bad'})
        self.assertEqual(output.getvalue(), '')

    def test_setup_page_suggests_a_valid_code(self):
        status, text = self.raw(None, path='/', method='GET')
        self.assertEqual(status, 200)
        code = next(line.strip() for line in text.decode().splitlines() if line.startswith('    '))
        self.assertEqual(self.post({'code': code, 'id': A})[0], 200)


if __name__ == '__main__':
    unittest.main()
