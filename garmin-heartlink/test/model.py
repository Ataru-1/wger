"""The rules of the watch app a second time, written independently of the Monkey C code.

vectors.json holds examples that this model and the watch code must both reproduce:
test_model.py checks the model, vectors.test.js the watch code.
"""

# Standard Library
import base64
import hashlib
import hmac
import math

# Third Party
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes


STATUS, TAP, NAME, LIVE = 0, 1, 2, 3


def sha(*parts):
    return hashlib.sha256(b''.join(parts)).digest()


def friend_secret(code):
    return sha(b'HeartLink code 1:', code.encode())


def radio_root(secret):
    return sha(secret, b'\x10')


def server_room(secret):
    return sha(secret, b'\x11')[:16].hex()


def server_root(secret):
    return sha(secret, b'\x13')


def envelope(root, sender_id, iv, mail):
    """What a watch gives to the server, in base64. mail: dict with the fields in this order."""

    def number(value, size):
        return value.to_bytes(size, 'big')

    text = b''.join(
        [
            b'\x03',
            bytes.fromhex(mail['salt']),
            number(mail['counter'], 4),
            bytes.fromhex(mail['echoSalt']),
            number(mail['echoCounter'], 4),
            number(mail['rate'], 1),
            number(mail['pace'], 1),
            number(mail['tapId'], 1),
            number(mail['tapRate'], 1),
            number(mail['ackId'], 2),
            number(mail['number'], 2),
            number(mail['namePart'] << 4 | mail['nameParts'], 1),
            bytes(mail['extra']),
        ]
    )
    encryption = sha(root, b'\x01', sender_id.encode())[:16]
    check = sha(root, b'\x02', sender_id.encode())
    sealed = iv + Cipher(algorithms.AES(encryption), modes.CBC(iv)).encryptor().update(text)
    return base64.b64encode(sealed + hmac.digest(check, sealed, 'sha256')[:16]).decode()


def pair(shows_key, nonce, enters_key, shared):
    """Returns fingerprint, code and friend secret."""
    transcript = sha(shows_key, nonce, enters_key)
    number = int.from_bytes(transcript[:4], 'big') & 0x7FFFFFFF
    secret = sha(b'HeartLink pair 1', shared, transcript)
    return sha(shows_key, nonce)[:21], f'{number % 1000000:06d}', secret


def message(kind, high, low):
    """Name: index and number of parts, two bytes. Else: rate and tap id or pace."""
    if kind == NAME:
        return kind << 22 | high[0] << 19 | high[1] - 1 << 16 | low
    return kind << 22 | high << 14 | low << 6


def _block(root, sender, receiver, use, counter, data=b''):
    key = sha(root, b'\x02', sender, receiver)[:16]
    aes = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return aes.update((bytes([use]) + counter.to_bytes(2, 'big') + data).ljust(16, b'\0'))


def seal(root, sender, receiver, counter, value):
    pad = _block(root, sender, receiver, 1, counter)
    data = bytes(a ^ b for a, b in zip(value.to_bytes(3, 'big'), pad))
    tag = _block(root, sender, receiver, 2, counter, data)[:3]
    return counter.to_bytes(2, 'big') + data + tag


def trend(log, today):
    """log: {day: resting rate}. Returns (kind, value)."""

    def compare(values, day):
        recent = [v for d, v in values.items() if day - 14 < d <= day]
        before = [v for d, v in values.items() if day - 42 < d <= day - 14]
        return recent, before

    recent, before = compare(log, today)
    if len(recent) < 7 or len(before) < 7:
        future = dict(log)
        for more in range(1, 43):
            future[today + more] = 60
            if min(map(len, compare(future, today + more))) >= 7:
                return 'needs', more
        return 'needs', 42

    def mean_and_error(values):
        middle = sum(values) / len(values)
        spread = sum((v - middle) ** 2 for v in values) / (len(values) - 1)
        return middle, spread / len(values)

    (new, new_error), (old, old_error) = mean_and_error(recent), mean_and_error(before)
    size = abs(new - old)
    if size < 2 or size < 2 * math.sqrt(new_error + old_error):
        return 'steady', 0
    return ('lower' if new < old else 'higher'), int(size + 0.5)


def guard(phases, limit):
    """Alerts for a list of [seconds, rate or None, running, moving], one reading a second."""
    alerts = []
    above = below = missing = 0
    high_since = last_alert = None
    alerted = helped = was_running = False
    moved = -(10**6)
    now = -1
    for seconds, rate, running, moving in phases:
        for _ in range(seconds):
            now += 1
            moved = now if moving else moved
            if running != was_running:
                was_running, last_alert, high_since, above = running, None, None, 0
                alerted = helped = False
            if limit == 0:
                continue
            if rate is None:
                missing += 1
                if missing > 5:
                    high_since, above, alerted, helped = None, 0, False, False
                continue
            missing = 0
            if high_since is None:
                above = max(0, above + (1 if rate > limit else -3)) if now else 0
                if above < 25:
                    continue
                high_since, below = now, 0
            else:
                below = below + 1 if rate <= limit - (5 if running else 10) else 0
                if below >= 10:
                    if running and alerted:
                        alerts.append([now, 'good pace'])
                    high_since, above, alerted, helped = None, 0, False, False
                    continue
                if not running and not helped and now - max(high_since, moved) >= 300:
                    helped, last_alert = True, now
                    alerts.append([now, 'help'])
                    continue
                if helped or (alerted and not running):
                    continue
            if last_alert is not None and now - last_alert < (180 if running else 600):
                continue
            last_alert, alerted = now, True
            kind = 'ease off' if now - moved < 300 else 'rest'
            alerts.append([now, 'slow down' if running else kind])
    return alerts
