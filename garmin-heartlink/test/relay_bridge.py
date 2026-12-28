"""Runs the real relay for the simulated watches: one JSON line in, one out. The clock is theirs."""

# Standard Library
import json
import pathlib
import sys


sys.path.insert(0, str(pathlib.Path(__file__).parent.parent / 'server'))
sys.dont_write_bytecode = True

# Third Party
import server  # noqa: E402


clock = [0.0]
relay = server.Relay(lambda: clock[0])
for line in sys.stdin:
    now, body = json.loads(line)
    clock[0] = now / 1000
    try:
        relay.check_global_rate()
        answer = [200, relay.sync(body)]
    except server.ApiError as error:
        answer = [error.status, {'error': error.message}]
    print(json.dumps(answer), flush=True)
