# @NAME@: a web application on Gelato.
#
#   make            build build/@NAME@.so (Cannoli) and build/@NAME@_http
#   make run        serve it on http://127.0.0.1:8090/
#   make test       build and run t/*.strada
#   make routes     every path and what answers it
#   make clean      remove build/
#
# `gelato sandbox` does what `make run` does, and builds and starts again
# when a source file changes. The variables that can be set here are
# listed at the top of gelato.mk (`gelato home` prints where that is).

APP    = @NAME@
GELATO ?= $(shell gelato home)

include $(GELATO)/gelato.mk
