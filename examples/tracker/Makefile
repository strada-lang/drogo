# Tracker: a small issue tracker on Gelato for Strada.
#
#   make            build build/tracker.so (Cannoli) and build/tracker_http
#   make run        start the sandbox on http://127.0.0.1:8090/
#   make reset      put the sample data back
#   make check      build, serve on a spare port, test with curl
#   make clean      remove build/ and the sandbox data
#
# Overridable: STRADA, CANNOLI, PORT, CHECK_PORT, DATA,
#   SERVER=cannoli|http  (default: Cannoli when it is there)

GELATO       ?= ../..
STRADA_TREE ?= $(HOME)/p/strada-lang
STRADA      ?= $(shell test -x $(STRADA_TREE)/strada && echo $(STRADA_TREE)/strada || echo strada)
CANNOLI     ?= $(HOME)/p/cannoli/cannoli
PORT        ?= 8090
CHECK_PORT  ?= 18090
DATA        ?= var/sandbox.json
SERVER      ?= $(shell test -x $(CANNOLI) && echo cannoli || echo http)

FLAGS   := -O1 -L $(GELATO)/lib -L lib
SOURCES := $(shell find lib $(GELATO)/lib -name '*.strada')

.PHONY: all run sandbox reset check clean

all: build/tracker.so build/tracker_http

build/tracker.so: app_cannoli.strada $(SOURCES)
	@mkdir -p build
	$(STRADA) --shared $(FLAGS) app_cannoli.strada -o $@

build/tracker_http: app_http.strada $(SOURCES)
	@mkdir -p build
	$(STRADA) $(FLAGS) app_http.strada -o $@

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

ifeq ($(SERVER),cannoli)
run: build/tracker.so sandbox
	@echo "Tracker sandbox: http://127.0.0.1:$(PORT)/   (Cannoli; Ctrl-C stops it)"
	@echo "Sign in as ada, grace, linus or admin, password: sandbox"
	@TRACKER_DATA=$(DATA) $(CANNOLI) --library ./build/tracker.so --dev -p $(PORT)
else
run: build/tracker_http sandbox
	@echo "Sign in as ada, grace, linus or admin, password: sandbox Ctrl-C stops it."
	@TRACKER_DATA=$(DATA) ./build/tracker_http $(PORT)
endif

check: all
	@CANNOLI=$(CANNOLI) CHECK_PORT=$(CHECK_PORT) ./check.sh

clean:
	rm -rf build var
