"""Checks the model against vectors.json and the pairing rules. Run: python3 -m unittest"""

# Standard Library
import json
import pathlib
import secrets
import unittest

# Third Party
import model
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat


VECTORS = json.loads(pathlib.Path(__file__).with_name('vectors.json').read_text())


def raw(key):
    point = key.public_key().public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)
    return point[1:]


class ModelTest(unittest.TestCase):
    def test_codes(self):
        for v in VECTORS['codes']:
            secret = model.friend_secret(v['code'])
            root = model.radio_root(secret)
            self.assertEqual(root.hex(), v['root'])
            self.assertEqual(model.server_room(secret), v['room'])
            self.assertEqual(model.channel_number(root), v['channel'])
            self.assertEqual(model.server_root(secret).hex(), v['serverRoot'])

    def test_envelopes(self):
        for v in VECTORS['envelopes']:
            root, iv = bytes.fromhex(v['root']), bytes.fromhex(v['iv'])
            self.assertEqual(model.envelope(root, v['sender'], iv, v['mail']), v['blob'])

    def test_packets(self):
        for v in VECTORS['packets']:
            keys = [bytes.fromhex(v[k]) for k in ('root', 'sender', 'receiver')]
            packet = model.seal(*keys, v['counter'], v['message'])
            self.assertEqual(packet.hex(), v['packet'])

    def test_trends(self):
        for v in VECTORS['trends']:
            with self.subTest(v['name']):
                log = dict(zip(v['log'][::2], v['log'][1::2]))
                self.assertEqual(list(model.trend(log, v['today'])), v['is'])

    def test_alerts(self):
        for v in VECTORS['alerts']:
            with self.subTest(v['name']):
                self.assertEqual(model.guard(v['phases'], v['limit']), v['is'])

    def test_both_sides_agree(self):
        """ECDH gives both watches the same code and secret."""
        a, b = (ec.generate_private_key(ec.SECP256R1()) for _ in range(2))
        nonce = secrets.token_bytes(16)
        one = model.pair(raw(a), nonce, raw(b), a.exchange(ec.ECDH(), b.public_key()))
        two = model.pair(raw(a), nonce, raw(b), b.exchange(ec.ECDH(), a.public_key()))
        self.assertEqual(one, two)

    def test_listener_in_between(self):
        """Somebody who swaps the keys gives the two watches different codes and secrets."""
        a, b, evil = (ec.generate_private_key(ec.SECP256R1()) for _ in range(3))
        nonce = b'n' * 16
        one = model.pair(raw(a), nonce, raw(evil), a.exchange(ec.ECDH(), evil.public_key()))
        two = model.pair(raw(evil), nonce, raw(b), b.exchange(ec.ECDH(), evil.public_key()))
        self.assertNotEqual(one[2], two[2])
        self.assertNotEqual(one[0], two[0])


if __name__ == '__main__':
    unittest.main()
