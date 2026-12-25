#!/bin/sh
# Serve the built tracker on a spare port with throwaway data and test it
# with curl: once on HTTP::Server, once under Cannoli when it is there.
#   CANNOLI=/path/to/cannoli CHECK_PORT=18091 ./check.sh
cd "$(dirname "$0")" || exit 1
CANNOLI=${CANNOLI:-$HOME/p/cannoli/cannoli}
PORT=${CHECK_PORT:-18091}
BUILD=$PWD/build
B=http://127.0.0.1:$PORT

n=0; failed=0
ok()  { n=$((n+1)); echo "ok $n - $1"; }
nok() { n=$((n+1)); failed=$((failed+1)); echo "not ok $n - $1"; [ -n "$2" ] && echo "#   $2"; }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else nok "$3" "got '$1', expected '$2'"; fi; }
has() { if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else nok "$3" "no '$2' in: $(printf '%s' "$1" | head -c 300)"; fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

wait_up() {
    i=0
    while [ $i -lt 50 ]; do
        curl -s -o /dev/null "$B/status/health" && return 0
        i=$((i+1)); sleep 0.1
    done
    return 1
}

run_checks() {   # $1 = label
    l=$1
    jar=$BUILD/check.cookies; rm -f $jar

    is "$(curl -s $B/status/health)" "ok 4 issues" "$l: Path action"

    # this browser's form token: the cookie, and the same value sent back
    # with every POST
    T=$(curl -s -c - $B/login | awk '$6 == "gelato_csrf" { print $7 }')
    X="-b gelato_csrf=$T -H X-CSRF-Token:$T"
    is "${#T}" "32" "$l: a page with a form sets the token cookie"
    has "$(curl -s -b "gelato_csrf=$T" $B/login)" "name=\"_csrf\" value=\"$T\"" "$l: and the form carries it"
    is "$(code -d 'user=ada&password=sandbox' $B/login)" "403" "$l: POST without the token: refused"
    is "$(code -b "gelato_csrf=$T" -d "user=ada&password=sandbox&_csrf=00000000000000000000000000000000" $B/login)" "403" "$l: POST with another token: refused"
    is "$(code -b "gelato_csrf=$T" -d "user=ada&password=sandbox&_csrf=$T" $B/login)" "303" "$l: token as a form field: accepted"
    has "$(curl -s $B/)" "<b>3</b> open, <b>1</b> closed" "$l: dashboard (Tracker)"
    is "$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' $B/issues)" "302 $B/issues/" "$l: auto_redirect"
    has "$(curl -s $B/issues/)" "CSV export should quote commas" "$l: list (Tracker::issues)"
    h=$(curl -s "$B/issues/?state=closed")
    has "$h" "Add a JSON API" "$l: closed issues listed"
    is "$(printf '%s' "$h" | grep -c 'Dark mode')" "0" "$l: open issues left out"
    has "$(curl -s $B/issues/1)" "Happens for me too" "$l: ActionRegex with a capture"
    is "$(code $B/issues/99)" "404" "$l: unknown issue"
    is "$(code $B/no/such/page)" "404" "$l: bad_dispatch"

    is "$(curl -s $B/issues/export/ | head -1 | tr -d '\r')" "id,title,state,author,opened,comments" "$l: CSV stream (Tracker::issues::export)"
    has "$(curl -s $B/issues/export/)" '^2,CSV export should quote commas,open,grace' "$l: inherited matching() feeds the export"
    has "$(curl -s "$B/issues/export/json?state=closed")" '"title":"Add a JSON API"' "$l: export as JSON"

    is "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' $B/api/)" "200 application/json" "$l: API index, content type from the overridden init"
    has "$(curl -s $B/api/issues/)" '"count":4' "$l: API list (Tracker::api::issues)"
    has "$(curl -s $B/api/issues/2)" '"author":"grace"' "$l: API one issue"
    is "$(curl -s -w ' %{http_code}' $B/api/issues/77)" '{"error":"no issue 77"}
 404' "$l: API unknown issue"
    has "$(curl -s -w ' %{http_code}' $B/api/nothing/here | tr '\n' ' ')" 'no such endpoint.* 404' "$l: API catch-all, found on the walk back"
    has "$(curl -s -w ' %{http_code}' $B/api/issues/boom | tr '\n' ' ')" 'on purpose.* 500' "$l: API error handler (overridden)"
    is "$(code $X -d 'title=x' $B/api/issues/)" "401" "$l: API create needs a user"

    # files of public/, served by Gelato (static => { "static" => "public" })
    is "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' $B/static/tracker.css)" "200 text/css; charset=utf-8" "$l: static file, type from the extension"
    is "$(curl -s $B/static/tracker.css | cmp -s - public/tracker.css && echo same)" "same" "$l: static file, byte for byte"
    lm=$(curl -s -D - -o /dev/null $B/static/tracker.css | tr -d '\r' | sed -n 's/^[Ll]ast-[Mm]odified: //p')
    is "$(code -H "If-Modified-Since: $lm" $B/static/tracker.css)" "304" "$l: static file not modified"
    hd=$(curl -s -D - -o /dev/null $B/static/tracker.css | tr -d '\r')
    has "$hd" "^[Cc]ache-[Cc]ontrol: public, max-age=300" "$l: static_max_age"
    et=$(printf '%s\n' "$hd" | sed -n 's/^[Ee][Tt]ag: //p')
    is "$(code -H "If-None-Match: $et" $B/static/tracker.css)" "304" "$l: static file, ETag matches"
    is "$(curl -s -o /dev/null -w '%{http_code} %{size_download}' -H 'Range: bytes=0-99' $B/static/tracker.css)" "206 100" "$l: a byte range of a file"
    is "$(curl -s -H 'Range: bytes=10-29' $B/static/tracker.css)" "$(tail -c +11 public/tracker.css | head -c 20)" "$l: the right bytes"
    is "$(code --path-as-is $B/static/../lib/Tracker.strada)" "404" "$l: static: no way out with .."
    is "$(code $B/static/%2e%2e/lib/Tracker.strada)" "404" "$l: static: nor with an encoded one"
    is "$(code $B/static/nothing.css)" "404" "$l: static: missing file"
    has "$(curl -s $B/)" 'href="/static/tracker.css"' "$l: pages link the style sheet"

    # accounts and sessions (SQLite)
    is "$(code $B/admin/)" "403" "$l: admin refused when signed out (mapping -> Tracker::Admin)"
    is "$(code -c $jar $X -d 'user=ada&password=wrong' $B/login)" "401" "$l: wrong password"
    is "$(grep -c gelato_session $jar)" "0" "$l: and no cookie"
    is "$(code -c $jar $X -d 'user=nobody&password=sandbox' $B/login)" "401" "$l: unknown name"
    is "$(curl -s -c $jar -o /dev/null -w '%{http_code} %{redirect_url}' $X -d 'user=ada&password=sandbox&next=/issues/' $B/login)" "303 $B/issues/" "$l: sign in, back to where it was asked"
    has "$(grep gelato_session $jar)" "#HttpOnly_" "$l: the session cookie is HttpOnly"
    has "$(curl -s -b $jar $B/)" "signed in as <b>ada</b>" "$l: session found in init"
    is "$(code $B/issues/)" "200" "$l: a visitor who is not signed in"
    is "$(curl -s -D - -o /dev/null $B/issues/ | grep -ci 'set-cookie: gelato_session')" "0" "$l: gets no session"
    is "$(code -b $jar $B/admin/)" "403" "$l: admin refused for ada"
    is "$(code -b $jar $B/admin/users/)" "403" "$l: accounts page too (inherited before_action)"
    is "$(code -b 'gelato_session=000000000000000000000000000000000000000000000000' $B/admin/)" "403" "$l: a made-up token is nobody"
    is "$(curl -s -o /dev/null -w '%{redirect_url}' $X -d 'user=ada&password=sandbox&next=//evil.example/' $B/login)" "$B/" "$l: next leaves the site: ignored"

    is "$(curl -s -b $jar -o /dev/null -w '%{http_code} %{redirect_url}' $X -d 'title=From+the+check&body=a%2Cb' $B/issues/create)" "303 $B/issues/5" "$l: create an issue"
    has "$(curl -s $B/issues/5)" "From the check" "$l: the new issue is stored"
    is "$(code -b $jar $X -d 'text=first' $B/issues/5/comment)" "303" "$l: comment"
    has "$(curl -s $B/issues/5)" "first" "$l: comment shown"
    is "$(code -b $jar $X -d '' $B/issues/5/close)" "303" "$l: close"
    has "$(curl -s $B/api/issues/5)" '"state":"closed"' "$l: state changed"
    has "$(curl -s -b $jar $X -d 'title=api+made' $B/api/issues/)" '"id":6' "$l: API create when signed in"

    # an account of one's own
    j2=$BUILD/check.cookies2; rm -f $j2
    is "$(code -c $j2 $X -d 'user=Zoe&password=short' $B/register)" "400" "$l: register: password too short"
    is "$(code -c $j2 $X -d 'user=ada&password=longenough' $B/register)" "400" "$l: register: name taken"
    is "$(code -c $j2 $X -d 'user=zoe&password=first-pass' $B/register)" "303" "$l: register"
    has "$(curl -s -b $j2 $B/account)" "Signed in as <b>zoe</b> (user), 1 session" "$l: registered and signed in"
    is "$(code $B/account)" "303" "$l: account page needs a session"
    is "$(code -b $j2 $X -d 'current=nope&new=second-pass' $B/account)" "400" "$l: password change needs the current one"
    old=$(grep gelato_session $j2 | awk '{print $7}')
    is "$(code -b $j2 -c $j2 $X -d 'current=first-pass&new=second-pass' $B/account)" "200" "$l: password changed"
    is "$(code -b "gelato_session=$old" $B/account)" "303" "$l: the old session is signed out"
    has "$(curl -s -b $j2 $B/account)" "<b>zoe</b>" "$l: the new one works"
    is "$(code $X -d 'user=zoe&password=first-pass' $B/login)" "401" "$l: old password refused"
    is "$(code $X -d 'user=zoe&password=second-pass' $B/login)" "303" "$l: new password accepted"
    tok=$(grep gelato_session $j2 | awk '{print $7}')
    is "$(code -b $j2 $B/logout)" "303" "$l: sign out"
    is "$(code -b "gelato_session=$tok" $B/account)" "303" "$l: the token is dead after signing out"

    # user management
    is "$(code -c $jar $X -d 'user=admin&password=sandbox' $B/login)" "303" "$l: sign in as admin"
    u=$(curl -s -b $jar $B/admin/users/)
    has "$u" "<td>zoe</td><td>user</td>" "$l: accounts listed (Tracker::Admin::users)"
    has "$u" "admin (you)" "$l: with the admin marked"
    has "$(curl -s -b $jar $X -d 'user=bob&password=bobs-pass&admin=1' $B/admin/users/create)" "Account bob created" "$l: admin creates an account"
    is "$(code $X -d 'user=bob&password=bobs-pass' $B/login)" "303" "$l: which can sign in"
    has "$(curl -s -b $jar $X -d 'role=user' $B/admin/users/bob/role)" "bob is now a user" "$l: role changed"
    has "$(curl -s -b $jar $X -d 'role=admin' $B/admin/users/zoe/role)" "zoe is now an admin" "$l: zoe made admin"
    is "$(code -c $j2 $X -d 'user=zoe&password=second-pass' $B/login)" "303" "$l: zoe signs in"
    is "$(code -b $j2 $B/admin/)" "200" "$l: and may use the admin pages"
    has "$(curl -s -b $jar $X -d 'password=reset-pass' $B/admin/users/zoe/password)" "sessions were signed out" "$l: admin sets a password"
    is "$(code -b $j2 $B/admin/)" "403" "$l: zoe's session ended with it"
    has "$(curl -s -b $jar -w ' %{http_code}' $X -d '' $B/admin/users/admin/delete | tr '\n' ' ')" "Delete your own account.* 400" "$l: no deleting yourself"
    has "$(curl -s -b $jar $X -d '' $B/admin/users/zoe/delete)" "Account zoe deleted" "$l: account deleted"
    has "$(curl -s -b $jar -w ' %{http_code}' $X -d 'role=user' $B/admin/users/admin/role | tr '\n' ' ')" "The last admin stays an admin.* 400" "$l: the last admin stays"
    is "$(code $X -d 'user=zoe&password=reset-pass' $B/login)" "401" "$l: a deleted account cannot sign in"
    has "$(curl -s -b $jar -w ' %{http_code}' $X -d '' $B/admin/users/ghost/delete | tr '\n' ' ')" "No account ghost.* 400" "$l: unknown account"

    has "$(curl -s -b $jar $B/admin/)" "6 issues, 3 comments" "$l: admin page"
    has "$(curl -s -b $jar -w ' %{http_code}' $B/admin/boom | tr '\n' ' ')" 'on purpose.* 500' "$l: error handler (Tracker's)"
    is "$(code -b $jar $X -d '' $B/admin/reset)" "303" "$l: reset"
    has "$(curl -s $B/api/issues/)" '"count":4' "$l: sample data is back"
}

serve() {   # $1 = label, rest = command
    l=$1; shift
    rm -f $BUILD/check.json $BUILD/check.json.lock $BUILD/check.users.db
    TRACKER_DATA=$BUILD/check.json "$@" >$BUILD/check.$l.log 2>&1 &
    pid=$!
    if wait_up; then
        run_checks "$l"
    else
        nok "$l: server did not start" "$(tail -3 $BUILD/check.$l.log)"
    fi
    kill $pid 2>/dev/null
    wait $pid 2>/dev/null
}

serve http-server $BUILD/tracker_http $PORT

if [ -x "$CANNOLI" ]; then
    serve cannoli "$CANNOLI" --library $BUILD/tracker.so --dev -h 127.0.0.1 -p $PORT
else
    echo "# no Cannoli at $CANNOLI: that half is skipped"
fi

echo "1..$n"
[ $failed -eq 0 ] && echo "# all checks passed" || echo "# $failed FAILED"
exit $failed
