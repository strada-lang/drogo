# Gelato for Strada
#
#   make test          unit tests (in-memory test server)
#   make integration   the test apps served by Cannoli (.so) and HTTP::Server
#   make example       build/example_app.so (Cannoli) and build/example_http
#   make check         both test targets
#   make lib           Gelato's modules as objects in build/lib, for applications
#                      that include gelato.mk (they run this themselves)
#   make -C examples/tracker run   a whole application, served as a sandbox

STRADA  ?= strada
CANNOLI ?= $(HOME)/p/cannoli/cannoli

OPT     ?= -O1

.PHONY: test integration check example lib clean

# Each module compiled once, on its own; an application built with gelato.mk
# links these and compiles only its own modules.
lib:
	@$(MAKE) --no-print-directory -f mk/modules.mk STRADA="$(STRADA)" OPT="$(OPT)" \
	  FROM=lib TREE=build/lib STATE=build/lib.state objects

test:
	STRADA=$(STRADA) ./run_tests.sh

integration:
	STRADA=$(STRADA) CANNOLI=$(CANNOLI) t/integration.sh

check: test integration

example:
	@mkdir -p build
	$(STRADA) --shared -L lib -L examples examples/app_cannoli.strada -o build/example_app.so
	$(STRADA) -L lib -L examples examples/app_http.strada -o build/example_http

clean:
	rm -rf build
