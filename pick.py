# The newest iPhone this Mac has: prints its id, then its name and iOS.
import json
import re
import sys

best = None
for runtime, phones in json.load(sys.stdin)['devices'].items():
    ios = re.search(r'iOS-(\d+)-(\d+)', runtime)
    if not ios:
        continue
    for phone in phones:
        name = re.fullmatch(r'iPhone (\d+)', phone['name'])
        if name and phone.get('isAvailable', True):
            rank = (int(ios[1]), int(ios[2]), int(name[1]))
            if best is None or rank > best[0]:
                best = (rank, phone['udid'], f"{phone['name']}, iOS {ios[1]}.{ios[2]}")
if best is None:
    sys.exit('This Mac has no iPhone to test with.')
print(best[1])
print(best[2], file=sys.stderr)
