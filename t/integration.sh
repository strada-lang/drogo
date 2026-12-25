#!/bin/sh
# Serve the test applications from Cannoli (as a .so handler library) and
# from Strada's HTTP::Server, and check the responses with curl.
#
#   t/integration.sh            both servers
#   CANNOLI=/path/to/cannoli STRADA=/path/to/strada t/integration.sh
cd "$(dirname "$0")/.." || exit 1
STRADA=${STRADA:-strada}
CANNOLI=${CANNOLI:-$HOME/p/cannoli/cannoli}
CPORT=${CPORT:-18471}
HPORT=${HPORT:-18472}
n=0; failed=0

ok()   { n=$((n+1)); echo "ok $n - $1"; }
nok()  { n=$((n+1)); failed=$((failed+1)); echo "not ok $n - $1"; [ -n "$2" ] && echo "#   $2"; }
is()   { if [ "$1" = "$2" ]; then ok "$3"; else nok "$3" "got '$1', expected '$2'"; fi; }
has()  { if printf '%s' "$1" | grep -qi -- "$2"; then ok "$3"; else nok "$3" "no '$2' in: $1"; fi; }
hasnt(){ if printf '%s' "$1" | grep -qi -- "$2"; then nok "$3" "unexpected '$2'"; else ok "$3"; fi; }

mkdir -p build
$STRADA --shared -L lib -L t/lib t/cannoli_app.strada -o build/gelato_test_app.so || exit 1
$STRADA -L lib -L t/lib t/http_app.strada -o build/gelato_http_app || exit 1

# a file too large for an ordinary response (send_file streams it or hands
# it to the server)
head -c 3000000 /dev/urandom > build/big.bin
GELATO_TEST_FILE=$PWD/build/big.bin; export GELATO_TEST_FILE

common() {   # $1 = base url, $2 = label
    b=$1; l=$2
    is "$(curl -s $b/)" "index" "$l: index"
    is "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' $b/)" "200 text/html" "$l: default status and content type"
    is "$(curl -s "$b/params?a=1&b=two&c=x&c=y")" "a=1;b=two;c=x,y" "$l: query parameters"
    is "$(curl -s -d 'a=posted&b=x%3Dy' $b/params)" "a=posted;b=x=y" "$l: POST body parameters"
    is "$(curl -s $b/dash-7-up)" "7,up" "$l: ActionRegex captures"
    is "$(curl -s $b/reports/daily)" "daily report" "$l: Path"
    is "$(curl -s -o /dev/null -w '%{http_code}' $b/no/such/page)" "404" "$l: bad_dispatch"
    is "$(curl -s -w ' %{http_code}' $b/boom)" "error: kaboom
 500" "$l: error handler"
    is "$(curl -s $b/detaching)" "before" "$l: detach"
    h=$(curl -si -H 'Cookie: session=abc123; theme=dark' $b/cookies)
    has "$h" "session=abc123,theme=dark" "$l: cookies read"
    has "$h" "^Set-Cookie: first=one" "$l: first Set-Cookie"
    has "$h" "^Set-Cookie: second=two" "$l: second Set-Cookie"
    h=$(curl -si $b/headers)
    has "$h" "^X-One: b" "$l: header_set"
    has "$h" "^Content-Type: text/plain" "$l: content type"
    is "$(printf '%s' "$h" | grep -ci '^X-Multi:')" "2" "$l: header_add sends both"
    is "$(curl -s -w ' %{http_code}' $b/streaming)" "streamed 201" "$l: dispatching(0) + server print"
    is "$(curl -s -w ' %{http_code}' "$b/stream?n=3")" "head
chunk 1
chunk 2
chunk 3
 201" "$l: start_stream body and status"
    h=$(curl -si "$b/stream?n=1")
    has "$h" "^X-Stream: yes" "$l: headers before the stream"
    has "$h" "^Set-Cookie: s=1" "$l: cookie before the stream"
    # auto_redirect: local_dispatch answers through the server object itself
    h=$(curl -si -H 'X-Gelato-App: Redirecting' $b/sub)
    has "$h" "^HTTP/1.1 302" "$l: auto_redirect status"
    has "$h" "^Location: /sub/" "$l: auto_redirect location"
    # an action that never sets a status while writing the response itself
    is "$(curl -s -o /dev/null -w '%{http_code}' $b/raw)" "200" "$l: hand-written response defaults to 200"
    # send_file with a large file: all of it, and a part of it
    curl -s -o build/big.out $b/bigfile
    if cmp -s build/big.out build/big.bin; then ok "$l: a 3 MB file arrives whole"; else nok "$l: a 3 MB file arrives whole"; fi
    curl -s -o build/big.out -r 1000000-1999999 $b/bigfile
    if tail -c +1000001 build/big.bin | head -c 1000000 | cmp -s - build/big.out; then ok "$l: a 1 MB range of it"; else nok "$l: a 1 MB range of it"; fi
    is "$(curl -s -o /dev/null -w '%{http_code}' -r 1000000-1999999 $b/bigfile)" "206" "$l: the range is answered 206"
    # HEAD: headers only, and the connection is still usable afterwards
    is "$(curl -s -I "$b/stream?n=3" "$b/stream?n=3" -o /dev/null -o /dev/null -w '%{http_code}/%{size_download} ')" "201/0 201/0 " "$l: two HEADs on a streaming action"
}

# --- Cannoli -----------------------------------------------------------------
if [ -x "$CANNOLI" ]; then
    "$CANNOLI" --library ./build/gelato_test_app.so --dev -p $CPORT >build/cannoli.log 2>&1 &
    cpid=$!
    i=0; until curl -s -o /dev/null http://127.0.0.1:$CPORT/ || [ $i -ge 50 ]; do sleep 0.1; i=$((i+1)); done
    b=http://127.0.0.1:$CPORT
    common $b cannoli

    is "$(curl -s -X POST -d x=1 $b/info)" "POST|127.0.0.1|/info|" "cannoli: request info"

    # an ordinary response has a length; a streamed one is chunked
    h=$(curl -si $b/)
    has "$h" "^Content-Length: 5" "cannoli: buffered response has a Content-Length"
    hasnt "$h" "^Transfer-Encoding" "cannoli: buffered response is not chunked"
    h=$(curl -si "$b/stream?n=2")
    has "$h" "^Transfer-Encoding: chunked" "cannoli: streamed response is chunked"
    hasnt "$h" "^Content-Length" "cannoli: streamed response has no Content-Length"

    # a large file is handed to Cannoli ($c->send_file_range): it has a
    # length, is not chunked, and the server does not hold it
    if grep -q send_file_range "$(dirname "$CANNOLI")/src/cannoli_obj.strada" 2>/dev/null || [ -n "$CANNOLI_FILE_RANGE" ]; then
        h=$(curl -s -D- -o /dev/null $b/bigfile)
        has "$h" "^Content-Length: 3000000" "cannoli: a large file has a Content-Length"
        hasnt "$h" "^Transfer-Encoding" "cannoli: a large file is not chunked"
        h=$(curl -s -D- -o /dev/null -r 1000000-1999999 $b/bigfile)
        has "$h" "^Content-Length: 1000000" "cannoli: a range has its own Content-Length"
        has "$h" "^Content-Range: bytes 1000000-1999999/3000000" "cannoli: and a Content-Range"
        h=$(curl -sI $b/bigfile)
        has "$h" "^Content-Length: 3000000" "cannoli: HEAD of a large file has its length"
    else
        echo "# this Cannoli has no send_file_range: large files are chunked (not checked)"
    fi

    # chunks arrive while the action is still running: with 300 ms between
    # 4 chunks, the first bytes must be there long before the last
    t=$(curl -s -o /dev/null -w '%{time_starttransfer} %{time_total}' "$b/stream?n=4&ms=300")
    first=${t% *}; total=${t#* }
    if awk "BEGIN { exit !($first < 0.25 && $total > 1.0) }"; then
        ok "cannoli: first chunk after ${first}s of ${total}s"
    else
        nok "cannoli: chunks are sent as they are printed" "first byte ${first}s, total ${total}s"
    fi

    # a large stream does not grow the server: 200 MB through, RSS stays small
    rss0=$(ps -o rss= -p $cpid)
    bytes=$(curl -s "$b/stream?n=200000&size=1024" | wc -c)
    rss1=$(ps -o rss= -p $cpid)
    if [ "$bytes" -gt 200000000 ]; then ok "cannoli: 200 MB streamed ($bytes bytes)"; else nok "cannoli: 200 MB streamed" "$bytes bytes"; fi
    grow=$((rss1 - rss0))
    if [ $grow -lt 20000 ]; then ok "cannoli: server grew ${grow} kB while streaming 200 MB"; else nok "cannoli: memory stays flat" "grew ${grow} kB"; fi

    # a client that goes away mid-stream ends the action; the server lives on
    curl -s --max-time 0.5 "$b/stream?n=1000000&size=1024&ms=1" >/dev/null
    sleep 0.3
    is "$(curl -s --max-time 5 $b/)" "index" "cannoli: serves again after a client left mid-stream"

    kill $cpid 2>/dev/null; wait $cpid 2>/dev/null
else
    echo "# cannoli not found at $CANNOLI: skipped"
fi

# --- HTTP::Server --------------------------------------------------------------
./build/gelato_http_app $HPORT >build/http_app.log 2>&1 &
hpid=$!
i=0; until curl -s -o /dev/null http://127.0.0.1:$HPORT/ || [ $i -ge 50 ]; do sleep 0.1; i=$((i+1)); done
b=http://127.0.0.1:$HPORT
common $b http-server
is "$(curl -s -X POST -d x=1 $b/info)" "POST|127.0.0.1|/info|" "http-server: request info"
is "$(curl -s "$b/params?na%6De=J%20Doe&city=New+York")" "city=New York;name=J Doe" "http-server: escapes"
curl -s $b/quit >/dev/null; kill $hpid 2>/dev/null; wait $hpid 2>/dev/null

echo "1..$n"
[ $failed -eq 0 ] && echo "# all integration tests passed" || echo "# FAILED $failed of $n"
exit $failed
