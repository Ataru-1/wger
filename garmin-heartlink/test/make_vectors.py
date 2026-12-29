"""Writes vectors.json from model.py. The expected alerts and trends are written by hand."""

# Standard Library
import json
import pathlib
import random

# Third Party
import model


rng = random.Random(7)
some = lambda n: bytes(rng.randrange(256) for _ in range(n))  # noqa: E731

codes = []
for code in ('k7m2p9xw4tq8rb5nh3cd', 'A-long_shared-Code_123', 'zzzzzzzzzzabcdef0123456789'):
    secret = model.friend_secret(code)
    root = model.radio_root(secret)
    codes.append(
        {'code': code, 'root': root.hex(), 'room': model.server_room(secret)}
        | {'serverRoot': model.server_root(secret).hex()}
    )

packets = []
for counter in (0, 1, 255, 256, 770, 12345, 32767):
    root, sender, receiver = some(32), some(7), some(7)
    kind = counter % 4
    high, low = ((counter % 8, 8), 0x4AC3) if kind == model.NAME else (rng.randrange(25, 251), 240)
    value = model.message(kind, high, low)
    packet = model.seal(root, sender, receiver, counter, value)
    packets.append(
        {'root': root.hex(), 'sender': sender.hex(), 'receiver': receiver.hex()}
        | {'counter': counter, 'message': value, 'packet': packet.hex()}
    )


full = {
    'salt': some(8).hex(),
    'counter': 0x01020384,
    'echoSalt': some(8).hex(),
    'echoCounter': 0x7FFFFFFF,
    'rate': 250,
    'pace': 240,
    'tapId': 255,
    'tapRate': 143,
    'ackId': 254,
    'number': 65535,
    'namePart': 0,
    'nameParts': 0,
    'extra': [240, 24] * 7,
}
empty = {k: 0 for k in full} | {'salt': '00' * 8, 'echoSalt': 'ff' * 8, 'extra': [0] * 14}
name = {'namePart': 3, 'nameParts': 4, 'extra': list('Zoë'.encode().ljust(14, b'\0'))}
typical = full | {'counter': 7, 'echoCounter': 6, 'tapId': 0, 'tapRate': 0} | name
envelopes = []
for mail in (full, empty, typical):
    root, sender_id, iv = some(32), some(8).hex(), some(16)
    blob = model.envelope(root, sender_id, iv, mail)
    envelopes.append(
        {'root': root.hex(), 'sender': sender_id, 'iv': iv.hex(), 'mail': mail, 'blob': blob}
    )


def days(first, values):
    return {first + i: v for i, v in enumerate(values) if v}


wave = [0, 1, -1, 2, -2, 1, 0]
trends = [
    ['nothing', {}, ['needs', 21]],
    ['one day', days(1000, [60]), ['needs', 20]],
    ['ten days', days(991, [60] * 10), ['needs', 11]],
    ['no change', days(959, [60 + wave[i % 7] for i in range(42)]), ['steady', 0]],
    ['small change', days(959, [60] * 28 + [59] * 14), ['steady', 0]],
    ['lower', days(959, [62 + w for w in wave * 4] + [58 + w for w in wave * 2]), ['lower', 4]],
    ['higher', days(959, [58] * 28 + [61] * 14), ['higher', 3]],
    ['noise', days(959, [50, 74] * 14 + [54, 74] * 7), ['steady', 0]],
    ['gaps', days(959, [64, 0, 0] * 9 + [0] + [60, 0] * 7), ['lower', 4]],
    ['too many gaps', days(959, [64, 0, 0] * 9 + [0] + [60, 0, 0] * 4), ['needs', 5]],
    ['old values only', days(800, [60] * 40), ['needs', 21]],
]

# seconds, rate, running, moving
RUN, REST = 172, 120
alerts = [
    ['steady run', RUN, [[600, 160, True, True]], []],
    ['too fast', RUN, [[60, 160, True, True], [40, 180, True, True]], [[84, 'slow down']]],
    ['spikes', RUN, [[20, 160, True, True], [3, 200, True, True]] * 20, []],
    [
        'slows down again',
        RUN,
        [[41, 180, True, True], [30, 165, True, True]],
        [[25, 'slow down'], [50, 'good pace']],
    ],
    [
        'stays too fast',
        RUN,
        [[400, 180, True, True]],
        [[25, 'slow down'], [205, 'slow down'], [385, 'slow down']],
    ],
    [
        'around the limit',
        RUN,
        [[41, 180, True, True]] + [[5, 170, True, True], [5, 174, True, True]] * 10,
        [[25, 'slow down']],
    ],
    ['short gaps', RUN, [[11, 180, True, True], [4, None, True, True]] * 3, [[33, 'slow down']]],
    ['long gap', RUN, [[21, 180, True, True], [20, None, True, True], [20, 180, True, True]], []],
    ['off', 0, [[900, 220, True, True]], []],
    ['calm', REST, [[900, 80, False, False]], []],
    ['high at rest', REST, [[60, 135, False, False]], [[25, 'rest']]],
    ['after stairs', REST, [[30, 100, False, True], [60, 130, False, False]], [[54, 'ease off']]],
    [
        'stays high at rest',
        REST,
        [[900, 135, False, False]],
        [[25, 'rest'], [325, 'help']],
    ],
    ['stays high but walking', REST, [[900, 135, False, True]], [[25, 'ease off']]],
    [
        'not again soon',
        REST,
        [[60, 135, False, False], [60, 90, False, False], [60, 135, False, False]],
        [[25, 'rest']],
    ],
    [
        'again later',
        REST,
        [[60, 135, False, False], [700, 90, False, False], [60, 135, False, False]],
        [[25, 'rest'], [784, 'rest']],
    ],
]

data = {
    'codes': codes,
    'packets': packets,
    'envelopes': envelopes,
    'trends': [
        {
            'name': name,
            'today': 1000,
            'log': [x for item in log.items() for x in item],
            'is': result,
        }
        for name, log, result in trends
    ],
    'alerts': [
        {'name': name, 'limit': limit, 'phases': phases, 'is': result}
        for name, limit, phases, result in alerts
    ],
}
path = pathlib.Path(__file__).with_name('vectors.json')
path.write_text(json.dumps(data, indent=1) + '\n')
