#!/usr/bin/env python3
"""Generate EDFC/FIX.BIN: mirroring corrections for 56 clean dumps whose iNES
header mirroring bit is wrong (header scan report, section 1).

Entry (8 bytes): CRC32 of first 2 KiB of PRG (little-endian), guard
prg16/chr8/l_cfg (header byte6 & $1B, original wrong value), fix byte
(bit7 = mirroring correction present, bit0 = target mirroring).
Header (8 bytes): "N8FX", version 1, count, checksum (sum of entry bytes
& $FF), reserved 0. Padded to one 512-byte sector.

Validation: every ROM in the collection is keyed the same way; an entry is
dropped if any other ROM (not itself / not an identical-header duplicate of
a listed game needing the same fix) shares its key. Already-fixed copies
have a different l_cfg guard, so they never match at runtime.

Usage: gen_fix.py <collection_dir> <report.md> <out FIX.BIN>
Prints a JSON summary. ROMs are only read, never copied out.
"""
import json, pathlib, re, struct, sys, zlib

def key_of(path):
    with open(path, 'rb') as f:
        hdr = f.read(16)
        if len(hdr) < 16 or hdr[:4] != b'NES\x1a':
            return None
        prg16, chr8, b6 = hdr[4], hdr[5], hdr[6]
        if b6 & 4:  # trainer
            f.seek(512, 1)
        prg = f.read(2048)
    if len(prg) < 2048:
        return None
    crc = zlib.crc32(prg) & 0xFFFFFFFF
    return (crc, prg16, chr8, b6 & 0x1B)

def main():
    coll, report, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    rows = []
    in_sec = False
    for line in report.read_text(encoding='utf-8').splitlines():
        if line.startswith('## 1.'):
            in_sec = True; continue
        if in_sec and line.startswith('## '):
            break
        m = re.match(r'\| (.+?\.nes) \| (\d+) \| ([HV]) \| ([HV]) \|', line)
        if in_sec and m:
            rows.append((m.group(1), int(m.group(2)), m.group(3), m.group(4)))
    assert len(rows) == 56, f'expected 56 rows, got {len(rows)}'

    # key every ROM in the collection
    by_key = {}
    total = 0
    for p in coll.rglob('*.nes'):
        k = key_of(p)
        if k is None:
            continue
        total += 1
        by_key.setdefault(k, []).append(p.name)

    entries, dropped, missing, covered = [], [], [], []
    wanted = {}
    for name, mapper, cur, correct in rows:
        p = coll / name
        if not p.exists():
            hits = list(coll.rglob(name))
            if not hits:
                missing.append(name); continue
            p = hits[0]
        k = key_of(p)
        assert k, name
        # sanity: header mirroring matches report current value
        assert (k[3] & 1) == (1 if cur == 'H' else 0), (name, cur, k)
        target = 1 if correct == 'H' else 0
        assert target != (k[3] & 1)
        wanted.setdefault(k, []).append((name, target))

    for k, games in wanted.items():
        targets = {t for _, t in games}
        others = [n for n in by_key.get(k, []) if n not in {g for g, _ in games}]
        # Same-title variants ([b]/[o]/[a]/[p]/translations/hacks of the same
        # game) share the key AND the wrong header guard: the same flip is
        # correct for them, so they are covered, not collisions. A different
        # title sharing the key would drop the entry.
        def base(n):
            n = re.sub(r'\[[^]]*\]', '', n)
            b = n.split(' (')[0].strip().lower()
            # hacks of a listed game under a new title: same board, same flip
            return {'millipede 2000': 'millipede',
                    'pac-man 3': 'ms. pac-man',
                    'pac-man 3 by dahrk diaz': 'ms. pac-man'}.get(b, b)
        foreign = [n for n in others if base(n) not in {base(g) for g, _ in games}]
        if foreign:
            dropped.append({'games': [g for g, _ in games], 'others': foreign})
            continue
        if others:
            covered.extend(others)
        if len(targets) > 1:
            dropped.append({'games': [g for g, _ in games], 'others': others})
            continue
        crc, prg16, chr8, cfg = k
        entries.append(struct.pack('<IBBBB', crc, prg16, chr8, cfg, 0x80 | targets.pop()))

    entries.sort()
    body = b''.join(entries)
    hdr = b'N8FX' + bytes([1, len(entries), sum(body) & 0xFF, 0])
    blob = (hdr + body).ljust(512, b'\x00')
    out.write_bytes(blob)
    print(json.dumps({'collection_keyed': total, 'listed': len(rows),
                      'entries': len(entries), 'dropped': dropped,
                      'missing': missing, 'variants_covered': len(covered), 'bytes': len(blob)}, ensure_ascii=False))

if __name__ == '__main__':
    main()
