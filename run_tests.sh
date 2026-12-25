#!/bin/sh
# Build and run the unit tests (TAP). Usage: ./run_tests.sh [name ...]
#   STRADA=/path/to/strada STRADA_FLAGS="-O0" ./run_tests.sh dispatch
cd "$(dirname "$0")" || exit 1
STRADA=${STRADA:-strada}
STRADA_FLAGS=${STRADA_FLAGS:--O0}
mkdir -p build
tests=${*:-dispatch attributes mapping hooks before_action static extras sessions fixes params cookies stream client_gone}
failed=0
for t in $tests; do
    echo "# t/$t.strada"
    if ! $STRADA $STRADA_FLAGS -L lib -L t/lib "t/$t.strada" -o "build/t_$t"; then
        echo "not ok - t/$t.strada does not compile"; failed=1; continue
    fi
    "./build/t_$t" || failed=1
done
[ $failed -eq 0 ] && echo "# all test files passed" || echo "# FAILURES"
exit $failed
