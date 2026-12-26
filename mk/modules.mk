# Module objects for one tree of Strada modules (strada -M): every module
# is compiled on its own, so a change to one module recompiles that module.
# Used by the top-level Makefile for Gelato's own modules and by gelato.mk
# for an application's. Not meant to be included: it is run,
#
#   $(MAKE) -f mk/modules.mk FROM=lib TREE=build/lib STATE=build/lib.state objects
#
#   FROM    directory of the module sources (FROM/Foo/Bar.strada)
#   TREE    where they are compiled: the sources are copied there and each
#           object is written beside its copy (TREE/Foo/Bar.o), which is
#           where `use Foo::Bar;` looks for it. FROM stays clean.
#   STATE   directory for dependency files
#   ONLY    files and directories in FROM to look for modules in (default:
#           all of it): ONLY="Gelato.strada Gelato"
#   LPATH   other trees of modules these ones use (built before this one)
#   STRADA, OPT, JOBS

FROM   ?= lib
TREE   ?= build/src
STATE  ?= build/state
LPATH  ?=
ONLY   ?= .
STRADA ?= strada
OPT    ?= -O1
JOBS   ?= $(shell nproc 2>/dev/null || echo 2)

SELF    := $(lastword $(MAKEFILE_LIST))
MODULES := $(patsubst ./%,%,$(shell cd $(FROM) && find $(ONLY) -name '*.strada'))
SOURCES := $(MODULES:%=$(TREE)/%)
OBJECTS := $(SOURCES:.strada=.o)
LFLAGS  := -L $(TREE) $(foreach d,$(LPATH),-L $(d))

# Objects are rebuilt when the compiler changes: stradac.id is beside the
# compiler in its build tree and in <prefix>/lib/strada when installed.
STRADA_BIN  := $(dir $(shell command -v $(STRADA) 2>/dev/null))
COMPILER_ID := $(firstword $(wildcard $(STRADA_BIN)stradac.id $(STRADA_BIN)../lib/strada/stradac.id))

# What the objects in TREE were built with: the compiler (stradac.id holds
# a hash of it) and the other trees. Times alone cannot tell objects of
# two compilers apart when both are in use on one machine.
BUILT_WITH := $(if $(COMPILER_ID),$(shell cat $(COMPILER_ID))) $(LPATH)

.PHONY: objects pass direct settle-force
.SECONDARY: $(SOURCES)

$(TREE)/%.strada: $(FROM)/%.strada
	@mkdir -p $(dir $@)
	@cp $< $@

# One module, one object. Every source is in place before any compile: a
# compile reads the modules its file uses.
#
# --deps-interfaces writes what each object must be rebuilt for
# (STATE/deps/NAME.d, included below): a module it knew through that
# module's object is listed by the object's interface stamp, which changes
# only when the module's functions, signatures or classes do. So a change
# inside a function body rebuilds one object, and a changed signature
# rebuilds the modules that use it.
$(TREE)/%.o: $(TREE)/%.strada $(COMPILER_ID) $(if $(SETTLE),settle-force) | $(SOURCES)
	@echo $@ >> $(STATE)/rebuilt.flag
	@echo "  compile  $*"
	@mkdir -p $(dir $(STATE)/deps/$*.d)
	@$(STRADA) -M $(OPT) $(LFLAGS) --deps-interfaces --deps=$(STATE)/deps/$*.d $<

# Three steps, each a new make run in parallel (with JOBS jobs, or the
# jobs of the make that started this one when it was given -j).
#
# 1. `direct`: the modules whose own source changed, and nothing else (the
#    dependency files are not read). They go first so that step 3 finds
#    their objects new: a module compiled while the object of a module it
#    uses is out of date reads that module's source, and is then listed as
#    depending on the source, body changes included.
# 2. On the first build only, everything once more, now that every object
#    exists: each module then knows the others by their objects, and from
#    here on a body change rebuilds one object.
# 3. `pass`, until one rebuilds nothing: a build may rewrite its interface
#    stamp, which other objects depend on, and a new make looks at the
#    stamps again. (Modules may use each other, so no rule can tie a stamp
#    to its object.)
SUBMAKE := $(MAKE) --no-print-directory -f $(SELF) $$jobs

objects:
	+@jobs=-j$(JOBS); case "$$MAKEFLAGS" in *jobserver*) jobs=;; esac; \
	if [ -d $(STATE)/deps ]; then \
	  why=; [ "$$(cat $(STATE)/built-with 2>/dev/null)" = "$(strip $(BUILT_WITH))" ] || why="another compiler or Gelato"; \
	  for f in $$(cd $(TREE) 2>/dev/null && find . -name '*.strada'); do \
	    [ -f "$(FROM)/$$f" ] || why="$${f#./} is gone"; done; \
	  if [ -n "$$why" ]; then echo "  rebuild  $(TREE) ($$why)"; rm -rf $(TREE) $(STATE); fi; \
	fi; \
	first=1; [ -d $(STATE)/deps ] && first=; mkdir -p $(STATE); \
	echo "$(strip $(BUILT_WITH))" > $(STATE)/built-with.new; \
	cmp -s $(STATE)/built-with.new $(STATE)/built-with || cp $(STATE)/built-with.new $(STATE)/built-with; \
	rm -f $(STATE)/built-with.new; \
	: > $(STATE)/rebuilt.flag; \
	$(SUBMAKE) direct || exit 1; \
	if [ -n "$$first" ]; then $(SUBMAKE) SETTLE=1 pass || exit 1; fi; \
	n=0; while [ $$n -lt 8 ]; do : > $(STATE)/rebuilt.flag; \
	  $(SUBMAKE) pass || exit 1; \
	  [ -s $(STATE)/rebuilt.flag ] || break; n=$$((n+1)); done

direct pass: $(OBJECTS)
	@:

settle-force:
	@:

ifneq ($(filter pass,$(MAKECMDGOALS)),)
ifndef SETTLE
-include $(MODULES:%.strada=$(STATE)/deps/%.d)
endif
endif
