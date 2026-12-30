#!/usr/bin/env python3
"""textos.py textos.json SALIDA/ — Genera los textos de TrashFW-N8: un solo idioma, chino tradicional (zh-Hant).

TrashFW-N8 es la versión en chino del OpenFirmware (ver README): sin selector de idioma ni LANG.BIN. La redacción es de
Syste (su tabla de traducción) y vive en os/textos_zh.json, generado a mano con herramientas/gen_zh.py desde su tabla y
la fuente Fusion Pixel 12px Mono zh_HK (TakWolf, SIL OFL 1.1; licencia en os/LICENSE-fusion-pixel.txt). Este script
comprueba que cada texto cabe en su `max` (columnas: un carácter chino son 2) y escribe en SALIDA/:

  textos_ids.inc   constantes de ca65: T_<ID> = desplazamiento en la tabla de punteros del bloque (2 bytes por texto),
                   IDIOMA_TAM (bytes del bloque), ZH_N (glifos chinos) y ZH_SEC (sectores de ZH.BIN)
  idioma_en.bin    el bloque chino (el nombre del archivo es herencia: va dentro de OS.BIN, idioma.s: segmento IDIOMA)
  zh_strings.inc   los textos fijos de otras pantallas («extra» de textos_zh.json) como etiquetas zh_<clave>, ya codificados
  ZH.BIN           EDFC/ZH.BIN: los glifos chinos de 16x16 (ver abajo)

Codificación de los textos (1 byte = 1 columna, como siempre; src/zh16.s dibuja):
  $20-$7E  ASCII, 1 columna (glifo de 8x16)
  $81 ▶, $85 …, $8D ◀, $8F █  (los códigos de siempre, 1 columna)
  carácter chino nº i (índice en «chars» de textos_zh.json): 2 bytes y 2 columnas, $C0|(i>>5) y $A0|(i&31)
Los nombres de archivo siguen en ASCII (los caracteres no ASCII salen «?»).

Bloque de idioma: tabla de punteros (un desplazamiento de 16 bits, desde el principio del bloque, por texto, en el orden
de los ids) y las cadenas de 0 terminado. Orden de la tabla: m0 (vacío), m1-m29 (mensajes: el número L_* / M_* de
os.inc), a0 (vacío), a1-a29 (su ayuda) y después el resto de ids en el orden del JSON.

EDFC/ZH.BIN: sector 0 = cabecera («N8ZH», versión 1, nº de glifos de 16 bits, suma de los glifos de 16 bits) y después
los glifos de os/zh_glyphs.bin (16 filas de 2 bytes por glifo, en el orden de «chars»), relleno hasta sector entero.
El OS lo carga en el banco 7 de la PRG-RAM al entrar al menú (zh16.s: zh_cargar); si falta, el menú sigue con cuadros."""
import json, pathlib, struct, sys

SIMBOLOS = {'▶': 0x81, '…': 0x85, '◀': 0x8D, '█': 0x8F}


def ordenar(entradas):
    """Los ids en el orden de la tabla y los textos: m0, m1-m29, a0, a1-a29 (con huecos vacíos), resto."""
    por_id = {e['id']: e for e in entradas}
    vacio = {'max': 0, 'sufijo': ''}
    nm = max(int(i[1:]) for i in por_id if i[0] == 'm' and i[1:].isdigit())
    orden = []
    for letra in 'ma':
        for n in range(nm + 1):
            i = f'{letra}{n}'
            orden.append(por_id.get(i, dict(vacio, id=i)))
    resto = [e for e in entradas if not (e['id'][0] in 'ma' and e['id'][1:].isdigit())]
    return orden + resto, nm


def main():
    aqui = pathlib.Path(__file__).resolve().parent.parent      # os/
    entradas = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding='utf-8'))
    salida = pathlib.Path(sys.argv[2])
    salida.mkdir(parents=True, exist_ok=True)
    zh = json.loads((aqui / 'textos_zh.json').read_text(encoding='utf-8'))
    chars, textos, extra = zh['chars'], zh['textos'], zh['extra']
    errores = []
    ids = [e['id'] for e in entradas]
    if len(set(ids)) != len(ids):
        errores.append('ids repetidos')
    orden, nm = ordenar(entradas)
    if len(orden) * 2 > 254:
        errores.append(f'{len(orden)} textos: la tabla no cabe en 256 bytes (se indexa con X)')

    def codificar(i, texto):
        b = bytearray()
        for c in texto:
            if c in chars:
                k = chars.index(c)
                b += bytes([0xC0 | (k >> 5), 0xA0 | (k & 31)])
            elif c in SIMBOLOS:
                b.append(SIMBOLOS[c])
            elif 0x20 <= ord(c) <= 0x7E:
                b.append(ord(c))
            else:
                errores.append(f'{i}: «{c}» no está en «chars» ni es ASCII')
        return bytes(b)

    def ancho(texto):
        return sum(2 if c in chars else 1 for c in texto)

    tabla = bytearray()
    cadenas = bytearray()
    vistos = {}
    base = len(orden) * 2
    for e in orden:
        # Sin selector de idioma (o_idi/o_len/o_les/o_lpt) y, en la fase 1, controles y acerca de siguen en inglés
        # a 8 px (opciones.s): sus textos chinos no van en el bloque (los glifos sí están en ZH.BIN, para la fase 2).
        texto = '' if e['id'] in ('o_idi', 'o_len', 'o_les', 'o_lpt') or \
            (len(e['id']) > 1 and e['id'][0] in 'cd' and (e['id'][1].isdigit() or e['id'][1] == '_')) \
            else textos.get(e['id'], '')
        if e['id'] in textos and ancho(texto) > e['max']:
            errores.append(f'{e["id"]}: «{texto}» mide {ancho(texto)} columnas y caben {e["max"]}')
        cod = codificar(e['id'], texto)
        if cod not in vistos:
            vistos[cod] = base + len(cadenas)
            cadenas += cod + b'\0'
        tabla += struct.pack('<H', vistos[cod])
    bloque = bytes(tabla + cadenas)
    if errores:
        sys.exit('textos_zh.json no es válido:\n  ' + '\n  '.join(errores))

    glifos = bytes.fromhex((aqui / 'zh_glyphs.hex').read_text())
    if len(glifos) != 32 * len(chars):
        sys.exit(f'zh_glyphs.bin mide {len(glifos)} y «chars» tiene {len(chars)} caracteres')
    zh_sec = 1 + (len(glifos) + 511) // 512
    cab = b'N8ZH' + bytes([1, 0]) + struct.pack('<HH', len(chars), sum(glifos) & 0xFFFF)
    zhbin = cab.ljust(512, b'\0') + glifos.ljust((zh_sec - 1) * 512, b'\0')

    inc = ['; textos_ids.inc — GENERADO por herramientas/textos.py desde textos.json + textos_zh.json: no se edita.',
           f'IDIOMA_TAM  = {len(bloque)}                ; bytes del bloque chino (va dentro de OS.BIN)',
           f'ZH_N        = {len(chars)}                  ; glifos chinos en EDFC/ZH.BIN',
           f'ZH_SEC      = {zh_sec}                   ; sectores de EDFC/ZH.BIN (cabecera + glifos)',
           f'T_N         = {len(orden)}                  ; textos del bloque',
           '; el texto del mensaje n está en T_M0 + 2 * n (T_M0 = 0) y su ayuda en T_A0 + 2 * n']
    for k, e in enumerate(orden):
        inc.append(f'T_{e["id"].upper():<10} = {2 * k}')
    (salida / 'textos_ids.inc').write_text('\n'.join(inc) + '\n')
    (salida / 'idioma_en.bin').write_bytes(bloque)
    (salida / 'ZH.BIN').write_bytes(zhbin)

    # Un .inc por consumidor (cada overlay solo lleva sus textos: el espacio es justo)
    grupos = {'zh_strings.inc': lambda c: not c.startswith(('gg_', 'banco_', 'nsf_')),
              'zh_gg.inc': lambda c: c.startswith('gg_'),
              'zh_banco.inc': lambda c: c.startswith('banco_')}
    for archivo, vale in grupos.items():
        lineas = [f'; {archivo} — GENERADO por herramientas/textos.py desde textos_zh.json («extra»): no se edita.',
                  '; Textos fijos de otras pantallas, ya codificados (chino = 2 bytes / 2 columnas; ver textos.py).']
        for clave, texto in extra.items():
            if not vale(clave):
                continue
            cod = codificar(clave, texto)
            lineas.append(f'zh_{clave}: .byte ' + ', '.join(f'${b:02X}' for b in cod + b'\0')
                          + f'   ; {texto}')
        (salida / archivo).write_text('\n'.join(lineas) + '\n')
    if errores:
        sys.exit('textos_zh.json no es válido:\n  ' + '\n  '.join(errores))
    print(f'textos: {len(orden)} textos en chino, bloque de {len(bloque)} bytes, '
          f'ZH.BIN {len(zhbin)} bytes ({len(chars)} glifos)')


if __name__ == '__main__':
    main()
