#!/bin/bash
# The gelato program, as installed: `make install` into a scratch prefix
# (never the real one), projects made from the templates, built, tested
# and served, all with the installed copy only.
#
#   make test-tool        (STRADA=... CANNOLI=... TOOL_PORT=18481)
cd "$(dirname "$0")/.." || exit 1
SRC=$PWD
export STRADA=${STRADA:-strada}
CANNOLI=${CANNOLI:-$(command -v cannoli)}; export CANNOLI
P=${TOOL_PORT:-18481}
T=$SRC/build/tool
rm -rf "$T"; mkdir -p "$T"
unset GELATO GELATO_HOME GELATO_DEBUG MAKEFLAGS MAKELEVEL

# two halves run side by side; the lines are numbered at the end
ok()    { echo "ok - $1"; }
nok()   { echo "not ok - $1"; [ -n "$2" ] && printf '%s' "${2:0:900}" | sed 's/^/#   /'; [ -n "$2" ] && echo; }
is()    { if [ "$1" = "$2" ]; then ok "$3"; else nok "$3" "got '$1', expected '$2'"; fi; }
has()   { case "$1" in *"$2"*) ok "$3" ;; *) nok "$3" "no '$2' in: $1" ;; esac; }
hasnt() { case "$1" in *"$2"*) nok "$3" "unexpected '$2'" ;; *) ok "$3" ;; esac; }
code()  { curl -s -o /dev/null -w '%{http_code}' "$@"; }
until_has() { # URL TEXT: within 30 s
    for _ in $(seq 150); do case "$(curl -s --max-time 2 "$1")" in *"$2"*) return 0 ;; esac; sleep 0.2; done; return 1; }

SANDBOX=

{
# ------------------------------------------------------------- install
I="PREFIX=$T/prefix BINDIR=$T/prefix/bin STRADALIBDIR=$T/prefix/lib/strada/lib DATADIR=$T/prefix/share"
out=$(make --no-print-directory install $I 2>&1) && ok "make install" || nok "make install" "$out"
export PATH=$T/prefix/bin:$PATH
L=$T/prefix/lib/strada/lib
is "$(command -v gelato)" "$T/prefix/bin/gelato" "the installed program is the one tested"
is "$(gelato home)" "$T/prefix/share/gelato" "gelato home"
is "$(cd lib && find . -name '*.strada' | wc -l)" "$(cd "$L" && find . -name '*.o' | wc -l)" "every module has its object"
before=$(cd "$T/prefix" && find . -type f -exec cksum {} + | sort -k3 | cksum)

# beside a Strada that did not make the objects: refused
F=$T/foreign
mkdir -p "$F/lib/strada/lib"; echo another > "$F/lib/strada/stradac.id"
out=$(make --no-print-directory install PREFIX="$F" BINDIR="$F/bin" STRADALIBDIR="$F/lib/strada/lib" DATADIR="$F/share" 2>&1)
has "$out" "was not made by the Strada installed in" "install: refused beside another Strada"
is "$(find "$F" -type f | wc -l)" "1" "install: and nothing was copied"

out=$(gelato doctor)
has "$out" "objects    installed, up to date" "doctor: the installed objects fit this Strada"

# ----------------------------------------------------- what is refused
cd "$T" || exit 1
has "$(gelato new test 2>&1)" "would hide the library module" "new: a name that hides a library module"
has "$(gelato new '../a b' 2>&1)" "a project's name is" "new: a bad name"
mkdir full; touch full/x
has "$(gelato new full 2>&1)" "is not empty" "new: a directory with something in it"
has "$(cd full && gelato sandbox 2>&1)" "not a Gelato project" "sandbox: outside a project"
gelato nonsense >/dev/null 2>&1; is "$?" "2" "an unknown command"

} >"$T/1.tap"

# ---------------------------------------------------- a project, served
served() {
cd "$T" || exit 1
gelato new my-shop >/dev/null || nok "new"
cd my-shop || exit 1
has "$(cat lib/MyShop.strada)" "package MyShop;" "new: the class is named after the project"
is "$(grep -rl '@[A-Z]*@' . | wc -l)" "0" "new: every placeholder is filled in"

out=$(gelato build 2>&1); is "$?" "0" "build"
hasnt "$out" "Gelato" "build: Gelato's objects are not compiled again"
[ -d build/gelato ] && nok "build: no copy of Gelato in the project" || ok "build: no copy of Gelato in the project"

out=$(gelato test 2>&1); is "$?" "0" "test: the project's own tests pass"
out=$(gelato routes 2>/dev/null)
has "$out" "MyShop::hello::to" "routes"
has "$(gelato request /hello/to/x 2>/dev/null)" "<h1>Hello, x</h1>" "request"
has "$(gelato request -i /name 'name=a b&c' 2>/dev/null)" "303" "request: a form, with its token"
gelato request /nope >/dev/null 2>&1; is "$?" "1" "request: a 404 is a failure"

serve() {   # $1 = label, rest = options
    label=$1; shift
    gelato sandbox --port "$P" --host 127.0.0.1 "$@" >"$T/$label.log" 2>&1 &
    SANDBOX=$!
    if until_has "http://127.0.0.1:$P/" "<h1>Welcome</h1>"; then ok "$label: sandbox answers"; else nok "$label: sandbox answers" "$(tail -5 "$T/$label.log")"; fi
}
stop() {    # $1 = label
    kill -INT "$SANDBOX"; wait "$SANDBOX" 2>/dev/null; SANDBOX=
    is "$(code --max-time 2 "http://127.0.0.1:$P/")" "000" "$1: nothing listens after Ctrl-C"
    is "$(pgrep -f "$T/my-shop|my-shop\.so|my-shop_http" | wc -l)" "0" "$1: no process is left"
}
U=http://127.0.0.1:$P

serve http --server http
is "$(code $U/static/style.css)" "200" "http: static file"
hasnt "$(curl -s $U/nope)" "development mode" "http: no debug pages unless asked"
stop http

if [ -n "$CANNOLI" ] && nm -D "$CANNOLI" 2>/dev/null | grep -q ' strada_attr_defer$'; then
    serve cannoli --debug
    has "$(cat "$T/cannoli.log")" "(Cannoli" "cannoli: is what serves"
    has "$(curl -s $U/nope)" "development mode" "cannoli: --debug explains a missing page"

    # a class is added while it runs
    out=$(gelato add cart/items); is "$?" "0" "add: a class, and the one on the way to it"
    if until_has "$U/cart/items/" "<h1>Items</h1>"; then ok "add: served after a rebuild"; else nok "add: served after a rebuild" "$(tail -5 "$T/cannoli.log")"; fi

    # a change that does not build leaves the old one running
    cp lib/MyShop.strada "$T/keep"
    echo 'func broken( {' >> lib/MyShop.strada
    for _ in $(seq 100); do grep -q 'does not build' "$T/cannoli.log" && break; sleep 0.2; done
    has "$(cat "$T/cannoli.log")" "the old one keeps running" "a source that does not compile is reported"
    is "$(code $U/)" "200" "and the old server still answers"
    sed 's/<h1>", \$self/<h1>New: ", $self/' "$T/keep" > lib/MyShop.strada
    if until_has "$U/" "<h1>New: Welcome</h1>"; then ok "the next good change is served"; else nok "the next good change is served" "$(tail -5 "$T/cannoli.log")"; fi

    # a class that is taken away is gone from the build
    is "$(code $U/cart/)" "200" "the class on the way has a page"
    rm lib/MyShop/cart/items.strada; sed -i '/^use MyShop::cart::items;$/d' lib/MyShop/cart.strada
    for _ in $(seq 150); do [ "$(code --max-time 2 $U/cart/items/)" = 404 ] && break; sleep 0.2; done
    is "$(code $U/cart/items/)" "404" "a class that is removed is no longer served"
    stop cannoli
else
    echo "# no Cannoli that loads module objects: not tested with one"
fi

# Ctrl-C as a terminal sends it, to make and the server as well
out=$(python3 "$SRC/t/ctrl_c.py" "$P" 2>&1)
has "$out" "serving: ended" "Ctrl-C on a terminal while serving"
has "$out" "building: ended" "Ctrl-C on a terminal during a build"
hasnt "$out" "waiting for a change" "an interrupted build is not taken for a failed one"
is "$(pgrep -f 'my-shop\.so|my-shop_http' | wc -l)" "0" "no process is left"

# a port that is taken: say so and leave
python3 -c "import socket,time;s=socket.socket();s.setsockopt(1,2,1);s.bind(('127.0.0.1',$P));s.listen();time.sleep(60)" & holder=$!
sleep 0.5
timeout 30 gelato sandbox --port "$P" --host 127.0.0.1 --server http >"$T/taken.log" 2>&1
is "$?" "1" "a port in use ends the sandbox with an error"
kill $holder; wait $holder 2>/dev/null
}

# ------------------------------------------------- the other templates
others() {
cd "$T" || exit 1
gelato new tiny --minimal >/dev/null
( cd tiny && gelato test 2>&1 ) >"$T/tiny.log"; is "$?" "0" "--minimal: builds, and its test passes"
( cd tiny && rm Makefile && gelato add 'about' && gelato request /about/ ) >"$T/tiny2.log" 2>&1
has "$(cat "$T/tiny2.log")" "<h1>About</h1>" "a project without a Makefile; add without a layout"

if gelato doctor | grep -q '^sqlite     yes'; then
    gelato new club --accounts >/dev/null
    out=$(cd club && gelato test 2>&1); is "$?" "0" "--accounts: builds, and its tests pass"
    has "$out" "the members' page" "--accounts: registering and signing in"
    [ -e club/var ] && nok "--accounts: tests leave no database" || ok "--accounts: tests leave no database"
fi

# ----------------------------- an install made by another Strada
mkdir -p "$T/other/bin"; cp -r "$T/prefix/share" "$T/other/share"; cp "$T/prefix/bin/gelato" "$T/other/bin/"
sed -i 's/^GELATO_COMPILER.*/GELATO_COMPILER := another/' "$T/other/share/gelato/installed.mk"
has "$("$T/other/bin/gelato" doctor)" "not usable: made by another" "doctor: objects of another Strada"
out=$(cd tiny && "$T/other/bin/gelato" test 2>&1); is "$?" "0" "a project then compiles its own copy of Gelato"
has "$out" "compile  Gelato/Guts" "in its own build directory"
}

trap - EXIT
( trap '[ -n "$SANDBOX" ] && kill "$SANDBOX" 2>/dev/null' EXIT; served ) >"$T/2.tap" 2>"$T/2.err" &
others >"$T/3.tap" 2>"$T/3.err"
wait

{
is "$(cd "$T/prefix" && find . -type f -exec cksum {} + | sort -k3 | cksum)" "$before" "nothing was written where Gelato is installed"

cd "$SRC" || exit 1
touch "$L/Other.strada"
make --no-print-directory uninstall $I >/dev/null 2>&1
is "$(cd "$T/prefix" && find . -type f)" "./lib/strada/lib/Other.strada" "make uninstall removes Gelato and nothing else"

} >"$T/4.tap"

cat "$T"/[1-4].tap | awk '
    /^ok - /     { n++; sub(/^ok/, "ok " n) }
    /^not ok - / { n++; bad++; sub(/^not ok/, "not ok " n) }
    { print }
    END { print "1.." n; if (bad) { print "# FAILED " bad " of " n; exit 1 } print "# all tool tests passed" }'
