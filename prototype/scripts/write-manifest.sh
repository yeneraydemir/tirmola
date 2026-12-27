#!/usr/bin/env bash
# data/*.pmtiles için manifest.json üretir (dosya, boyut, SHA-256, sürüm).
source "$(dirname "$0")/env.sh"
cd "$DATA"
python3 - <<'PY'
import hashlib, json, os, glob, datetime
out = []
for f in sorted(glob.glob('*.pmtiles')):
    h = hashlib.sha256()
    with open(f, 'rb') as fh:
        for chunk in iter(lambda: fh.read(8 << 20), b''): h.update(chunk)
    out.append({'file': f, 'size': os.path.getsize(f), 'sha256': h.hexdigest(),
                'version': datetime.datetime.fromtimestamp(os.path.getmtime(f)).strftime('%Y%m%d')})
json.dump(out, open('manifest.json.tmp', 'w'), indent=2)
os.replace('manifest.json.tmp', 'manifest.json')
print(json.dumps(out, indent=2))
PY
