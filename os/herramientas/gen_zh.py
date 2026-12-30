#!/usr/bin/env python3
"""gen_zh.py TABLA.md BDF — Genera los datos chinos de TrashFW-N8 (solo se corre a mano, no en el build).

Lee la tabla de traducción de Syste (N8-繁中介面譯字表.md, fuera del repo: su redacción manda, no se toca) y la
fuente Fusion Pixel 12px Mono zh_HK en BDF (TakWolf, SIL OFL 1.1; la licencia va en os/LICENSE-fusion-pixel.txt)
y escribe, junto a este script (os/):

  textos_zh.json   {id: texto} para los 120 ids de textos.json + «extra» con los textos fijos de otras pantallas
                   (opciones RESET, aviso Game Genie, chip FDS, banco y NSF para fases siguientes) y «chars»,
                   los caracteres anchos en orden de primera aparición (su índice es el de la codificación).
  zh_glyphs.bin    un glifo de 16x16 a 1 bit por carácter de «chars», en el mismo orden: 16 filas de 2 bytes.
                   El glifo de 12 px va dentro de la celda de 16 (x = 2 + BBX.x, línea base en y = 12).

El build (herramientas/textos.py) codifica los textos con esos índices y monta EDFC/ZH.BIN con zh_glyphs.bin.
"""
import json, pathlib, re, sys

# Textos fijos fuera de textos.json: clave -> (inglés en la tabla, sufijo que se añade al codificar).
EXTRA = [
    ('rst_label', 'RESET restarts game', ''),
    ('rst_desc', 'Hold RESET 3 s: to the menu', ''),
    ('gg_title', 'Cheats: ', ' '),
    ('gg_applied', 'applied', ''),
    ('gg_notfound', 'not found', ''),
    ('gg_invalid', 'invalid', ''),
    ('gg_help1', 'Up/Down  A: on/off', ''),
    ('gg_help2', 'Start: launch  B: back', ''),
    ('gg_aviso_on', 'Cheats on: #', ''),
    ('gg_aviso_inv', 'Invalid: #', ''),
    ('gg_none', 'No cheats in the file', ''),
    ('vol_fds', None, ''),            # la fila de chips: «磁碟機» (ver abajo)
    ('banco_tit', 'Modo banco', '  '),
    ('banco_fin', 'Lista terminada', ''),
    ('banco_ayuda', 'Start lanzar ◀▶ otra B menú', ''),
    ('banco_noarch', 'No encuentro el archivo', ''),
    ('nsf_tit', 'OPENFIRMWARE - NSF PLAYER', ''),
    ('nsf_title', 'TITLE:', ''),
    ('nsf_author', 'AUTHOR:', ''),
    ('nsf_copy', 'COPYRIGHT:', ''),
    ('nsf_track', 'TRACK', ''),
    ('nsf_auto', 'Auto', ''),
    ('nsf_a_track', 'track', ''),
    ('nsf_a_advance', 'advance', ''),
    ('nsf_a_pause', 'pause', ''),
    ('nsf_a_restart', 'restart', ''),
    ('nsf_a_menu', 'back to menu', ''),
    ('nsf_off', 'off', ''),
]


def filas_tabla(texto):
    """Filas de datos de la tabla markdown: [(inglés, chino)] en orden, sin cabeceras ni separadores."""
    filas = []
    for linea in texto.splitlines():
        if not linea.startswith('|') or '---' in linea:
            continue
        celdas = [c.strip() for c in linea.strip().strip('|').split('|')]
        if len(celdas) < 2 or celdas[0] in ('英文原文', '原文'):
            continue
        filas.append((celdas[0], celdas[1]))
    return filas


def norm(s):
    return re.sub(r'\s+', ' ', s).strip().lower()


def parse_bdf(ruta, queridos):
    """{codepoint: (bbx, filas)} solo para los caracteres pedidos."""
    glifos = {}
    enc = bbx = filas = None
    for linea in open(ruta, encoding='utf-8', errors='ignore'):
        linea = linea.strip()
        if linea.startswith('ENCODING '):
            enc = int(linea.split()[1])
        elif linea.startswith('BBX '):
            bbx = tuple(map(int, linea.split()[1:5]))
        elif linea == 'BITMAP':
            filas = []
        elif linea == 'ENDCHAR':
            if enc in queridos and filas is not None:
                glifos[enc] = (bbx, filas)
            enc = filas = None
        elif filas is not None and linea:
            filas.append(int(linea, 16))
    return glifos


def glifo16(bbx, filas):
    """Bitmap BDF (12 px) -> 32 bytes: celda 16x16, 16 filas de 2 bytes, 1 bit por píxel."""
    w, h, xoff, yoff = bbx
    celda = [[0] * 16 for _ in range(16)]
    y0 = 12 - (yoff + h)                # línea base en y = 12
    bits = 16 if w > 8 else 8
    for ry, fila in enumerate(filas):
        for rx in range(w):
            if fila >> (bits - 1 - rx) & 1:
                x, y = 2 + xoff + rx, y0 + ry
                if 0 <= x < 16 and 0 <= y < 16:
                    celda[y][x] = 1
    out = bytearray()
    for fila in celda:
        for mitad in (0, 8):
            b = 0
            for i in range(8):
                b = b << 1 | fila[mitad + i]
            out.append(b)
    return bytes(out)


def ancho(s):
    return sum(2 if ord(c) > 0x2E7F else 1 for c in s)


def main():
    tabla_ruta, bdf_ruta = sys.argv[1], sys.argv[2]
    aqui = pathlib.Path(__file__).resolve().parent.parent      # os/
    filas = filas_tabla(pathlib.Path(tabla_ruta).read_text(encoding='utf-8'))
    entradas = json.loads((aqui / 'textos.json').read_text(encoding='utf-8'))

    # Emparejar por el inglés, consumiendo duplicados en orden de tabla.
    por_en = {}
    for en, zh in filas:
        por_en.setdefault(norm(en), []).append(zh)
    textos = {}
    for e in entradas:
        cola = por_en.get(norm(e['en']), [])
        if not cola:
            sys.exit(f"sin traducción para {e['id']}: {e['en']!r}")
        textos[e['id']] = cola.pop(0)
    # m27 era «Missing EDFC/LANG.BIN»: en TrashFW el archivo de glifos es ZH.BIN (mismo texto, otro nombre).
    textos['m27'] = textos['m27'].replace('LANG.BIN', 'ZH.BIN')

    extra = {}
    for clave, en, sufijo in EXTRA:
        if clave == 'vol_fds':
            extra[clave] = '磁碟機'
            continue
        cola = por_en.get(norm(en), [])
        if not cola:
            sys.exit(f"sin traducción extra {clave}: {en!r}")
        extra[clave] = cola.pop(0) + sufijo

    chars = []
    for s in list(textos.values()) + list(extra.values()):
        for c in s:
            if ord(c) > 0x2E7F and c not in chars:
                chars.append(c)
    glifos = parse_bdf(bdf_ruta, {ord(c) for c in chars})
    faltan = [c for c in chars if ord(c) not in glifos]
    if faltan:
        sys.exit('caracteres sin glifo en la BDF: ' + ''.join(faltan))

    datos = {'chars': ''.join(chars), 'textos': textos, 'extra': extra}
    (aqui / 'textos_zh.json').write_text(
        json.dumps(datos, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    (aqui / 'zh_glyphs.bin').write_bytes(b''.join(glifo16(*glifos[ord(c)]) for c in chars))
    print(f"{len(textos)} textos, {len(extra)} extra, {len(chars)} caracteres anchos, "
          f"zh_glyphs.bin {32 * len(chars)} bytes")


if __name__ == '__main__':
    main()
