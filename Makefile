# Gelato for Strada
#
#   ./configure        choose directories and tools (optional; --help)
#   make               Gelato's modules as objects (build/lib) and the
#                      gelato program (build/gelato)
#   make install       the modules and objects beside Strada's own libraries,
#                      the program, gelato.mk and the project templates
#   make uninstall
#
#   make test          unit tests (in-memory test server)
#   make integration   the test apps served by Cannoli (.so) and HTTP::Server
#   make test-tool     the gelato program: installed into a scratch
#                      directory, new projects made, built and served
#   make check         all three
#   make example       build/example_app.so (Cannoli) and build/example_http
#   make lib           the objects alone (applications that use this
#                      checkout run it themselves)
#   make -C examples/tracker run   a whole application, served as a sandbox

-include config.mk

STRADA  ?= strada
CANNOLI ?= $(HOME)/p/cannoli/cannoli
OPT     ?= -O1

# Where Strada is installed, its libraries and so Gelato's are
STRADA_FOUND := $(dir $(shell command -v $(STRADA) 2>/dev/null))
PREFIX       ?= $(if $(wildcard $(STRADA_FOUND)../lib/strada/stradac.id),$(abspath $(STRADA_FOUND)..),/usr/local)
BINDIR       ?= $(PREFIX)/bin
STRADALIBDIR ?= $(PREFIX)/lib/strada/lib
DATADIR      ?= $(PREFIX)/share
DESTDIR      ?=
HOMEDIR      := $(DATADIR)/gelato

.PHONY: all lib install uninstall test integration test-tool check example clean distclean
.DEFAULT_GOAL := all

all: lib build/gelato

# Each module compiled once, on its own; an application built with gelato.mk
# links these and compiles only its own modules.
lib:
	@$(MAKE) --no-print-directory -f mk/modules.mk STRADA="$(STRADA)" OPT="$(OPT)" \
	  FROM=lib TREE=build/lib STATE=build/lib.state objects

build/gelato: bin/gelato.strada $(wildcard lib/Gelato/*.strada lib/Gelato/*/*.strada lib/*.strada) $(wildcard config.mk) | lib
	@echo "  program  $@"
	@sed 's|@DATADIR@|$(HOMEDIR)|' bin/gelato.strada > build/gelato.strada
	@$(STRADA) $(OPT) -L build/lib build/gelato.strada -o $@

# Only copies: `make` first, as yourself, then `make install` as whoever
# owns PREFIX. Times are kept (-p): Strada uses an object that is not older
# than its source and than the compiler. The modules are named one by one,
# so nothing else in Strada's library directory is touched.
# Objects go beside a Strada only when that very Strada made them: it would
# link another one's just as readily, and nothing would warn.
BUILT_ID  = $$(cut -d' ' -f1 build/lib.state/built-with 2>/dev/null)
TARGET_ID = $(STRADALIBDIR)/../stradac.id

install:
	@test -x build/gelato && test -f build/lib/Gelato.o || { echo "nothing is built yet: run make first"; exit 1; }
	@for f in $$(cd lib && find Gelato.strada Gelato -name '*.strada'); do \
	  cmp -s "lib/$$f" "build/lib/$$f" && test -f "build/lib/$${f%.strada}.o" || { echo "build/lib is not up to date ($$f): run make first"; exit 1; }; \
	done
	@test -n "$(BUILT_ID)" || { echo "build/lib does not say which Strada made it: run make first"; exit 1; }
	@if [ -f "$(TARGET_ID)" ] && [ "$$(cat "$(TARGET_ID)")" != "$(BUILT_ID)" ]; then \
	  echo "build/lib was not made by the Strada installed in $(abspath $(STRADALIBDIR)/../../..)."; \
	  echo "Build with that one first: make STRADA=$(abspath $(STRADALIBDIR)/../../..)/bin/strada"; exit 1; fi
	@echo "modules    $(DESTDIR)$(STRADALIBDIR)/Gelato*"
	@rm -rf "$(DESTDIR)$(STRADALIBDIR)/Gelato"
	@cd build/lib && for f in $$(find Gelato.strada Gelato -name '*.strada'); do \
	  d="$(DESTDIR)$(STRADALIBDIR)/$$(dirname "$$f")"; mkdir -p "$$d" || exit 1; \
	  for e in "$$f" "$${f%.strada}.o" "$${f%.strada}.o.ifstamp"; do \
	    test ! -f "$$e" || install -p -m 644 "$$e" "$$d/" || exit 1; done; done
	@echo "data       $(DESTDIR)$(HOMEDIR)"
	@rm -rf "$(DESTDIR)$(HOMEDIR)/templates"
	@for f in gelato.mk mk/modules.mk $$(find templates -type f); do \
	  d="$(DESTDIR)$(HOMEDIR)/$$(dirname "$$f")"; mkdir -p "$$d" && install -m 644 "$$f" "$$d/" || exit 1; done
	@printf '# Written by make install; read by gelato.mk.\nGELATO_LIBDIR := %s\nGELATO_COMPILER := %s\n' \
	  "$(STRADALIBDIR)" "$(BUILT_ID)" > "$(DESTDIR)$(HOMEDIR)/installed.mk"
	@echo "program    $(DESTDIR)$(BINDIR)/gelato"
	@mkdir -p "$(DESTDIR)$(BINDIR)" && install -m 755 build/gelato "$(DESTDIR)$(BINDIR)/gelato"

uninstall:
	rm -rf "$(DESTDIR)$(STRADALIBDIR)/Gelato" "$(DESTDIR)$(HOMEDIR)"
	rm -f "$(DESTDIR)$(STRADALIBDIR)/Gelato.strada" "$(DESTDIR)$(STRADALIBDIR)/Gelato.o" \
	  "$(DESTDIR)$(STRADALIBDIR)/Gelato.o.ifstamp" "$(DESTDIR)$(BINDIR)/gelato"

test:
	STRADA=$(STRADA) ./run_tests.sh

integration:
	STRADA=$(STRADA) CANNOLI=$(CANNOLI) t/integration.sh

test-tool: all
	STRADA=$(STRADA) CANNOLI=$(CANNOLI) t/tool.sh

check: test integration test-tool

example:
	@mkdir -p build
	$(STRADA) --shared -L lib -L examples examples/app_cannoli.strada -o build/example_app.so
	$(STRADA) -L lib -L examples examples/app_http.strada -o build/example_http

clean:
	rm -rf build

distclean: clean
	rm -f config.mk
