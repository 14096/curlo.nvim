# Variables

## Magic variables

Magic variables automatically generate dynamic values.

| Variable        | Value                            | Format/Range                  | Example             |
| --------------- | -------------------------------- | ----------------------------- | ------------------- |
| `{{uuid}}`      | Random UUID v4                   | 36-char UUID string           | `550e8400-e29b-...` |
| `{{timestamp}}` | Current Unix timestamp (seconds) | Numeric (seconds since epoch) | `1783436416`        |
| `{{date}}`      | Current date                     | `yyyy-MM-dd`                  | `2026-07-07`        |
| `{{randomint}}` | Random integer                   | 1 to 9999                     | `4283`              |

All magic variables are **case-insensitive** and generate a new value each time they're referenced.

**Examples:**

```
# API request with request ID and timestamp
curl -X POST https://api.example.com/events
  -H "X-Request-ID: {{uuid}}"
  -H "X-Timestamp: {{timestamp}}"
  -d '{"event": "signup", "date": "{{date}}"}'
```

## Local variables

Define variables anywhere in your `.curl` file using `@name = value`.
Reference them in requests with `{{name}}` (lookup is case-insensitive). Definitions may appear before or after the
requests that use them; if a name is defined twice, the last definition wins. Values may reference other variables.

```
@base_url = https://api.example.com
@token    = my-secret-token

curl {{base_url}}/users
  -H "Authorization: Bearer {{token}}"
  -H "Accept: application/json"

curl -X DELETE {{base_url}}/users/42
  -H "Authorization: Bearer {{token}}"
```

## Environment variables

Place a `.env` file in the same directory as the `.curl` file (parent directories are searched too, nearest wins):

```sh
# .env
BASE_URL=https://api.example.com
TOKEN=my-secret-token
```

Then reference with the same `{{NAME}}` syntax:

```
curl {{BASE_URL}}/users
  -H "Authorization: Bearer {{TOKEN}}"
```

## Prompt variables

`{{?name}}` asks for a value via `vim.ui.input` each time the request runs. Use `{{?name:default}}` to
provide a default (used when the answer is empty). The last answer is offered as the next default, and
the same prompt used several times in a request is asked once. Dismissing a prompt cancels the request.

```curl
curl https://api.example.com/users/{{?id}}?env={{?env:dev}}
```
