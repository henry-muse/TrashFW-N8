; opciones.s — pantalla de opciones del menú (toque de Select o Select+Start), TrashFW-N8. GPL-3.0-or-later.
;
; Nueve opciones en chino a 16 px (zh16.s), de cinco en cinco por página (la segunda, cuatro), etiqueta y valor en la
; misma fila lógica: diagnóstico, colores, último juego al encender, último juego tras RESET, trucos Game Genie
; （金手指）, RESET reinicia el juego, volumen, controles y acerca de. ▲ ▼ eligen (la elegida, en rojo: REG_ROJA con
; su bit de pareja), ◀ ▶ cambian el valor (開/關； los colores dan la vuelta y se ven al momento). Volumen, controles
; y acerca de abren su página con A o ▶: en la fase 1 esas tres páginas siguen en inglés a 8 px (fuente 8px en los
; bancos CHR 2/3/4, REG_CHR = 3; principal.s: subir_fuente), como el resto de pantallas de fase 2.
; B o Start vuelven a la lista y lo guardan en el banco 8 (PRG-RAM con pila, $6120: "N8OP", +4 paso del FDS, +5 suma,
; +6 opciones, +7 suma + $A5, +8..+13 pasos de los seis chips, +14 suma, +15 RESET reinicia el juego, +16 suma).
; Opciones (opc_bits): bit 0 = diagnóstico, bit 1 = 1 si NO se abre el último juego al encender, bits 2-3 = tema,
; bits 4-5 = idioma (ya no se usa: solo chino), bit 6 = 1 si NO se vuelve al juego tras RESET, bit 7 = trucos Game Genie.
; Al salir se vuelve a recorrer la carpeta (releer_lista): el reparto de tiles de zh16.s usa la zona de trabajo donde
; vive el índice del orden alfabético.
;
; Es el overlay 1 (segmento OPCOVL, $7000-$7FFF, banco 8 en la ventana); las rutinas residentes que llama no cargan
; otro overlay. Las filas lógicas van en filas_txt (0 título, 1-5 opciones, 6 descripción, 7-8 ayuda) y las pinta
; zh_pintar; mover el cursor solo cambia el registro rojo y repinta la descripción, y cambiar un valor repinta su fila.

        .setcpu "6502"
        .include "os.inc"
        .include "version.inc"
        .include "textos_ids.inc"

        .import compon_ayuda, compon_diag, vol_reg, opc_bits, ppu_dir, textos_fijos, espacio, sin_scroll, repetir
        .import reencender, opc_rst, firma_opc, fila_roja, fila_info, fila_dst, fila_blanca, copia_src, txt_ptr
        .import zh_pintar, zh_prepara, zh_escribe, zh_cabe_fila, zh_espera_vb, paleta, reg_chr, borrar_pantalla, releer_lista
        .importzp ptr, src, dst, nmis, botones, antes, nuevos, sel_ant

NT       = $2000
OPC      = $6120
OPCIONES = 9
O_VOL    = 6                    ; volumen, controles (7) y acerca de (8) abren página
CHIP0    = OPCIONES             ; los seis chips de la página de volumen: 9-14
CHIP_FIN = CHIP0 + 6

.macro en dir
        lda     #>(dir)
        ldx     #<(dir)
        jsr     ppu_dir
.endmacro

.macro texto dir, cad
        .byte   >(dir), <(dir)
        .byte   cad, 0
.endmacro

        .segment "FDSBSS"
opc_sel:    .res 1              ; opción elegida (0-8; en la página de volumen, 9-14 = el chip)
opc_pag:    .res 1              ; página de opciones a la vista (0: 0-4, 1: 5-8)
opc_i:      .res 1
opc_r:      .res 1              ; fila lógica que se compone
opc_tmp:    .res 1
opc_valp:   .res 2              ; texto del valor que se compone
opc_valw:   .res 1              ; su ancho en columnas
opc_flechas: .res 1             ; 1 = el valor lleva ◀ ▶

        .segment "OPCOVL"
        ovl_cabecera OVL_OPC
        jmp     opc_pantalla            ; $7010

opc_pantalla:
        lda     #0
        sta     opc_sel
        sta     opc_pag
opc_dibuja:                             ; compone la página y la pinta a 16 px (también al volver de una subpágina)
        jsr     componer_pagina
        lda     #1
        jsr     zh_pintar
        jsr     opc_roja
        jsr     encender                ; (lo que siga pulsado no cuenta)
@bucle: jsr     espera_pad
        jsr     repetir
        lda     nuevos
        and     #%01010000              ; B o Start: volver
        beq     :+
        jmp     @salir
:       lda     nuevos
        and     #%10000000              ; A: abrir la página de volumen/controles/acerca de
        beq     @mover
        lda     opc_sel
        cmp     #O_VOL
        bcc     @mover
        jmp     @abrir
@mover: lda     nuevos
        and     #%00000100              ; abajo: la siguiente (de la última, la primera)
        beq     :+
        ldx     opc_sel
        inx
        cpx     #OPCIONES
        bcc     @a
        ldx     #0
@a:     stx     opc_sel
:       lda     nuevos
        and     #%00001000              ; arriba: la anterior
        beq     :+
        ldx     opc_sel
        bne     @b
        ldx     #OPCIONES
@b:     dex
        stx     opc_sel
:       jsr     pagina_de_sel           ; ¿ha cambiado de página? se repinta entera
        cmp     opc_pag
        beq     @misma
        sta     opc_pag
        jmp     opc_dibuja
@misma: jsr     opc_roja                ; la fila en rojo y la descripción de la nueva
        jsr     componer_desc
        lda     #6                      ; si la descripción trae glifos nuevos, se repinta la página (zh16.s)
        jsr     zh_cabe_fila
        bne     :+
        jmp     opc_dibuja
:       ldx     #6                      ; descripción: expandir ahora, escribir en el VBlank (zh16.s)
        jsr     zh_prepara
        jsr     zh_espera_vb
        jsr     zh_escribe
        jsr     sin_scroll
        lda     nuevos
        and     #%00000011              ; ◀ o ▶
        beq     @sin
        lda     opc_sel
        cmp     #O_VOL
        bcc     @cambia
        lda     nuevos                  ; en volumen/controles/acerca de, ▶ abre su página
        and     #%00000001
        bne     @abrir
        beq     @sin
@cambia:
        jsr     opc_cambia
        lda     opc_sel                 ; la fila del valor otra vez (etiqueta y valor): expandir ahora,
        jsr     fila_de_sel             ; escribir en el VBlank siguiente
        sta     opc_r
        lda     opc_sel
        jsr     componer_opcion
        ldx     opc_r
        jsr     zh_prepara
        jsr     zh_espera_vb
        jsr     zh_escribe
        jsr     sin_scroll
        lda     opc_sel                 ; los colores: la paleta entera, en el VBlank siguiente
        cmp     #1
        bne     @sin
        jsr     zh_espera_vb
        jsr     paleta
@sin:   jsr     sin_scroll
        jmp     @bucle
@abrir: lda     opc_sel
        cmp     #O_VOL
        bne     @pag
        jmp     pagina_volumen
@pag:   jmp     pagina_texto
@salir: jsr     opc_guardar
        lda     #$FF                    ; la pantalla de opciones sigue a la vista mientras se relee la
        jsr     fila_roja               ; carpeta: zh_pintar apaga solo para subir glifos y pintar
        jsr     releer_lista            ; la carpeta otra vez (el reparto de tiles pisó el índice del orden)
        jsr     compon_diag
        jsr     compon_ayuda
        lda     #0
        jsr     zh_pintar               ; el menú otra vez, a 16 px
        lda     #$FF                    ; el cursor se vuelve a pintar
        sta     sel_ant
        jmp     reencender

; A = página (0/1) de la opción elegida.
pagina_de_sel:
        lda     opc_sel
        cmp     #5
        bcc     @cero
        lda     #1
        rts
@cero:  lda     #0
        rts

; A = fila lógica (1-5) de la opción A en su página.
fila_de_sel:
        cmp     #5
        bcc     @una
        sec
        sbc     #4                      ; 5-8 -> filas 1-4
        rts
@una:   clc
        adc     #1                      ; 0-4 -> filas 1-5
        rts

; REG_ROJA según la opción elegida: tiles 4 + 2 * (fila - 1), con el bit de pareja.
opc_roja:
        lda     opc_sel
        jsr     fila_de_sel
        sec
        sbc     #1
        asl     a
        clc
        adc     #4 + $40
        jmp     fila_roja

; Compone en filas_txt el título, las opciones de la página, la descripción y la ayuda.
componer_pagina:
        ldx     #0
        jsr     fila_dst
        jsr     fila_blanca
        ldx     #T_O_TIT
        jsr     txt_src_opc
        ldy     #0
        jsr     copia_src
        lda     opc_pag                 ; «1/2» o «2/2» a la derecha del título
        clc
        adc     #'1'
        ldy     #27
        sta     (dst),y
        lda     #'/'
        iny
        sta     (dst),y
        lda     #'2'
        iny
        sta     (dst),y
        lda     opc_pag                 ; las opciones de la página: 0-4 o 5-8
        beq     @p0
        lda     #5
        bne     @ini
@p0:    lda     #0
@ini:   sta     opc_i
@b:     lda     opc_i
        cmp     #OPCIONES
        bcs     @vacia
        jsr     fila_de_sel
        sta     opc_r
        lda     opc_i
        jsr     componer_opcion
        inc     opc_i
        lda     opc_i
        cmp     #5
        bne     @b
        lda     opc_pag
        beq     @desc                   ; la primera página acaba en la opción 4
        bne     @b
@vacia: ldx     #5                      ; la quinta fila de la segunda página, en blanco
        jsr     fila_dst
        jsr     fila_blanca
@desc:  jsr     componer_desc
        ldx     #7
        jsr     fila_dst
        jsr     fila_blanca
        ldx     #T_O_A1
        jsr     txt_src_opc
        ldy     #0
        jsr     copia_src
        ldx     #8
        jsr     fila_dst
        jsr     fila_blanca
        ldx     #T_O_A2
        jsr     txt_src_opc
        ldy     #0
        jmp     copia_src

; src = el texto T_* de X (txt_src de idioma.s no está importado: se usa txt_ptr y se pasa a src).
txt_src_opc:
        jsr     txt_ptr
        lda     ptr
        sta     src
        lda     ptr+1
        sta     src+1
        rts

; Compone la descripción de la opción elegida en la fila lógica 6.
componer_desc:
        ldx     #6
        jsr     fila_dst
        jsr     fila_blanca
        ldx     opc_sel
        lda     desc_id,x
        cmp     #$FF
        beq     @fin
        cmp     #$FE                    ; la de RESET: texto propio
        beq     @propio
        tax
        jsr     txt_src_opc
        ldy     #0
        jmp     copia_src
@propio:
        lda     #<zh_rst_desc
        sta     src
        lda     #>zh_rst_desc
        sta     src+1
        ldy     #0
        jmp     copia_src
@fin:   rts

; Compone la fila lógica opc_r con la opción A: etiqueta a la izquierda (recortada con … si no cabe) y valor a la derecha.
componer_opcion:
        sta     opc_i
        ldx     opc_r
        jsr     fila_dst
        jsr     fila_blanca
        jsr     valor_de                ; opc_valp/opc_valw/opc_flechas según opc_i
        lda     #30                     ; dónde empieza el valor: pegado a la derecha
        sec
        sbc     opc_valw
        ldx     opc_flechas
        beq     @sin_f
        sec
        sbc     #4                      ; «◀ » y « ▶»
@sin_f: sta     opc_tmp                 ; columna del valor (o de su ◀)
        ldx     opc_i                   ; la etiqueta, hasta una columna antes del valor
        lda     etq_id,x
        cmp     #$FE
        beq     @propia
        tax
        jsr     txt_src_opc
        jmp     @etq
@propia:
        lda     #<zh_rst_label
        sta     src
        lda     #>zh_rst_label
        sta     src+1
@etq:   ldy     #0
@e:     lda     (src),y
        beq     @valor
        cpy     opc_tmp
        bcs     @recorta
        sta     (dst),y
        iny
        bne     @e
@recorta:                               ; no cabe: … en la última columna de la etiqueta
        ldy     opc_tmp
        dey
        lda     (dst),y
        cmp     #$A0                    ; si era la continuación de un carácter chino, su primera mitad también se va
        bcc     :+
        cmp     #$C0
        bcs     :+
        dey
        lda     #' '
        sta     (dst),y
        iny
:       lda     #3                      ; …
        sta     (dst),y
@valor: ldy     opc_tmp
        lda     opc_flechas
        beq     @texto
        lda     #$8D                    ; ◀
        sta     (dst),y
        iny
        lda     #' '
        sta     (dst),y
        iny
@texto: lda     opc_valp
        sta     src
        lda     opc_valp+1
        sta     src+1
        jsr     copia_src
        lda     opc_flechas
        beq     @fin
        lda     #' '
        sta     (dst),y
        iny
        lda     #$81                    ; ▶
        sta     (dst),y
@fin:   rts

; El valor de la opción opc_i: texto, ancho y si lleva flechas.
valor_de:
        lda     #1
        sta     opc_flechas
        lda     opc_i
        cmp     #O_VOL
        bcc     @con_valor
        lda     #0                      ; volumen/controles/acerca de: «撳A查看», sin flechas
        sta     opc_flechas
        ldx     #T_O_PAG
        jmp     @pon
@con_valor:
        cmp     #1
        beq     @color
        jsr     valor_si_no             ; A = 0/1 (關/開)
        beq     @no
        ldx     #T_O_SI
        bne     @pon
@no:    ldx     #T_O_NO
        bne     @pon
@color: lda     opc_bits
        and     #%1100
        lsr                             ; 2 x tema: el nombre está en T_O_T0 + 2 x tema
        clc
        adc     #T_O_T0
        tax
@pon:   jsr     txt_ptr
        lda     ptr
        sta     opc_valp
        lda     ptr+1
        sta     opc_valp+1
        ldy     #0                      ; el ancho (bytes = columnas)
@w:     lda     (ptr),y
        beq     @fin
        iny
        bne     @w
@fin:   sty     opc_valw
        rts

; A = 0/1 según el valor 開/關 de la opción opc_i (0, 2, 3, 4, 5).
valor_si_no:
        lda     opc_i
        beq     @diag
        cmp     #2
        beq     @ule
        cmp     #3
        beq     @ulr
        cmp     #4
        beq     @gg
        lda     opc_rst                 ; 5: RESET reinicia el juego
        rts
@diag:  lda     opc_bits
        and     #1
        rts
@ule:   lda     opc_bits                ; bit 1 a 1 = 關
        and     #2
        eor     #2
        rts
@ulr:   lda     opc_bits                ; bit 6 a 1 = 關
        and     #$40
        eor     #$40
        rts
@gg:    lda     opc_bits
        and     #$80
        rts

; ◀ (bit 1 de nuevos) o ▶ (bit 0) sobre la opción elegida (0-5).
opc_cambia:
        lda     opc_sel
        cmp     #1
        beq     @col
        cmp     #0
        beq     @diag
        cmp     #5
        beq     @rst
        cmp     #4
        beq     @gg
        ldx     #%0010                  ; 2: al encender (bit 1); 3: tras RESET (bit 6), a 1 = 關
        cmp     #2
        beq     @u
        ldx     #%1000000
@u:     stx     opc_tmp
        lda     nuevos                  ; ▶ = 開 (el bit a 0), ◀ = 關 (el bit a 1)
        lsr
        lda     opc_tmp
        bcc     @un
        eor     #$FF
        and     opc_bits
        jmp     @st
@un:    ora     opc_bits
        bne     @st
@diag:  lda     nuevos                  ; ▶ = 開 (bit 0 a 1), ◀ = 關
        lsr
        lda     opc_bits
        bcc     @dn
        ora     #%0001
        bne     @st
@dn:    and     #%11111110
@st:    sta     opc_bits
@fin:   rts
@gg:    lda     nuevos                  ; 金手指 (bit 7): ▶ = 開, ◀ = 關
        lsr
        lda     opc_bits
        bcc     @gn
        ora     #%10000000
        bne     @st
@gn:    and     #%01111111
        sta     opc_bits
        rts
@rst:   lda     nuevos                  ; RESET reinicia el juego (opc_rst)
        lsr
        lda     #0
        rol
        sta     opc_rst
        rts
@col:   lda     nuevos                  ; el tema (bits 2-3) da la vuelta
        lsr
        lda     opc_bits
        bcc     @ci
        clc
        adc     #4
        jmp     @cm
@ci:    sec
        sbc     #4
@cm:    and     #%1100
        sta     opc_tmp
        lda     opc_bits
        and     #%1110011
        ora     opc_tmp
        jmp     @st

; ---------------------------------------------------------------------------------------------- páginas 8px (inglés, fase 1)
; Entra en una subpágina 8px: fuente 8px (REG_CHR = 3), pantalla en blanco y atributos a cero.
entra_8px:
        lda     #0
        sta     PPUMASK
        lda     #3
        jsr     reg_chr
        lda     #$FF
        jsr     fila_roja
        lda     #3                      ; el título, en el color de la línea de información
        jsr     fila_info
        jmp     borrar_pantalla

; Vuelve de una subpágina a las opciones a 16 px.
vuelve_opc:
        lda     #0
        sta     PPUMASK
        lda     #$FF
        jsr     fila_info
        jmp     opc_dibuja

; Página de volumen (inglés, 8px): los seis chips, ▲ ▼ eligen y ◀ ▶ cambian su paso (-4 a +4).
pagina_volumen:
        jsr     entra_8px
        lda     #<fijos_vol
        sta     ptr
        lda     #>fijos_vol
        sta     ptr+1
        jsr     textos_fijos
        lda     #CHIP0
        sta     opc_sel
        ldx     #CHIP_FIN - 1
@v:     stx     opc_i
        jsr     vol_fila
        ldx     opc_i
        dex
        cpx     #CHIP0
        bcs     @v
        jsr     vol_roja
        jsr     encender
@bucle: jsr     espera_pad
        jsr     repetir
        lda     nuevos
        and     #%01010000              ; B o Start: otra vez las opciones
        beq     :+
        lda     #O_VOL
        sta     opc_sel
        jmp     vuelve_opc
:       lda     nuevos
        and     #%00000100
        beq     :+
        ldx     opc_sel
        inx
        cpx     #CHIP_FIN
        bcc     @a
        ldx     #CHIP0
@a:     stx     opc_sel
:       lda     nuevos
        and     #%00001000
        beq     :+
        ldx     opc_sel
        cpx     #CHIP0
        bne     @b
        ldx     #CHIP_FIN
@b:     dex
        stx     opc_sel
:       jsr     vol_roja
        lda     nuevos
        and     #%00000011
        beq     @sin
        jsr     vol_cambia
        ldx     opc_sel
        jsr     vol_fila
@sin:   jsr     sin_scroll
        jmp     @bucle

vol_roja:
        ldx     opc_sel
        lda     vol_roja_reg-CHIP0,x
        jmp     fila_roja

vol_cambia:
        ldx     opc_sel
        lda     nuevos
        lsr
        bcc     @vi
        lda     vol_reg-CHIP0,x         ; ▶ sube (tope en +4)
        cmp     #8
        bcs     @vi
        inc     vol_reg-CHIP0,x
@vi:    lda     nuevos
        and     #%00000010              ; ◀ baja (tope en -4)
        beq     @fin
        lda     vol_reg-CHIP0,x
        beq     @fin
        dec     vol_reg-CHIP0,x
@fin:   rts

; La fila del chip X (9-14): «FDS   ◀ -2 ▶  ███------» (nombre, paso con signo y barra de 9).
vol_fila:
        stx     opc_i
        lda     vol_hi-CHIP0,x
        pha
        lda     vol_lo-CHIP0,x
        tax
        pla
        jsr     ppu_dir
        ldx     opc_i
        lda     vol_reg-CHIP0,x
        sta     opc_tmp
        txa
        sec
        sbc     #CHIP0
        asl
        sta     opc_r
        asl
        adc     opc_r
        tay                             ; 6 x chip: su nombre
        ldx     #6
@n:     lda     vol_nom,y
        sta     PPUDATA
        iny
        dex
        bne     @n
        lda     #C_IZQ
        sta     PPUDATA
        jsr     espacio
        ldx     #'+'
        lda     opc_tmp
        sec
        sbc     #4
        bcs     @pos
        eor     #$FF
        adc     #1
        ldx     #'-'
@pos:   bne     @sig
        ldx     #0                      ; el 0, sin signo
@sig:   ora     #'0'
        pha
        ldy     #8
        txa
        beq     @s0
        sta     PPUDATA
        iny
@s0:    pla
        sta     PPUDATA
        iny
        jsr     espacio
        lda     #C_CURSOR
        sta     PPUDATA
        iny
        iny
        lda     #14                     ; la barra siempre en la misma columna
@r:     cpy     #14
        bcs     @barra
        jsr     espacio
        iny
        bne     @r
@barra: ldx     #0
@b:     lda     #C_BLOQUE
        cpx     opc_tmp
        bcc     @p
        beq     @p
        lda     #'-'
@p:     sta     PPUDATA
        inx
        cpx     #9
        bne     @b
        rts

; Controles y acerca de (inglés, 8px).
pagina_texto:
        jsr     entra_8px
        lda     opc_sel
        cmp     #7
        beq     @ctl
        lda     #<fijos_acd
        ldx     #>fijos_acd
        bne     @pon
@ctl:   lda     #<fijos_ctl
        ldx     #>fijos_ctl
@pon:   sta     ptr
        stx     ptr+1
        jsr     textos_fijos
        jsr     encender
@cw:    jsr     espera_pad
        lda     nuevos
        and     #%11010000              ; B, A o Start: otra vez las opciones
        beq     @cw
        jmp     vuelve_opc

; Una pulsación nueva cada fotograma: espera la NMI y deja en `nuevos` lo recién pulsado.
espera_pad:
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        lda     antes
        eor     #$FF
        and     botones
        sta     nuevos
        lda     botones
        sta     antes
        rts

; Enciende la pantalla en un VBlank; lo que esté pulsado ahora no cuenta.
encender:
        lda     #$FF
        sta     antes
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        jsr     sin_scroll
        lda     #%00001010
        sta     PPUMASK
        rts

opc_guardar:
        ldx     #3
@f:     lda     firma_opc,x
        sta     OPC,x
        dex
        bpl     @f
        lda     vol_reg
        sta     OPC+4
        clc
        adc     #$5A
        sta     OPC+5
        lda     opc_bits
        sta     OPC+6
        clc
        adc     #$A5
        sta     OPC+7
        lda     #$5A                    ; los seis pasos y su suma
        sta     opc_tmp
        ldx     #5
@v:     lda     vol_reg,x
        sta     OPC+8,x
        clc
        adc     opc_tmp
        sta     opc_tmp
        dex
        bpl     @v
        sta     OPC+14
        lda     opc_rst
        sta     OPC+15
        clc
        adc     #$A5
        sta     OPC+16
        rts

        .segment "OPCOVL"
        .include "zh_strings.inc"       ; zh_rst_label, zh_rst_desc (y el resto, para fases siguientes)

; Etiquetas y descripciones ($FE = texto propio zh_*, $FF = ninguna)
etq_id:     .byte   T_O_DIA, T_O_COL, T_O_ULE, T_O_ULR, T_O_GG, $FE, T_O_VOL, T_O_CTL, T_O_ACD
desc_id:    .byte   T_O_DN, $FF, T_O_UN, T_O_URN, T_O_GGN, $FE, T_O_VD1, T_O_PAG, T_O_PAG
; Página de volumen: fila de cada chip (7, 9, ... 17, desde la columna 2), su fila roja y su nombre (seis letras)
vol_hi:     .byte   >(NT + 7 * 32 + 2), >(NT + 9 * 32 + 2), >(NT + 11 * 32 + 2), >(NT + 13 * 32 + 2), >(NT + 15 * 32 + 2), >(NT + 17 * 32 + 2)
vol_lo:     .byte   <(NT + 7 * 32 + 2), <(NT + 9 * 32 + 2), <(NT + 11 * 32 + 2), <(NT + 13 * 32 + 2), <(NT + 15 * 32 + 2), <(NT + 17 * 32 + 2)
vol_roja_reg: .byte 7, 9, 11, 13, 15, 17
vol_nom:    .byte   "FDS   VRC6  VRC7  5B    N163  MMC5  "

; Textos fijos de las subpáginas en inglés (fase 1: 8px)
fijos_vol:
        texto   NT + 3 * 32 + 1,        "Expansion audio volume"
        texto   NT + 21 * 32 + 1,       "0 = calibrated volume"
        texto   NT + 22 * 32 + 1,       "Heard on Famicom or NES mod"
        texto   NT + 26 * 32 + 1,       "Up/Down: choose option"
        texto   NT + 27 * 32 + 1,       {C_IZQ, C_CURSOR, " change  B save and exit"}
        .byte   $FF
fijos_ctl:
        texto   NT + 3 * 32 + 1,        "Controls"
        texto   NT + 6 * 32 + 1,        "In the list"
        texto   NT + 7 * 32 + 2,        "A / Start     open or play"
        texto   NT + 8 * 32 + 2,        "B             go back"
        texto   NT + 9 * 32 + 2,        "Up/Down       move (hold)"
        texto   NT + 10 * 32 + 2,       {C_IZQ, C_CURSOR, "            change page"}
        texto   NT + 11 * 32 + 2,       {"Select+", C_IZQ, C_CURSOR, "     jump by letter"}
        texto   NT + 12 * 32 + 2,       "Select        options"
        texto   NT + 13 * 32 + 2,       "Up/Down at the edge: page"
        texto   NT + 14 * 32 + 1,       "In a game"
        texto   NT + 15 * 32 + 2,       "Hold RESET    back to menu"
        texto   NT + 16 * 32 + 2,       "Lava kit: Select 2.5 s,"
        texto   NT + 17 * 32 + 2,       "then Select+A 5 s"
        texto   NT + 18 * 32 + 2,       "FDS: B+Select flips the side"
        texto   NT + 27 * 32 + 1,       "A, B or Start: back"
        .byte   $FF
fijos_acd:
        texto   NT + 3 * 32 + 1,        "About"
        texto   NT + 6 * 32 + 1,        {"OpenFirmware N8 v", VERSION_OS}
        texto   NT + 7 * 32 + 1,        "Free firmware for the"
        texto   NT + 8 * 32 + 1,        "EverDrive N8 (Chinese clone)"
        texto   NT + 10 * 32 + 1,       "Developer:"
        texto   NT + 11 * 32 + 2,       "Luisk Aycardi"
        texto   NT + 12 * 32 + 1,       "License: GPL-3.0-or-later"
        texto   NT + 14 * 32 + 1,       "Source code:"
        texto   NT + 15 * 32 + 2,       "github.com/LuiskAycardi/"
        texto   NT + 16 * 32 + 2,       "OpenFirmware-EverDrive-N8-"
        texto   NT + 17 * 32 + 2,       "ChinaVersion"
        texto   NT + 19 * 32 + 1,       "Support the project:"
        texto   NT + 20 * 32 + 2,       "ko-fi.com/luiskaycardi"
        texto   NT + 27 * 32 + 1,       "A, B or Start: back"
        .byte   $FF
