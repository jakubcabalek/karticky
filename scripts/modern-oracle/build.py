import csv, gzip, json, sys, unicodedata
csvp, gzp, outp = sys.argv[1:4]
data = json.load(gzip.open(gzp))['data']
def norm(s): return unicodedata.normalize('NFKD', s).encode('ascii','ignore').decode().lower().strip()
idx = {}
for k in data: idx.setdefault(norm(k), k)
for k, v in data.items():
    for f in v:
        if f.get('faceName'): idx.setdefault(norm(f['faceName']), k)
        if f.get('asciiName'): idx.setdefault(norm(f['asciiName']), k)
names = [r['name'] for r in csv.DictReader(open(csvp, encoding='utf-8'))]
out, missing, fuzzy = [], [], []
for n in names:
    k = n if n in data else idx.get(norm(n))
    if k is None and ' // ' in n: k = idx.get(norm(n.split(' // ')[0]))
    if k is None: missing.append(n); continue
    if k != n: fuzzy.append((n, k))
    faces, seen = [], set()
    for f in sorted(data[k], key=lambda f: f.get('side') or 'a'):
        s = f.get('side') or 'a'
        if s in seen: continue
        seen.add(s); faces.append(f)
    f0 = faces[0]
    e = {'n': n,
         't': ' // '.join(f.get('type','') for f in faces),
         'm': ' // '.join(f.get('manaCost','') for f in faces) if any(f.get('manaCost') for f in faces) else '',
         'o': '\n//\n'.join(f.get('text','') for f in faces)}
    for key, src in (('p','power'),('h','toughness'),('l','loyalty')):
        if f0.get(src) is not None: e[key] = f0[src]
    out.append(e)
json.dump(out, open(outp,'w',encoding='utf-8'), ensure_ascii=False, separators=(',',':'))
print('names', len(names), 'written', len(out), 'missing', len(missing), 'renamed', len(fuzzy))
print('MISSING', missing[:50]); print('RENAMED', fuzzy[:20])
