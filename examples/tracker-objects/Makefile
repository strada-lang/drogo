# Tracker, built from module objects (strada -M): every module is compiled
# on its own, and a change to one page recompiles that page's object and
# links again. A complete application of its own: its sources are in lib/,
# and it shares nothing with ../tracker but Gelato.
#
#   make            build build/tracker.so (Cannoli) and build/tracker_http
#   make run        start the sandbox on http://127.0.0.1:8091/
#   make reset      put the sample data back
#   make check      build, serve on a spare port, test with curl
#   make clean      remove build/ and the sandbox data
#
# The building is Gelato's gelato.mk, which finds lib/, app_cannoli.strada
# and app_http.strada here; what is below is the tracker's own.
# Overridable: STRADA, CANNOLI, PORT, CHECK_PORT, DATA, JOBS, OPT,
#   SERVER=cannoli|http  (default: Cannoli when it can load the library)

GELATO = ../..
APP   = tracker

PORT       ?= 8091
CHECK_PORT ?= 18091
DATA       ?= var/sandbox.json

RUN_ENV  = TRACKER_DATA=$(DATA)
RUN_DEPS = sandbox
RUN_NOTE = Sign in as ada, grace, linus or admin, password: sandbox
CLEAN    = var

include $(GELATO)/gelato.mk

.PHONY: sandbox reset check

# The sandbox is a JSON file (the issues) and an SQLite database beside it
# (accounts and sessions). They are made on the first run and then kept:
# what you add stays until `make reset`.
$(DATA): | build/tracker_http
	@mkdir -p $(dir $(DATA))
	@TRACKER_DATA=$(DATA) ./build/tracker_http --seed

sandbox: $(DATA)

reset: build/tracker_http
	@mkdir -p $(dir $(DATA))
	@TRACKER_DATA=$(DATA) ./build/tracker_http --seed

check: all
	@CHECK_PORT=$(CHECK_PORT) \
	  CANNOLI=$(if $(CANNOLI_OK),$(CANNOLI),/no-cannoli-that-can-load-module-objects) ./check.sh
