# jq filtering

Append `| <jq filter>` on its own line immediately after a request block to filter the JSON response through [`jq`](https://jqlang.github.io/jq/) before it's displayed (and before it's written to a file, if `>> path` is also used).

```
curl https://api.example.com/users
| .[] | select(.active == true)
```

```
curl https://api.example.com/users/1
>> ~/responses/user.json
| { id, name }
```

Requires `jq` to be installed and on `$PATH`. If `jq` is unavailable, or the filter fails, a message is shown and the unfiltered body is displayed as is.
