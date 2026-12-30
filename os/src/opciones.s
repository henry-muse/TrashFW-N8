; opciones.s — pantalla de opciones del menú (toque de Select o Select+Start), TrashFW-N8. GPL-3.0-or-later.
;
; Nueve opciones en chino a 16 px (zh16.s), de cinco en cinco por página (la segunda, cuatro), etiqueta y valor en la
; misma fila lógica: diagnóstico, colores, último juego al encender, último juego tras RESET, trucos Game Genie
; （金手指）, RESET reinicia el juego, volumen, controles y acerca de. ▲ ▼ eligen (la elegida, en rojo: REG_ROJA con
; su bit de pareja), ◀ ▶ cambian el valor (開/關； los colores dan la vuelta y se ven al momento). Volumen, controles
; y acerca de abren su página con A o ▶: en la fase 2 esas tres páginas van en chino a 16 px (zh_pintar modo 2).
; B o Start vuelven a la lista y lo guardan en el banco 8 (PRG-RAM con pila, $6120: "N8OP", +4 paso del FDS, +5 suma,
; +6 opciones, +7 suma + $A5, +8..+13 pasos de los seis chips, +14 suma, +15 RESET reinicia el juego, +16 suma).
; Opciones (opc_bits): bit 0 = diagnóstico, bit 1 = 1 si NO se abre el último juego al encender, bits 2-3 = tema,
; bit 4 = 1 si el FDS no espera la música, bit 5 = 手動入碟 (el FDS espera a pulsar A), bit 6 = 1 si NO se
; vuelve al juego tras RESET, bit 7 = trucos Game Genie.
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

        .import compon_ayuda, compon_diag, vol_reg, opc_bits, ppu_dir, espacio, sin_scroll, repetir
        .import reencender, opc_rst, opc_info, firma_opc, opc_cargar, opc_sd_err, tipo_arranque, arch_lba, grabar_sector, fila_roja, fila_info, fila_reg, fila_dst, fila_blanca, copia_src, txt_ptr
.import abrir_edfc, dir_buscar, arch_abrir, arch_leer, arch_avanzar, arch_tam, sector, fat_error, borrar_pantalla, zh_modo_ant
        .import sd_iniciar, fat_montar, leer_sector
        .import zh_pintar, zh_prepara, zh_escribe, zh_cabe_fila, zh_espera_vb, paleta, releer_lista, zh_opc_pag
        .importzp ptr, src, dst, nmis, botones, antes, nuevos, sel_ant, mando_on, nombre, sd_lba

NT       = $2000
OPCIONES = 13
O_VOL    = 8                    ; volumen, controles (9) y acerca de (10) abren página; 7 = 手動入碟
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
lg_rest:    .res 2              ; bytes que faltan por subir del LOGO.BIN (logo_boot)
lg_sec:     .res 2              ; bytes que quedan en el sector en curso
lg_cnt:     .res 1
opc_save_res: .res 1             ; phase2.5: 0 sin guardar, 1 ok, 2 fallo (desc de la opción 12)

        .segment "OPCOVL"
        ovl_cabecera OVL_OPC
        jmp     opc_pantalla            ; $7010
        jmp     logo_boot               ; $7013

opc_pantalla:
        lda     #0
        sta     opc_sel
        sta     opc_pag
opc_dibuja:                             ; compone la página y la pinta a 16 px (también al volver de una subpágina)
        lda     opc_pag
        sta     zh_opc_pag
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
        cmp     #12                     ; 12 = 儲存在SD卡: A guarda ya
        beq     @guardar
        cmp     #O_VOL
        bcc     @mover
        cmp     #11                     ; 11 = 顯示遊戲資訊: A no abre página
        bcs     @mover
        jmp     @abrir
@guardar:
        jsr     opc_guardar             ; phase2.5: solo este botón escribe (SD + pila)
        lda     opc_sd_err
        beq     :+
        lda     #2
        bne     :++
:       lda     #1
:       sta     opc_save_res
        jmp     opc_dibuja              ; la descripción enseña 儲存成功/儲存失敗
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
        cmp     #11
        bcs     @cambia                  ; 顯示遊戲資訊: ◀ ▶ cambian el valor
        lda     nuevos                  ; en volumen/controles/acerca de, ▶ abre su página
        and     #%00000001
        bne     @abrir
        beq     @sin
@cambia:
        jsr     opc_cambia
        lda     #0                      ; phase2.5: cambiar no guarda; solo 儲存在SD卡 escribe
        sta     opc_save_res
        lda     opc_sel                 ; la fila del valor otra vez (etiqueta y valor): expandir ahora,
        jsr     fila_de_sel             ; escribir en el VBlank siguiente
        sta     opc_r
        lda     opc_sel
        jsr     componer_opcion
        lda     opc_r                   ; un valor con glifos nuevos (nombre de tema): repintar la página
        jsr     zh_cabe_fila
        bne     :+
        jmp     opc_dibuja
:       ldx     opc_r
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
@salir:                                 ; phase2.5: salir no guarda
        lda     #0                      ; que leer_pagina no pinte: se pinta una sola vez, ya con diag/ayuda
        sta     mando_on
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
        cmp     #10
        bcc     @una
        lda     #2
        rts
@una:   lda     #1
        rts
@cero:  lda     #0
        rts

; A = fila lógica (1-5) de la opción A en su página.
fila_de_sel:
        cmp     #5
        bcc     @una
        cmp     #10
        bcc     @dos
        sec
        sbc     #9                      ; 10 -> fila 1
        rts
@dos:   sec
        sbc     #4                      ; 5-9 -> filas 1-5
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
        ldx     #5                      ; las cinco filas de opciones en blanco (la tercera página solo trae una)
@bl:    jsr     fila_dst
        jsr     fila_blanca
        dex
        bne     @bl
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
        lda     #'3'
        iny
        sta     (dst),y
        lda     opc_pag                 ; las opciones de la página: 0-4, 5-9 o 10
        asl
        asl
        clc
        adc     opc_pag                 ; página x 5
@ini:   sta     opc_i
@b:     lda     opc_i
        cmp     #OPCIONES
        bcs     @desc
        jsr     fila_de_sel
        sta     opc_r
        lda     opc_i
        jsr     componer_opcion
        lda     opc_i                   ; su descripción en la fila 9+ (no se pinta: zh16 reparte sus glifos
        pha                             ; y mover el cursor no repinta la página entera)
        jsr     fila_de_sel
        clc
        adc     #8
        sta     opc_r
        jsr     desc_componer
        pla
        sta     opc_i
        inc     opc_i
        lda     opc_i
        cmp     #5
        beq     @fin_pag
        cmp     #10
        bne     @b
@fin_pag:
        lda     opc_pag
        asl
        asl
        clc
        adc     opc_pag
        clc
        adc     #5
        cmp     opc_i
        bne     @b                       ; aún no se acabó esta página
        jmp     @desc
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
        lda     opc_sel
        sta     opc_i
        lda     #6
        sta     opc_r
; La descripción de la opción opc_i en la fila lógica opc_r.
desc_componer:
        ldx     opc_r
        jsr     fila_dst
        jsr     fila_blanca
        ldx     opc_i
        lda     desc_id,x
        cmp     #$FF
        beq     @fin
        cmp     #$FE                    ; la de RESET: texto propio
        beq     @propio
        cmp     #$FD                    ; la del FDS: texto propio
        beq     @fds
        cmp     #$FC                    ; la manual: texto propio
        beq     @manual
        cmp     #$FB                    ; 顯示遊戲資訊: texto propio
        beq     @info
        cmp     #$FA                    ; 儲存在SD卡: descripción o resultado
        beq     @save
        tax
        jsr     txt_src_opc
        ldy     #0
        jmp     copia_src
@save:  lda     #<zh_save_desc
        sta     src
        lda     #>zh_save_desc
        sta     src+1
        lda     opc_save_res
        beq     @sd2
        cmp     #1
        bne     :+
        lda     #<zh_save_ok
        sta     src
        lda     #>zh_save_ok
        sta     src+1
        bne     @sd2
:       lda     #<zh_save_fail
        sta     src
        lda     #>zh_save_fail
        sta     src+1
@sd2:   ldy     #0
        jmp     copia_src
@info:  lda     #<zh_info_desc
        sta     src
        lda     #>zh_info_desc
        sta     src+1
        ldy     #0
        jmp     copia_src
@manual:
        lda     #<zh_manual_desc
        sta     src
        lda     #>zh_manual_desc
        sta     src+1
        ldy     #0
        jmp     copia_src
@fds:   lda     #<zh_fds_desc
        sta     src
        lda     #>zh_fds_desc
        sta     src+1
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
        cmp     #$FD
        beq     @fds
        cmp     #$FC
        beq     @manual
        cmp     #$FB
        beq     @info
        cmp     #$FA
        beq     @save
        tax
        jsr     txt_src_opc
        jmp     @etq
@save:  lda     #<zh_save_label
        sta     src
        lda     #>zh_save_label
        sta     src+1
        jmp     @etq
@info:  lda     #<zh_info_label
        sta     src
        lda     #>zh_info_label
        sta     src+1
        jmp     @etq
@manual:
        lda     #<zh_manual_label
        sta     src
        lda     #>zh_manual_label
        sta     src+1
        jmp     @etq
@fds:   lda     #<zh_fds_label
        sta     src
        lda     #>zh_fds_label
        sta     src+1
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
        cmp     #12                     ; 儲存在SD卡: «撳A儲存», sin flechas
        bne     :+
        lda     #0
        sta     opc_flechas
        lda     #<zh_save_val
        sta     opc_valp
        lda     #>zh_save_val
        sta     opc_valp+1
        lda     #7
        sta     opc_valw
        rts
:       cmp     #11
        beq     @con_valor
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
        cmp     #5
        beq     @rst
        cmp     #7
        beq     @manual
        cmp     #11
        beq     @info
        lda     opc_bits                ; 6: FDS, bit 4 a 1 = 關 (no espera la música)
        and     #$10
        eor     #$10
        rts
@rst:   lda     opc_rst                 ; 5: RESET reinicia el juego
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
@manual:
        lda     opc_bits                ; 7: 手動入碟, bit 5 a 1 = 開
        and     #$20
        rts
@info:  lda     opc_info                ; 11: 顯示遊戲資訊
        rts

; ◀ (bit 1 de nuevos) o ▶ (bit 0) sobre la opción elegida (0-5).
opc_cambia:
        lda     opc_sel
        cmp     #12                     ; 儲存在SD卡: ◀ ▶ no hacen nada
        bne     :+
        rts
:       cmp     #1
        bne     :+
        jmp     @col
:       cmp     #0
        beq     @diag
        cmp     #5
        bne     :+
        jmp     @rst
:
        cmp     #4
        beq     @gg
        cmp     #7
        beq     @manual
        cmp     #11
        bne     :+
        jmp     @info2
:       ldx     #%0010                  ; 2: al encender (bit 1); 3: tras RESET (bit 6); 6: FDS (bit 4), a 1 = 關
        cmp     #2
        beq     @u
        ldx     #%10000
        cmp     #6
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
@manual:
        lda     nuevos                  ; 手動入碟 (bit 5): ▶ = 開, ◀ = 關
        lsr
        lda     opc_bits
        bcc     @mn
        ora     #%00100000
        bne     @st
@mn:    and     #%11011111
        sta     opc_bits
        rts
@info2: lda     nuevos                  ; 顯示遊戲資訊 (opc_info): ▶ = 開, ◀ = 關
        lsr
        lda     #0
        rol
        sta     opc_info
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

; ---------------------------------------------------------------------------------------------- subpáginas 16px (fase 2)
; Volumen, controles y acerca de: filas lógicas compuestas en filas_txt y pintadas con zh_pintar modo 2
; (14 filas). Cambiar un volumen recompone su fila y la escribe en el VBlank (zh_prepara/zh_escribe).
vuelve_opc:                             ; phase2.5: volver no guarda
        lda     #$FF
        jsr     fila_info
        jmp     opc_dibuja

; Las 14 filas lógicas en blanco y sin fila de información (subpáginas fase 2).
filas_limpias_opc:
        lda     #$FF
        jsr     fila_info
        ldx     #13
@b:     txa
        pha
        jsr     fila_dst
        jsr     fila_blanca
        pla
        tax
        dex
        bpl     @b
        rts

; Compone las filas de la tabla ptr: (fila, <texto, >texto)*, $FF al final.
comp_tabla:
        ldy     #0
@b:     lda     (ptr),y
        cmp     #$FF
        beq     @fin
        tax
        iny
        lda     (ptr),y
        sta     src
        iny
        lda     (ptr),y
        sta     src+1
        iny
        sty     opc_tmp
        jsr     fila_dst
        jsr     fila_blanca
        ldy     #0
        jsr     copia_src
        ldy     opc_tmp
        bne     @b
@fin:   rts

; Página de volumen: los seis chips, ▲ ▼ eligen y ◀ ▶ cambian su paso (-4 a +4).
pagina_volumen:
        jsr     filas_limpias_opc
        lda     #<tabla_vol
        sta     ptr
        lda     #>tabla_vol
        sta     ptr+1
        jsr     comp_tabla
        lda     #CHIP0
        sta     opc_sel
        ldx     #CHIP_FIN - 1
@v:     stx     opc_i
        jsr     vol_fila
        ldx     opc_i
        dex
        cpx     #CHIP0
        bcs     @v
        lda     #2
        jsr     zh_pintar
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
        jsr     vol_fila                ; recomponer durante la pantalla, escribir en el VBlank
        lda     opc_sel
        sec
        sbc     #CHIP0 - 1
        tax
        jsr     zh_prepara
        jsr     zh_espera_vb
        jsr     zh_escribe
@sin:   jsr     sin_scroll
        jmp     @bucle

vol_roja:
        lda     opc_sel
        sec
        sbc     #CHIP0 - 1              ; fila lógica 1-6
        asl
        clc
        adc     #2 + $40                ; fila de tiles 2 + 2*fila, con pareja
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

; Compone la fila del chip X (CHIP0..): «磁碟機  ◀ -2 ▶  ███------» en su fila lógica.
vol_fila:
        stx     opc_i
        txa
        sec
        sbc     #CHIP0 - 1
        tax
        jsr     fila_dst
        jsr     fila_blanca
        lda     opc_i
        cmp     #CHIP0
        bne     @jug
        lda     #<zh_vol_fds
        sta     src
        lda     #>zh_vol_fds
        sta     src+1
        bne     @nom
@jug:   bne     @ascii
@ascii: sec
        sbc     #CHIP0 + 1              ; 0-4: VRC6 VRC7 5B N163 MMC5, 5 letras cada uno
        sta     opc_tmp
        asl
        adc     opc_tmp
        asl                             ; x 6 (nombre + dos ceros)
        clc
        adc     #<vol_nom
        sta     src
        lda     #>vol_nom
        adc     #0
        sta     src+1
@nom:   ldy     #0
        jsr     copia_src
        ldy     #7
        lda     #$8D                    ; ◀
        sta     (dst),y
        iny
        iny
        ldx     opc_i
        lda     vol_reg-CHIP0,x
        sta     opc_tmp
        sec
        sbc     #4
        bcs     @pos
        eor     #$FF
        clc
        adc     #1
        pha
        lda     #'-'
        sta     (dst),y
        iny
        pla
        bne     @dig
@pos:   beq     @dig                    ; el 0, sin signo (columna del signo en blanco)
        pha
        lda     #'+'
        sta     (dst),y
        iny
        pla
@dig:   ora     #'0'
        sta     (dst),y
        ldy     #12
        lda     #$81                    ; ▶
        sta     (dst),y
        ldy     #15                     ; la barra: paso+1 bloques de 9
        ldx     #0
@b:     lda     #'='                    ; barra (█ salía como columnas pegadas)
        cpx     opc_tmp
        bcc     @p
        beq     @p
        lda     #'-'
@p:     sta     (dst),y
        iny
        inx
        cpx     #9
        bne     @b
        rts

; Controles (9) y acerca de (10), a 16 px.
pagina_texto:
        jsr     filas_limpias_opc
        lda     opc_sel
        cmp     #9
        beq     @ctl
        lda     #<tabla_acd
        ldx     #>tabla_acd
        bne     @pon
@ctl:   lda     #<tabla_ctl
        ldx     #>tabla_ctl
@pon:   sta     ptr
        stx     ptr+1
        jsr     comp_tabla
        lda     #2
        jsr     zh_pintar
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

; ------------------------------------------------------------------------------------------------ logo de arranque
; EDFC/LOGO.BIN: «老番N8中文版» a letra enorme (muestra aprobada por Syste) + VintageGadgetHK / TrashFW en
; pequeño. Formato: «N8LG», versión 1, nº de tiles, paleta 0 y 1 (4+4), los patrones (tiles x 16), la
; nametable (960) y los atributos (64). Se sube en flujo sector a sector con la pantalla apagada, a un banco
; CHR que el menú no usa (REG_CHR = 3: tabla $0000 = banco 2), así la fuente y los glifos del menú quedan
; intactos; al salir se restaura REG_CHR, la paleta del tema y la nametable en blanco (zh_modo_ant = $FF
; obliga a zh_pintar a limpiar). Se ve unos 2 s (120 fotogramas) y cualquier botón lo salta. Si LOGO.BIN no
; está o está mal, no hay logo y se sigue al menú: nunca cuelga el arranque. Solo en frío (principal.s): un
; RESET o la vuelta de un juego no lo enseña, y el modo banco tampoco (va antes).
logo_boot:                              ; phase2.5: la SD se lee con el logo a la vista (o sin logo, antes del menú);
        lda     #0                      ; al arrancar no se escribe nada: solo guarda el botón 儲存在SD卡
        sta     opc_save_res
        sta     opc_tmp
        lda     tipo_arranque
        beq     :+
        jmp     @sin                     ; logo solo en frío
:
        jsr     abrir_edfc
        bcc     :+
        jmp     @sin
:
        lda     #<n_logo
        sta     nombre
        lda     #>n_logo
        sta     nombre+1
        jsr     dir_buscar
        bcc     :+
        jmp     @sin
:
        jsr     arch_abrir
        lda     arch_tam+1              ; al menos la cabecera + un tile + la pantalla (14+16+1024)
        cmp     #4
        bcs     :+
        jmp     @sin
:
        jsr     arch_leer
        bcc     :+
        jmp     @sin
:
        ldx     #4                      ; «N8LG» + versión 1
@c:     lda     sector,x
        cmp     cab_logo,x
        beq     :+
        jmp     @sin
:
        dex
        bpl     @c
        lda     sector+5                ; nº de tiles (0 = mal)
        bne     :+
        jmp     @sin
:
        ; pantalla apagada (al arrancar ya lo está; por si acaso) y sin sustitución de fila de la FPGA
        lda     #0
        sta     PPUMASK
        lda     #$FF
        jsr     fila_roja
        lda     #$FF
        jsr     fila_info
        lda     #3                      ; tabla $0000 = banco CHR 2, que el menú no usa
        ldx     #REG_CHR
        jsr     fila_reg
        en      $3F00                   ; paletas: la 0 y la 1 del archivo, repetidas en 2-3 y sprites
        ldx     #4
@pal:   ldy     #0
@p:     lda     sector+6,y
        sta     PPUDATA
        iny
        cpy     #8
        bne     @p
        dex
        bne     @pal
        en      $0000                   ; patrones, en flujo desde el sector ya leído (tras la cabecera)
        lda     sector+5
        sta     lg_rest                 ; tiles x 16, desplazando el contador de 16 bits
        lda     #0
        sta     lg_rest+1
        ldx     #4
@sh:    asl     lg_rest
        rol     lg_rest+1
        dex
        bne     @sh
        lda     #<(sector+14)
        sta     ptr
        lda     #>(sector+14)
        sta     ptr+1
        lda     #<(512-14)
        sta     lg_sec
        lda     #>(512-14)
        sta     lg_sec+1
        jsr     lg_subir
        bcs     @mal
        en      $2000                   ; nametable + atributos, seguidos en el archivo y en la PPU
        lda     #<1024
        sta     lg_rest
        lda     #>1024
        sta     lg_rest+1
        jsr     lg_subir
        bcs     @mal
        jsr     zh_espera_vb            ; encender solo en VBlank, sin fotograma partido
        jsr     sin_scroll
        lda     #%00001010
        sta     PPUMASK
        lda     #1
        sta     mando_on                ; el mando, para saltarlo con cualquier botón
        lda     #$FF
        sta     antes                   ; lo que esté pulsado al encender no cuenta; una pulsación nueva sí
        jsr     opc_sd_leer             ; phase2.5: leer SETTINGS.BIN mientras se ve el logo
        lda     #$FF
        sta     opc_tmp                 ; ya leída: @sin no repite
        lda     #120                    ; unos 2 s
        sta     lg_cnt
@ver:   jsr     espera_pad
        lda     nuevos
        bne     @salir
        dec     lg_cnt
        bne     @ver
@salir: jsr     zh_espera_vb            ; apagar en VBlank y dejar la pantalla como la espera el menú
        lda     #0
        sta     PPUMASK
@mal:   lda     #0
        ldx     #REG_CHR
        jsr     fila_reg
        jsr     paleta
        jsr     borrar_pantalla
        lda     #$FF
        sta     zh_modo_ant
        sta     antes
@sin:   lda     opc_tmp                 ; sin logo (o RESET): leer la SD ahora, antes del menú
        cmp     #$FF
        beq     :+
        jsr     opc_sd_leer
        jsr     paleta                  ; phase2.7: principal puso la paleta por defecto antes de leer la SD;
                                        ; sin logo no había reaplicación y el menú volvía al tema clásico
:       lda     #0                      ; sin logo no es un error de la tarjeta
        sta     fat_error
        lda     #0
        sta     opc_tmp
        rts

; Sube lg_rest bytes en flujo a PPUDATA desde el archivo (ptr/lg_sec = lo que queda del sector en curso).
; Acarreo = 1 si la tarjeta falla a mitad.
lg_subir:
@b:     ldy     #0
        lda     (ptr),y
        sta     PPUDATA
        inc     ptr
        bne     :+
        inc     ptr+1
:       lda     lg_sec                  ; contar también el último byte: si no, la nametable
        bne     :+                      ; empezaba un byte antes y toda la pantalla iba corrida
        dec     lg_sec+1
:       dec     lg_sec
        lda     lg_rest
        bne     :+
        dec     lg_rest+1
:       dec     lg_rest
        lda     lg_rest
        ora     lg_rest+1
        beq     @fin
        lda     lg_sec
        ora     lg_sec+1
        bne     @b
        jsr     arch_avanzar            ; sector siguiente del archivo
        bcs     @err
        jsr     arch_leer
        bcs     @err
        lda     #<sector
        sta     ptr
        lda     #>sector
        sta     ptr+1
        lda     #<512
        sta     lg_sec
        lda     #>512
        sta     lg_sec+1
        jmp     @b
@fin:   clc
        rts
@err:   sec
        rts

n_logo:     .byte "LOGO    BIN"
cab_logo:   .byte "N8LG", 1

opc_guardar:
        jmp     opc_sd_grabar           ; phase2.6: la SD es la única fuente; la pila N8OP ya no se lee ni se escribe

; Compone el sector SETTINGS (N8OP de 19 bytes, resto a cero) desde los valores en RAM.
; Se llama DESPUÉS de buscar el archivo: dir_buscar usa `sector` para el directorio.
opc_sector:
        ldx     #0
        lda     #0
@z:     sta     sector,x
        sta     sector+256,x
        inx
        bne     @z
        ldx     #3
@f:     lda     firma_opc,x
        sta     sector,x
        dex
        bpl     @f
        lda     vol_reg
        sta     sector+4
        clc
        adc     #$5A
        sta     sector+5
        lda     opc_bits
        sta     sector+6
        clc
        adc     #$A5
        sta     sector+7
        lda     #$5A                    ; los seis pasos y su suma
        sta     opc_tmp
        ldx     #5
@v:     lda     vol_reg,x
        sta     sector+8,x
        clc
        adc     opc_tmp
        sta     opc_tmp
        dex
        bpl     @v
        sta     sector+14
        lda     opc_rst
        sta     sector+15
        clc
        adc     #$A5
        sta     sector+16
        lda     opc_info
        sta     sector+17
        clc
        adc     #$A5
        sta     sector+18
        rts

; --- EDFC/SETTINGS.BIN: un sector con el mismo N8OP de 19 bytes (resto a cero). La SD manda: la pila de la
; PRG-RAM puede no sobrevivir al apagado en el clon. Sin archivo o corrupto: vale el N8OP de la pila.
n_settings: .byte "SETTINGSBIN"   ; 8.3 sin relleno: SETTINGS ya mide 8 (con un espacio nunca se encontraba)
opc_sd_buscar:                          ; acarreo = 0: SETTINGS.BIN abierto (arch_lba = su primer sector)
        jsr     abrir_edfc
        bcs     @no
        lda     #<n_settings
        sta     nombre
        lda     #>n_settings
        sta     nombre+1
        jsr     dir_buscar
        bcs     @no
        jsr     arch_abrir
        clc
@no:    rts
opc_sd_leer:
        jsr     opc_sd_buscar
        bcs     @fin
        jsr     arch_leer
        bcs     @fin
        ldx     #3                      ; firma N8OP y suma del volumen: si no, corrupto y no se toca nada
@f:     lda     sector,x
        cmp     firma_opc,x
        bne     @fin
        dex
        bpl     @f
        lda     sector+4
        cmp     #9
        bcs     @fin
        clc
        adc     #$5A
        cmp     sector+5
        bne     @fin
        jsr     opc_cargar              ; phase2.6: opc_cargar lee `sector` directamente (sin pasar por la pila)
        rts
@fin:   rts
opc_sd_grabar:
        lda     #0
        sta     opc_sd_err
        jsr     @intento
        bcc     @fin
        jsr     sd_iniciar              ; phase2.4: reintento tras reiniciar la tarjeta y remontar
        bcs     @fin
        jsr     fat_montar
        bcs     @fin
        jsr     @intento
@fin:   rts
@intento:
        jsr     opc_sd_buscar
        bcc     @hay
        lda     #1
        sta     opc_sd_err
        sec
        rts
@hay:   jsr     opc_sector
        ldx     #3
@l:     lda     arch_lba,x
        sta     sd_lba,x
        dex
        bpl     @l
        jsr     grabar_sector
        bcc     @ver
        lda     fat_error               ; phase2.6: 2A CMD24, 2B bloque rechazado, 2C ocupada (sd.s E_*)
        ora     #$20
        sta     opc_sd_err
        sec
        rts
@ver:   ldx     #3                      ; leer de vuelta y comprobar la firma
@l2:    lda     arch_lba,x
        sta     sd_lba,x
        dex
        bpl     @l2
        jsr     leer_sector
        bcs     @mal
        ldx     #3
@f:     lda     sector,x
        cmp     firma_opc,x
        bne     @mal
        dex
        bpl     @f
        lda     #0
        sta     opc_sd_err
        clc
        rts
@mal:   lda     #3
        sta     opc_sd_err
        sec
        rts

        .segment "OPCOVL"
        .include "zh_strings.inc"       ; zh_rst_label, zh_rst_desc (y el resto, para fases siguientes)

; Etiquetas y descripciones ($FE = texto propio zh_*, $FF = ninguna)
etq_id:     .byte   T_O_DIA, T_O_COL, T_O_ULE, T_O_ULR, T_O_GG, $FE, $FD, $FC, T_O_VOL, T_O_CTL, T_O_ACD, $FB, $FA
desc_id:    .byte   T_O_DN, $FF, T_O_UN, T_O_URN, T_O_GGN, $FE, $FD, $FC, T_O_VD1, T_O_PAG, T_O_PAG, $FB, $FA
; Nombres ASCII de los chips 1-5 (el 0 es 磁碟機, zh_vol_fds), 5 letras cada uno
vol_nom:    .byte   "VRC6", 0, 0, "VRC7", 0, 0, "5B", 0, 0, 0, 0, "N163", 0, 0, "MMC5", 0, 0
; Tablas de filas de las subpáginas: (fila lógica, texto zh_*)
.macro fila_zh fila, cad
        .byte   fila, <(cad), >(cad)
.endmacro
tabla_vol:
        fila_zh 0, zh_o_vol
        fila_zh 8, zh_o_vp1
        fila_zh 9, zh_o_vp2
        fila_zh 11, zh_o_vd1
        fila_zh 12, zh_vol_help1
        fila_zh 13, zh_vol_help2
        .byte   $FF
tabla_ctl:
        fila_zh 0, zh_ctl_tit
        fila_zh 1, zh_ctl_l
        fila_zh 2, zh_ctl1
        fila_zh 3, zh_ctl2
        fila_zh 4, zh_ctl3
        fila_zh 5, zh_ctl4
        fila_zh 6, zh_ctl5
        fila_zh 7, zh_ctl6
        fila_zh 8, zh_ctl7
        fila_zh 9, zh_ctl_j
        fila_zh 10, zh_ctl8
        fila_zh 11, zh_ctl9
        fila_zh 12, zh_ctl11
        fila_zh 13, zh_ctl_back
        .byte   $FF
tabla_acd:
        fila_zh 0, zh_acd_tit
        fila_zh 1, zh_acd1
        fila_zh 2, zh_acd2
        fila_zh 3, zh_acd3
        fila_zh 4, zh_acd4
        fila_zh 5, zh_acd5
        fila_zh 6, zh_acd6
        fila_zh 7, zh_acd7
        fila_zh 8, zh_acd8
        fila_zh 9, zh_acd9
        fila_zh 10, zh_acd10
        fila_zh 11, zh_acd11
        fila_zh 12, zh_acd12
        fila_zh 13, zh_ctl_back
        .byte   $FF
