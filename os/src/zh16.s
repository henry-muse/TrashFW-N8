; zh16.s — dibujo en chino a 16 px de TrashFW-N8 (menú principal y opciones). GPL-3.0-or-later.
;
; El texto sigue siendo 1 byte = 1 columna en filas lógicas de 30 (filas_txt, principal.s): ASCII 1 byte/columna,
; chino 2 bytes/2 columnas ($C0|(i>>5), $A0|(i&31); i = índice del carácter, herramientas/textos.py). Cada fila lógica
; se dibuja en dos filas de tiles: el chino es un glifo de 16x16 (2x2 tiles, Fusion Pixel 12px zh_HK dentro de la celda)
; y el ASCII va a doble alto (8x16, cada fila del glifo de 8x8 repetida). La fila elegida la sigue tiñendo la FPGA
; (REG_ROJA con su bit de pareja: dos filas de tiles), así que los tiles se suben dos veces: tabla $0000 (banco CHR 127,
; plano 0 = glifo, color 1) y tabla $1000 (banco 0, plano 1 = glifo, color 2). La línea de información no puede usar
; REG_INFO (no tiene bit de pareja, sin tocar la RBF): va con la paleta 1 por atributos (principal.s: paleta), igual
; que la cabecera; la ayuda y el diagnóstico, con la paleta 2. Las filas lógicas caen en filas de tiles pares para que
; cada una sea media fila de atributos: cabecera 2-3, lista 4-23, información 24-25, ayuda 26-27, diagnóstico 28-29.
;
; No caben todos los glifos en 256 tiles: en cada pantalla/página se reparten los tiles entre los caracteres que se ven
; (más una reserva de los que pueden aparecer sin repintar: información, ayuda, valores y descripciones de opciones).
; Lo que no quepa sale «?» (nombres de archivo muy variados), nunca basura. El reparto y la subida se hacen con la
; pantalla apagada (un parpadeo al cambiar de página/pantalla); mover el cursor no reparte nada.
;
; Los glifos chinos están en EDFC/ZH.BIN (cabecera «N8ZH» + 16 filas de 2 bytes por glifo): zh_cargar los deja en el
; banco 7 de la PRG-RAM (que ya no usa el orden alfabético, orden.s) al entrar al menú, porque un juego puede pisar ese
; banco. Si ZH.BIN falta o está mal, zh_ok = 0 y el chino sale como cuadros: el menú sigue funcionando en ASCII.

        .setcpu "6502"
        .include "os.inc"
        .include "textos_ids.inc"

        .export zh_cargar, zh_ok, zh_pintar, zh_fila, zh_modo, zh_cabe_fila, zh_espera_vb, zh_opc_pag, zh_modo_ant
        .export zh_prepara, zh_prepara_src, zh_escribe
        .exportzp zh_lista
        .import filas_txt, fuente, ppu_dir, sin_scroll, txt_ptr, opc_bits, fila_reg
        .importzp nmis
        .import abrir_edfc, dir_buscar, arch_abrir, arch_leer, arch_avanzar, sector, arch_tam
        .importzp nombre, ptr, src

ZH_BANCO = 7
ZH_BLANCO = 1                   ; tile blanco dedicado (el 0 no se usa: en hardware salía con basura)                    ; banco de PRG-RAM con los glifos (ventana $6000; glifos en $6200, tras la cabecera)

        .segment "ZEROPAGE"
zh_p:       .res 2              ; puntero de trabajo (cadena, glifo, destino)
zh_q:       .res 2
zh_i:       .res 1
zh_j:       .res 1
zh_k:       .res 1
zh_lista:   .res 1              ; 1 = hay una fila expandida en zh_top/zh_bot esperando al VBlank (zh_escribe)

        .segment "ESTADO"
zh_ok:      .res 1              ; 1 = ZH.BIN cargado y bueno
zh_modo:    .res 1              ; pantalla dibujada: 0 = menú, 1 = opciones
zh_sig:     .res 1              ; siguiente tile libre del reparto (0 = lleno)
zh_filas:   .res 1              ; filas lógicas de la pantalla
zh_opc_pag: .res 1              ; página de opciones (la pone opciones.s antes de zh_pintar modo 1)
zh_modo_ant: .res 1             ; modo de la última pintura ($FF = ninguna: hay que limpiar la nametable)

        .segment "TRABAJO"
zh_tasc:    .res 128            ; código ASCII/especial -> tile (0 = sin tile; el espacio es el tile 0)
zh_tzh:     .res 256            ; índice chino -> tile
zh_top:     .res 32             ; fila de tiles de arriba / de abajo al expandir una fila lógica
zh_bot:     .res 32

        .segment "CODE"

; ---------------------------------------------------------------------------------------------- ZH.BIN
; Carga EDFC/ZH.BIN en el banco 7. A = zh_ok (0 si falta o está mal: el menú sale con cuadros, no se cuelga).
zh_cargar:
        lda     #$FF
        sta     zh_modo_ant
        lda     #0
        sta     zh_ok
        jsr     abrir_edfc
        bcc     :+
        jmp     @fin
:
        lda     #<n_zh
        sta     nombre
        lda     #>n_zh
        sta     nombre+1
        jsr     dir_buscar
        bcc     :+
        jmp     @fin
:
        jsr     arch_abrir
        lda     arch_tam+1              ; tiene que medir al menos la cabecera + los glifos
        cmp     #>(512 + 32 * ZH_N)
        bcs     :+
        jmp     @fin
:
        lda     #ZH_BANCO
        jsr     banco_ventana
        lda     #$00
        sta     zh_p
        lda     #$60
        sta     zh_p+1
        lda     #ZH_SEC
        sta     zh_k
@sec:   jsr     arch_leer
        bcs     @mal
        ldy     #0
@c1:    lda     sector,y
        sta     (zh_p),y
        iny
        bne     @c1
        inc     zh_p+1
@c2:    lda     sector+256,y
        sta     (zh_p),y
        iny
        bne     @c2
        inc     zh_p+1
        jsr     arch_avanzar
        dec     zh_k
        bne     @sec
        ldy     #7                      ; cabecera: «N8ZH», versión 1, 0, ZH_N (2 bytes)
@c3:    lda     $6000,y
        cmp     cab_zh,y
        bne     @mal
        dey
        bpl     @c3
        inc     zh_ok
@mal:   lda     #8                      ; la ventana vuelve al banco de las marcas/overlay
        jsr     banco_ventana
@fin:   lda     zh_ok
        rts

banco_ventana:                          ; A = banco de PRG-RAM en la ventana $6000 (registro 129)
        ldx     #129
        jmp     fila_reg

; ---------------------------------------------------------------------------------------------- reparto de tiles
; Reparte los tiles de la pantalla zh_modo (filas_txt ya compuestas). Solo CPU: se hace con la pantalla
; encendida (la página anterior sigue a la vista) para que el apagón de zh_pintar sea más corto; la subida
; de glifos (subir_glifos) sí va con la pantalla apagada.
zh_repartir:
        ldx     #0                      ; tablas a cero
        txa
@c:     sta     zh_tasc,x
        sta     zh_tzh,x
        sta     zh_tzh+128,x
        inx
        bpl     @c
        lda     #2                      ; el tile 1 es el blanco dedicado; el reparto empieza en el 2
        sta     zh_sig
        lda     zh_modo
        cmp     #1
        beq     @opc
        bcc     @menu
        lda     #<res_ascii             ; fase 2: pantalla genérica de 14 filas lógicas (volumen, controles,
        ldx     #>res_ascii             ; acerca de, trucos, banco); lo dinámico ya va compuesto en las filas
        jsr     reserva_ascii
        lda     #14
        bne     @filas
@menu:  jsr     reserva_menu
        lda     #14                     ; cabecera + 10 de lista + información + ayuda + diagnóstico
        bne     @filas
@opc:   jsr     reserva_opciones
        lda     #9                      ; título + 5 opciones + descripción + 2 de ayuda
@filas: sta     zh_filas
        lda     #0
        sta     zh_k
@f:     lda     zh_k
        jsr     fila_ptr                ; ptr = la fila lógica zh_k
        jsr     escanear_fila
        inc     zh_k
        lda     zh_k
        cmp     #14                     ; en opciones, las filas 9-13 traen las descripciones de la página
        bne     @f                       ; (opciones.s): sus glifos quedan repartidos y mover el cursor no
        rts                             ; repinta la página (antes las filas 3-4 parpadeaban)

; Reserva del menú: lo que puede cambiar sin repintar la página (información, ayuda, diagnóstico).
reserva_menu:
        lda     #<res_menu
        ldx     #>res_menu
        jsr     reserva_lista
        lda     opc_bits                ; el diagnóstico solo si está encendido (si no, sus glifos no quitan sitio)
        and     #1
        beq     @fijos
        lda     #<res_diag
        ldx     #>res_diag
        jsr     reserva_lista
@fijos: lda     #<res_ascii
        ldx     #>res_ascii
        jmp     reserva_ascii

; Reserva de opciones: valores y descripciones que cambian al mover el cursor o con ◀▶.
reserva_opciones:                       ; sin reserva ASCII: título, ayuda y descripciones ya traen
        lda     zh_opc_pag              ; dígitos y flechas; reservar «0123456789:/» gastaba ~20 tiles
        beq     @p1                     ; y dejaba descripciones/temas sin sitio (parpadeo al mover el cursor)
        lda     #<res_opc2              ; páginas 2-3: sin nombres de tema (solo están en la 1)
        ldx     #>res_opc2
        jmp     reserva_lista
@p1:    lda     #<res_opc               ; página 1: con temas, sin «撳A查看» (solo páginas 2-3)
        ldx     #>res_opc
        jmp     reserva_lista
reserva_ascii:                          ; A:X = la cadena ASCII de la reserva
        sta     ptr
        stx     ptr+1
        jmp     escanear

; Escanea los textos T_* de la lista de A:X (0 = fin).
reserva_lista:
        sta     zh_p
        stx     zh_p+1
        ldy     #0
@b:     lda     (zh_p),y
        beq     @fin
        sty     zh_k
        tax
        jsr     txt_ptr
        jsr     escanear
        ldy     zh_k
        iny
        bne     @b
@fin:   rts

; Escanea la cadena de 0 terminado de ptr y pide tile para cada carácter. Las filas lógicas no llevan 0 (van con
; espacios hasta la columna 30): escanear_fila para en la columna 30, no sigue a la fila siguiente.
escanear:
        lda     #0
        beq     escanear_n
escanear_fila:
        lda     #30
escanear_n:
        sta     zh_j                    ; límite de columnas (0 = hasta el 0)
        ldy     #0
@b:     lda     zh_j
        beq     :+
        cpy     zh_j
        bcs     @fin
:       lda     (ptr),y
        beq     @fin
        cmp     #$C0
        bcc     @simple
        iny                             ; chino: el byte siguiente es la continuación
        lda     (ptr),y
        beq     @fin
        jsr     idx_chino               ; A = continuación, el anterior en la pila... (ver abajo)
        jsr     pedir_zh
        iny
        bne     @b
@simple:
        cmp     #$A0
        bcs     @salta                  ; continuación huérfana: se salta
        jsr     pedir_asc
@salta: iny
        bne     @b
@fin:   rts

; El índice chino desde la pareja: al entrar, (ptr),y es la continuación y (ptr),y-1 el primero.
idx_chino:
        and     #$1F
        sta     zh_i
        dey
        lda     (ptr),y
        iny
        and     #$3F
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        ora     zh_i
        rts

; A = byte simple: le pide 2 tiles si no tiene.
pedir_asc:
        jsr     codigo_simple
        beq     fin_pedir
        tax
        lda     zh_tasc,x
        bne     fin_pedir
        lda     zh_sig
        beq     fin_pedir                    ; lleno: saldrá «?»
        cmp     #255
        bcs     lleno_sig
        sta     zh_tasc,x
        inc     zh_sig
.ifndef TEST_8X8
        inc     zh_sig
.endif
        rts
lleno_sig:
        lda     #0
        sta     zh_sig
fin_pedir:   rts

; A = índice chino: le pide 4 tiles si no tiene.
pedir_zh:
        tax
        lda     zh_tzh,x
        bne     @fin
        lda     zh_sig
        beq     @fin
.ifdef TEST_8X8
        cmp     #255
.else
        cmp     #253
.endif
        bcs     lleno_sig
        sta     zh_tzh,x
        clc
.ifdef TEST_8X8
        adc     #1
.else
        adc     #4
.endif
        sta     zh_sig
@fin:   rts

; ---------------------------------------------------------------------------------------------- subida de glifos
subir_glifos:
        ; Solo el tile blanco (1) se pone a cero en las dos tablas: la nametable solo referencia tiles
        ; repartidos (que se suben enteros, los dos planos) y el blanco, así que limpiar las dos tablas
        ; enteras (8192 escrituras, fase 1.1) era apagar la pantalla ~2,5 fotogramas de más sin necesidad.
        ; La basura de hardware era por escribir pasado el VBlank (fase 1.3), no por tiles sin limpiar.
        lda     #0
        sta     zh_j
@blanco:
        lda     #ZH_BLANCO
        jsr     dir_tile
        ldx     #16
        jsr     ceros
        inc     zh_j
        lda     zh_j
        cmp     #2
        bne     @blanco
        lda     #1
        sta     zh_k
@asc:   ldx     zh_k
        lda     zh_tasc,x
        beq     @sig_a
        jsr     subir_asc               ; X = código, A = tile
@sig_a: inc     zh_k
        lda     zh_k
        cmp     #128
        bne     @asc
        lda     #ZH_BANCO               ; los glifos chinos, desde el banco 7
        jsr     banco_ventana
        lda     #0
        sta     zh_k
@zh:    ldx     zh_k
        lda     zh_tzh,x
        beq     @sig_z
        jsr     subir_zh                ; X = índice, A = tile
@sig_z: inc     zh_k
        bne     @zh
        lda     #8
        jmp     banco_ventana

ceros:  lda     #0                      ; X ceros en PPUDATA (X par: 8 o 16)
@c:     sta     PPUDATA
        sta     PPUDATA
        dex
        dex
        bne     @c
        rts

; Dirección PPU del tile A en la tabla de arriba (zh_j = 0: $0000; 1: $1000). Deja PPUDATA listo.
dir_tile:
        pha
        asl     a
        asl     a
        asl     a
        asl     a                       ; byte bajo (tile << 4)
        tax
        pla
        lsr     a
        lsr     a
        lsr     a
        lsr     a                       ; byte alto del tile (tile >> 4)
        sta     zh_q
        lda     zh_j
        asl     a
        asl     a
        asl     a
        asl     a                       ; $00 o $10 (sin bits en común con tile >> 4)
        ora     zh_q
        jmp     ppu_dir                 ; ppu_dir: A = alto, X = bajo

; X = código simple, A = tile: sube su glifo a doble alto en las dos tablas (plano 0 / plano 1).
subir_asc:
        sta     zh_i                    ; tile
        cpx     #$20
        bcc     @especial
        txa
        sec
        sbc     #$20
        pha
        asl     a
        asl     a
        asl     a
        sta     zh_p
        pla
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #>fuente
        sta     zh_p+1
        lda     zh_p
        clc
        adc     #<fuente
        sta     zh_p
        bcc     @listo
        inc     zh_p+1
        bne     @listo
@especial:
        txa
        asl     a
        asl     a
        asl     a
        clc
        adc     #<(especiales - 8)
        sta     zh_p
        lda     #>(especiales - 8)
        adc     #0
        sta     zh_p+1
@listo: lda     #0
        sta     zh_j
        jsr     asc_tabla
        lda     #1
        sta     zh_j
        jmp     asc_tabla

; Sube el glifo ASCII de zh_p al tile zh_i (y zh_i+1) en la tabla zh_j: filas 0-3 repetidas y filas 4-7 repetidas,
; en el plano 0 (tabla $0000) o en el 1 (tabla $1000, la fila elegida).
asc_tabla:
        lda     zh_i
        jsr     dir_tile
        ldy     #0
        jsr     asc_mitad
.ifndef TEST_8X8
        ldy     #4
        jmp     asc_mitad
.endif
        rts
asc_mitad:
        sty     zh_q+1
        lda     zh_j
        bne     @plano1
        jsr     asc_doble
        ldx     #8
        jmp     ceros
@plano1:
        ldx     #8
        jsr     ceros
        jmp     asc_doble
asc_doble:                              ; 4 filas del glifo desde zh_q+1, cada una dos veces (8x8: 8 filas, una vez)
        ldy     zh_q+1
.ifdef TEST_8X8
        ldx     #8
.else
        ldx     #4
.endif
@c:     lda     (zh_p),y
        sta     PPUDATA
.ifndef TEST_8X8
        sta     PPUDATA
.endif
        iny
        dex
        bne     @c
        rts

; X = índice chino, A = tile: sube sus 4 tiles (TL, TR, BL, BR) en las dos tablas. Banco 7 en la ventana.
subir_zh:
        sta     zh_i
        lda     zh_ok
        beq     @cuadro
        txa                             ; zh_p = $6200 + índice * 32
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        sta     zh_p
        txa
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #$62
        sta     zh_p+1
        bne     @listo
@cuadro:
        lda     #<cuadro
        sta     zh_p
        lda     #>cuadro
        sta     zh_p+1
@listo: lda     #0
        sta     zh_j
        jsr     zh_tabla
        lda     #1
        sta     zh_j
        jmp     zh_tabla

; Sube el glifo chino de zh_p (32 bytes) al tile zh_i en la tabla zh_j.
zh_tabla:
        lda     zh_i
        jsr     dir_tile
.ifdef TEST_8X8
        lda     #0
        jmp     cuadrante
.endif
        lda     #0                      ; cuadrante: 0 TL, 1 TR, 2 BL, 3 BR (desplazamiento en el glifo)
        jsr     cuadrante
        lda     #1
        jsr     cuadrante
        lda     #16
        jsr     cuadrante
        lda     #17
        jmp     cuadrante

; A = desplazamiento del cuadrante en el glifo (filas de 2 bytes): escribe su tile (plano según zh_j).
cuadrante:
        sta     zh_q+1
        lda     zh_j
        bne     @plano1
        jsr     columna
        ldx     #8
        jmp     ceros
@plano1:
        ldx     #8
        jsr     ceros
        jmp     columna
columna:                                ; 8 filas de la columna zh_q+1 del glifo
        ldy     zh_q+1
        ldx     #8
@c:     lda     (zh_p),y
        sta     PPUDATA
        iny
.ifndef TEST_8X8
        iny
.endif
        dex
        bne     @c
        rts

; ---------------------------------------------------------------------------------------------- pintado
; A = pantalla (0 menú, 1 opciones, 2 genérica fase 2): reparte tiles, sube glifos y pinta las filas lógicas de filas_txt. Apaga y
; enciende la pantalla; la fila roja la pone quien llama (fila_roja / opciones).
zh_pintar:
        sta     zh_modo
        lda     #0
        sta     zh_lista                ; ninguna fila preparada sobrevive a un repintado entero
        jsr     zh_repartir             ; el reparto es solo CPU: con la pantalla encendida, la página
        jsr     zh_espera_vb            ; anterior sigue a la vista; apagar solo desde el VBlank, sin
        lda     #0                      ; fotograma partido, y solo para subir glifos y pintar
        sta     PPUMASK
        lda     #$FF                    ; sin sustitución de fila de la FPGA mientras se escribe la CHR:
        ldx     #REG_ROJA               ; quien llama vuelve a poner la fila roja (cursor/opc_roja)
        jsr     fila_reg
        lda     #$FF                    ; la información va por atributos, no por el registro
        ldx     #REG_INFO
        jsr     fila_reg
        lda     #0
        ldx     #REG_CHR
        jsr     fila_reg
        jsr     subir_glifos
        lda     zh_modo                 ; mismo modo que la pintura anterior (cambio de página): la
        cmp     zh_modo_ant             ; nametable ya está en blanco en los huecos y los atributos ya
        beq     @filas                  ; son los de este modo; limpiar otra vez alargaba el apagón
        lda     #$20                    ; nametable a blanco y atributos según la pantalla
        ldx     #$00
        jsr     ppu_dir
        ldx     #0
        ldy     #4
        lda     #ZH_BLANCO
@c:     sta     PPUDATA
        inx
        bne     @c
        dey
        bne     @c
        lda     #$23
        ldx     #$C0
        jsr     ppu_dir
        ldx     #0                      ; atributos: un byte por fila, repetido en las 8 columnas
@a:     lda     zh_modo
        cmp     #1                      ; solo opciones usa atr_opc; la genérica (2), como el menú
        beq     @a_opc
        lda     atr_menu,x
        jmp     @a_pon
@a_opc: lda     atr_opc,x
@a_pon: ldy     #8
@a2:    sta     PPUDATA
        dey
        bne     @a2
        inx
        cpx     #8
        bne     @a
@filas: lda     zh_modo
        sta     zh_modo_ant
        lda     #0
        sta     zh_k
@f:     ldx     zh_k
        jsr     zh_fila
        inc     zh_k
        lda     zh_k
        cmp     zh_filas
        bne     @f
        jsr     zh_espera_vb            ; encender solo en VBlank, nunca a media pantalla: si no, la PPU
        jsr     sin_scroll              ; arranca a buscar patrones desde donde quedó la dirección de VRAM
        lda     #%00001010
        sta     PPUMASK
        rts

; Espera al siguiente VBlank (contador de la NMI; con la NMI apagada, el tope evita colgarse: eeprom.s).
zh_espera_vb:
        lda     nmis
        sta     zh_i
        ldx     #0
        ldy     #64
@vb:    lda     nmis
        cmp     zh_i
        bne     @ok
        inx
        bne     @vb
        dey
        bne     @vb
@ok:    rts

; ptr = la fila lógica A de filas_txt (30 bytes cada una).
fila_ptr:
        tax
        lda     #<filas_txt
        sta     ptr
        lda     #>filas_txt
        sta     ptr+1
        cpx     #0
        beq     @fin
@b:     lda     ptr
        clc
        adc     #30
        sta     ptr
        bcc     :+
        inc     ptr+1
:       dex
        bne     @b
@fin:   rts

; X = fila lógica: la expande y la escribe ya (solo con la pantalla apagada: zh_pintar).
; Con la pantalla encendida NO vale: expandir (miles de ciclos) + 60 escrituras no cabe en el VBlank
; (medido en el modelo: escrituras a 3538 ciclos de la NMI, límite ~2270; en hardware la PPU corrompe
; la nametable y salen tiles basura en los blancos). Ahí va en dos tiempos: zh_prepara durante la
; pantalla (solo CPU, no toca la PPU) y zh_escribe al principio del VBlank (60 escrituras, ~600 ciclos).
zh_fila:
        jsr     zh_prepara
        jmp     zh_escribe
; X = fila lógica, ptr = su texto (30 columnas): lo mismo desde ptr.
zh_prepara_src:
        stx     zh_k
        jmp     zh_prepara_ya
; X = fila lógica: la expande a zh_top/zh_bot y la deja lista para zh_escribe. No toca la PPU.
zh_prepara:
        stx     zh_k
        txa
        jsr     fila_ptr
zh_prepara_ya:
.ifdef TEST_SIN_NOMBRES
        ; Diagnóstico (no es una versión): las filas de la lista salen en blanco, mismo camino de código.
        lda     zh_modo
        bne     @normal
        lda     zh_k
        beq     @normal
        cmp     #11
        bcs     @normal
        ldx     #0
        jmp     @rellena
@normal:
.endif
        ldy     #0                      ; columna de entrada (sin limpiar antes: cada columna de salida se
        ldx     #0                      ; escribe, y al acabar el texto se rellena el resto a blanco; así
@b:     cpy     #30                     ; una fila cabe en el VBlank, que es donde se llama con la pantalla
        bcc     :+                      ; encendida: dos filas, o una lenta, escribían ya en pantalla y la
        jmp     @rellena                ; PPU corrompía la nametable en hardware)
:       lda     (ptr),y
        bne     :+
        jmp     @rellena
:       cmp     #' '
        bne     :+
        jmp     @blanco
:       cmp     #$C0
        bcs     :+
        jmp     @simple
:       iny
        lda     (ptr),y
        bne     :+
        jmp     @rellena
:
        jsr     idx_chino
        stx     zh_i
        tax
        lda     zh_tzh,x
        ldx     zh_i
        cmp     #0
        beq     @sin_zh
        sta     zh_top,x
.ifdef TEST_8X8
        lda     #ZH_BLANCO
        sta     zh_bot,x
        inx
.else
        clc
        adc     #1
        sta     zh_top+1,x
        adc     #1
        sta     zh_bot,x
        adc     #1
        sta     zh_bot+1,x
        inx
        inx
.endif
        iny
        bne     @b
@sin_zh:                        ; sin tile: «?» y blanco
        lda     zh_tasc+'?'
        sta     zh_top,x
.ifdef TEST_8X8
        lda     #ZH_BLANCO
        sta     zh_bot,x
        inx
.else
        clc
        adc     #1
        sta     zh_bot,x
        lda     #ZH_BLANCO
        sta     zh_top+1,x
        sta     zh_bot+1,x
        inx
        inx
.endif
        iny
        bne     @b
@simple:
        cmp     #$21
        bcc     @lento                  ; $01-$1F: especiales (o blanco)
        cmp     #$7F
        bcc     @codigo                  ; ASCII directo
@lento: cmp     #$A0
        bcs     @salta                  ; continuación huérfana: se salta sin avanzar columna
        jsr     codigo_simple           ; $7F-$9F: especiales $81/$8D/$85/$8F o blanco
        beq     @blanco
@codigo:
        stx     zh_i
        tax
        lda     zh_tasc,x
        ldx     zh_i
        cmp     #0
        bne     @pon_asc
        lda     zh_tasc+'?'             ; sin tile: «?»
@pon_asc:
        sta     zh_top,x
.ifdef TEST_8X8
        lda     #ZH_BLANCO
        sta     zh_bot,x
.else
        clc
        adc     #1
        sta     zh_bot,x
.endif
        bne     @avanza
@blanco:
        lda     #ZH_BLANCO
        sta     zh_top,x
        sta     zh_bot,x
@avanza:
        inx
@salta: iny
        jmp     @b
@rellena:                               ; resto de columnas a blanco
        lda     #ZH_BLANCO
        sta     zh_top,x
        sta     zh_bot,x
        inx
        cpx     #30
        bcc     @rellena
        inc     zh_lista                ; (estaba a 0: quien prepara escribe antes de preparar otra)
        rts
; Escribe en la PPU la fila preparada (si la hay): 60 escrituras. Llamar al principio del VBlank,
; antes de sin_scroll, o con la pantalla apagada.
zh_escribe:
        lsr     zh_lista                ; 1 -> 0 con acarreo; 0 -> sin acarreo y nada que escribir
        bcc     @fin
@escribe:
        lda     zh_k                    ; fila de tiles: 2 + 2 * fila (+2 tras las opciones, por el hueco)
        asl     a
        clc
        adc     #2
        sta     zh_i
        lda     zh_modo
        cmp     #1                      ; el hueco tras las opciones solo existe en modo 1
        bne     @dir
        lda     zh_k
        cmp     #6
        bcc     @dir
        lda     zh_i
        clc
        adc     #2
        sta     zh_i
@dir:   lda     #0
        sta     zh_j                    ; 0 = fila de arriba (zh_top), 1 = la de abajo (zh_bot, +32)
@fila:  lda     zh_i                    ; dirección: $2000 + fila * 32 + 1
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #$20
        pha
        lda     zh_i
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        clc
        adc     #1
        tax
        pla
        jsr     ppu_dir
        lda     zh_j
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        tay                             ; Y = 0 o 32: zh_top,y recorre zh_top y luego zh_bot
        ldx     #0
@t:     lda     zh_top,y
        sta     PPUDATA
        iny
        inx
        cpx     #30
        bne     @t
.ifdef TEST_8X8
        rts
.endif
        inc     zh_i                    ; la de abajo
        inc     zh_j
        lda     zh_j
        cmp     #2
        bne     @fila
@fin:   rts

; A = fila lógica -> A = 1 si solo trae caracteres con tile en el reparto actual; 0 si trae alguno nuevo (quien
; llama repinta la pantalla entera para repartir otra vez, en vez de sacar «?»: principal.s subir_info, opciones.s).
zh_cabe_fila:
        jsr     fila_ptr
        ldy     #0
@b:     cpy     #30
        bcs     @si
        lda     (ptr),y
        beq     @si
        cmp     #$C0
        bcc     @simple
        iny
        lda     (ptr),y
        beq     @si
        jsr     idx_chino
        tax
        lda     zh_tzh,x
        beq     @no
        iny
        bne     @b
@simple:
        cmp     #$A0
        bcs     @salta
        jsr     codigo_simple
        beq     @salta
        tax
        lda     zh_tasc,x
        beq     @no
@salta: iny
        bne     @b
@si:    lda     #1
        rts
@no:    lda     #0
        rts

; A = byte simple -> A = código de zh_tasc (0 = blanco). Como pedir_asc pero sin pedir.
codigo_simple:                          ; no toca X ni Y (quien llama lleva ahí la columna)
        cmp     #$20
        bcc     @especial
        cmp     #$7F
        bcc     @vale
        cmp     #$81
        beq     @e1
        cmp     #$8D
        beq     @e2
        cmp     #$85
        beq     @e3
        cmp     #$8F
        bne     @cero
        lda     #4
        rts
@e1:    lda     #1
        rts
@e2:    lda     #2
        rts
@e3:    lda     #3
        rts
@especial:
        cmp     #5
        bcs     @cero
        rts
@vale:  cmp     #' '
        beq     @cero
        rts
@cero:  lda     #0
        rts

        .segment "RODATA"
n_zh:   .byte   "ZH      BIN"
cab_zh: .byte   "N8ZH", 1, 0, <ZH_N, >ZH_N
; Textos de la reserva (desplazamientos T_*; 0 = fin).
res_menu:
        .byte   T_AYUDA, T_RAIZ, T_VACIA, T_PILA, T_FDS, T_CARAS, T_CARA, T_M1, 0
res_diag:
        .byte   T_ARR, T_FRIO, T_RESET, T_VUELTA, T_CLUSTER, T_ERROR, T_MANDO, 0
res_opc:                        ; valores página 1 (incluidos los nombres de tema: cambiar de tema no repinta)
        .byte   T_O_SI, T_O_NO, T_O_T0, T_O_T1, T_O_T2, T_O_T3, 0
res_opc2:                       ; valores páginas 2-3
        .byte   T_O_SI, T_O_NO, T_O_PAG, 0
res_ascii:
.ifdef TEST_SIN_NOMBRES
        .byte   "0123456789:/-+!?KMRap", 1, 2, 3, 0   ; diagnóstico: reserva corta para que quepa
.else
        .byte   "0123456789.:/-ABSTUDLRKaperx", 1, 2, 3, 4, 0   ; aper: «Mapper» de la información
.endif
res_ascii_opc:
        .byte   "0123456789:/", 1, 2, 3, 0
; Glifos especiales de 8x8 (los de fuente.py): ▶ ◀ … █
especiales:                             ; ▶ ◀ estrechas y centradas (a todo ancho, en hardware, eran un bloque)
        .byte   $00, $30, $38, $3C, $3C, $38, $30, $00
        .byte   $00, $0C, $1C, $3C, $3C, $1C, $0C, $00
        .byte   $00, $00, $00, $00, $00, $DB, $DB, $00
        .byte   $FE, $FE, $FE, $FE, $FE, $FE, $FE, $FE
; Cuadro para cuando falta ZH.BIN (16x16, filas de 2 bytes).
cuadro:
        .byte   $FF, $FF, $80, $01, $80, $01, $80, $01, $80, $01, $80, $01, $80, $01, $80, $01
        .byte   $80, $01, $80, $01, $80, $01, $80, $01, $80, $01, $80, $01, $80, $01, $FF, $FF
; Atributos: menú (cabecera paleta 1; información 1, ayuda 2; diagnóstico 2) y opciones (título 1; descripción 1,
; ayuda 2). Cada byte: cuadrantes TL, TR, BL, BR de 2 bits.
atr_menu: .byte $50, $00, $00, $00, $00, $00, $A5, $0A
atr_opc:  .byte $50, $00, $00, $00, $A5, $0A, $00, $00
