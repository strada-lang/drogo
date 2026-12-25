# Drogo for Strada

A Strada port of the dispatcher of [Drogo](https://metacpan.org/dist/Drogo)
0.27 (the Perl sources are in `Drogo-0.27.tar.gz`). A request path is
dispatched to a function of a class by the same rules as in Perl; the
function gets an object with Drogo's request/response methods.

```strada
package Example::App;
use Drogo;
use Drogo::Dispatch;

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
only Drogo.

## Building an application

An application's Makefile sets a few variables and includes `drogo.mk`:

```make
DROGO = /path/to/this/checkout
APP   = shop
include $(DROGO)/drogo.mk
```

With modules in `lib/` and the entry files `app_cannoli.strada` and
`app_http.strada` (either or both), that gives `make` (`build/shop.so` for
Cannoli, `build/shop_http` with its own server), `make run` and
`make clean`. Every module is compiled on its own (`strada -M`), so a
change to one page recompiles that page and links again: about half a
second. Drogo's own modules are compiled once into `build/lib` here
(`make lib`, which `drogo.mk` runs) and shared by every application.
The variables are listed at the top of `drogo.mk`;
`examples/tracker-objects/Makefile` is a complete one.

## What differs from Perl

| Perl | Strada |
|---|---|
| `use Drogo::Dispatch( auto_redirect => 1 );` | `use Drogo::Dispatch (auto_redirect => 1);` |
| `sub foo :Action { ... }` | `func foo(scalar $self) :Action { ... }` (the attribute goes after the parameter list) |
| an attribute Drogo does not know is ignored | it stops the program when it starts, naming the function |
| `use base 'Foo';` | `extends Foo;` |
| `$self->r->print(...)` | `$self->r()->print(...)` (`$self->r->print(...)` also works) |
| `-name => 'a'` (cookies) | `"-name" => "a"` or `"name" => "a"` |
| `HTTP_NOT_FOUND` | `Drogo::Guts::HTTP_NOT_FOUND()` |
| `$SIG{__WARN__}` to catch Drogo's warnings | `Drogo::Guts::set_warn_handler(func (str $m) { ... })` |

The attributes are Drogo's (`Index`, `Action`, `ActionMatch`,
`ActionRegex('...')`, `Path('...')`) and are stored as Drogo stores them
(`index`, `action`, `action_match`, `action_regex-PATTERN`, `path-TEXT`).
An `ActionRegex` that does not compile dies when the program starts.
`use Drogo::Dispatch;` makes the class it is written in a dispatch class,
which is also what gives the class Drogo's attributes. Needs a Strada with
function attributes and `use` calling `import` with the using package
(2026-12-24 or later).

Write `use Drogo::Dispatch` above any `use` of the class's own subclasses
(`use Foo::bar;` in `Foo`): a subclass gets its attributes checked when
its module is read, and by then its parent must be a dispatch class.

For a class that is put together at run time the same can be done by
hand: `Drogo::dispatch(CLASS, PARAMS)`, `Drogo::attr(CLASS, "name",
"Action")`, `Drogo::attrs(CLASS, "a" => "Action", "b" => "ActionMatch")`.
No trailing comma is allowed before the `)` of a call.

Dispatch rules, in order, as in `Drogo::Dispatcher::dig_for_dispatch`:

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

Not in Perl's Drogo. A dispatch class may define `before_action`; Drogo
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
`use` line), and a class that is not below one with `use Drogo::Dispatch;`.
A class without `bad_dispatch` answers 500, and the warning on standard
error carries the same text with the request path.

### Added

Not in Perl's Drogo; each is described in its own section below or above.

- `before_action`: a hook before every action of a class and the classes
  below it, with `action_name()` and `action_class()`.
- `dispatch_error()`: why a path has no page.
- `static => { prefix => directory }` and `send_file(PATH)`: files of the
  project's directories.
- `start_stream([TYPE])`: a response sent as it is produced.
- `set_warn_handler`: Drogo's warnings handed to a function.
- `drogo.mk`: the build of an application from module objects.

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
use Drogo::Dispatch (static => { "assets" => "public", "favicon.ico" => "public/favicon.ico" });
```

`/assets/css/site.css` is then `public/css/site.css`. A key is a path
prefix, a value a directory or one file. A relative directory is relative
to the `root` parameter of the same line when there is one, else to the
directory the server was started in. A request for a directory gets its
`index.html`.

- The content type comes from the file name (`Drogo::Static::set_type`
  adds one). The response carries `Last-Modified`, and a request whose
  `If-Modified-Since` equals it is answered 304.
- Refused, as a 404 through `bad_dispatch`: a path component that is
  `..`, `.` or starts with a dot (`.git`, `.env`), one with a backslash,
  anything that lies outside the directory once symbolic links are
  followed, anything that is not a regular file.
- A path under a static prefix is never looked for among the actions.
- `init` and `before_action` of the root class run for these requests
  too, so a guard there covers the files.
- A file up to 256 KB is an ordinary response with a `Content-Length`; a
  larger one is streamed in 64 KB pieces (see Streaming for what each
  server does with that).

To send a file from an action: `$self->r()->send_file(PATH [, TYPE])`,
which returns 0 when PATH is not a readable regular file. It uses PATH as
given; for a path that comes from a request, find the file with
`Drogo::Static::resolve(DIRECTORY, REQUESTED)`, which applies the rules
above.

## Streaming

An ordinary action prints into Drogo's buffer and the response goes out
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

- **`Drogo::Server::Cannoli`**: a chunked response, one chunk per `print`,
  written to the socket in that call. `t/integration.sh` sends 200 MB
  through it and checks that the server's memory does not grow. When the
  client has gone, `print` throws `drogo-client-gone`, which ends the
  action without calling the error handler (one "client gone" warning).
  A HEAD request gets the headers and no body. Over HTTP/2 Cannoli itself
  collects a chunked stream and sends it as one response.
- **`Drogo::Server::HTTPServer`**: `HTTP::Server` sends every response
  whole after the handler returns, so the pieces are collected in its
  response object. Fine for tests and tools, not for large responses.
- **`Drogo::Server::Test`**: collects into `$r->{"output"}`.

A buffered response is handed to a server module in one `send_buffered(TYPE,
BODY)` call when it has that method (Cannoli and HTTP::Server then send it
with a `Content-Length`), else as `send_http_header(TYPE)` and one `print`.

## Servers

```strada
# Cannoli handler library:  strada --shared -L lib app.strada -o app.so
#                           cannoli --library ./app.so
use Drogo;
use Drogo::Server::Cannoli;
use Example::App;

func cannoli_dispatch(scalar $c) str {
    return Drogo::Server::Cannoli::dispatch($c, "Example::App");
}
```

```strada
# Strada's HTTP::Server
use HTTP::Server;
use Drogo;
use Drogo::Server::HTTPServer;
use Example::App;

func main() int {
    my scalar $srv = HTTP::Server->new("Port" => 8080);
    Drogo::Server::HTTPServer::mount($srv, "Example::App");   # all unrouted paths
    $srv->run();
    return 0;
}
```

```strada
# In memory, for tests: returns the Drogo::Server::Test object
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
lib/Drogo.strada                      loads the rest; Drogo::dispatch / attr / attrs for run-time classes
lib/Drogo/Dispatcher.strada           dig_for_dispatch, handler, r / request / response
lib/Drogo/Dispatcher/Attributes.strada  the dispatch flags, MODIFY_CODE_ATTRIBUTES
lib/Drogo/Dispatch.strada             import / setup (use Drogo::Dispatch), local_dispatch
lib/Drogo/Guts.strada                 request lifecycle and the r() methods
lib/Drogo/{Request,Response,RequestResponse,Cookie}.strada
lib/Drogo/Static.strada               files of the project's directories (static => ...), content types
lib/Drogo/Server.strada               base class for server modules
lib/Drogo/Server/{Test,Cannoli,HTTPServer}.strada
t/*.strada, t/lib/                    Drogo's own tests and test apps, ported
t/integration.sh                      the test app under Cannoli (.so) and HTTP::Server
drogo.mk                              include for an application's Makefile (module objects, run, clean)
mk/modules.mk                         the object build of one tree of modules, used by drogo.mk and `make lib`
examples/                             the synopsis app, for both servers
examples/tracker/                     a whole application: ten modules, accounts in SQLite, its own Makefile, `make run`
examples/tracker-objects/             the same application, its own copy, built from module objects (strada -M)
```

## Tests

```
make test          # 189 unit tests: dispatch, attributes, mapping, hooks, before_action, static, params, cookies, stream, client_gone
make integration   # 57 checks with curl against Cannoli (.so) and HTTP::Server
make example       # build/example_app.so, build/example_http
```

`make integration` needs `curl` and Cannoli (`CANNOLI=/path/to/cannoli`,
default `~/p/cannoli/cannoli`); without Cannoli that half is skipped.
`t/dispatch`, `mapping`, `hooks`, `params`, `cookies`, `attributes` and
`client_gone` are ports of the Perl distribution's tests of the same names
(the Perl suite passes here too, and was used to check the expected
results); `multipart.t` and `psgi.t` test parts that are not ported.
Cookie text was compared with CGI::Cookie's.
