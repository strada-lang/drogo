# @NAME@

A web application on [Gelato](https://github.com/strada-lang/gelato).

```
gelato sandbox            # build, serve on http://127.0.0.1:8090/, rebuild on change
gelato sandbox --debug    # the same, with errors explained in the browser
gelato add cart           # a new class for /cart/
gelato routes             # every path and what answers it
gelato request /hello/    # run one request in memory and print the answer
gelato test               # t/*.strada
```

- `lib/@PATH@.strada` is `/` and what every page inherits.
- `lib/@PATH@/hello.strada` is `/hello/...`.
- `public/` is served at `/static/`.
- `app_cannoli.strada` and `app_http.strada` are the two ways to serve it:
  a library for Cannoli, and a program with its own server.
