; idioma.s — textos del OS: un solo idioma, chino tradicional (TrashFW-N8). GPL-3.0-or-later.
;
; Todos los textos que se ven en pantalla viven en un bloque (herramientas/textos.py lo genera desde textos.json +
; textos_zh.json): una tabla de punteros (desplazamientos de 16 bits desde el principio del bloque, 2 bytes por texto) y
; las cadenas de 0 terminado, codificadas como dice textos.py (ASCII 1 byte/columna; chino 2 bytes/2 columnas). El
; bloque va dentro de OS.BIN (segmento IDIOMA): TrashFW es solo en chino, sin selector ni LANG.BIN. El código pide cada
; texto por su desplazamiento en la tabla (T_* de textos_ids.inc): `ldx #T_RAIZ` y txt_src (o txt_ptr), que deja su
; dirección en `src` (o `ptr`). Los glifos chinos están en EDFC/ZH.BIN y los carga zh16.s.

        .setcpu "6502"
        .include "os.inc"
        .include "textos_ids.inc"

        .export txt_src, txt_ptr, ranura
        .importzp src, ptr

        .segment "CODE"

; X = desplazamiento del texto (T_*) -> src = su dirección en el bloque. No toca X ni Y.
txt_src:
        lda     ranura,x
        clc
        adc     #<ranura
        sta     src
        lda     ranura+1,x
        adc     #>ranura
        sta     src+1
        rts

; Igual, en ptr.
txt_ptr:
        lda     ranura,x
        clc
        adc     #<ranura
        sta     ptr
        lda     ranura+1,x
        adc     #>ranura
        sta     ptr+1
        rts

        .segment "IDIOMA"
ranura: .incbin "idioma_en.bin" ; el bloque chino (nombre heredado del bloque inglés)
