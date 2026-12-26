# gelato.mk - build a Gelato application from module objects.
#
# An application's Makefile sets a few variables and includes this file:
#
#   APP    = shop                      # names build/shop.so and build/shop_http
#   GELATO ?= $(shell gelato home)     # or the path of a Gelato checkout
#   include $(GELATO)/gelato.mk
#
# and gets
#
#   make          build/APP.so (a Cannoli library) and build/APP_http
#                 (a program with its own server), whichever entry file exists
#   make run      start it on http://127.0.0.1:PORT/
#   make test     build and run t/*.strada
#   make routes   every path of the application and what answers it
#   make clean    remove build/
#
# (`gelato sandbox`, `gelato test`, ... run these; a project without a
# Makefile of its own is built with this file alone.)
#
# Every module is compiled on its own (strada -M), so changing one page
# recompiles that page and links again. Gelato's own modules are compiled
# once and shared by every application: in GELATO/build/lib of a checkout,
# or beside Strada's own libraries where `make install` put them.
#
# Variables (all optional except GELATO):
#   APP            output name (default: the directory's name)
#   ROOT           the root class (default: the one an entry file names)
#   LIB            the application's modules (default: lib)
#   CANNOLI_ENTRY  entry file of the Cannoli library (default: app_cannoli.strada)
#   HTTP_ENTRY     entry file of the program (default: app_http.strada)
#   BUILD          build directory (default: build)
#   STRADA, CANNOLI, OPT (-O1), JOBS, PORT (8090)
#   HOST           address `make run` listens on (default: every address);
#                  the program gets it as its second argument
#   SERVER         cannoli or http, for `make run` (default: Cannoli when it
#                  can load the library, else http)
#   TESTS          test programs (default: t/*.strada)
#   RUN_ENV        environment for `make run` (NAME=value ...)
#   RUN_DEPS       targets `make run` needs besides the build
#   RUN_NOTE       a line printed before the server starts
#   CLEAN          more things for `make clean` to remove

ifeq ($(strip $(GELATO)),)
$(error GELATO is not set: install Gelato so that `gelato` is on the PATH, or set GELATO to a Gelato checkout)
endif

# `make install` writes installed.mk beside this file: GELATO_LIBDIR, where
# the modules and objects are, and GELATO_COMPILER, the compiler that made
# them. A checkout has no such file.
GELATO_LIBDIR :=
-include $(GELATO)/installed.mk

# The Makefile that was started (an application's, or this file)
APP_MAKEFILE := $(firstword $(MAKEFILE_LIST))

APP           ?= $(notdir $(CURDIR))
LIB           ?= lib
CANNOLI_ENTRY ?= $(wildcard app_cannoli.strada)
HTTP_ENTRY    ?= $(wildcard app_http.strada)
BUILD         ?= build
ifneq ($(GELATO_LIBDIR),)
STRADA        ?= strada
CANNOLI       ?= $(shell command -v cannoli 2>/dev/null)
else
# A checkout: what its ./configure chose, else the same defaults as its
# Makefile, so that both build the shared objects with the same Strada.
configured     = $(shell sed -n 's/^$(1) *= *//p' $(GELATO)/config.mk 2>/dev/null)
STRADA        ?= $(or $(call configured,STRADA),strada)
CANNOLI       ?= $(or $(call configured,CANNOLI),$(firstword $(wildcard $(HOME)/p/cannoli/cannoli) $(shell command -v cannoli 2>/dev/null)))
endif
OPT           ?= -O1
JOBS          ?= $(shell nproc 2>/dev/null || echo 2)
PORT          ?= 8090
HOST          ?=
TESTS         ?= $(wildcard t/*.strada)
ROOT          ?= $(shell sed -n 's/^[^\#]*\(dispatch\|mount\)(\$$[A-Za-z_]*, *"\([A-Za-z0-9_:]*\)").*/\2/p' $(CANNOLI_ENTRY) $(HTTP_ENTRY) /dev/null | head -1)

# A library made of module objects applies its function attributes after
# it is loaded, through a runtime call that a Cannoli built before
# 2026-12-24 does not have. Such a Cannoli cannot load it: use the program.
CANNOLI_OK := $(shell test -n "$(CANNOLI)" && test -x "$(CANNOLI)" && nm -D $(CANNOLI) 2>/dev/null | grep -q ' strada_attr_defer$$' && echo yes)
SERVER     ?= $(if $(and $(CANNOLI_OK),$(CANNOLI_ENTRY)),cannoli,http)

APP_TREE   := $(BUILD)/src
MODULES_MK := $(GELATO)/mk/modules.mk
MK_ARGS    := STRADA="$(STRADA)" OPT="$(OPT)" JOBS="$(JOBS)"

# Where Gelato's objects are. Installed ones are used as they are when this
# compiler made them and has not been installed again since (an object
# older than the compiler is not used by it). Otherwise they are compiled
# once for this application, in BUILD/gelato, from the installed sources:
# nothing is ever written where Gelato is installed.
ifneq ($(GELATO_LIBDIR),)
STRADA_BINDIR  := $(dir $(shell command -v $(STRADA) 2>/dev/null))
STRADAC_ID     := $(firstword $(wildcard $(STRADA_BINDIR)stradac.id $(STRADA_BINDIR)../lib/strada/stradac.id))
OBJECTS_USABLE := $(shell test -n "$(STRADAC_ID)" && test "$$(cat $(STRADAC_ID))" = "$(GELATO_COMPILER)" && \
  test -f $(GELATO_LIBDIR)/Gelato.o && test -z "$$(find $(STRADAC_ID) -newer $(GELATO_LIBDIR)/Gelato.o)" && echo yes)
GELATO_FROM    := $(GELATO_LIBDIR)
GELATO_TREE    := $(if $(OBJECTS_USABLE),$(GELATO_LIBDIR),$(BUILD)/gelato)
GELATO_MAKE    := $(if $(OBJECTS_USABLE),,$(MAKE) --no-print-directory -f $(MODULES_MK) $(MK_ARGS) \
  FROM=$(GELATO_LIBDIR) ONLY="Gelato.strada Gelato" TREE=$(BUILD)/gelato STATE=$(BUILD)/gelato.state objects)
else
GELATO_FROM    := $(GELATO)/lib
GELATO_TREE    := $(GELATO)/build/lib
GELATO_MAKE    := $(MAKE) --no-print-directory -C $(GELATO) lib $(MK_ARGS)
endif

APP_OBJECTS    := $(patsubst $(LIB)/%.strada,$(APP_TREE)/%.o,$(shell find $(LIB) -name '*.strada' 2>/dev/null))
GELATO_OBJECTS := $(patsubst $(GELATO_FROM)/%.strada,$(GELATO_TREE)/%.o,$(shell find $(GELATO_FROM)/Gelato.strada $(GELATO_FROM)/Gelato -name '*.strada'))

TARGETS := $(if $(CANNOLI_ENTRY),$(BUILD)/$(APP).so) $(if $(HTTP_ENTRY),$(BUILD)/$(APP)_http)
CONSOLE := $(BUILD)/console
TEST_PROGRAMS := $(patsubst %.strada,$(BUILD)/%,$(TESTS))

.PHONY: all objects run test routes console clean gelato-info
.DEFAULT_GOAL := all

all: $(TARGETS)

LINK_DEPS := $(APP_OBJECTS) $(GELATO_OBJECTS)

ifndef GELATO_LINKING

# Gelato's objects first (nothing to do once they are built), then the
# application's, which read them.
objects:
	$(if $(GELATO_MAKE),@$(GELATO_MAKE))
	@$(MAKE) --no-print-directory -f $(MODULES_MK) $(MK_ARGS) \
	  FROM=$(LIB) TREE=$(APP_TREE) STATE=$(BUILD)/state LPATH=$(GELATO_TREE) objects

# Linking is decided by a second make, started once the objects are up to
# date: this one looked at the object files before they were rebuilt, and
# make does not look twice.
$(TARGETS) $(CONSOLE) $(TEST_PROGRAMS): objects
	@$(MAKE) -s --no-print-directory -f $(APP_MAKEFILE) GELATO_LINKING=1 $@

else

objects:
	@:

# The entry files are compiled against the objects: `use Shop;` finds
# build/src/Shop.o, and the objects it names in turn are linked in.
#
# --module-cache: the standard-library modules an entry file uses
# (HTTP::Server and what it uses, for the program) are compiled once and
# kept in ~/.cache/strada/modules. Without it every link compiled them
# again, about ten seconds. The first link after a compiler change fills
# the cache and is slow, once.
LINK := $(STRADA) $(OPT) --module-cache -L $(APP_TREE) -L $(GELATO_TREE)

ifneq ($(CANNOLI_ENTRY),)
$(BUILD)/$(APP).so: $(CANNOLI_ENTRY) $(LINK_DEPS)
	@echo "  link     $@"
	@$(LINK) --shared $(CANNOLI_ENTRY) -o $@
endif

ifneq ($(HTTP_ENTRY),)
$(BUILD)/$(APP)_http: $(HTTP_ENTRY) $(LINK_DEPS)
	@echo "  link     $@"
	@$(LINK) $(HTTP_ENTRY) -o $@
endif

# A small program around the application: lists its routes, runs one
# request in memory (Gelato::Console).
$(CONSOLE): $(LINK_DEPS)
	@test -n "$(ROOT)" || { echo "no root class found: set ROOT in the Makefile"; exit 1; }
	@echo "  link     $@"
	@printf 'use Gelato;\nuse Gelato::Console;\nuse %s;\n\nfunc main(int $$argc, array @argv) int {\n    return Gelato::Console::run("%s", @argv);\n}\n' "$(ROOT)" "$(ROOT)" > $@.strada
	@$(LINK) $@.strada -o $@

$(TEST_PROGRAMS): $(BUILD)/%: %.strada $(LINK_DEPS)
	@mkdir -p $(dir $@)
	@echo "  link     $@"
	@$(LINK) $< -o $@

endif

console: $(CONSOLE)

routes: $(CONSOLE)
	@./$(CONSOLE) routes

test: $(TEST_PROGRAMS)
	@test -n "$(TESTS)" || echo "no tests: t/*.strada"
	@failed=; for t in $(TEST_PROGRAMS); do echo "# $$t"; ./$$t || failed="$$failed $$t"; done; \
	if [ -n "$$failed" ]; then echo "# FAILED:$$failed"; exit 1; fi

ifeq ($(SERVER),cannoli)
run: $(BUILD)/$(APP).so $(RUN_DEPS)
	@echo "$(APP): http://$(if $(HOST),$(HOST),127.0.0.1):$(PORT)/   (Cannoli; Ctrl-C stops it)"
	@$(if $(RUN_NOTE),echo "$(RUN_NOTE)")
	@$(RUN_ENV) $(CANNOLI) --library ./$(BUILD)/$(APP).so --dev $(if $(HOST),-h $(HOST)) -p $(PORT)
else
run: $(BUILD)/$(APP)_http $(RUN_DEPS)
	@echo "$(APP): http://$(if $(HOST),$(HOST),127.0.0.1):$(PORT)/   (Ctrl-C stops it)"
	@$(if $(RUN_NOTE),echo "$(RUN_NOTE)")
	@$(RUN_ENV) ./$(BUILD)/$(APP)_http $(PORT) $(HOST)
endif

clean:
	rm -rf $(BUILD) $(CLEAN)

# For `gelato doctor`: what this file decided, one NAME=VALUE a line.
gelato-info:
	@echo "strada=$(shell command -v $(STRADA) 2>/dev/null)"
	@echo "cannoli=$(CANNOLI)"
	@echo "cannoli_ok=$(CANNOLI_OK)"
	@echo "installed=$(GELATO_LIBDIR)"
	@echo "objects=$(GELATO_TREE)"
	@echo "usable=$(OBJECTS_USABLE)"
	@echo "root=$(ROOT)"
	@echo "server=$(SERVER)"
