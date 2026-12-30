# Makefile del OS de TrashFW-N8 (chino tradicional a 16 px). Salida: build/OS.BIN (48 KiB: 16 de overlays y 32 de imagen) y build/ZH.BIN (los glifos chinos, para EDFC/).
# Necesita cc65 (ca65, ld65) y Python 3.
B := build
OBJS := $(B)/arranque.o $(B)/principal.o $(B)/sd.o $(B)/fat.o $(B)/lanzar.o $(B)/partida.o $(B)/orden.o $(B)/nsf.o $(B)/nsf_ovl.o $(B)/banco.o $(B)/fds.o $(B)/fds_ovl.o $(B)/opciones.o $(B)/eeprom.o $(B)/idioma.o $(B)/zh16.o $(B)/overlay.o $(B)/gg.o

all: $(B)/OS.BIN $(B)/fds_parche.bin $(B)/ZH.BIN $(B)/NSFPLAY.BIN $(B)/LOGO.BIN

# EDFC/LOGO.BIN: el logo de arranque (opciones.s logo_boot; sin él, arranque directo al menú).
$(B)/LOGO.BIN: logo.hex herramientas/gen_logo.py | $(B)
	python3 -I herramientas/gen_logo.py $< $@

# La versión del título (y de «Acerca de») sale de git cada vez: última etiqueta + commits desde ella (version.py). Solo
# se reescribe si cambia, así que no recompila de más.
$(B)/version.inc: FORCE | $(B)
	python3 -I herramientas/version.py $@

# La fuente: 224 glifos de $20-$FF (1792 bytes). La ROM del OS lleva los de $20-$7F (fuente_asc.glf, 768 bytes) y la
# ranura de overlay 2 (EEPROM) los de $80-$FF (fuente_alta.glf, 1024 bytes); nsfplay.s usa el entero.
$(B)/fuente.glf: herramientas/fuente.py | $(B)
	python3 -I $< $@

$(B)/fuente_asc.glf: $(B)/fuente.glf
	head -c 768 $< > $@

$(B)/fuente_alta.glf: $(B)/fuente.glf
	tail -c 1024 $< > $@

# Los textos en chino (textos.json + textos_zh.json, la redacción de Syste; herramientas/gen_zh.py los regenera desde
# su tabla y la fuente Fusion Pixel): las constantes T_*, el bloque que va dentro de OS.BIN (idioma.s), los textos
# fijos de otras pantallas (zh_strings.inc) y EDFC/ZH.BIN con los glifos chinos (zh_glyphs.bin).
$(B)/textos_ids.inc: textos.json textos_zh.json zh_glyphs.hex herramientas/textos.py | $(B)
	python3 -I herramientas/textos.py textos.json $(B)

$(B)/idioma_en.bin $(B)/ZH.BIN $(B)/zh_strings.inc $(B)/zh_gg.inc $(B)/zh_banco.inc: $(B)/textos_ids.inc

$(B)/%.o: src/%.s src/os.inc $(B)/version.inc src/fds_tablas.inc $(B)/fuente.glf $(B)/fuente_asc.glf $(B)/fuente_alta.glf $(B)/textos_ids.inc | $(B)
	ca65 -I src -I $(B) --bin-include-dir $(B) -o $@ $<

$(B)/idioma.o: $(B)/idioma_en.bin

# Bloque del parche FDS (corre en $5000): lo incluye fds.s y lo usa tools/fds/probar_parche.py.
$(B)/fds_parche.bin: src/fds_parche.s fds_parche.cfg | $(B)
	ca65 -o $(B)/fds_parche.o src/fds_parche.s
	ld65 -C fds_parche.cfg -o $@ -Ln $(B)/fds_parche.lbl $(B)/fds_parche.o

$(B)/fds_ovl.o: $(B)/fds_parche.bin

$(B)/OS.BIN: $(OBJS) n8os.cfg
	ld65 -C n8os.cfg -o $@ -m $(B)/os.map -Ln $(B)/os.lbl $(OBJS)
	python3 -I herramientas/sellar_os.py $@ $(B)/os.lbl
	python3 -I herramientas/comprobar_os.py $@ $(B)/os.map

# EDFC/NSFPLAY.BIN: el lanzador de NSF que no cabe en la ROM del OS (nsf_ovl.s: ld65 lo deja en build/NSFOVL.BIN al
# enlazar el OS, 1 KiB) y detrás el reproductor (nsf/nsfplay.s) en inglés, español y portugués: 8 KiB cada uno (banco
# 126, la fuente; banco 127, el reproductor), de los que el OS copia el del idioma del menú a los bancos 126 y 127 de la
# SRAM PRG. Ver docs/reproductor-nsf.md.
NSF_IDIOMAS := zh   # fase 2: el reproductor NSF en chino a 16 px (etiquetas y ayuda)

$(B)/nsf_%/pantalla.inc: nsf/gen_pantalla.py | $(B)
	mkdir -p $(@D)
	python3 -I nsf/gen_pantalla.py $@ $*

$(B)/nsf_%/banco.bin: nsf/nsfplay.s nsf/nsfplay.cfg $(B)/fuente.glf $(B)/nsf_%/pantalla.inc
	ca65 -I $(B)/nsf_$* -I $(B) --bin-include-dir $(B) -o $(B)/nsf_$*/nsfplay.o nsf/nsfplay.s
	ld65 -C nsf/nsfplay.cfg -o $@ -m $(B)/nsf_$*/nsfplay.map $(B)/nsf_$*/nsfplay.o

$(B)/NSFPLAY.BIN: $(B)/OS.BIN $(foreach l,$(NSF_IDIOMAS),$(B)/nsf_$(l)/banco.bin)
	cat $(B)/NSFOVL.BIN $(foreach l,$(NSF_IDIOMAS),$(B)/nsf_$(l)/banco.bin) > $@
	@test $$(stat -c %s $@) -eq 9216 || (echo "NSFPLAY.BIN no mide 9216 bytes"; rm -f $@; exit 1)


$(B):
	mkdir -p $@

clean:
	rm -rf $(B)

FORCE:

.PHONY: all clean FORCE
