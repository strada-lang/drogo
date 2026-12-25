# gelato.mk - build a Gelato application from module objects.
#
# An application's Makefile sets a few variables and includes this file:
#
#   GELATO = /path/to/gelato          # this checkout
#   APP   = shop                    # names build/shop.so and build/shop_http
#   include $(GELATO)/gelato.mk
#
# and gets
#
#   make          build/APP.so (a Cannoli library) and build/APP_http
#                 (a program with its own server), whichever entry file exists
#   make run      start it on http://127.0.0.1:PORT/
#   make clean    remove build/
#
# Every module is compiled on its own (strada -M), so changing one page
# recompiles that page and links again. Gelato's own modules are compiled
# once, into GELATO/build/lib, and shared by every application.
#
# Variables (all optional except GELATO):
#   APP            output name (default: the directory's name)
#   LIB            the application's modules (default: lib)
#   CANNOLI_ENTRY  entry file of the Cannoli library (default: app_cannoli.strada)
#   HTTP_ENTRY     entry file of the program (default: app_http.strada)
#   BUILD          build directory (default: build)
#   STRADA, CANNOLI, OPT (-O1), JOBS, PORT (8090)
#   SERVER         cannoli or http, for `make run` (default: Cannoli when it
#                  can load the library, else http)
#   RUN_ENV        environment for `make run` (NAME=value ...)
#   RUN_DEPS       targets `make run` needs besides the build
#   RUN_NOTE       a line printed before the server starts
#   CLEAN          more things for `make clean` to remove

ifndef GELATO
$(error set GELATO to the Gelato checkout before including gelato.mk)
endif

APP           ?= $(notdir $(CURDIR))
LIB           ?= lib
CANNOLI_ENTRY ?= $(wildcard app_cannoli.strada)
HTTP_ENTRY    ?= $(wildcard app_http.strada)
BUILD         ?= build
STRADA_TREE   ?= $(HOME)/p/strada-lang
STRADA        ?= $(shell test -x $(STRADA_TREE)/strada && echo $(STRADA_TREE)/strada || echo strada)
CANNOLI       ?= $(HOME)/p/cannoli/cannoli
OPT           ?= -O1
JOBS          ?= $(shell nproc 2>/dev/null || echo 2)
PORT          ?= 8090

# A library made of module objects applies its function attributes after
# it is loaded, through a runtime call that a Cannoli built before
# 2026-12-24 does not have. Such a Cannoli cannot load it: use the program.
CANNOLI_OK := $(shell test -x $(CANNOLI) && nm -D $(CANNOLI) 2>/dev/null | grep -q ' strada_attr_defer$$' && echo yes)
SERVER     ?= $(if $(and $(CANNOLI_OK),$(CANNOLI_ENTRY)),cannoli,http)

GELATO_TREE := $(GELATO)/build/lib
APP_TREE   := $(BUILD)/src
MODULES_MK := $(GELATO)/mk/modules.mk
MK_ARGS    := STRADA="$(STRADA)" OPT="$(OPT)" JOBS="$(JOBS)"

APP_OBJECTS   := $(patsubst $(LIB)/%.strada,$(APP_TREE)/%.o,$(shell find $(LIB) -name '*.strada'))
GELATO_OBJECTS := $(patsubst $(GELATO)/lib/%.strada,$(GELATO_TREE)/%.o,$(shell find $(GELATO)/lib -name '*.strada'))

TARGETS := $(if $(CANNOLI_ENTRY),$(BUILD)/$(APP).so) $(if $(HTTP_ENTRY),$(BUILD)/$(APP)_http)

.PHONY: all objects run clean
.DEFAULT_GOAL := all

all: $(TARGETS)

LINK_DEPS := $(APP_OBJECTS) $(GELATO_OBJECTS)

ifndef GELATO_LINKING

# Gelato's objects first (nothing to do once they are built), then the
# application's, which read them.
objects:
	@$(MAKE) --no-print-directory -C $(GELATO) lib $(MK_ARGS)
	@$(MAKE) --no-print-directory -f $(MODULES_MK) $(MK_ARGS) \
	  FROM=$(LIB) TREE=$(APP_TREE) STATE=$(BUILD)/state LPATH=$(GELATO_TREE) objects

# Linking is decided by a second make, started once the objects are up to
# date: this one looked at the object files before they were rebuilt, and
# make does not look twice.
$(TARGETS): objects
	@$(MAKE) -s --no-print-directory GELATO_LINKING=1 $@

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

endif

ifeq ($(SERVER),cannoli)
run: $(BUILD)/$(APP).so $(RUN_DEPS)
	@echo "$(APP): http://127.0.0.1:$(PORT)/   (Cannoli; Ctrl-C stops it)"
	@$(if $(RUN_NOTE),echo "$(RUN_NOTE)")
	@$(RUN_ENV) $(CANNOLI) --library ./$(BUILD)/$(APP).so --dev -p $(PORT)
else
run: $(BUILD)/$(APP)_http $(RUN_DEPS)
	@echo "$(APP): http://127.0.0.1:$(PORT)/   (Ctrl-C stops it)"
	@$(if $(RUN_NOTE),echo "$(RUN_NOTE)")
	@$(RUN_ENV) ./$(BUILD)/$(APP)_http $(PORT)
endif

clean:
	rm -rf $(BUILD) $(CLEAN)
