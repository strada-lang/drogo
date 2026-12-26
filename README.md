# Gelato

A Strada port of the dispatcher of [Drogo](https://metacpan.org/dist/Drogo)
0.27 (the Perl sources are in `Drogo-0.27.tar.gz`). A request path is
dispatched to a function of a class by the same rules as in Perl; the
function gets an object with Drogo's request/response methods.

```strada
package Example::App;
use Gelato;
use Gelato::Dispatch;

func primary(scalar $self) :Index {                          # /
    $self->r()->print("Welcome!");
}

func moo(scalar $self) :ActionMatch {                        # /moo/whatever
    my array @args = $self->r()->matches();
    $self->r()->print("Howdy: " . $args[0]);
}

func beavers(scalar $self) :ActionRegex('king/(.*)/snake/(.*)') {
    my array @args = $self->r()->matches();
    $self->r()->print("roar: " . $args[0] . ", " . $args[1]);
}
```

`examples/Example/App.strada` is the whole synopsis of `perldoc Drogo`.

`examples/tracker/` is a whole application (an issue tracker) in several
modules whose classes subclass each other. `cd examples/tracker && make
run` starts it as a sandbox on http://127.0.0.1:8090/.
`examples/tracker-objects/` is the same application built from module
objects (`strada -M`), so that a changed page recompiles alone. The two
are separate projects, each with its own copy of the sources; they share
only Gelato.

## Installing

```
./configure          # optional: --prefix, --with-strada, ... (--help)
make                 # the modules as objects, and the gelato program
sudo make install    # sudo only if the prefix needs it
```

Three things are installed, by default under the prefix Strada is in:

| | |
|---|---|
| `lib/strada/lib/Gelato*` | the modules and their objects, beside Strada's own libraries: `use Gelato;` works in any program without `-L`, and is not compiled again |
| `bin/gelato` | the command below |
| `share/gelato` | `gelato.mk` and the project templates |

`make install` only copies; it refuses when `make` has not been run or was
run with another Strada. Strada does not use an object that is older than
the compiler, so after installing Strada again, run `make && make install`
here again. Until then everything still works, only slower: `gelato
doctor` says so. `DESTDIR` and `make uninstall` do what they usually do.

## The `gelato` command

```
gelato new shop             # a project: pages, layout, form tokens, a test
gelato new club --accounts  # with registering, signing in and a members' area
cd shop
gelato sandbox              # http://127.0.0.1:8090/, rebuilt when a file changes
```

| Command | |
|---|---|
| `new NAME [--minimal \| --accounts] [--class Class]` | makes a project. The class is the name (`my-shop` is `MyShop`) |
| `add PATH` | a class for `/PATH/`, and the `use` line that loads it. `add cart/items` makes `cart` too when it is missing: `/cart/items/` is only found through a class `cart` |
| `sandbox [DIR]` | builds, serves under Cannoli (or with the program's own server when there is none), and builds and starts again when a source changes. A change that does not compile leaves the old one running. `--port`, `--host`, `--server cannoli\|http`, `--debug`, `--no-watch` |
| `build`, `test`, `clean` | the project's `make`, `make test` (`t/*.strada`), `make clean` |
| `routes` | every path and what answers it |
| `request [-i] [METHOD] PATH [name=value ...]` | runs one request in memory and prints the answer |
| `doctor` | which Strada, Cannoli and objects are used, and whether they fit together |

The sandbox listens on every address, so that it can be opened from another
machine; `--host 127.0.0.1` keeps it on this one. `--debug` sets
`GELATO_DEBUG=1`, which the templates turn into `debug => 1`: errors are
then explained in the browser, to anyone who can reach the port.

`sandbox` runs the project's own `make run`, so an application that needs
more (sample data, environment) says so in its Makefile: `gelato sandbox
examples/tracker-objects` works.

## Building an application

An application's Makefile sets a few variables and includes `gelato.mk`
(`gelato new` writes one):

```make
APP    = shop
GELATO ?= $(shell gelato home)     # or the path of this checkout
include $(GELATO)/gelato.mk
```

With modules in `lib/` and the entry files `app_cannoli.strada` and
`app_http.strada` (either or both), that gives `make` (`build/shop.so` for
Cannoli, `build/shop_http` with its own server), `make run` and
`make clean`. Every module is compiled on its own (`strada -M`), so a
change to one page recompiles that page and links again: about half a
second. Gelato's own modules are compiled once and shared by every
application: the installed objects, or `build/lib` when `GELATO` is this
checkout (`make lib`, which `gelato.mk` runs).
The variables are listed at the top of `gelato.mk`;
`examples/tracker-objects/Makefile` is a complete one.

## What differs from Perl

| Perl | Strada |
|---|---|
| `use Drogo::Dispatch( auto_redirect => 1 );` | `use Gelato::Dispatch (auto_redirect => 1);` |
| `sub foo :Action { ... }` | `func foo(scalar $self) :Action { ... }` (the attribute goes after the parameter list) |
| an attribute Drogo does not know is ignored | it stops the program when it starts, naming the function |
| `use base 'Foo';` | `extends Foo;` |
| `$self->r->print(...)` | `$self->r()->print(...)` (`$self->r->print(...)` also works) |
| `-name => 'a'` (cookies) | `"-name" => "a"` or `"name" => "a"` |
| `HTTP_NOT_FOUND` | `Gelato::Guts::HTTP_NOT_FOUND()` |
| `$SIG{__WARN__}` to catch Drogo's warnings | `Gelato::Guts::set_warn_handler(func (str $m) { ... })` |

The attributes are Drogo's (`Index`, `Action`, `ActionMatch`,
`ActionRegex('...')`, `Path('...')`) and are stored as Drogo stores them
(`index`, `action`, `action_match`, `action_regex-PATTERN`, `path-TEXT`).
An `ActionRegex` that does not compile dies when the program starts.
`use Gelato::Dispatch;` makes the class it is written in a dispatch class,
which is also what gives the class Gelato's attributes. Needs a Strada with
function attributes and `use` calling `import` with the using package
(2026-12-24 or later).

Write `use Gelato::Dispatch` above any `use` of the class's own subclasses
(`use Foo::bar;` in `Foo`): a subclass gets its attributes checked when
its module is read, and by then its parent must be a dispatch class.

For a class that is put together at run time the same can be done by
hand: `Gelato::dispatch(CLASS, PARAMS)`, `Gelato::attr(CLASS, "name",
"Action")`, `Gelato::attrs(CLASS, "a" => "Action", "b" => "ActionMatch")`.
No trailing comma is allowed before the `)` of a call.

Dispatch rules, in order, as in `Gelato::Dispatcher::dig_for_dispatch`:

1. `mapping` replaces the class when the path starts with a mapped prefix.
2. `/a/b/c` looks for a flagged function `c` in `Class::a::b`; an empty
   last component is that class's `Index` function.
3. Otherwise, if `Class::a::b::c` is a dispatch class, its `Index`.
4. Otherwise walk back from the deepest class to the root, offering the
   trailing components to `ActionMatch` (the rest become `matches`),
   `ActionRegex` (captures become `matches`) and `Path` (whole match).
5. Otherwise the base class's `bad_dispatch`.

Then the request runs: `init`, `before_action`, the action, the response
is sent, `cleanup`. An exception goes to `error`
(`$self->r()->get_error()` has it); `$self->r()->detach()` ends the action
normally. Flags belong to the package they are registered for; methods
(`error`, `bad_dispatch`, `init`, `before_action`) are inherited.

### `before_action`: one guard for a whole class

Not in Perl's Drogo. A dispatch class may define `before_action`; Gelato
calls it after `init` and before every action of that class and of the
classes below it (it is found by inheritance, so a subclass may override
it and call `SUPER::before_action($self)`). When it returns, the action
runs. When it calls `detach()`, what it printed is the response and the
action does not run; `cleanup` still does. An exception in it goes to
`error`.

```strada
package Shop::admin;
use Shop;
extends Shop;

func before_action(scalar $self) {
    return if $self->user() eq "admin";

    $self->r()->status(403);
    $self->r()->print("Admins only");
    $self->r()->detach();
}

func home(scalar $self) :Index { ... }      # no guard line needed
func reset(scalar $self) :Action { ... }
```

`$self->r()->action_name()` and `$self->r()->action_class()` say which
function the request is going to. The hook is not run for `error` and
`bad_dispatch`, which are not actions.

### When a path has no page

`$self->r()->dispatch_error()` says what the dispatcher looked for, for
use in `bad_dispatch` while developing:

```
nothing dispatches /vault/silver: Guarded::vault has no function silver, and
there is no dispatch class Guarded::vault::silver; no :ActionMatch, :ActionRegex
or :Path function matched 'silver' to Guarded::vault, 'vault/silver' to Guarded
```

It names the three usual mistakes: a function that exists but has no
dispatch attribute, a class no module of the program defines (a missing
`use` line), and a class that is not below one with `use Gelato::Dispatch;`.
A class without `bad_dispatch` gets Gelato's own: a plain `404 Not Found`.
(Perl's Drogo answers 500 there.)

### Sessions

```strada
use Gelato::Dispatch (session => 1);

my scalar $s = $self->r()->session();
$s->set("cart", ["pen", "ink"]);       # the browser gets its cookie now
my scalar $cart = $s->get("cart");     # on a later request
$s->remove("cart");
$s->regenerate();   $s->owner("ada");  # at sign-in: new id, and whose it is
$s->destroy();                         # sign out
```

The browser holds only an id (cookie `gelato_session`: 48 random hex
digits, HttpOnly, SameSite=Lax); the data is on the server. A browser
gets an id the first time something is set, so a visitor who only reads
has no session. What was set is saved once, when the response is sent,
also when the action threw. A session lives `ttl` seconds (a week) after
its last save and is renewed when it is used past half of that. Values
are what JSON holds: strings, numbers, arrays, hashes.

`session => { store => ..., ttl => SECONDS, cookie => "name", secure => 1 }`
sets it up. `store` is a store object, or a function that returns one
(called once in each process):

| Store | Where the data is |
|---|---|
| `Gelato::Session::File->new(dir => "var/sessions")` | one file a session. The default (`$TMPDIR/gelato-sessions-UID`, which must belong to this user and is closed to everyone else; one made by someone else is refused); works under every server. `private => 1` asks the same of your own directory |
| `Gelato::Session::DBI->new(connect => FUNCTION)` | a table of a database, through Strada's DBI |
| `Gelato::Session::Custom->new(load => ..., save => ..., remove => ...)` | whatever your three functions talk to (Redis, memcached, another library) |
| `Gelato::Session::Memory->new()` | a hash of the process: tests, and a one-process server |

**With a database.** `connect` is a function that returns a DBI handle;
it is called once in each server process, the first time a session is
read or written there (a handle opened before the server forks its
workers cannot be shared). It can return the handle the application uses
for its own tables, and the sessions are then in the same database:

```strada
use Gelato::Session::DBI;

func session_store() scalar {
    return Gelato::Session::DBI->new(connect => func () { return My::Db::handle(); });
}

use Gelato::Dispatch (session => { store => \&session_store });
```

The table (`gelato_sessions`, or `table => "name"`; made when missing
unless `create => 0`) is `id` (the cookie's value, the key), `data` (the
session's data as JSON text), `expires` (epoch seconds) and `owner`. The
owner is what `$s->owner("ada")` was given: a plain column, so that your
own SQL can use it (`JOIN users u ON u.name = s.owner`), and so that
`$s->store()->count_owned("ada")` and `remove_owned("ada")` (end all of
a person's sessions, say when the password changes) are one statement.
The SQL is `SELECT`, `UPDATE`, `INSERT`, `DELETE` and `CREATE TABLE IF
NOT EXISTS` with `VARCHAR`, `TEXT` and `BIGINT` columns and `?`
placeholders, nothing that belongs to one database; it is tested on
SQLite. Gelato itself does not load this module, so an application without
a database needs no database library.

**Any other backend** is `Gelato::Session::Custom` with three functions,
or a class of your own with the methods `load`, `save`, `remove`,
`sweep`, `remove_owned`, `count_owned` (`lib/Gelato/Session.strada` lists
what each gets and returns).

### Form tokens

```strada
use Gelato::Dispatch (csrf => 1);

$self->r()->print("<form method=\"post\" action=\"/save\">" . $self->r()->csrf_field() . ...);
```

Another site can make a visitor's browser send a form here, cookies
included. With `csrf => 1` a POST, PUT, PATCH or DELETE is answered 403,
before `before_action` and the action, unless it carries this browser's
token: the form field `_csrf` that `csrf_field()` writes, or the header
`X-CSRF-Token` with `csrf_token()`. The token is a cookie only this site
can read (`gelato_csrf`), so it needs no session. `csrf_exempt =>
["api/hooks"]` lists path prefixes that are not checked (paths inside the
application: without its `app_path`); a class's own
`csrf_failed` method replaces the 403 page.

### Helpers

On `$self->r()`: `escape_html($text)`, `field("name")` (one trimmed
value, `""` when it was not sent), `is_post()`, `is_get()`,
`redirect($url [, $status])` (303, and the action ends there).

### Routes and development mode

`Gelato::routes_text("Shop")` is every path of the application and what
answers it, one a line (`Gelato::routes` gives the list):

```
/                      Shop::home          Index
/cart/add              Shop::cart::add     Action
/orders/ ~ ^(\d+)$     Shop::orders::show  ActionRegex
/assets/...            public              files
```

`use Gelato::Dispatch (debug => 1)` is for development: an exception is
answered with a page that shows it, where it was thrown and the request
(in place of the `error` handler), and a path with no page with what the
dispatcher looked for and the routes (in place of `bad_dispatch`). Both
name internals: not for a server strangers can reach.
`$self->r()->error_trace()` is the call stack at the throw, in any mode.

### Added

Not in Perl's Drogo; each is described in its own section below or above.

- `before_action`: a hook before every action of a class and the classes
  below it, with `action_name()` and `action_class()`.
- `dispatch_error()`: why a path has no page; a plain 404 when the class
  has no `bad_dispatch`.
- `session => ...`: sessions, kept in files, a database or your own
  backend.
- `csrf => 1`: form tokens.
- `escape_html`, `field`, `is_post`, `is_get`, `redirect`.
- `Gelato::routes_text`, `debug => 1`, `error_trace()`.
- `static => { prefix => directory }` and `send_file(PATH)`: files of the
  project's directories, with `ETag`, byte ranges and `static_max_age`.
- `start_stream([TYPE])`: a response sent as it is produced.
- `set_warn_handler`: Gelato's warnings handed to a function.
- `header_set`, `header_add`, `location` and `redirect` refuse a name or
  value with a line break or a NUL byte in it (the action dies, so text
  from a request cannot add headers to the response).
- `gelato.mk`: the build of an application from module objects.
- the `gelato` command, `make install`, and `Gelato::Console`.

### Not ported

- `Drogo::MultiPart` (multipart/form-data uploads). `request_part` /
  `request_parts` are there, and a server module with a `request_parts`
  method can supply the parts.
- `Drogo::Server::Nginx`, `Drogo::Server::PSGI`, `bin/drogo`,
  `Drogo::LoadModules`.
- `auto_import` is accepted and ignored: a compiled program already holds
  every module (`use` them).
- `error_stack` is always empty: a Strada exception is caught after the
  stack has unwound. The exception itself is logged and in `get_error`.
- `dispatch(..., bless => 0)`: the action always runs on an object of the
  dispatched class.
- Only the exception that aborts the action is logged; Perl's die handler
  also logs the ones an action catches itself.

## Files

Not in Perl's Drogo, which leaves files to the web server. A dispatch
class can serve directories of the project:

```strada
use Gelato::Dispatch (static => { "assets" => "public", "favicon.ico" => "public/favicon.ico" });
```

`/assets/css/site.css` is then `public/css/site.css`. A key is a path
prefix, a value a directory or one file. A relative directory is relative
to the `root` parameter of the same line when there is one, else to the
directory the server was started in. A request for a directory gets its
`index.html`.

- The content type comes from the file name (`Gelato::Static::set_type`
  adds one).
- The response carries `Last-Modified` and an `ETag`; a request whose
  `If-None-Match` names the tag (or, without it, whose
  `If-Modified-Since` equals the date) is answered 304.
  `static_max_age => SECONDS` on the same line adds `Cache-Control:
  public, max-age=SECONDS`, so a browser does not ask at all for that
  long.
- `Range: bytes=A-B` (one range) is answered 206 with that part, 416 when
  it lies outside the file: downloads resume and players seek.
- Refused, as a 404 through `bad_dispatch`: a path component that is
  `..`, `.` or starts with a dot (`.git`, `.env`), one with a backslash,
  anything that lies outside the directory once symbolic links are
  followed, anything that is not a regular file.
- A path under a static prefix is never looked for among the actions.
- A file is sent without `init`, `before_action`, the form token check
  and `cleanup`: it is not an action. `static_hooks => 1` on the same
  line runs them (those of the root class) for files too, so a guard
  there covers the files; or send a guarded file from an action with
  `send_file`.
- A file up to 256 KB is an ordinary response with a `Content-Length`. A
  larger one is never whole in memory. Cannoli (2026-12-25 or later,
  with `$c->send_file_range`) is handed the file: it sends it from disk,
  with a `Content-Length`. Under an older Cannoli and under other
  servers it is streamed in 64 KB pieces, without a `Content-Length`
  (see Streaming for what each server does with that). A HEAD request
  gets the headers with the file's length, and the file is not read.

To send a file from an action: `$self->r()->send_file(PATH [, TYPE])`,
which returns 0 when PATH is not a readable regular file. It uses PATH as
given; for a path that comes from a request, find the file with
`Gelato::Static::resolve(DIRECTORY, REQUESTED)`, which applies the rules
above.

## Streaming

An ordinary action prints into Gelato's buffer and the response goes out
when the action returns, as in Perl. To send a response as it is produced:

```strada
func export(scalar $self) {
    $self->r()->header_set("Cache-Control", "no-store");
    $self->r()->start_stream("text/csv");       # status + headers go to the server
    while (defined(my $row = next_row())) {
        $self->r()->print($row, "\n");          # written to the client now
    }
}
```

`start_stream([TYPE])` is an addition to Drogo. It sends the status and the
headers and cookies set so far, and from then on `print` passes each piece
to the server object and keeps nothing. Drogo's own idiom works as well:
`$self->dispatcher()->dispatching(0)`, then `$self->server()->header_out`,
`send_http_header` and `print`. Either way, as in Perl, `cleanup` is not
called for an action that took over the response.

What the server object does with `print` decides whether it is really
streamed:

- **`Gelato::Server::Cannoli`**: a chunked response, one chunk per `print`,
  written to the socket in that call. `t/integration.sh` sends 200 MB
  through it and checks that the server's memory does not grow. When the
  client has gone, `print` throws `gelato-client-gone`, which ends the
  action without calling the error handler (one "client gone" warning).
  A HEAD request gets the headers and no body. Over HTTP/2 Cannoli itself
  collects a chunked stream and sends it as one response.
- **`Gelato::Server::HTTPServer`**: `HTTP::Server` sends every response
  whole after the handler returns, so the pieces are collected in its
  response object. Fine for tests and tools, not for large responses.
- **`Gelato::Server::Test`**: collects into `$r->{"output"}`.

A buffered response is handed to a server module in one `send_buffered(TYPE,
BODY)` call when it has that method (Cannoli and HTTP::Server then send it
with a `Content-Length`), else as `send_http_header(TYPE)` and one `print`.

## Servers

```strada
# Cannoli handler library:  strada --shared -L lib app.strada -o app.so
#                           cannoli --library ./app.so
use Gelato;
use Gelato::Server::Cannoli;
use Example::App;

func cannoli_dispatch(scalar $c) str {
    return Gelato::Server::Cannoli::dispatch($c, "Example::App");
}
```

```strada
# Strada's HTTP::Server
use HTTP::Server;
use Gelato;
use Gelato::Server::HTTPServer;
use Example::App;

func main() int {
    my scalar $srv = HTTP::Server->new("Port" => 8080);
    Gelato::Server::HTTPServer::mount($srv, "Example::App");   # all unrouted paths
    $srv->run();
    return 0;
}
```

```strada
# In memory, for tests: returns the Gelato::Server::Test object
my scalar $r = Example::App->handler("uri" => "/foo", "args" => "stuff=1");
say($r->{"status"} . " " . $r->{"output"});
```

In an action, `$self->server()` is the server object;
`$self->server()->cannoli()` is Cannoli's `$c`, and
`$self->server()->http_request()` / `http_response()` are HTTP::Server's.

The request state is process-global, as in Drogo: one request at a time
per process. That fits Cannoli's preforked workers and HTTP::Server. Under
Cannoli `--loop-workers` an action that blocks mid-request (a slow stream)
could interleave with another request in the same worker; use the default
worker mode.

## Layout

```
lib/Gelato.strada                      loads the rest; Gelato::dispatch / attr / attrs for run-time classes
lib/Gelato/Dispatcher.strada           dig_for_dispatch, handler, r / request / response
lib/Gelato/Dispatcher/Attributes.strada  the dispatch flags, MODIFY_CODE_ATTRIBUTES
lib/Gelato/Dispatch.strada             import / setup (use Gelato::Dispatch), local_dispatch
lib/Gelato/Guts.strada                 request lifecycle and the r() methods
lib/Gelato/{Request,Response,RequestResponse,Cookie}.strada
lib/Gelato/Static.strada               files of the project's directories (static => ...), content types
lib/Gelato/Session.strada              sessions; Session/{File,DBI,Custom,Memory}.strada are the stores
lib/Gelato/Routes.strada               the list of routes
lib/Gelato/Debug.strada                the pages of development mode
lib/Gelato/Console.strada              routes and in-memory requests from the command line
lib/Gelato/Server.strada               base class for server modules
lib/Gelato/Server/{Test,Cannoli,HTTPServer}.strada
t/*.strada, t/lib/                    Drogo's own tests and test apps, ported
t/integration.sh                      the test app under Cannoli (.so) and HTTP::Server
t/tool.sh                             the gelato program, from a scratch install
bin/gelato.strada                     the gelato command
templates/                            what `gelato new` copies: basic, minimal, accounts (laid over basic)
configure                             writes config.mk for the Makefile
gelato.mk                              include for an application's Makefile (module objects, run, clean)
mk/modules.mk                         the object build of one tree of modules, used by gelato.mk and `make lib`
examples/                             the synopsis app, for both servers
examples/tracker/                     a whole application: ten modules, accounts in SQLite, its own Makefile, `make run`
examples/tracker-objects/             the same application, its own copy, built from module objects (strada -M)
```

## Tests

```
make test          # 477 unit tests: dispatch, attributes, mapping, hooks, before_action, static, extras, sessions, fixes, params, cookies, stream, client_gone
make test-tool     # 54 checks of the gelato program, installed into build/tool
make integration   # 68 checks with curl against Cannoli (.so) and HTTP::Server
make example       # build/example_app.so, build/example_http
```

`t/sessions` tests the database store on SQLite, so `make test` needs a
Strada built with SQLite support. `make integration` needs `curl` and Cannoli (`CANNOLI=/path/to/cannoli`,
default `~/p/cannoli/cannoli`); without Cannoli that half is skipped.
`t/dispatch`, `mapping`, `hooks`, `params`, `cookies`, `attributes` and
`client_gone` are ports of the Perl distribution's tests of the same names
(the Perl suite passes here too, and was used to check the expected
results); `multipart.t` and `psgi.t` test parts that are not ported.
Cookie text was compared with CGI::Cookie's.
