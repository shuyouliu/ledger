import json
import sys

p = r'.sign\release\release.p7b'
b = open(p, 'rb').read()
print('p7b size', len(b))

best = None
i = b.find(b'{')
while i != -1:
    try:
        obj, end = json.JSONDecoder().raw_decode(b[i:].decode('utf-8', 'ignore'))
        if isinstance(obj, dict) and ('bundle-name' in obj or 'type' in obj):
            best = obj
            break
    except Exception:
        pass
    i = b.find(b'{', i + 1)

if best is None:
    print('no profile json found')
    sys.exit(0)

print('KEYS', list(best.keys()))
for k in ['type', 'bundle-name', 'app-identifier', 'app-distribution-type',
          'distribution-type', 'apl', 'uuid', 'profile-name', 'validity', 'issuer']:
    if k in best:
        v = best[k]
        s = json.dumps(v, ensure_ascii=False) if isinstance(v, (dict, list)) else str(v)
        print(k, '=', s[:400])
print('--- full (trim) ---')
print(json.dumps(best, ensure_ascii=False)[:1500])
