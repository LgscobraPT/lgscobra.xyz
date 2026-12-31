import base64, sys, os, re
log, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
parts = {}
for line in open(log, encoding='utf-8', errors='replace'):
    m = re.search(r'B64 (\S+) (\S+)', line)
    if m: parts.setdefault(m[1], []).append(m[2])
for name, chunks in parts.items():
    open(os.path.join(out, os.path.basename(name) + '.jpg'), 'wb').write(base64.b64decode(''.join(chunks)))
print(sorted(parts))
