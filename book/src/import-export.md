# Import and export

## Import

```vim
:CurloImport [postman|openapi] {file}
```

Converts a Postman collection (v2.x) or an OpenAPI 3.x / Swagger 2.0 spec into a new `curl` buffer (the format is
auto-detected when omitted). Save it with `:w api.curl`. YAML specs need `yq` (or python3 with PyYAML) on `$PATH`.

- **Postman:** folders become sections; collection variables become `@name = value`; headers, raw / urlencoded /
  form-data / file / GraphQL bodies and bearer / basic / API-key auth are converted; `:id` path variables are
  substituted. `{{vars}}` are kept as is.
- **OpenAPI:** tags become sections; the server URL becomes `@baseUrl`; path params and required query/header params
  become prompt variables (`{{?petId}}`, with an example as default); request bodies are generated from examples or
  schemas (`$ref` resolved); the first security scheme becomes `{{token}}` / `{{apiKey}}` / `{{username}}` variables.

## Export

```vim
:CurloExport [shell|postman] [path]
```

Without a format, the buffer is exported as a shell script. The default path is the buffer name with the format's
extension (`.sh` or `.postman_collection.json`).

**shell** writes an executable bash script. Variables become shell variables, magic variables use `uuidgen` /
`date` / `$RANDOM`, prompts use `read`, captures and `| jq` filters use `jq`, and `>> file` uses `tee`. A `.env`
next to the script is sourced. The script runs from its own directory, so relative paths (`-d @body.json`,
`>> out.json`) resolve against it. Prompts are asked once per script run, and `jq` is required when the file uses
captures or `| jq` filters.

**postman** writes a Postman collection (v2.1) that Postman and compatible tools can import:

- Comment banners (a `# ────` line, a `# Title` line, another `# ────` line) become folders.
- The comment directly above a request becomes its name; otherwise `METHOD url` is used.
- `@name = value` definitions become collection variables; `{{?name:default}}` prompts become collection variables
  too; `{{uuid}}`, `{{timestamp}}` and `{{randomint}}` map to Postman's `{{$guid}}`, `{{$timestamp}}` and
  `{{$randomInt}}`.
- Headers, raw / urlencoded / form-data / file bodies, `-u` basic auth and `Authorization: Bearer` headers (as bearer
  auth) are converted.
- Captures (`@x <- $.a.b`) become a test script that sets collection variables.
- `| jq` filters and `>>` redirects have no Postman equivalent; they are dropped and reported in a warning.

Importing the exported collection with `:CurloImport` gives back an equivalent `.curl` file.
