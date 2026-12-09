# Captures

Extract values from a JSON response and store them as runtime variables, available to all subsequent requests in the same session.

Write capture directives after a request block (at most one blank line between the request and its captures):

```
# Step 1: obtain an access token
curl -X POST https://auth.example.com/oauth/token
  -H "Content-Type: application/x-www-form-urlencoded"
  -d "grant_type=client_credentials&client_id=myapp&client_secret=secret"

@access_token <- $.access_token
@expires_in   <- $.expires_in

# Step 2: use the captured token
curl https://api.example.com/users
  -H "Authorization: Bearer {{access_token}}"
  -H "Accept: application/json"
```

## Syntax

```
@var_name <- $.json.path
```

| Example                         | Extracts      |
| ------------------------------- | ------------- |
| `@token <- $.access_token`      | Top-level key |
| `@city  <- $.user.address.city` | Nested path   |
| `@first <- $.items[0].name`     | Array element |
| `@last  <- $.items[-1].id`      | Last element  |
| `@v     <- $['a.b'].c`          | Quoted key    |
| `@x     <- $.m[1][0]`           | Chained index |

## Resolution priority

Variable resolution follows this order (highest to lowest priority):

```
prompt answers        ({{?name}}, asked when the request runs)
      ↓
magic variables       ({{uuid}}, {{timestamp}}, {{date}}, {{randomint}})
      ↓
captured runtime vars (set by @var <- $.path directives)
      ↓
@name = value         (file-local definitions)
      ↓
.env file             (exact name first, then case-insensitive)
      ↓
$PROCESS_ENV
```
