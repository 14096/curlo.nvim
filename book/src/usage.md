# Usage

Create a file with the `.curl` extension, put the cursor on a request and press `<leader>cc` (or run `:CurloRun`).
The leading `curl` is optional, and requests are separated by blank lines or `#` comments.

```curl
# Simple GET
curl https://jsonplaceholder.typicode.com/todos/1

# Multi-line: backslash continuations or indented lines
curl -X POST https://jsonplaceholder.typicode.com/posts \
  -H "Content-Type: application/json" \
  -d '{
    "title": "hello",
    "userId": 1
  }'
```

Quoted values may span several lines (including blank lines); their newlines are sent to curl unchanged.

A ready-to-run tour of every feature (methods, variables, prompts, captures, jq, redirects, errors) against public
APIs is in [`sample.curl`](./sample.curl).

In the result window: `q` close, `H` toggle headers, `[` / `]` previous / next response (the last 100 responses of the
session are kept), `?` help. `setup()` validates its options and raises an error for invalid values.
