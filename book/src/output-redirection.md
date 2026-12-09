# Output redirection

Append `>> path` on its own line immediately after a request block to write the formatted response body to a file.

```
curl https://api.example.com/users/1
>> ~/responses/user.json
```
