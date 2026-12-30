; principal.s — OS propio del EverDrive N8 clon, etapa 6: menú ordenado, información del juego y último juego.
; GPL-3.0-or-later. La entrada y el tipo de arranque están en arranque.s; la SD en sd.s; la FAT en fat.s; el
; lanzador en lanzar.s.
;
; Con la pantalla apagada: inicializa la tarjeta, monta la FAT y recorre la carpeta actual una vez (cuenta las
; entradas y guarda dónde empieza cada bloque de 16). Después enciende la pantalla (páginas de 20 filas, nombres de
; 30 letras en las columnas 1-30; la fila elegida va en rojo, sin cursor). La información de diagnóstico (arranque,
; contadores, SD y mando en vivo) es una opción de la pantalla de opciones y de fábrica está oculta. Arriba y abajo mueven el
; cursor (al pasar del borde se cambia de página), derecha e izquierda cambian de página, A o Start abren la
; entrada (una carpeta se recorre; un juego se lanza) y B vuelve a la carpeta de arriba. Mantener una dirección la
; repite. Con Select pulsado solo valen derecha e izquierda (saltan a la letra siguiente o anterior): Select y luego
; Select+A es el reset del kit Lava. La lista va en orden alfabético (orden.s), con las carpetas primero; con el
; cursor quieto, la fila 26 muestra el mapper, los tamaños y si el juego tiene pila. La carpeta y el juego del último
; lanzamiento se guardan en la PRG-RAM con pila (banco 8): al encender, el menú vuelve a ellos. Un toque de Select (o Select+Start) abre la
; pantalla de opciones: el volumen del sonido de expansión (reg 137 del FPGA al lanzar), también en el banco 8.
;
; Los nombres: el largo (LFN) si lo hay, si no el 8.3 (con las minúsculas que marca Windows en el byte 12); sin la
; extensión «.nes»; las carpetas acaban en «/»; si no cabe, «…». No se listan «.», «..», lo oculto ni lo que
; empieza por punto (archivos de macOS como «._juego.nes»).
;
; La ruta (hasta PROF carpetas), la caché de páginas y el texto de la lista viven en el segmento GRANDE, dentro de
; la imagen del OS: llegan a cero al encender y sobreviven a los resets y a la vuelta de un juego, así que al volver
; de un juego el menú abre su carpeta con el cursor sobre él.

        .setcpu "6502"
        .include "os.inc"
        .include "version.inc"
        .include "textos_ids.inc"

        .export principal, nmi, ppu_dir, info_de_ent, dec16, fila_blanca, copia_src
        .export vol_reg, espacio, sin_scroll, repetir, subir_filas, releer_lista
        .export fila_roja, fila_info, fila_reg, reencender, firma_opc, opc_bits, opc_rst, opc_info, opc_sd_err, pintar_fijos, compon_ayuda, temas, opc_cargar
        .export filas_txt, fuente, paleta, reg_chr, borrar_pantalla, compon_diag, fila_dst, marca_fila
        .exportzp antes, nuevos, fila_sub, filas_pend, sel_ant
        .import txt_src, txt_ptr, ovl_localizar, ovl_cargar
        .import zh_cargar, zh_pintar, zh_ok, zh_cabe_fila
        .import zh_prepara, zh_prepara_src, zh_escribe
        .importzp zh_lista
        .exportzp ptr, dst, src, botones, nmis, mando_on, w16
        .import banco
        .import tipo_arranque, arranques, resets, vueltas
        .import sd_iniciar, sd_error, sd_r1, sd_sdhc
        .import fat_montar, dir_abrir_raiz, dir_abrir_c, dir_siguiente, dir_guardar, dir_restaurar, ent_clus
        .import fat_error, fat_tipo, fat_spc, lfn_buf, lfn_val
        .import lanzar, l_error, nombre_rbf, ultimo_juego, ult_pagina, ult_fila
        .import partida_pendiente, pt_err, banco_marca, fds_pend, partida_nombre, gg_pantalla, gg_aviso
        .import orden_ini, orden_clave, orden_fin, orden_k, orden_letra, ord_ok, orden_pos_ptr, orden_pos_traer
        .import orden_puesto
        .importzp ord_src, ord_k, ord_n
        .import leer_cabecera, l_prg16, l_chr8, l_cfg, arch_abrir, arch_leer
        .import fds_reconocer, fds_caras, fds_cod, fds_rev
        .importzp l_mapper, l_n20, l_vista
        .import nsf_es, sector
        .importzp dir_ent, dir_pos, clus

ESC_ESPERA = 60                 ; fotogramas quieto con el nombre al principio antes de desplazarlo: 1 s
ESC_PASO   = 8                  ; fotogramas por letra
ESC_FINAL  = 90                 ; fotogramas quieto con el final a la vista: 1,5 s
AVISO_FOT = 240                ; fotogramas que dura un aviso (M_GUARDADA, M_DISCO): 4 s
FILA_T   = 4                    ; fila de tiles de la primera fila de la lista (a doble alto: 4-5, 6-7, ...)
FILA_AYU = FILAS + 2            ; fila lógica de la ayuda (tiles 26-27)
FILA_DIAG = FILAS + 3           ; fila lógica del diagnóstico (tiles 28-29)
BLOQ    = 16                    ; entradas por bloque de la caché pag_pos (posición del recorrido al principio de cada uno)
MAX_PAG = 255                   ; páginas que se recuerdan: 4080 entradas por carpeta como mucho
PROF    = 8                     ; carpetas de profundidad
NOM     = 20                    ; caracteres del nombre de cada carpeta de la ruta
LFN_MAX = 64                    ; tamaño de lfn_buf (fat.s)

; ------------------------------------------------------------------------------------------------ variables
        .segment "ZEROPAGE"
ptr:        .res 2
botones:    .res 1              ; A en el bit 7 ... Derecha en el bit 0
tmp:        .res 1
tmp2:       .res 1
msk:        .res 1
nmis:       .res 2              ; lo incrementa la NMI: un fotograma = una NMI
mando_on:   .res 1              ; 0 mientras arranca: la NMI no lee el mando (ver nmi)
cuenta:     .res 1
sd_bien:    .res 1              ; 1 = hay carpeta y se puede navegar
sel_ant:    .res 1              ; fila donde está pintado el cursor ($FF = en ninguna)
antes:      .res 1              ; botones del fotograma anterior
nuevos:     .res 1              ; botones recién pulsados
dst:        .res 2              ; texto de la fila que se escribe
src:        .res 2              ; nombre que se copia
entradas:   .res 2              ; entradas de la carpeta
paginas:    .res 1
pagina:     .res 1              ; página a la vista (de FILAS entradas)
fila_c:     .res 1              ; fila del cursor (0-19)
filas_pag:  .res 1              ; entradas en la página a la vista
filas_pend: .res 1              ; filas de texto que faltan por subir a la PPU
fila_sub:   .res 1              ; siguiente fila que se sube
resto:      .res 1
tmp3:       .res 2              ; puesto (pagina x 20 + fila): producto parcial
dig:        .res 1
impreso:    .res 1
msj_ini:    .res 1              ; mensaje al encender la pantalla (lo que pasó con la partida pendiente)
w16:        .res 2              ; puesto o k en curso
cuenta2:    .res 1
info_pag:   .res 1              ; dónde estaba el cursor la última vez (fila 26: información del juego)
info_fila:  .res 1
info_cnt:   .res 1              ; fotogramas que faltan para leer la información (0 = ya está o no toca)
info_borrar: .res 1             ; 1 = vaciar la fila 26 (el cursor se ha movido)
rep_dir:    .res 1              ; dirección mantenida y fotogramas que lleva (repetición)
rep_cnt:    .res 1
pad_ant:    .res 1              ; la lectura anterior del mando, sin filtrar (NMI)
dir_min:    .res 1              ; las direcciones que han estado pulsadas en TODAS las lecturas del mando desde la última vez que repetir
                                ; miró (la NMI hace el AND; $FF = ninguna soltada). El OS puede estar bloqueado leyendo la SD varios
                                ; fotogramas sin llamar a repetir: una dirección soltada y vuelta a pulsar en ese tiempo no cuenta como mantenida.
sel_k:      .res 2              ; k (orden de la FAT) de la entrada del cursor (buscar_sel)
cur_k:      .res 2              ; k donde hay que poner el cursor después de recorrer la carpeta
cur_k_ok:   .res 1
ini_p:      .res 2              ; letra_ant: puesto de partida
pend_ini:   .res 1              ; filas pendientes al empezar el fotograma
repintar:   .res 1              ; 1 = se ha leído una página: volver a poner en rojo la fila del cursor
msg_num:    .res 1              ; mensaje que se está mostrando (L_* o M_*), mientras mensaje lo prepara
ayuda_msg:  .res 1              ; mensaje cuya ayuda está en la fila 27 (0 = la ayuda fija o el «Mando:» del diagnóstico)
aviso_cnt:  .res 1              ; fotogramas que faltan para que un aviso (M_GUARDADA, M_DISCO) se borre solo (0 = nada)
idi_fallo:  .res 1              ; L_SINLANG si al arrancar no se pudo cargar el idioma guardado
sel_tap:    .res 1              ; Select solo: fotogramas que lleva pulsado (1-30 = toque; 31 = mantener, kit Lava)

        .segment "BSS"
vol_reg:    .res 6              ; volumen del sonido de expansión de cada chip: FDS, VRC6, VRC7, 5B, N163, MMC5; 0-8 (4 = calibrado),
                                ; el valor del reg 137 al lanzar un juego con ese chip (lanzar.s)
opc_info:   .res 1              ; 顯示遊戲資訊 (1; de fábrica 1): N8OP +17 (y +18 = su suma + $A5). A 0, la fila de
                                ; información va en blanco y no se lee la cabecera del archivo al mover el cursor
opc_rst:    .res 1              ; RESET reinicia el juego (1; de fábrica 0): N8OP +15 (y +16 = su suma + $A5); lanzar.s, reg 136
opc_bits:   .res 1              ; opciones: bit 0 = diagnóstico a la vista (de fábrica, 0); bit 1 = 1: no abrir el último juego al
                                ; encender (de fábrica, 0 = sí); bits 2-3 = tema de colores (0 = clásico); bits 4-5 = idioma
                                ; (0 inglés, 1 español, 2 portugués; el 3 no vale); bit 6 = 1: tras RESET en un juego, el menú
                                ; abre la raíz con el cursor arriba (de fábrica, 0 = vuelve al juego); bit 7 = 1: trucos Game Genie
                                ; activados (de fábrica, 0 = no) (opciones.s, idioma.s, gg.s)
opc_sd_err: .res 1              ; phase2.6: resultado guardar SETTINGS ($FF sin intentar, 0 ok, 1 no encontrado, 2 CMD24, 3 verificación); residente, no en FDSBSS/banco 8
diag_err:   .res 1              ; código del error de la tarjeta o de la FAT que se ve en la fila de la SD
esc_act:    .res 1              ; 1 = el nombre de la fila elegida se desplaza (esc_pinta)
esc_pos:    .res 1              ; letras que se ha desplazado ya (0 = la fila tal como está en filas_txt)
esc_max:    .res 1              ; las que se desplaza en total (el nombre menos ANCHO letras)
esc_cnt:    .res 1              ; fotogramas hasta el siguiente paso

        .segment "GRANDE"
pag_pos:    .res 12 * MAX_PAG   ; posición del recorrido al principio de cada página (fat.s: dir_guardar)
filas_txt:  .res (FILAS + 4) * ANCHO    ; 0: cabecera; 1-10: la lista; 11: información; 12: ayuda; 13: diagnóstico (zh16.s)
filas_dir:  .res FILAS          ; $10 = la fila es una carpeta
esc_buf:    .res LFN_MAX + 1    ; el nombre entero de la fila elegida (con extensión, y «/» si es carpeta), para desplazarlo
corto_buf:  .res 14             ; nombre 8.3 como texto
num_buf:    .res 8
ruta_n:     .res 1              ; profundidad (0 = raíz)
ruta_clus:  .res 4 * PROF       ; clúster de cada carpeta de la ruta
ruta_pag:   .res PROF           ; página y fila del cursor en la carpeta de arriba (para volver con B)
ruta_fila:  .res PROF
ruta_nom:   .res NOM * PROF     ; nombre de cada carpeta (para la cabecera)
RUTA_TAM = 1 + 4 * PROF + PROF + PROF + NOM * PROF      ; ruta_n ... ruta_nom, seguidos

; ------------------------------------------------------------------------------------------------ código
        .segment "CODE"

.macro en dir                   ; coloca la escritura de la PPU en una dirección de la pantalla
        lda     #>(dir)
        ldx     #<(dir)
        jsr     ppu_dir
.endmacro


principal:
        lda     #$FF
        sta     dir_min
        sta     opc_sd_err              ; aún no se ha intentado guardar (el diagnóstico enseña FF, no un falso 00)
        jsr     opc_defecto             ; phase2.6: valores de fábrica; los de la SD llegan con el logo (opc_sd_leer)
        lda     #REG_CHR
        sta     REG_SEL
        lda     #0
        sta     REG_DAT

        jsr     subir_fuente
        jsr     paleta
        jsr     borrar_pantalla

        lda     #$80                    ; NMI activa con la pantalla apagada: cuenta fotogramas y lee el mando
        sta     PPUCTRL

        lda     tipo_arranque           ; al encender, la raíz (GRANDE ya llega a cero; por si acaso)
        bne     @no_frio
        sta     ruta_n
@no_frio:
        jsr     sd_iniciar
        bcc     :+
        jmp     @error_sd
:       jsr     fat_montar
        bcc     :+
        jmp     @error_fat
:       jsr     ovl_localizar           ; EDFC/OS.BIN: de ahí se leen los overlays (overlay.s)
        jsr     fuente_alta             ; y de ahí mismo, la mitad alta de la fuente 8px ($80-$FF: pantallas de fase 2)
        lda     #0
        sta     idi_fallo
        sta     sel_tap
        jsr     zh_cargar               ; los glifos chinos de EDFC/ZH.BIN (sin él, cuadros y aviso L_SINLANG)
        bne     :+
        lda     #L_SINLANG
        sta     idi_fallo
:       jsr     partida_pendiente       ; la partida del último juego (vuelta de juego o encendido con pila)
        sta     msj_ini
        jsr     fds_pend                ; y su disco FDS (solo al volver: la SRAM PRG no tiene pila)
        cmp     #0
        beq     :+
        sta     msj_ini
:       lda     msj_ini
        bne     :+
        lda     idi_fallo
        sta     msj_ini
:
        lda     #OVL_OPC                ; overlay 1: lee EDFC/SETTINGS.BIN (única fuente; sin archivo, de fábrica)
        jsr     ovl_cargar              ; y, solo en frío, el logo de arranque (opciones.s logo_boot)
        bcs     @sin_logo
        jsr     OVL_TAB + 3
@sin_logo:
        jsr     banco                   ; tras leer la SD: el modo banco usa los valores de la tarjeta
        lda     #0
        sta     pagina
        sta     fila_c
        lda     tipo_arranque           ; al encender: la carpeta y el juego del último lanzamiento (si la opción lo quiere)
        bne     @no_frio2
        lda     #0
        sta     cur_k_ok
        lda     opc_bits
        and     #2
        bne     @abrir                  ; «Último juego al encender: No»: la raíz con el cursor arriba
        jsr     cargar_ultimo
        jmp     @abrir
@no_frio2:
        lda     tipo_arranque           ; al volver de un juego: el cursor sobre él (su k en la carpeta)
        cmp     #TIPO_VUELTA
        beq     @vuelta
        lda     ult_pagina              ; un RESET en el menú: la carpeta (ruta_n) y la página y la fila del cursor que había
        sta     pagina                  ; (leer_pagina deja la página y el cursor dentro de la carpeta si ya no caben)
        lda     ult_fila
        sta     fila_c
        jmp     @abrir
@vuelta:
        lda     opc_bits
        and     #%01000000
        beq     @vuelve
        lda     #0                      ; «Último juego tras RESET: No»: la raíz con el cursor arriba
        sta     ruta_n
        sta     cur_k_ok
        beq     @abrir
@vuelve:
        lda     ultimo_juego
        sta     cur_k
        lda     ultimo_juego+1
        sta     cur_k+1
        lda     #1
        sta     cur_k_ok
@abrir: jsr     escanear
        bcc     @bien
        lda     #0
        sta     cur_k_ok
        lda     ruta_n                  ; la carpeta guardada no se lee: a la raíz
        beq     @error_fat
        lda     #0
        sta     ruta_n
        sta     pagina
        sta     fila_c
        jsr     escanear
        bcs     @error_fat
@bien:  lda     cur_k_ok                ; k -> su puesto en el orden de ahora: página y fila
        beq     @sin_k
        lda     cur_k
        ldx     cur_k+1
        jsr     orden_puesto
        sta     w16
        stx     w16+1
        lda     w16
        cmp     entradas
        lda     w16+1
        sbc     entradas+1
        bcs     @sin_k                  ; ya no está (otra tarjeta): al principio
        jsr     div20                   ; puesto -> página y fila
        sta     pagina
        stx     fila_c
@sin_k: lda     #1
        sta     sd_bien
        jsr     leer_pagina
        jmp     @pantalla
@error_sd:
        lda     sd_error
        jmp     @error
@error_fat:
        lda     fat_error
@error: sta     diag_err

@pantalla:
        jsr     compon_diag             ; la fila lógica del diagnóstico (o el error de la SD)
        jsr     compon_ayuda
        lda     #0
        jsr     zh_pintar               ; reparte tiles, sube glifos y pinta el menú a 16 px (zh16.s)
        lda     #$FF
        sta     sel_ant
        jsr     fila_roja               ; ninguna fila en rojo todavía (un RESET dentro del OS no apaga el registro)
        lda     #$FF
        sta     antes                   ; lo que esté pulsado al encender la pantalla no cuenta
        sta     info_pag                ; ($FF) la información del juego, cuando el cursor se quede quieto
        lda     msj_ini
        beq     encender
        jmp     mensaje
encender:
        lda     #$80
        sta     PPUCTRL
        lda     #1
        sta     mando_on
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        jsr     sin_scroll
        lda     #%00001010              ; fondo visible, también en la columna izquierda
        sta     PPUMASK

; Un paso por fotograma, sincronizado con la NMI. En el VBlank solo se escribe la fila ya expandida en el
; fotograma anterior (zh_escribe: 60 escrituras) y sin_scroll: expandir una fila de 16 px cuesta miles de
; ciclos y hacerlo en el VBlank escribía ya en pantalla (medido: 3538 ciclos tras la NMI; en hardware,
; tiles basura en los blancos). La expansión (zh_prepara: cola, cursor, nombre largo) va durante la
; pantalla, que no toca la PPU. Una fila por fotograma, como mucho.
bucle:
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        jsr     zh_escribe              ; la fila preparada, al principio del VBlank
        jsr     sin_scroll
        lda     filas_pend              ; ¿hay filas en cola? (el cursor y el nombre largo esperan)
        sta     pend_ini
        lda     pagina                  ; dónde está el cursor, por si llega un RESET en el menú (principal: @no_frio2)
        sta     ult_pagina
        lda     fila_c
        sta     ult_fila
        lda     opc_bits                ; el mando en vivo, solo con el diagnóstico
        and     #1
        beq     :+
        lda     ayuda_msg               ; con la ayuda de un error en la fila 27, el mando en vivo espera
        bne     :+
        jsr     valores_vivos
:       jsr     esc_pinta               ; prepara el nombre largo desplazado (se escribe en el VBlank siguiente)
        jsr     cursor                  ; prepara la fila anterior del cursor y pone el rojo
        jsr     entrada
        jsr     info_tick
        jsr     subir_filas             ; prepara la cabeza de la cola si no hay fila preparada
        jmp     bucle

; Cursor y fila seleccionada en rojo: la FPGA sirve la fuente roja (tabla $1000) en la fila de tiles que dice su registro 142
; (REG_ROJA), así que mover el cursor es escribir ese registro: la fila no se reescribe. sel_ant = la fila de la lista que
; está en rojo ($FF = ninguna). Solo en un fotograma sin filas de texto pendientes. Después de leer una página (`repintar`)
; se vuelve a poner. Sin entradas, no hay cursor.
cursor: lda     sd_bien
        beq     @fin
        lda     pend_ini
        bne     @fin
        lda     repintar
        bne     @rep
        lda     filas_pag
        beq     @sin
        lda     fila_c
        cmp     sel_ant
        beq     @fin
        ldx     sel_ant                 ; la de antes, con su texto de siempre: si su nombre se estaba desplazando,
        bmi     @pon                    ; vuelve a su «…» (el color lo pone la FPGA, pero el texto no se arregla solo)
        jsr     fila_ppu
        lda     fila_c
@pon:   sta     sel_ant
        asl     a                       ; a doble alto: tiles 4 + 2 * fila, con el bit de pareja
        clc
        adc     #FILA_T + $40
        bne     fila_roja
@rep:   lda     #0
        sta     repintar
        lda     filas_pag
        bne     @c
@nada:  lda     #$FF
        sta     sel_ant
        bne     fila_roja
@c:     lda     fila_c
        jmp     @pon
@sin:   lda     sel_ant
        bpl     @nada
@fin:   rts

; REG_ROJA = A (la fila de tiles en rojo; bit 6 = también la siguiente; $FF = ninguna). Cambia X.
fila_info:                              ; REG_INFO = A (la fila de tiles en el color 3; $FF = ninguna). Cambia X.
        ldx     #REG_INFO
        bne     fila_reg
fila_roja:
        ldx     #REG_ROJA
fila_reg:
        stx     REG_SEL
        sta     REG_DAT
        rts

; Prepara la fila X de la lista (su texto de filas_txt, a 16 px) para el VBlank siguiente.
fila_ppu:
        inx                             ; filas_txt: la fila 0 es la cabecera
        jmp     zh_prepara

; Nombre largo de la fila elegida (en rojo): si pasa de ANCHO letras, tras 1 s quieto se desplaza una letra cada 8 fotogramas
; hasta ver el final, se queda 1,5 s y vuelve al principio (la fila tal como está en filas_txt, con su «…»), y así mientras el
; cursor siga ahí. esc_preparar (mostrar_info) lo arma; mover el cursor (info_tick), leer_pagina y las opciones lo paran. Solo escribe en un
; fotograma sin filas pendientes ni cambio del cursor (el cursor y esta rutina no escriben a la vez), antes de `cursor`.
esc_pinta:
        lda     esc_act
        beq     @fin
        lda     pend_ini
        ora     repintar
        bne     @fin
        lda     fila_c
        cmp     sel_ant                 ; el cursor se acaba de mover: primero lo pinta él
        bne     @fin
        dec     esc_cnt
        bne     @fin
        ldy     #ESC_PASO
        lda     esc_pos
        cmp     esc_max
        bcs     @vuelta
        inc     esc_pos
        lda     esc_pos
        cmp     esc_max
        bne     :+
        ldy     #ESC_FINAL
:       sty     esc_cnt
        clc
        lda     #<esc_buf
        adc     esc_pos
        sta     ptr
        lda     #>esc_buf
        adc     #0
        sta     ptr+1
        ldx     fila_c
        inx
        jmp     zh_prepara_src
@vuelta:
        lda     #0
        sta     esc_pos
        lda     #ESC_ESPERA
        sta     esc_cnt
        ldx     fila_c
        jmp     fila_ppu
@fin:   rts

; dir_ent = la entrada del cursor: si su nombre (con extensión, y «/» si es carpeta) pasa de ANCHO letras, lo copia a
; esc_buf y arma el desplazamiento. Si ya se desplaza (cualquier cambio de fila o de página lo para), lo deja como está.
esc_preparar:
        lda     esc_act
        bne     @fin
        jsr     nombre_src
        ldy     #0
@c:     lda     (src),y
        beq     @n
        sta     esc_buf,y
        iny
        cpy     #LFN_MAX
        bne     @c
@n:     tya
        tax                             ; X = las letras
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @sin
        lda     #'/'
        sta     esc_buf,x
        inx
@sin:   cpx     #ANCHO + 1
        bcc     @fin                    ; cabe entero: no hay nada que desplazar
        txa
        sec
        sbc     #ANCHO
        sta     esc_max
        lda     #0
        sta     esc_pos
        lda     #ESC_ESPERA
        sta     esc_cnt
        lda     #1
        sta     esc_act
@fin:   rts

; Prepara la cabeza de la cola de filas pendientes (filas_txt, a 16 px: zh16.s) si no hay ya una fila
; preparada (cursor o nombre largo): se escribe en el VBlank siguiente (zh_escribe, en bucle).
subir_filas:
        lda     zh_lista
        bne     @fin
        lda     filas_pend
        beq     @fin
        ldx     fila_sub
        jsr     zh_prepara
        inc     fila_sub
        dec     filas_pend
@fin:   rts

; Mando: un toque de Select solo (pulsar y soltar en menos de medio segundo, sin tocar nada más) abre las
; opciones al soltar; Select+Start también. Con Select mantenido solo valen derecha e izquierda (letra): el
; toque se decide al soltar para no romper ni el salto por letra ni el reset del kit Lava (Select ~2,5 s y
; luego Select+A: mantener pasa de 30 fotogramas y ya no cuenta como toque). Abajo/arriba: cursor (cambia de
; página en el borde); derecha/izquierda: página; A o Start solos: abrir; B solo: volver.
entrada:
        lda     antes
        eor     #$FF
        and     botones
        sta     nuevos
        lda     botones
        sta     antes
        jsr     repetir
        lda     sd_bien
        bne     :+
        rts
:       lda     botones
        cmp     #%00100000
        beq     @sel_solo
        lda     sel_tap
        beq     @ruta
        lda     botones
        bne     @sel_cancela            ; otro botón (con o sin Select): ya no es un toque
        lda     sel_tap                 ; soltado sin nada más: opciones si fue un toque corto
        cmp     #31
        bcs     @sel_cancela
        lda     #0
        sta     sel_tap
        jmp     opciones
@sel_cancela:
        lda     #0
        sta     sel_tap
@ruta:  lda     botones
        and     #%00100000
        beq     @sin_sel
        lda     nuevos                  ; Select + Start: opciones
        and     #%00010000
        beq     :+
        jmp     opciones
:       lda     nuevos                  ; Select + derecha / izquierda: letra siguiente / anterior
        and     #%00000001
        beq     :+
        jmp     letra_sig
:       lda     nuevos
        and     #%00000010
        beq     @fin
        jmp     letra_ant
@sel_solo:
        lda     nuevos
        and     #%00100000
        beq     @sel_sigue
        lda     #1                      ; recién pulsado y solo: empieza a contar el toque
        sta     sel_tap
        rts
@sel_sigue:
        lda     sel_tap
        beq     @fin2
        cmp     #31
        bcs     @fin2
        inc     sel_tap
@fin2:  rts
@sin_sel:
        lda     nuevos
        and     #%00000100
        beq     @n1
        jsr     abajo
@n1:    lda     nuevos
        and     #%00001000
        beq     @n2
        jsr     arriba
@n2:    lda     nuevos
        and     #%00000001
        beq     @n3
        jsr     pag_der
@n3:    lda     nuevos
        and     #%00000010
        beq     @n4
        jsr     pag_izq
@n4:    lda     nuevos
        and     #%10010000              ; A o Start recién pulsados...
        beq     @n5
        lda     botones
        cmp     #%10000000              ; ...y solos
        beq     @abrir
        cmp     #%00010000
        bne     @n5
        jmp     abrir_start             ; Start solo: con los trucos activados, la pantalla de trucos del juego
@n5:    lda     nuevos
        and     #%01000000
        beq     @fin
        lda     botones
        cmp     #%01000000
        bne     @fin
        jmp     volver
@abrir: jmp     abrir_sel
@fin:   rts

; Mantener una dirección: a los 20 fotogramas se repite cada 4 (como si se volviera a pulsar).
repetir:
        lda     dir_min                 ; ¿la dirección que se repetía se soltó en algún momento (aunque ahora esté pulsada)?
        ldx     #$FF
        stx     dir_min
        and     rep_dir
        cmp     rep_dir
        beq     @sigue
        lda     #0                      ; sí: una pulsación nueva (con sus 20 fotogramas de espera)
        sta     rep_dir
        lda     botones
        and     #%00001111
        ora     nuevos
        sta     nuevos
@sigue: lda     botones
        and     #%00001111
        beq     @cero
        cmp     rep_dir
        beq     @mismo
        sta     rep_dir
        lda     #0
        sta     rep_cnt
        rts
@mismo: inc     rep_cnt
        lda     rep_cnt
        cmp     #20
        bcc     @fin
        lda     #16
        sta     rep_cnt
        lda     rep_dir
        ora     nuevos
        sta     nuevos
@fin:   rts
@cero:  sta     rep_dir
        sta     rep_cnt
        rts

; Abajo en la última fila pasa a la página siguiente con el cursor en la primera fila; arriba en la primera, a la anterior con el
; cursor en la última (leer_pagina deja fila_c en la última si la página tiene menos filas). Da la vuelta como derecha e
; izquierda; con una sola página, abajo en la última fila va a la primera y arriba en la primera, a la última.
abajo:  ldx     fila_c
        inx
        cpx     filas_pag
        bcs     @sig
        stx     fila_c
        rts
@sig:   ldx     #0
        stx     fila_c
        lda     paginas
        cmp     #2
        bcc     @fin
        jmp     pag_mas
@fin:   rts

arriba: lda     fila_c
        beq     @ini
        dec     fila_c
        rts
@ini:   lda     paginas
        cmp     #2
        bcc     @una
        lda     #FILAS - 1
        sta     fila_c
        jmp     pag_menos
@una:   ldx     filas_pag
        beq     @fin
        dex
        stx     fila_c
@fin:   rts

pag_der:
        lda     paginas
        cmp     #2
        bcc     pag_fin
pag_mas:
        ldx     pagina
        inx
        cpx     paginas
        bcc     @p
        ldx     #0
@p:     stx     pagina
        jmp     leer_pagina
pag_izq:
        lda     paginas
        cmp     #2
        bcc     pag_fin
pag_menos:
        ldx     pagina
        bne     @p
        ldx     paginas
@p:     dex
        stx     pagina
        jmp     leer_pagina
pag_fin:
        rts

; A sobre la fila del cursor: entra en la carpeta o lanza el juego (con los trucos activados, tras avisar de los suyos).
abrir_sel:
        lda     filas_pag
        beq     @fin
        ldx     fila_c
        lda     filas_dir,x
        bne     entrar
        jsr     gg_prep                 ; aviso FIX.BIN siempre; trucos solo con opc_bits bit 7 (gg.s)
        bcs     @lanza
        jsr     gg_aviso                ; (un fallo del overlay no impide lanzar)
        bcs     @lanza
        lda     #%00001010              ; acarreo = 0: el aviso está en pantalla y sigue a la vista mientras carga
        jmp     lanzar_vista
@lanza: jmp     lanzar_sel
@fin:   rts

; Start sobre un juego con los trucos activados (gg.s): si tiene EDFC/GG/<nombre>.txt, su pantalla de trucos; B vuelve al menú
; (la pantalla no vuelve) y Start lanza. Sin archivo, con otra cosa que un .nes o sin el overlay, lanza como siempre.
abrir_start:
        lda     opc_bits
        bpl     abrir_sel
        lda     filas_pag
        beq     @fin
        ldx     fila_c
        lda     filas_dir,x
        bne     abrir_sel
        jsr     gg_prep
        bcs     @lanza
        jsr     gg_pantalla
@lanza: jmp     lanzar_sel
@fin:   rts

; Deja listo el nombre del juego del cursor para el overlay de los trucos (dir_ent y pt_*, como al lanzar). Acarreo = 1 si falla.
gg_prep:
        jsr     buscar_sel
        bcs     @fin
        jsr     partida_nombre
        clc
@fin:   rts

entrar: lda     ruta_n
        cmp     #PROF
        bcc     @cabe
        lda     #M_PROF
        jmp     mensaje
@cabe:  jsr     buscar_sel
        bcc     @ok
        lda     #L_SD
        jmp     mensaje
@ok:    ldx     ruta_n
        lda     pagina
        sta     ruta_pag,x
        lda     fila_c
        sta     ruta_fila,x
        jsr     ent_clus
        lda     ruta_n
        asl
        asl
        tax
        ldy     #0
@c:     lda     clus,y
        sta     ruta_clus,x
        inx
        iny
        cpy     #4
        bne     @c
        ldx     fila_c                  ; el nombre, del texto de la fila (sin la «/» final)
        inx
        jsr     fila_dst
        ldx     ruta_n
        lda     nom_desp,x
        tax
        ldy     #0
@n:     lda     (dst),y
        cmp     #'/'
        beq     @fin_n
        sta     ruta_nom,x
        inx
        iny
        cpy     #NOM
        bne     @n
        beq     @sube
@fin_n: lda     #0
        sta     ruta_nom,x
@sube:  inc     ruta_n
        lda     #0
        sta     pagina
        sta     fila_c
        jmp     cambiar_carpeta

; B: a la carpeta de arriba, con el cursor donde estaba.
volver: lda     ruta_n
        beq     @fin
        dec     ruta_n
        ldx     ruta_n
        lda     ruta_pag,x
        sta     pagina
        lda     ruta_fila,x
        sta     fila_c
        jmp     cambiar_carpeta
@fin:   rts

; Recorre la carpeta nueva y deja su primera página en filas_txt para que el bucle la suba en el VBlank (sin apagar la
; pantalla: mientras se recorre, y hasta que llegan las filas, se sigue viendo la carpeta de antes). Si no se puede
; leer, vuelve a la raíz y lo dice.
cambiar_carpeta:
        jsr     escanear
        bcc     @ok
        lda     #0
        sta     ruta_n
        sta     pagina
        sta     fila_c
        lda     fat_error
        pha
        jsr     escanear
        jsr     leer_pagina
        pla
        sta     fat_error
        lda     #L_SD
        jmp     mensaje
@ok:    jsr     leer_pagina
        jsr     borrar_msj
        lda     #$FF                    ; carpeta nueva: información del juego cuando el cursor se quede quieto
        sta     info_pag
        jmp     reencender

; Tras cambiar de idioma en las opciones: la zona de trabajo (el índice del orden alfabético) se pisó al leer LANG.BIN.
; Se vuelve a recorrer la carpeta (con la pantalla apagada: llama opciones.s), se rehace la página a la vista
; (cabecera y «carpeta vacía» en el idioma nuevo) y se borra el mensaje de antes, que estaba en el idioma anterior.
releer_lista:
        jsr     escanear
        bcc     @ok
        lda     #0                      ; la carpeta no se lee: la raíz
        sta     ruta_n
        sta     pagina
        sta     fila_c
        jsr     escanear
@ok:    jsr     leer_pagina
        jsr     borrar_msj
        lda     #$FF                    ; la información del juego, otra vez cuando el cursor se quede quieto
        sta     info_pag
        jmp     banco_marca             ; escanear y leer_pagina dejan la ventana en los bancos 0-11: el overlay de las
                                        ; opciones, que nos llama, corre en el banco 8 y lo necesita al volver

; dir_ent = entrada de la fila del cursor. Acarreo = 1 si falla.
buscar_sel:
        lda     fila_c
        jsr     puesto
        jsr     orden_k
        sta     sel_k
        stx     sel_k+1
; dir_ent = entrada k (A bajo, X alto) en el orden de la FAT: vuelve al principio de su bloque de 16 (pag_pos) y
; avanza. Acarreo = 1 si falla.
traer_k:
        sta     w16
        stx     w16+1
        sta     ord_k
        stx     ord_k+1
        jsr     orden_pos_traer         ; carpeta ordenada: su posición exacta
        bcs     @pagina
        jsr     dir_restaurar
        jmp     ent_sig
@pagina:
        lda     w16+1                   ; bloque = k / 16
        asl
        asl
        asl
        asl
        sta     tmp
        lda     w16
        lsr
        lsr
        lsr
        lsr
        ora     tmp
        jsr     pos_pagina
        jsr     dir_restaurar
        lda     w16
        and     #BLOQ - 1
        tax
@b:     stx     cuenta2
        jsr     ent_sig
        bcs     @fin
        ldx     cuenta2
        dex
        bpl     @b
        clc
@fin:   rts

; A:X = puesto de la fila A de la página a la vista (pagina x FILAS + A); también en w16.
puesto: sta     tmp
        lda     pagina
        sta     w16
        lda     #0
        sta     w16+1
        asl     w16
        rol     w16+1                   ; 2 x página
        lda     w16
        sta     tmp3
        lda     w16+1
        sta     tmp3+1
        asl     w16
        rol     w16+1
        asl     w16
        rol     w16+1                   ; 8 x página
        lda     w16
        clc
        adc     tmp3
        sta     w16
        lda     w16+1
        adc     tmp3+1
        sta     w16+1                   ; 10 x página
        lda     w16
        clc
        adc     tmp
        sta     w16
        bcc     :+
        inc     w16+1
:       ldx     w16+1
        rts

; w16 / 10: A = cociente, X = resto (w16 queda destruido). Por restas: solo para puestos (como mucho 4095).
div20:  ldx     #0
@m:     lda     w16+1
        bne     @r
        lda     w16
        cmp     #10
        bcc     @fin
@r:     lda     w16
        sec
        sbc     #10
        sta     w16
        bcs     :+
        dec     w16+1
:       inx
        bne     @m
@fin:   txa
        ldx     w16
        rts

; Lanza la entrada de la fila del cursor. Si no se puede, muestra por qué y vuelve al menú.
lanzar_sel:
        lda     #0
lanzar_vista:                           ; A = PPUMASK durante la carga (lanzar.s: l_vista)
        sta     l_vista
        sta     PPUMASK
        lda     #0
        sta     mando_on
        sta     PPUCTRL
        jsr     buscar_sel
        bcs     @error_sd
        lda     sel_k
        sta     ultimo_juego
        lda     sel_k+1
        sta     ultimo_juego+1
        jsr     guardar_ultimo
        jsr     lanzar                  ; solo vuelve si falla
        lda     l_error
        pha
        lda     fat_error               ; (el código de «SD read error: xx»: escanear lo borra)
        pha
        jsr     zh_cargar               ; el juego pudo pisar el banco 7 (los glifos chinos)
        jsr     escanear                ; la partida pudo pisar las claves del orden (PRG-RAM): se rehacen
        pla
        sta     fat_error
        pla
        bne     mensaje
@error_sd:
        lda     #L_SD
; Muestra el mensaje A (L_* o M_*) en la fila de información y vuelve al bucle. No apaga la pantalla: compone el texto
; en filas_txt y lo sube por la cola (subir_filas), en el VBlank. (Con la pantalla ya apagada —el lanzador falló o es
; el arranque— reencender la enciende y la cola sube el texto.)
mensaje:
        sta     msg_num
        pha
        lda     #0
        sta     ayuda_msg               ; (se decide al final: errores con ayuda, avisos con plazo)
        sta     aviso_cnt
        lda     pagina                  ; que la información del juego no tape el mensaje hasta que se mueva el cursor
        sta     info_pag
        lda     fila_c
        sta     info_fila
        lda     #0
        sta     info_cnt
        sta     info_borrar
        lda     #REG_CHR                ; la fuente: el lanzador puede haber movido el banco de la CHR
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        pla
        pha
        asl                             ; el texto del mensaje n está en la tabla en 2 * n
        tax
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        pla
        cmp     #L_SINMAPPER
        bne     @m5
        lda     l_mapper                ; en decimal, con los bits 11-8 de NES 2.0
        sta     w16
        lda     l_n20
        and     #$0F
        sta     w16+1
        jsr     dec16
        jmp     @sube
@m5:    cmp     #L_SINRBF
        bne     @m7
        ldx     #0
@n:     lda     nombre_rbf,x
        sta     (dst),y
        iny
        inx
        cpx     #3
        bne     @n
        jmp     @sube
@m7:    cmp     #L_SD
        bne     @m12
        lda     fat_error
        jsr     hex_dst
        jmp     @sube
@m12:   cmp     #L_ESCRIBIR
        beq     @err
        cmp     #L_PENDIENTE
        beq     @err
        cmp     #M_NOGUARDADA
        bne     @sube
@err:   lda     pt_err
        jsr     hex_dst
@sube:  jsr     subir_info
        ldx     msg_num
        cpx     #M_GUARDADA             ; avisos: sin ayuda, se borran solos
        beq     @aviso
        cpx     #M_DISCO
        beq     @aviso
        stx     ayuda_msg               ; error: su ayuda en la fila 27 hasta que se mueva el cursor
        jmp     @ayuda
@aviso: lda     #AVISO_FOT
        sta     aviso_cnt
@ayuda: jsr     compon_ayuda            ; (la ayuda del error o, si no, la de siempre)
        jsr     compon_diag
        lda     #0
        sta     filas_pend
        jsr     zh_pintar               ; el mensaje puede traer glifos nuevos: se reparte y se pinta (zh16.s)
        lda     #1
        sta     repintar
reencender:
        ldx     #$FF
        txs
        stx     antes
        jmp     encender

; A en hexadecimal en (dst) desde la columna Y (Y avanza 2; sin comprobar el ancho: los mensajes son más cortos).
hex_dst:
        pha
        lsr
        lsr
        lsr
        lsr
        tax
        lda     cifras,x
        sta     (dst),y
        iny
        pla
        and     #$0F
        tax
        lda     cifras,x
        sta     (dst),y
        iny
        rts

; Vacía la fila de información (que desaparezca un mensaje o la información del juego de antes).
borrar_msj:
        jsr     quitar_ayuda
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        jmp     subir_info

; La ayuda de un error (fila 27) vuelve a la de siempre (o al «Mando:» del diagnóstico) y el aviso deja de contar.
quitar_ayuda:
        lda     #0
        sta     aviso_cnt
        lda     ayuda_msg
        beq     @fin
        lda     #0
        sta     ayuda_msg
        jsr     compon_ayuda
        lda     #FILA_AYU
        jmp     marca_fila
@fin:   rts

; Compone en filas_txt (fila FILA_AYU, la 27 de la pantalla) la ayuda del error `ayuda_msg`; sin error, la ayuda fija
; o el rótulo «Mando:» (diagnóstico a la vista; los botones los escribe valores_vivos).
compon_ayuda:
        ldx     #FILA_AYU
        jsr     fila_dst
        jsr     fila_blanca
        lda     ayuda_msg
        beq     @fija
        asl                             ; la ayuda del mensaje n: T_A0 + 2 * n
        clc
        adc     #T_A0
        tax
        jmp     @copia
@fija:  ldx     #T_AYUDA
        lda     opc_bits
        and     #1
        beq     @copia
        ldx     #T_MANDO
@copia: jsr     txt_src
        ldy     #0
        jmp     copia_src

; ------------------------------------------------------------------------------------------------ carpetas
; Abre la carpeta actual de la ruta.
abrir_actual:
        ldx     ruta_n
        bne     @sub
        jmp     dir_abrir_raiz
@sub:   dex
        txa
        asl
        asl
        tax
        ldy     #0
@c:     lda     ruta_clus,x
        sta     clus,y
        inx
        iny
        cpy     #4
        bne     @c
        jmp     dir_abrir_c

; Siguiente entrada que se lista (salta «.», «..», lo oculto y lo que empieza por punto). Acarreo = 1 al final.
ent_sig:
@otra:  jsr     dir_siguiente
        bcs     @fin
        ldy     #11
        lda     (dir_ent),y
        and     #$02
        bne     @otra
        lda     ruta_n                  ; fase 2: la carpeta EDFC de la raíz no se enseña (es del sistema)
        bne     @visible
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @visible
        ldy     #3
@edfc:  lda     (dir_ent),y
        cmp     n_edfc,y
        bne     @visible
        dey
        bpl     @edfc
        ldy     #10                     ; y el resto del nombre 8.3, espacios
@esp:   lda     (dir_ent),y
        cmp     #' '
        bne     @visible
        dey
        cpy     #3
        bne     @esp
        jmp     @otra
@visible:
        ldy     #0
        lda     (dir_ent),y
        cmp     #'.'
        beq     @otra
        lda     lfn_val
        beq     @ok
        lda     lfn_buf
        cmp     #'.'
        beq     @otra
@ok:    clc
@fin:   rts

; Recorre la carpeta actual: cuenta las entradas y guarda dónde empieza cada bloque de 16. Acarreo = 1 si falla.
escanear:
        jsr     orden_ini
        lda     #0
        sta     fat_error
        sta     entradas
        sta     entradas+1
        jsr     abrir_actual
@sig:   lda     entradas
        and     #BLOQ - 1
        bne     @leer
        lda     entradas+1              ; bloque = entradas / 16
        asl
        asl
        asl
        asl
        sta     tmp
        lda     entradas
        lsr
        lsr
        lsr
        lsr
        ora     tmp
        cmp     #160                     ; 2550 entradas como mucho: 255 páginas de 10 (paginas es un byte)
        bcs     @fin
        jsr     pos_pagina
        jsr     dir_guardar
@leer:  lda     entradas                ; posición antes de la entrada (para leerla luego directamente)
        sta     ord_k
        lda     entradas+1
        sta     ord_k+1
        jsr     orden_pos_ptr
        bcs     :+
        jsr     dir_guardar
:       jsr     ent_sig
        bcs     @fin
        jsr     clave_ent
        inc     entradas
        bne     @sig
        inc     entradas+1
        jmp     @sig
@fin:   lda     entradas
        sta     ord_n
        lda     entradas+1
        sta     ord_n+1
        jsr     orden_fin
        clc                             ; páginas = (entradas + FILAS - 1) / FILAS
        lda     entradas
        adc     #FILAS - 1
        sta     w16
        lda     entradas+1
        adc     #0
        sta     w16+1
        jsr     div20
        sta     paginas
        lda     fat_error
        cmp     #1                      ; acarreo = 1 si hubo error
        rts

; Clave del orden de la entrada dir_ent, que es la número `entradas` de la carpeta.
clave_ent:
        lda     entradas
        sta     ord_k
        lda     entradas+1
        sta     ord_k+1
        jsr     nombre_src
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        bne     :+
        jsr     quitar_nes              ; el orden compara el nombre sin «.nes» / «.fds» (lo que se ve en la lista lo lleva)
:       lda     src
        sta     ord_src
        lda     src+1
        sta     ord_src+1
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @arch
        lda     #0
        jmp     orden_clave
@arch:  lda     #1
        jmp     orden_clave

; dir_pos = pag_pos + 12 * A (A = bloque)
pos_pagina:
        ldx     #0
        stx     tmp2
        asl
        rol     tmp2
        asl
        rol     tmp2                    ; tmp2:A = 4 * página
        sta     dir_pos
        ldx     tmp2
        stx     dir_pos+1
        asl
        rol     tmp2                    ; tmp2:A = 8 * página
        clc
        adc     dir_pos
        sta     dir_pos
        lda     tmp2
        adc     dir_pos+1
        sta     dir_pos+1
        clc
        lda     dir_pos
        adc     #<pag_pos
        sta     dir_pos
        lda     dir_pos+1
        adc     #>pag_pos
        sta     dir_pos+1
        rts

; Prepara el texto de la página `pagina` (filas_txt: cabecera y las 20 filas) y lo marca para subirlo. Deja el cursor dentro de la página.
leer_pagina:
        lda     #0
        sta     esc_act
        lda     pagina
        cmp     paginas
        bcc     @pag
        lda     #0
        sta     pagina
@pag:   lda     #0
        sta     filas_pag
        lda     ord_ok
        beq     @fat
        ldx     #0                      ; en orden: cada fila es la entrada k = ord_idx[puesto]
@ro:    stx     cuenta
        txa
        jsr     puesto
        cpx     entradas+1              ; puesto >= entradas: filas vacías
        bcc     @dentro
        bne     @vac
        cmp     entradas
        bcs     @vac
@dentro:
        jsr     orden_k
        jsr     traer_k
        bcs     @vac
        jsr     @poner
        ldx     cuenta
        inx
        cpx     #FILAS
        bne     @ro
        beq     @vacia
@vac:   jmp     @vacias
@fat:   lda     #0                      ; sin orden: la primera fila es la entrada puesto(0) (traer_k) y las demás, las siguientes
        jsr     puesto
        jsr     traer_k
        ldx     #0
        stx     cuenta                  ; (no cambia el acarreo)
        bcs     @vacias
@r:     stx     cuenta
        jsr     @poner
        ldx     cuenta
        inx
        cpx     #FILAS
        beq     @vacia
        stx     cuenta
        jsr     ent_sig
        ldx     cuenta                  ; (no cambia el acarreo)
        bcc     @r
        bcs     @vacias
; Texto y tipo de la fila `cuenta` con la entrada dir_ent.
@poner:
        ldx     cuenta
        inx
        jsr     fila_dst
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        ldx     cuenta
        sta     filas_dir,x
        jsr     nombre_en_fila
        inc     filas_pag
        rts
@vacias:
        ldx     cuenta
@v:     stx     cuenta
        inx
        jsr     fila_dst
        jsr     fila_blanca
        ldx     cuenta
        inx
        cpx     #FILAS
        bne     @v
@vacia: lda     entradas
        ora     entradas+1
        bne     @cab
        ldx     #1
        jsr     fila_dst
        ldx     #T_VACIA
        jsr     txt_src
        ldy     #0
        jsr     copia_src
@cab:   jsr     cabecera
        lda     fila_c
        cmp     filas_pag
        bcc     @ok
        ldx     filas_pag
        beq     @cero
        dex
        stx     fila_c
        jmp     @ok
@cero:  lda     #0
        sta     fila_c
@ok:    lda     #0
        sta     filas_pend
        sta     fila_sub
        lda     #1
        sta     repintar
        lda     mando_on                ; con la pantalla ya en marcha, la página nueva se reparte y se pinta entera
        beq     @fin                    ; (zh16.s; al arrancar la pinta principal tras componer ayuda y diagnóstico)
        lda     #0
        jmp     zh_pintar
@fin:   rts

; dst = texto de la fila X (0 = cabecera)
fila_dst:
        lda     txt_lo,x
        sta     dst
        lda     txt_hi,x
        sta     dst+1
        rts

fila_blanca:
        ldy     #ANCHO - 1
        lda     #' '
@b:     sta     (dst),y
        dey
        bpl     @b
        rts

; Cabecera: nombre de la carpeta (o «Raíz») y, a la derecha, página/páginas.
cabecera:
        ldx     #0
        jsr     fila_dst
        jsr     fila_blanca
        ldx     ruta_n
        bne     @sub
        ldx     #T_RAIZ
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        jmp     @pag
@sub:   lda     nom_desp-1,x
        tax
        ldy     #0
@n:     lda     ruta_nom,x
        beq     @pag
        sta     (dst),y
        inx
        iny
        cpy     #NOM
        bne     @n
@pag:   lda     paginas
        beq     @fin
        ldx     #0
        lda     pagina
        clc
        adc     #1
        jsr     dec_a
        lda     #'/'
        sta     num_buf,x
        inx
        lda     paginas
        jsr     dec_a
        stx     tmp
        lda     #ANCHO
        sec
        sbc     tmp
        tay
        ldx     #0
@cp:    lda     num_buf,x
        sta     (dst),y
        inx
        iny
        cpx     tmp
        bne     @cp
@fin:   rts

; A (0-255) en decimal, sin ceros delante, en num_buf a partir de X (X avanza).
dec_a:  sta     resto
        lda     #0
        sta     impreso
        ldy     #2
@d:     lda     #'0'
        sta     dig
@s:     lda     resto
        cmp     pot10,y
        bcc     @pon
        sbc     pot10,y
        sta     resto
        inc     dig
        jmp     @s
@pon:   lda     dig
        cmp     #'0'
        bne     @si
        lda     impreso
        bne     @si
        cpy     #0
        bne     @sig
@si:    lda     dig
        sta     num_buf,x
        inx
        lda     #1
        sta     impreso
@sig:   dey
        bpl     @d
        rts

; Escribe en (dst) el nombre de la entrada dir_ent, ANCHO caracteres con relleno.
nombre_en_fila:
        jsr     nombre_src
        ldy     #0
@c:     lda     (src),y
        beq     @fin_nom
        sta     (dst),y
        iny
        cpy     #ANCHO
        bne     @c
        lda     (src),y                 ; no cabe: «…» al final
        beq     @fin_nom
        lda     #3                      ; … (código simple de zh16.s)
        ldy     #ANCHO - 1
        sta     (dst),y
        ldy     #ANCHO
@fin_nom:
        sty     tmp
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @rell
        ldy     tmp                     ; carpeta: «/» al final (en la última columna si no cabe)
        cpy     #ANCHO
        bcc     @barra
        ldy     #ANCHO - 1
@barra: lda     #'/'
        sta     (dst),y
        iny
        jmp     @rell2
@rell:  ldy     tmp
@rell2: cpy     #ANCHO
        bcs     @fin
        lda     #' '
@r:     sta     (dst),y
        iny
        cpy     #ANCHO
        bne     @r
@fin:   rts

; src = el nombre que se ve de la entrada dir_ent: el largo o el 8.3, entero (con su extensión).
nombre_src:
        lda     lfn_val
        beq     @corto
        lda     #<lfn_buf
        sta     src
        lda     #>lfn_buf
        sta     src+1
        rts
@corto: jmp     corto

; Nombre 8.3 de dir_ent como texto en corto_buf (src apunta a él). Bits 3 y 4 del byte 12: base y extensión en
; minúsculas (así guarda Windows nombres como «zelda.nes» sin entrada larga).
corto:  ldy     #12
        lda     (dir_ent),y
        sta     tmp2
        lda     #$08
        sta     msk
        ldx     #0
        ldy     #0
@b:     lda     (dir_ent),y
        cmp     #' '
        beq     @e0
        jsr     car83
        sta     corto_buf,x
        inx
        iny
        cpy     #8
        bne     @b
@e0:    ldy     #8
        lda     (dir_ent),y
        cmp     #' '
        beq     @fin
        lda     #'.'
        sta     corto_buf,x
        inx
        lda     #$10
        sta     msk
@e:     lda     (dir_ent),y
        cmp     #' '
        beq     @fin
        jsr     car83
        sta     corto_buf,x
        inx
        iny
        cpy     #11
        bne     @e
@fin:   lda     #0
        sta     corto_buf,x
        lda     #<corto_buf
        sta     src
        lda     #>corto_buf
        sta     src+1
        rts

car83:  cmp     #$20
        bcc     @raro
        cmp     #$7F
        bcs     @raro
        cmp     #'A'
        bcc     @ya
        cmp     #'Z' + 1
        bcs     @ya
        pha
        lda     tmp2
        and     msk
        beq     @may
        pla
        ora     #$20
        rts
@may:   pla
        rts
@raro:  lda     #'?'
@ya:    rts

; Quita «.nes» o «.fds» (en mayúsculas o minúsculas) del final del nombre de (src) (solo para la clave del orden: la lista
; enseña el nombre entero).
quitar_nes:
        ldy     #0
@l:     lda     (src),y
        beq     @hay
        iny
        cpy     #LFN_MAX
        bne     @l
        rts
@hay:   cpy     #5
        bcc     @no
        dey
        lda     (src),y
        ora     #$20
        cmp     #'s'
        bne     @no
        dey
        lda     (src),y
        ora     #$20
        sta     tmp2
        dey
        lda     (src),y
        ora     #$20
        cmp     #'n'
        bne     @f
        lda     tmp2
        cmp     #'e'
        bne     @no
        beq     @p
@f:     cmp     #'f'
        bne     @no
        lda     tmp2
        cmp     #'d'
        bne     @no
@p:     dey
        lda     (src),y
        cmp     #'.'
        bne     @no
        lda     #0
        sta     (src),y
@no:    rts

; ------------------------------------------------------------------------------------------------ información
; Con el cursor quieto 12 fotogramas (y la página ya subida), la fila 26 dice el mapper, los tamaños y si tiene pila.
info_tick:
        lda     sd_bien
        beq     @fin
        lda     aviso_cnt               ; un aviso se borra solo: como si el cursor se hubiera movido (sin moverse)
        beq     @sin_aviso
        dec     aviso_cnt
        bne     @sin_aviso
        lda     #12
        sta     info_cnt
        lda     #1
        sta     info_borrar
@sin_aviso:
        lda     pagina
        cmp     info_pag
        bne     @mov
        lda     fila_c
        cmp     info_fila
        bne     @mov
        lda     filas_pend
        bne     @fin
        lda     info_borrar             ; primero, vaciar la fila (que no se vea la información de otro juego)
        beq     @cuenta
        lda     #0
        sta     info_borrar
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        jmp     subir_info
@cuenta:
        lda     info_cnt
        beq     @fin
        dec     info_cnt
        bne     @fin
        jmp     mostrar_info
@mov:   lda     #0
        sta     esc_act                 ; (y el nombre deja de desplazarse)
        jsr     quitar_ayuda            ; el error (y su ayuda) se van al mover el cursor
        lda     pagina
        sta     info_pag
        lda     fila_c
        sta     info_fila
        lda     #12
        sta     info_cnt
        lda     #1
        sta     info_borrar
@fin:   rts

; Prepara la fila de información (filas_txt 21) de la entrada del cursor y la marca para subirla.
FILA_INFO = FILAS + 1
mostrar_info:
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        lda     filas_pag
        beq     @nada
        lda     opc_info                ; 顯示遊戲資訊 en 關 y el nombre cabe: ni buscar la entrada (sin SD);
        bne     @buscar                 ; solo un nombre largo (fila llena) necesita el desplazamiento
        ldx     fila_c
        inx
        jsr     fila_dst
        ldy     #29
        lda     (dst),y
        cmp     #' '
        beq     @nada
@buscar:
        jsr     buscar_sel              ; (la entrada también da el nombre entero para esc_preparar)
        bcs     @nada
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     esc_preparar
        lda     opc_info                ; 顯示遊戲資訊 en 關: fila en blanco y ni leer la cabecera (sin SD)
        beq     @nada
        ldx     fila_c
        lda     filas_dir,x
        bne     @nada                   ; carpeta: nada más
        jsr     info_de_ent
@nada:  jmp     subir_info

; Escribe en (dst), desde la columna 0, la información del archivo de la entrada dir_ent (la fila ya en blanco).
info_de_ent:
        jsr     arch_abrir
        jsr     arch_leer
        bcc     :+
        rts
:       jsr     leer_cabecera
        bcc     @rom
        cmp     #L_NOINES
        bne     @msj
        jsr     nsf_es                  ; ¿un NSF? (nsf.s)
        bcs     @no_nsf
        jmp     info_nsf
@no_nsf:
        jsr     fds_reconocer           ; ¿un disco FDS?
        bcs     @noines
        tax
        bne     @msj
        jmp     info_fds
@noines: lda    #L_NOINES
@msj:   asl                             ; no se puede lanzar: el mismo texto que al intentarlo
        tax
        jsr     txt_src
        ldy     #0
        jmp     copia_src
@rom:   ldy     #0                      ; «Mapper N  PRGK+CHRK  pila»
        lda     #<t_mapper
        sta     src
        lda     #>t_mapper
        sta     src+1
        jsr     copia_src
        lda     l_mapper
        sta     w16
        lda     l_n20
        and     #$0F
        sta     w16+1
        jsr     dec16
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        lda     l_prg16                 ; x 16 KiB
        sta     w16
        lda     #0
        sta     w16+1
        ldx     #4
@p:     asl     w16
        rol     w16+1
        dex
        bne     @p
        jsr     dec16
        lda     #'K'
        sta     (dst),y
        iny
        lda     #'+'
        sta     (dst),y
        iny
        lda     l_chr8
        bne     @chr
        lda     #<t_ram
        sta     src
        lda     #>t_ram
        sta     src+1
        jsr     copia_src
        jmp     @pila
@chr:   sta     w16                     ; x 8 KiB
        lda     #0
        sta     w16+1
        ldx     #3
@c:     asl     w16
        rol     w16+1
        dex
        bne     @c
        jsr     dec16
        lda     #'K'
        sta     (dst),y
        iny
@pila:  lda     l_cfg
        and     #$02
        beq     @fin
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        ldx     #T_PILA
        jsr     txt_src
        jmp     copia_src
@fin:   rts

; Un NSF: su título (el de la cabecera; las demás comprobaciones, al lanzarlo).
info_nsf:
        lda     #<(sector + $0E)
        sta     src
        lda     #>(sector + $0E)
        sta     src+1
        ldy     #0
        jmp     copia_src

; «Disco FDS  2 caras  SMB r0» (el código y la revisión del bloque 1, si el código son letras o cifras).
info_fds:
        ldy     #0
        ldx     #T_FDS
        jsr     txt_src
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        lda     fds_caras
        ora     #'0'
        sta     (dst),y
        iny
        lda     #' '
        sta     (dst),y
        iny
        ldx     #T_CARAS
        lda     fds_caras
        cmp     #1
        bne     :+
        ldx     #T_CARA
:       jsr     txt_src
        jsr     copia_src
        ldx     #2                      ; ¿código legible?
@l:     lda     fds_cod,x
        cmp     #'0'
        bcc     @fin
        cmp     #'Z' + 1
        bcs     @fin
        dex
        bpl     @l
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        ldx     #0
@c:     lda     fds_cod,x
        sta     (dst),y
        iny
        inx
        cpx     #3
        bne     @c
        lda     #' '
        sta     (dst),y
        iny
        lda     #'r'
        sta     (dst),y
        iny
        lda     fds_rev
        sta     w16
        lda     #0
        sta     w16+1
        jsr     dec16
@fin:   rts

; Marca la fila de información para subirla; si trae glifos que no están en el reparto actual (un error poco común, el
; título de un NSF...), se repinta el menú entero a 16 px para repartir otra vez (un parpadeo, zh16.s: zh_cabe_fila).
subir_info:
        lda     #FILA_INFO
        jsr     zh_cabe_fila
        bne     @marca
        lda     #0
        sta     filas_pend
        jsr     zh_pintar
        lda     #1
        sta     repintar
        rts
@marca: lda     #FILA_INFO
; Marca la fila A de filas_txt (21: información, 22: ayuda) para subirla. Si ya hay filas pendientes (una página que
; se está subiendo), la cola se amplía hasta incluirla: así no se pierde ninguna.
marca_fila:
        ldx     filas_pend
        bne     @une
        sta     fila_sub
        lda     #1
        sta     filas_pend
        rts
@une:   sta     tmp
        lda     fila_sub                ; fin de la cola (exclusivo)
        clc
        adc     filas_pend
        sta     tmp2
        ldx     tmp
        inx
        cpx     tmp2
        bcc     :+
        stx     tmp2                    ; la fila nueva queda más allá del fin
:       lda     tmp
        cmp     fila_sub
        bcs     :+
        sta     fila_sub                ; o antes del principio
:       lda     tmp2
        sec
        sbc     fila_sub
        sta     filas_pend
        rts

; Copia la cadena (src) a (dst) desde la columna Y (Y avanza; como mucho hasta ANCHO).
copia_src:
        sty     tmp
        ldy     #0
@c:     lda     (src),y
        beq     @fin
        sty     tmp2
        ldy     tmp
        cpy     #ANCHO
        bcs     @fin
        sta     (dst),y
        inc     tmp
        ldy     tmp2
        iny
        bne     @c
@fin:   ldy     tmp
        rts

; w16 (0-999) en decimal, sin ceros delante, en (dst) desde la columna Y (Y avanza).
dec16:  lda     #0
        sta     impreso
        ldx     #3
@d:     lda     #'0'
        sta     dig
@s:     lda     w16                     ; ¿w16 >= 10^x?
        cmp     pot10,x
        lda     w16+1
        sbc     pot10_hi,x
        bcc     @pon
        lda     w16
        sbc     pot10,x                 ; acarreo = 1
        sta     w16
        lda     w16+1
        sbc     pot10_hi,x
        sta     w16+1
        inc     dig
        jmp     @s
@pon:   lda     dig
        cmp     #'0'
        bne     @si
        lda     impreso
        bne     @si
        cpx     #0
        bne     @sig
@si:    lda     dig
        sta     (dst),y
        iny
        lda     #1
        sta     impreso
@sig:   dex
        bpl     @d
        rts

; ------------------------------------------------------------------------------------------------ saltos por letra
; Select + derecha: al primer puesto con otra letra (o al principio, desde la última). Solo con la carpeta ordenada.
letra_sig:
        lda     ord_ok
        beq     @fin
        lda     filas_pag
        beq     @fin
        lda     fila_c
        jsr     puesto
        sta     w16
        stx     w16+1
        jsr     orden_letra
        sta     tmp2                    ; letra actual
@b:     inc     w16
        bne     :+
        inc     w16+1
:       lda     w16                     ; ¿al final? al principio
        cmp     entradas
        lda     w16+1
        sbc     entradas+1
        bcs     @cero
        lda     w16
        ldx     w16+1
        jsr     orden_letra
        cmp     tmp2
        beq     @b
        jmp     ir_puesto
@cero:  lda     #0
        sta     w16
        sta     w16+1
        jmp     ir_puesto
@fin:   rts

; Select + izquierda: al principio de la letra actual o, si ya se está en él, al de la anterior.
letra_ant:
        lda     ord_ok
        beq     @fin
        lda     filas_pag
        beq     @fin
        lda     fila_c
        jsr     puesto
        sta     w16
        stx     w16+1
        jsr     inicio_letra
        lda     w16                     ; ¿se ha movido?
        cmp     ini_p                   ; (ini_p guarda el puesto de partida)
        bne     @ir
        lda     w16+1
        cmp     ini_p+1
        bne     @ir
        lda     w16                     ; ya al principio: la letra anterior (o la última, desde el 0)
        ora     w16+1
        bne     @atras
        lda     entradas
        sta     w16
        lda     entradas+1
        sta     w16+1
@atras: lda     w16
        bne     :+
        dec     w16+1
:       dec     w16
        jsr     inicio_letra
@ir:    jmp     ir_puesto
@fin:   rts

; w16 = primer puesto de la racha de letras de w16 (hacia atrás). Deja en ini_p el puesto de partida.
inicio_letra:
        lda     w16
        sta     ini_p
        lda     w16+1
        sta     ini_p+1
        lda     w16
        ldx     w16+1
        jsr     orden_letra
        sta     tmp2
@b:     lda     w16
        ora     w16+1
        beq     @fin
        lda     w16                     ; ¿la de antes tiene la misma letra?
        sec
        sbc     #1
        pha
        lda     w16+1
        sbc     #0
        tax
        pla
        pha
        stx     tmp
        jsr     orden_letra
        cmp     tmp2
        bne     @fin2
        pla
        sta     w16
        lda     tmp
        sta     w16+1
        jmp     @b
@fin2:  pla
@fin:   rts

; Lleva el cursor al puesto w16 (página y fila) y pide la página.
ir_puesto:
        jsr     div20
        sta     pagina
        stx     fila_c
        jmp     leer_pagina

; ------------------------------------------------------------------------------------------------ último juego
; Guarda en el banco 8 (PRG-RAM con pila, detrás de la marca de partida) la ruta y el cursor del juego que se lanza.
ULT = $6040
guardar_ultimo:
        jsr     banco_marca
        ldx     #3
@f:     lda     firma_ult,x
        sta     ULT,x
        dex
        bpl     @f
        lda     #$5A
        sta     tmp
        ldx     #0
@r:     lda     ruta_n,x
        sta     ULT+4,x
        clc
        adc     tmp
        sta     tmp
        inx
        cpx     #RUTA_TAM
        bne     @r
        lda     sel_k                   ; el juego: su k en la carpeta
        sta     ULT+4+RUTA_TAM
        clc
        adc     tmp
        sta     tmp
        lda     sel_k+1
        sta     ULT+5+RUTA_TAM
        clc
        adc     tmp
        sta     ULT+6+RUTA_TAM
        rts

; Al encender: si el banco 8 tiene un último juego válido y su carpeta sigue ahí, lo pone en la ruta y el cursor.
cargar_ultimo:
        jsr     banco_marca
        ldx     #3
@f:     lda     ULT,x
        cmp     firma_ult,x
        bne     @no
        dex
        bpl     @f
        lda     #$5A
        ldx     #0
@s:     clc
        adc     ULT+4,x
        inx
        cpx     #RUTA_TAM + 2
        bne     @s
        cmp     ULT+6+RUTA_TAM
        bne     @no
        lda     ULT+4                   ; profundidad
        cmp     #PROF + 1
        bcs     @no
        ldx     #0
@c:     lda     ULT+4,x
        sta     ruta_n,x
        inx
        cpx     #RUTA_TAM
        bne     @c
        lda     ULT+4+RUTA_TAM
        sta     cur_k
        lda     ULT+5+RUTA_TAM
        sta     cur_k+1
        lda     #1
        sta     cur_k_ok
        lda     ruta_n                  ; la carpeta tiene que seguir siendo una carpeta: su primera entrada es «.»
        beq     @si
        jsr     abrir_actual
        jsr     dir_siguiente
        bcs     @raiz
        ldy     #10
@p:     lda     (dir_ent),y
        cmp     n_punto,y
        bne     @raiz
        dey
        bpl     @p
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @raiz
@si:    rts
@raiz:  lda     #0
        sta     ruta_n
        sta     cur_k_ok
@no:    rts

; ------------------------------------------------------------------------------------------------ opciones
; Opciones: la pantalla de opciones (opciones.s, el overlay 1) corre en el banco 8: ovl_cargar lo lee de la tarjeta y deja
; el banco 8 en la ventana. Si no se puede (OS.BIN no encontrado o de otra compilación...), el mensaje L_SD con su código.
; phase2.6: ajustes solo en EDFC/SETTINGS.BIN (sector N8OP de 19 bytes); la pila ya no guarda ajustes.
opciones:
        lda     #0
        sta     esc_act
        lda     #OVL_OPC
        jsr     ovl_cargar
        bcc     :+
        jmp     mensaje                 ; A = L_SD (fat_error = OVL_E_*)
:       jmp     OVL_TAB

; Al arrancar: los pasos guardados en el banco 8 si la firma y la suma valen; si no, el calibrado (4). Los seis pasos
; (+8..+13, con +14 = $5A + su suma) valen si cuadra su suma; si no, pero +4 y +5 sí (un N8OP de la v1.0.0, con un solo
; paso para todos), los seis chips toman el de +4. Las opciones (+6, con +7 = +6 + $A5) solo valen si cuadra su suma: un
; N8OP viejo, de antes de las opciones, sigue valiendo para el volumen y deja el diagnóstico apagado.
opc_defecto:
        lda     #4
        ldx     #5
@d:     sta     vol_reg,x
        dex
        bpl     @d
        lda     #0
        sta     opc_bits
        sta     opc_rst
        lda     #1                      ; 顯示遊戲資訊: de fábrica, 開
        sta     opc_info
        rts

; phase2.6: la SD es la única fuente de ajustes. opc_sd_leer deja el sector SETTINGS.BIN en `sector`
; y aquí se aplica entero (volumen, tema, diagnóstico, último juego, GG, FDS, RESET, información).
; La pila N8OP del banco 8 ya no se lee: sin SETTINGS.BIN válido quedan los valores de fábrica.
opc_cargar:
        jsr     opc_defecto
        ldx     #3
@f:     lda     sector,x
        cmp     firma_opc,x
        bne     @no
        dex
        bpl     @f
        lda     sector+4
        cmp     #9
        bcs     @no
        tax
        adc     #$5A                    ; (acarreo = 0)
        cmp     sector+5
        bne     @no
        txa
        ldx     #5
@m:     sta     vol_reg,x
        dex
        bpl     @m
        ldy     #$5A
        ldx     #5
@s:     lda     sector+8,x
        cmp     #9
        bcs     @op
        sta     tmp
        tya
        adc     tmp
        tay
        dex
        bpl     @s
        cpy     sector+14
        bne     @op
        ldx     #5
@v:     lda     sector+8,x
        sta     vol_reg,x
        dex
        bpl     @v
@op:    lda     sector+15
        cmp     #2
        bcs     @inf
        tax
        adc     #$A5
        cmp     sector+16
        bne     @inf
        stx     opc_rst
@inf:   lda     sector+17
        cmp     #2
        bcs     @o6
        tax
        adc     #$A5
        cmp     sector+18
        bne     @o6
        stx     opc_info
@o6:    lda     sector+6
        clc
        adc     #$A5
        cmp     sector+7
        bne     @no
        lda     sector+6
        sta     opc_bits
@no:    rts

; NMI: lee el mando una vez por fotograma, como el v13 (puerto 1 y el de expansión de la Famicom: bits 0 y 1 de
; $4016 y $4017). El kit Lava ve las mismas lecturas para su reset (Select ~2 s y luego Select+A).
; No toca $4400/$4401: puede caer en mitad de una lectura de la SD.
; Mientras el OS arranca (mando_on = 0), los primeros ARR_SILENCIO fotogramas no lee el mando: así cada reset deja un
; silencio sin LATCH que el Nano del banco cuenta como un reset (con la lectura activa desde el principio el silencio
; era de 54 ms, menos que su umbral de 60 ms; medido en la NES). Después sí lo lee, aunque siga arrancando: el kit Lava
; solo ve el mando cuando el programa lo lee, y si el arranque pasa segundos sin leerlo (al volver de un disco FDS,
; fds_pendiente compara el disco entero con la SD) sigue viendo Select+A pulsados y resetea una y otra vez, cortando
; cada vez la lectura de la SD, hasta que la tarjeta deja de contestar (2026-11-24, en la Famicom: «SD: error 01»).
ARR_SILENCIO = 6                ; ~100 ms desde que se activa la NMI
nmi:    pha
        txa
        pha
        lda     mando_on
        bne     @leer
        lda     nmis+1
        bne     @leer
        lda     nmis
        cmp     #ARR_SILENCIO
        bcc     @sin_mando
@leer:  lda     #1
        sta     MANDO1
        lda     #0
        sta     MANDO1
        ldx     #8
@b:     lda     MANDO2
        ora     MANDO1
        and     #%00000011
        cmp     #1                      ; acarreo = algún bit a 1
        rol     botones
        dex
        bne     @b
        lda     pad_ant                 ; una dirección solo se suelta si falta en dos lecturas seguidas: una lectura suelta sin
        and     #%00001111              ; ella (contacto sucio, mando de famiclón) no es soltar y volver a pulsar (issue #3)
        ldx     botones
        stx     pad_ant
        ora     botones
        sta     botones
        and     dir_min                 ; (repetir: ¿se soltó alguna dirección desde que miró?)
        sta     dir_min
@sin_mando:
        inc     nmis
        bne     @fin
        inc     nmis+1
@fin:   pla
        tax
        pla
        rti

; ------------------------------------------------------------------------------------------------ diagnóstico
; Compone la fila lógica del diagnóstico (filas_txt 13, tiles 28-29): con el diagnóstico encendido, «Load機: ...» y
; la SD en una sola fila; apagado, solo el error de la SD si la tarjeta o la FAT fallaron (si no, no se sabría por qué
; la lista está vacía). El mando en vivo va en la fila de la ayuda (compon_ayuda + valores_vivos).
compon_diag:
        ldx     #FILA_DIAG
        jsr     fila_dst
        jsr     fila_blanca
        lda     opc_bits
        and     #1
        bne     @diag
        lda     sd_bien
        bne     @fin
        ldy     #0
        jmp     compon_sd
@diag:  ldx     #T_ARR
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        lda     tipo_arranque           ; frio, reset y vuelta van seguidos en la tabla
        asl
        clc
        adc     #T_FRIO
        tax
        jsr     txt_src
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        jsr     compon_sd
        ldy     #24                     ; resets, vueltas y resultado guardar SETTINGS (FF sin intentar)
        lda     resets
        jsr     hex_dst
        lda     vueltas
        jsr     hex_dst
        lda     opc_sd_err              ; phase2.4: resultado escritura SETTINGS (0 ok)
        jmp     hex_dst
@fin:   rts

; «SD: SDHC FAT32 區塊 40» o «SD: 錯誤 01 R1=82» en (dst) desde la columna Y.
compon_sd:
        lda     #<t_sd
        sta     src
        lda     #>t_sd
        sta     src+1
        jsr     copia_src
        lda     sd_bien
        beq     @error
        lda     sd_sdhc
        beq     @sdsc
        lda     #<t_sdhc
        sta     src
        lda     #>t_sdhc
        bne     @tipo
@sdsc:  lda     #<t_sdsc
        sta     src
        lda     #>t_sdsc
@tipo:  sta     src+1
        jsr     copia_src
        lda     fat_tipo
        cmp     #32
        beq     @f32
        lda     #<t_fat16
        sta     src
        lda     #>t_fat16
        bne     @fat
@f32:   lda     #<t_fat32
        sta     src
        lda     #>t_fat32
@fat:   sta     src+1
        jsr     copia_src
        ldx     #T_CLUSTER
        jsr     txt_src
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        lda     fat_spc
        jmp     hex_dst
@error: ldx     #T_ERROR
        jsr     txt_src
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        lda     diag_err
        jsr     hex_dst
        lda     #<t_r1
        sta     src
        lda     #>t_r1
        sta     src+1
        jsr     copia_src
        lda     sd_r1
        jmp     hex_dst

; Compatibilidad: las pantallas de fase 2 (gg.s) llaman a pintar_fijos al volver; ahora solo recompone el diagnóstico
; (quien vuelve repinta el menú con zh_pintar).
pintar_fijos:
        jmp     compon_diag

; El mando en vivo en la fila de la ayuda: «手掣: A B - - ...» (diagnóstico; valores_vivos se llama cada fotograma).
valores_vivos:
        ldx     #FILA_AYU
        jsr     fila_dst
        ldx     #T_MANDO
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        lda     botones
        sta     tmp
        ldx     #0
@m:     asl     tmp
        lda     #'-'
        bcc     @no
        lda     letras_mando,x
@no:    sta     (dst),y
        iny
        lda     #' '
        sta     (dst),y
        iny
        inx
        cpx     #8
        bne     @m
        lda     #FILA_AYU
        jmp     marca_fila

; ------------------------------------------------------------------------------------------------ rutinas
sin_scroll:
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        lda     #$80
        sta     PPUCTRL                 ; NMI activa, nametable 0, patrones del fondo en $0000
        rts

; ppu_dir: A = byte alto, X = byte bajo
ppu_dir:
        bit     PPUSTATUS
        sta     PPUADDR
        stx     PPUADDR
        rts

; Escribe A en hexadecimal en PPUDATA. Usa Y.
hex:
        pha
        lsr
        lsr
        lsr
        lsr
        tay
        lda     cifras,y
        sta     PPUDATA
        pla
        and     #$0F
        tay
        lda     cifras,y
        sta     PPUDATA
        rts

espacio:
        lda     #' '
        sta     PPUDATA
        rts

; La fuente (fuente.py): 224 glifos de $20-$FF, un plano, 8 bytes cada uno. La PPU lleva dos tablas de patrones iguales salvo
; el plano: la $0000 (el color 1 de la paleta: plano 0 = glifo) para todo el texto y la $1000 (el color 2, el rojo: plano 1 =
; glifo) que la FPGA sirve en la fila elegida (REG_ROJA). El tile t es el carácter t; los tiles $00-$1F quedan vacíos.
; Los glifos $20-$7F van en la ROM (`fuente`: siempre están, también para los errores de la tarjeta); los de $80-$FF, en
; la ranura 2 de overlays (OVL_FUENTE, eeprom.s) y los sube fuente_alta una vez montada la tarjeta; sin ellos esos tiles
; quedan vacíos. Pantalla apagada. Fase 2: solo el triple del menú (bancos 127/0/1); ya no hay pantallas 8px.
subir_fuente:
        lda     #0
        jsr     sf_triple               ; bancos 127/0/1: el menú a 16 px (zh16.s reparte encima)
        lda     #0
        jmp     reg_chr
; A = valor de REG_CHR del triple: sube las tres copias (tabla $0000 plano 0, $1000 plano 1 y $1000 los dos planos
; en el banco siguiente, con REG_CHR + 1) y deja REG_CHR como estaba.
sf_triple:
        sta     tmp3
        jsr     reg_chr
        lda     #0
        jsr     sf_tabla
        lda     #1
        jsr     sf_tabla
        lda     tmp3
        clc
        adc     #1
        jsr     reg_chr
        lda     #2
        jsr     sf_tabla
        lda     tmp3
        jmp     reg_chr
reg_chr:
        ldx     #REG_CHR
        jmp     fila_reg
sf_tabla:
        sta     tmp2                    ; 0 = tabla $0000 (plano 0), 1 = tabla $1000 (plano 1), 2 = $1000 (los dos planos)
        beq     :+
        lda     #$10
:       ldx     #0
        jsr     ppu_dir
        ldx     #32                     ; tiles $00-$1F: vacíos
        jsr     sf_vacios
        lda     #<fuente
        sta     ptr
        lda     #>fuente
        sta     ptr+1
        ldx     #96                     ; $20-$7F
        jsr     sf_tiles
        ldx     #128                    ; $80-$FF: vacíos hasta que llegue fuente_alta
sf_vacios:
        jsr     sf_ceros
        jsr     sf_ceros
        dex
        bne     sf_vacios
        rts
; X tiles con los glifos de (ptr) (avanza), en el plano de tmp2.
sf_tiles:
        lda     tmp2
        bne     @rojo
        jsr     sf_glifo
        jsr     sf_ceros
        jmp     @sig
@rojo:  lsr
        bcs     @r1
        jsr     sf_plano                ; color 3: el glifo en los dos planos
        jmp     @r2
@r1:    jsr     sf_ceros
@r2:    jsr     sf_glifo
@sig:   dex
        bne     sf_tiles
        rts
sf_plano:                               ; los 8 bytes del glifo de (ptr), sin avanzar
        ldy     #0
@g:     lda     (ptr),y
        sta     PPUDATA
        iny
        cpy     #8
        bne     @g
        rts
sf_glifo:
        jsr     sf_plano
        lda     ptr
        clc
        adc     #8
        sta     ptr
        bcc     :+
        inc     ptr+1
:       rts
sf_ceros:
        ldy     #8
        lda     #0
@c:     sta     PPUDATA
        dey
        bne     @c
        rts

; Los glifos $80-$FF desde la ranura 2 de overlays (la lee de la tarjeta; sin tarjeta o sin OS.BIN válido no se sube nada y
; el OS sigue sin ellos). Con la pantalla apagada, tras ovl_localizar.
fuente_alta:
        lda     #OVL_EEP
        jsr     ovl_cargar
        bcc     @ok
        lda     #0                      ; (sin mensaje: que el error del overlay no quede como error de la tarjeta)
        sta     fat_error
        sta     pt_err
        rts
@ok:    lda     #0
        jsr     @triple
        lda     #0
        jmp     reg_chr
@triple:
        sta     tmp3
        jsr     reg_chr
        lda     #0
        jsr     @tabla
        lda     #1
        jsr     @tabla
        lda     tmp3
        clc
        adc     #1
        jsr     reg_chr
        lda     #2
        jsr     @tabla
        lda     tmp3
        jmp     reg_chr
@tabla: sta     tmp2
        lda     #$08                    ; el tile $80 de la tabla: $0800 o $1800
        ldy     tmp2
        beq     :+
        lda     #$18
:       ldx     #0
        jsr     ppu_dir
        lda     #<OVL_FUENTE
        sta     ptr
        lda     #>OVL_FUENTE
        sta     ptr+1
        ldx     #128
        jmp     sf_tiles

; La paleta entera con el tema guardado (bits 2-3 de opc_bits). Fondo: paleta 0 = el tema (fondo, texto, elegido,
; información); paleta 1 = cabecera e información a 16 px (fondo, información, elegido, texto: el texto chino va en el
; color 1 y la fila elegida, en el 2, como siempre); paleta 2 = ayuda y diagnóstico (fondo, gris, elegido, información);
; paleta 3 y sprites = el tema (las pantallas 8px usan la 0 con los atributos a cero).
paleta:
        lda     #$3F
        ldx     #$00
        jsr     ppu_dir
        lda     opc_bits
        and     #%1100                  ; 4 bytes por tema
        sta     tmp
        ldx     #4                      ; paletas de fondo 0-3 (se escriben al revés: 3, 2, 1, 0 no vale, ver abajo)
        jsr     @tema                   ; paleta 0: el tema
        ldy     tmp                     ; paleta 1: fondo, información, elegido, texto
        lda     temas,y
        sta     PPUDATA
        lda     temas+3,y
        sta     PPUDATA
        lda     temas+2,y
        sta     PPUDATA
        lda     temas+1,y
        sta     PPUDATA
        ldy     tmp                     ; paleta 2: fondo, gris, elegido, información
        lda     temas,y
        sta     PPUDATA
        lda     #$10
        sta     PPUDATA
        lda     temas+2,y
        sta     PPUDATA
        lda     temas+3,y
        sta     PPUDATA
        ldx     #5                      ; paleta 3 y las 4 de sprites: el tema
@g:     jsr     @tema
        dex
        bne     @g
        rts
@tema:  ldy     tmp
        lda     temas,y
        sta     PPUDATA
        lda     temas+1,y
        sta     PPUDATA
        lda     temas+2,y
        sta     PPUDATA
        lda     temas+3,y
        sta     PPUDATA
        rts

borrar_pantalla:
        lda     #$20
        ldx     #$00
        jsr     ppu_dir
        lda     #0                      ; tile 0 = blanco (a 16 px el espacio no es un tile fijo)
        ldx     #0
        ldy     #4                      ; 1024 bytes: 960 de tiles + 64 de atributos (ver abajo)
@b:     sta     PPUDATA
        inx
        bne     @b
        dey
        bne     @b
        lda     #$23                    ; atributos a 0 (paleta 0)
        ldx     #$C0
        jsr     ppu_dir
        lda     #0
        ldx     #64
@a:     sta     PPUDATA
        dex
        bne     @a
        rts

; Registros con formato: dirección alta, baja, texto, 0. Termina con un byte alto $FF.
; ------------------------------------------------------------------------------------------------ datos
        .segment "RODATA"

; Pantalla (nametable 0), todo desde la columna 1 (30 columnas: 1-30):
;   2 título   3 arranque y contadores (diagnóstico)   4 cabecera: carpeta y página   5 SD (diagnóstico)
;   6-25 la lista (20 filas)   26 información del juego y mensajes   27 ayuda (o el mando en vivo, con diagnóstico)

.macro texto dir, cad
        .byte   >(dir), <(dir)
        .byte   cad, 0
.endmacro


t_sd:       .byte "SD: ", 0
t_sdhc:     .byte "SDHC ", 0
t_sdsc:     .byte "SDSC ", 0
t_fat16:    .byte "FAT16 ", 0
t_fat32:    .byte "FAT32 ", 0
t_r1:       .byte " R1=", 0
t_mapper:   .byte "Mapper ", 0
t_ram:      .byte "RAM", 0
firma_ult:  .byte "N8UL"
n_edfc:     .byte "EDFC"
firma_opc:  .byte "N8OP"

; fila lógica (0 = cabecera) -> dónde está en filas_txt
txt_lo:
        .repeat FILAS + 4, i
        .byte   <(filas_txt + ANCHO * i)
        .endrepeat
txt_hi:
        .repeat FILAS + 4, i
        .byte   >(filas_txt + ANCHO * i)
        .endrepeat
nom_desp:
        .repeat PROF, i
        .byte   NOM * i
        .endrepeat
pot10:  .byte   1, 10, 100, 1000 & $FF
pot10_hi: .byte 0, 0, 0, 1000 >> 8
n_punto: .byte  ".          "

; mensajes del lanzador (L_* de lanzar.s): sus textos y ayudas están en el bloque de idioma (textos.json: m1-m27, a1-a27)
M_PROF = 9

cifras:
        .byte   "0123456789ABCDEF"
letras_mando:
        .byte   "ABSTUDLR"              ; A, B, Select, sTart, arriba (Up), abajo (Down), izquierda (Left), derecha (Right)
; Los temas de colores de la pantalla de opciones (opciones.s; mismo orden que sus nombres): fondo, texto (color 1),
; elegido (color 2, rojo en el clásico) y la línea de información (color 3, issue #16). Sin $0D (negro «más negro que negro»).
temas:
        .byte   $0F, $30, $16, $28      ; clásico: blanco, rojo y amarillo
        .byte   $01, $30, $28, $27      ; azul: blanco, amarillo y naranja (el celeste no se distinguía sobre el azul)
        .byte   $0F, $2A, $30, $28      ; verde: verde, blanco y amarillo
        .byte   $0F, $27, $30, $3C      ; ámbar: ámbar, blanco y celeste
fuente:
        .incbin "fuente_asc.glf"
