import glob, re, difflib

def get(f):
    txt = open(f, encoding='utf-8').read().replace('\r\n', '\n')
    joined = txt.replace('^\n', ' ')
    lines = [l.strip() for l in joined.split('\n') if 'winws.exe' in l]
    return lines[0]

def segments(cmd):
    return re.split(r'\s+--new\s+', cmd)

def tokens(seg):
    return re.findall(r'"[^"]*"|\S+', seg)

def key_info(toks):
    info = {}
    for t in toks:
        if t.startswith('--dpi-desync='):
            info['desync'] = t
        elif t.startswith('--dpi-desync-repeats='):
            info['repeats'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-fooling='):
            info['fooling'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-cutoff='):
            info['cutoff'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-fake-tls='):
            info.setdefault('fake-tls', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-http='):
            info.setdefault('fake-http', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-quic='):
            info.setdefault('fake-quic', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-discord='):
            info.setdefault('fake-discord', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-stun='):
            info.setdefault('fake-stun', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-unknown-udp='):
            info.setdefault('fake-unknown-udp', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fake-unknown='):
            info.setdefault('fake-unknown', []).append(t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"',''))
        elif t.startswith('--dpi-desync-fakedsplit-pattern='):
            info['fakedsplit-pattern'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-hostfakesplit-mod='):
            info['hostfakesplit-mod'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-split-seqovl='):
            info['split-seqovl'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-split-pos='):
            info['split-pos'] = t.split('=',1)[1]
        elif t.startswith('--dpi-desync-split-seqovl-pattern='):
            info['split-seqovl-pattern'] = t.split('=',1)[1].replace('\"%BIN%','BIN:').replace('\"','')
        elif t.startswith('--filter-'):
            info.setdefault('filters', []).append(t)
        elif t.startswith('--hostlist'):
            info.setdefault('hostlists', []).append(t)
        elif t.startswith('--ipset'):
            info.setdefault('ipsets', []).append(t)
        elif t == '--new':
            pass
        elif t == '--dpi-desync-any-protocol=1':
            info['any-protocol'] = True
        elif t == '--dpi-desync-fake-tls-mod=none':
            info['fake-tls-mod'] = 'none'
        elif t.startswith('--dpi-desync-fake-tls-mod='):
            info['fake-tls-mod'] = t.split('=',1)[1]
        elif t == '--new':
            pass
    return info

ref = get('general.bat')
ref_segs = segments(ref)
ref_info = [key_info(tokens(s)) for s in ref_segs]

for f in sorted(glob.glob('general*.bat')):
    if f == 'general.bat':
        continue
    txt = get(f)
    segs = segments(txt)
    infos = [key_info(tokens(s)) for s in segs]
    # Only print segments that differ
    diff_segs = []
    for i in range(max(len(segs), len(ref_segs))):
        if i >= len(segs):
            diff_segs.append((i, 'MISSING (ref has seg %d)' % i))
            continue
        if i >= len(ref_segs):
            diff_segs.append((i, 'EXTRA: %s' % ' '.join(tokens(segs[i]))))
            continue
        if re.sub(r'["\s]', '', str(infos[i])) != re.sub(r'["\s]', '', str(ref_info[i])):
            diff_segs.append((i, infos[i]))
    if not diff_segs:
        print(f'{f}: NO DIFFERENCES')
        continue
    print('=' * 100)
    print(f)
    for i, s in diff_segs:
        if isinstance(s, str):
            print(f'  seg {i}: {s[:300]}')
            continue
        r = ref_info[i]
        lines = []
        for k in sorted(set(list(s) + list(r))):
            if s.get(k) != r.get(k):
                lines.append(f'{k}: ref={r.get(k)!r} -> {s.get(k)!r}')
        print(f'  seg {i}:')
        for l in lines:
            print('    ' + l[:400])
