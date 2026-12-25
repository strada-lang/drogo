# Tracker

A small issue tracker: a complete Gelato application in several modules
whose classes subclass each other.

```
make run        # builds, creates the sandbox, serves http://127.0.0.1:8090/
make reset      # put the sample data back
make check      # 88 curl checks, on HTTP::Server and under Cannoli
```

`make run` serves it with Cannoli when `~/p/cannoli/cannoli` exists
(`CANNOLI=...`), otherwise with Strada's own `HTTP::Server`
(`make run SERVER=http` forces that). `PORT=8091 make run` picks another
port. Sign in as `ada`, `grace`, `linus` or `admin`, password `sandbox`,
or create an account at `/register`. The sandbox is two files: the issues
in `var/sandbox.json` and the accounts and sessions in an SQLite database,
`var/sandbox.users.db`. What you add stays until `make reset`.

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

It needs a Strada with function attributes and `use` calling `import`
(2026-12-24 or later). The Makefile uses `~/p/strada-lang/strada` when
that exists, else `strada` from the PATH (`STRADA=...`).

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
