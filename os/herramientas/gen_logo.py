#!/usr/bin/env python3
"""LOGO.BIN desde logo.hex (datos del logo de arranque «老番N8中文版», muestra aprobada
boot-logo-sample.png: 242 tiles únicos, paletas y nametable; formato en opciones.s logo_boot).
El .hex es texto para que el repo viaje como texto; esto lo pasa a binario."""
import pathlib, sys
src = pathlib.Path(sys.argv[1]); dst = pathlib.Path(sys.argv[2])
data = bytes.fromhex(''.join(src.read_text().split()))
assert data[:4] == b'N8LG' and data[4] == 1, 'cabecera LOGO mala'
tiles = data[5]
assert len(data) == 14 + tiles * 16 + 1024, f'tamaño LOGO malo: {len(data)}'
dst.write_bytes(data)
print(f'LOGO.BIN: {len(data)} bytes, {tiles} tiles')
