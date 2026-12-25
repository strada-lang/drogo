# Tracker, built from module objects

A small issue tracker on Gelato, built the way a larger project wants:
every module is compiled on its own (`strada -M`), and changing one page
recompiles that page and links again.

It is a complete application of its own: sources in `lib/`, two entry
files, `public/`, its checks, its build directory and its sandbox data.
`../tracker` is the same application built as one program; the two share
nothing but Gelato, and a change in one does not reach the other.

```
make run        # builds, creates the sandbox, serves http://127.0.0.1:8091/
make reset      # put the sample data back
make check      # 88 curl checks, on HTTP::Server and under Cannoli
```

There is almost no Makefile: it names the application and includes
Gelato's `gelato.mk`, which does the building. The tracker's 10 modules
(`lib/`) are compiled into `build/src`; Gelato's own 14 are compiled once
into `../../build/lib` and shared with every other application built this
way. Edit a page in `lib/` and run `make`.

Sign in as `ada`, `grace`, `linus` or `admin`, password `sandbox`.

## What a change costs

Measured on this build (2 cores, `-O1`):

| Change | Compiled again | Time |
|---|---|---|
| nothing | nothing | 0.03 s |
| inside a function of any tracker module (`Tracker::Admin`, `Tracker::issues`, `Tracker`, `Tracker::Page`, ...) | that module | 0.5 to 0.8 s, both links included |
| inside a function of a Gelato module | that module | about 2 s |
| a new function, or a changed signature | that module, then the modules that use it | a second pass |
| first build of the application, Gelato's objects already built | the 10 tracker modules, twice | 6 s |
| first build of Gelato's objects (once per checkout and compiler) | its 14 modules, twice | 10 s |

Times are without ccache; with it they are lower. Built as one program
(the library, and again the `HTTP::Server` binary), the same one-page
change costs 25 s.

A first build compiles every module twice: the first time there are no
objects to read, so each compile reads the other modules' sources; the
second time it compiles against the objects, and from then on a compile
depends on the other modules' interfaces only.

The first link after a compiler change is slow once (about 30 s): the
entry files are linked with `--module-cache`, which compiles the
standard-library modules they use (`HTTP::Server` and what it uses) and
keeps them in `~/.cache/strada/modules`. Without it every link compiled
them again, 10 s each time.

## How it works

- `strada -M FILE.strada` writes `FILE.o` beside the source. A later
  `use Tracker::issues;` that finds a fresh `Tracker/issues.o` reads the
  object's description of the module and does not parse its source.
- To keep objects out of the source trees, the sources are copied into
  `build/src` (the application's) and `../../build/lib` (Gelato's) and
  compiled there.
- `--deps-interfaces --deps=FILE.d` makes each compile write what its
  object must be rebuilt for. A module known through its object is listed
  by that object's interface stamp (`NAME.o.ifstamp`), which is rewritten
  only when the module's functions, signatures or classes change.
- Modules here use each other (`Tracker` and its subclasses), so make
  cannot be told which stamp comes from which object without a circular
  rule. `mk/modules.mk` runs make over the objects in steps: first the
  modules whose own source changed (so the others then find their objects
  new), then passes until one compiles nothing.
- The two entry files (`app_cannoli.strada`, `app_http.strada`) are
  compiled against the objects and link them in.

## Rules for modules that are compiled on their own

- **Name every module you call.** A file that calls `Tracker::Store::find`
  needs `use Tracker::Store;` itself, also when a module it uses already
  uses it. Compiled together with the rest of the program the call works
  without it; compiled on its own, the compiler does not know the
  function's parameters, and a call that passes a hash or a list goes
  wrong at run time without an error at build time.
- **`use Mod ();`** names a module without running its `import`:
  `Gelato::Dispatcher` uses `Gelato::Dispatch` that way.
- **Cannoli must be current.** A library made of module objects applies
  its function attributes after it is loaded, through a runtime call that
  a Cannoli built before 2026-12-24 lacks. The Makefile looks for it and
  serves with `HTTP::Server` when it is missing; rebuild Cannoli with the
  current Strada to get it.

## Accounts

- **Passwords** are stored as crypt(3) hashes (SHA-512, salted), made and
  checked by Strada's `crypt` module. The password itself is never stored.
- **Sessions are Gelato's** (`session => { store => ... }` on the `use
  Gelato::Dispatch` line). The store is `Gelato::Session::DBI` on the same
  SQLite connection as the accounts, so the rows are in that database's
  `gelato_sessions` table, with the account's name in the `owner` column.
  The browser holds only the id: the cookie `gelato_session` (48 random
  hex digits, HttpOnly, SameSite=Lax, seven days).
- **Signing in** gives the session a new id and marks it as the
  account's; `Tracker::init` reads the owner on every request. Signing
  out ends the session, so a copied cookie stops working. A visitor who
  is not signed in has no session at all.
- **Every form carries a token** (`csrf => 1`): a POST without this
  browser's token is answered 403 before any action runs. The API takes
  it as the `X-CSRF-Token` header.
- **`/register`** creates an account, **`/account`** changes one's own
  password (which signs out the account's other sessions).
- **`/admin/users/`** is for admins: list, create, make admin or user, set
  a password, delete. The last admin cannot be removed or demoted.
- Each server process opens its own SQLite connection on first use, so it
  works the same under Cannoli's worker processes and in the single
  `HTTP::Server` process. It needs SQLite support in Strada (`./configure`
  finds `libsqlite3-dev`) and libcrypt.
- Not there, because this is a sandbox: a limit on sign-in attempts, the
  `secure` cookie flag (it is served over plain HTTP).
- `./build/tracker_http --routes` lists every path and what answers it;
  `TRACKER_DEBUG=1 make run` explains exceptions and missing pages in the
  browser.

## The classes

```
Tracker::Page                 layout, escaping, user, fields, redirect   (plain class)
  Tracker                     /  /login  /logout  /register  /account  /status/health  (dispatch class)
    Tracker::issues           /issues/  /issues/create  /issues/12  /issues/12/close
      Tracker::issues::export /issues/export/ (CSV stream)  /issues/export/json
    Tracker::api              /api/   and a catch-all for unknown API paths
      Tracker::api::issues    /api/issues/  /api/issues/12
    Tracker::Admin            /admin/  /admin/reset  /admin/boom
      Tracker::Admin::users   /admin/users/  /admin/users/create  /admin/users/NAME/role ...
Tracker::Store                the JSON file (not a page class)
Tracker::Users                accounts in SQLite, and the session store (not a page class)
public/tracker.css            served by Gelato at /static/tracker.css
```

What each one shows:

- **`Tracker`** has the one `use Gelato::Dispatch (...)` line of the
  application, and the hooks every request runs through: `init` (finds
  the signed-in user from the session), `cleanup` (writes a log
  line), `error`, `bad_dispatch`. The same line has `static => { "static"
  => "public" }`, which makes Gelato serve the style sheet.
  Its subclasses are dispatch classes because they extend it; their
  functions carry attributes with no further set-up.
- **`Tracker::issues`** is found by its name: `/issues/...` looks in
  `Tracker::issues`. `:Index`, `:Action` and `:ActionRegex` with captures.
- **`Tracker::issues::export`** is a subclass of a subclass. It adds two
  actions and calls its parent's `matching()`. The CSV is sent with
  `start_stream`.
- **`Tracker::Admin`** guards all its pages with one `before_action`,
  which Gelato runs before every action of the class.
- **`Tracker::Admin::users`** extends it and so inherits the guard without
  a line of its own.
- **`Tracker::api`** overrides `init` (calling `SUPER::init`) and `error`,
  so its whole part of the tree answers in JSON. Its `:ActionRegex('^.+$')`
  catches unknown API paths: Gelato asks the deepest class first and walks
  back, so `Tracker::api::issues` is asked before it.
- **`Tracker::Admin`** is reached through `mapping => { admin =>
  "Tracker::Admin" }`, for a class that is not named by its path.
- **`section()`** is overridden in each branch; the inherited layout calls
  it to mark the current navigation entry.

`app_cannoli.strada` and `app_http.strada` are the two entry points, a
dozen lines each.
