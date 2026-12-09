local importer = require("curlo.import")
local exporter = require("curlo.export.shell")
local export = require("curlo.export")
local postman_export = require("curlo.export.postman")
local parser = require("curlo.parser")

local function text(lines)
  return table.concat(lines, "\n")
end

describe("import", function()
  it("detects formats", function()
    assert.equals("postman", importer.detect({ info = { name = "x" }, item = {} }))
    assert.equals("openapi", importer.detect({ openapi = "3.0.0" }))
    assert.equals("openapi", importer.detect({ swagger = "2.0" }))
    assert.is_nil(importer.detect({ log = { entries = {} } }))
  end)

  it("reports unknown formats", function()
    local f = vim.fn.tempname() .. ".json"
    vim.fn.writefile({ '{"log":{"entries":[]}}' }, f)
    local lines, err = importer.import_file(f)
    assert.is_nil(lines)
    assert.matches("could not detect", err)
    assert.matches("unknown format", select(2, importer.import_file(f, "har")))
  end)

  it("converts a Postman collection to parseable curl", function()
    local lines, err, n = importer.import_file("tests/fixtures/postman.json")
    lines = vim.split(table.concat(lines, "\n"), "\n", { plain = true })
    assert.is_nil(err)
    assert.equals(3, n)
    local out = text(lines)
    assert.matches("@baseUrl = https://api.example.com", out, 1, true)
    assert.matches("# Users", out, 1, true)
    assert.is_nil(out:find("Off", 1, true))

    local cmds = parser.extract_all(lines)
    assert.equals(3, #cmds)
    assert.same({ "curl", "{{baseUrl}}/users?limit=5", "-H", "Authorization: Bearer {{token}}" }, cmds[1].argv)
    local create = cmds[2].argv
    assert.is_true(vim.tbl_contains(create, "X-Id: it's"))
    assert.is_true(vim.tbl_contains(create, "Content-Type: application/json"))
    assert.is_true(vim.tbl_contains(create, '{\n  "a": 1\n}'))
    assert.is_true(vim.tbl_contains(cmds[3].argv, "PUT"))
    assert.is_true(vim.tbl_contains(cmds[3].argv, "k=v w"))
  end)

  it("converts an OpenAPI spec to parseable curl", function()
    local lines, err, n = importer.import_file("tests/fixtures/openapi.json", "openapi")
    lines = vim.split(table.concat(lines, "\n"), "\n", { plain = true })
    assert.is_nil(err)
    assert.equals(3, n)
    local out = text(lines)
    assert.matches("@baseUrl = https://api.example.com/v1", out, 1, true)
    assert.matches("@token = change-me", out, 1, true)
    assert.matches("optional query: q", out, 1, true)

    local cmds = parser.extract_all(lines)
    assert.equals(3, #cmds)
    assert.equals("{{baseUrl}}/pets?limit={{?limit:10}}", cmds[1].argv[2])
    assert.is_true(vim.tbl_contains(cmds[2].argv, '{\n  "name": "string",\n  "tags": [\n    "string"\n  ]\n}'))
    assert.is_true(vim.tbl_contains(cmds[3].argv, "{{baseUrl}}/pets/{{?petId}}"))
    assert.is_true(vim.tbl_contains(cmds[3].argv, "DELETE"))
  end)
end)

describe("export", function()
  it("translates placeholders to shell words", function()
    local ctx = { defined = { host = true }, prompts = {}, used_names = {} }
    assert.equals([['a b']], exporter.shell_word("a b", ctx))
    assert.equals([["${host}"/x]], exporter.shell_word("{{host}}/x", ctx))
    assert.equals([["$(date +%s)"]], exporter.shell_word("{{timestamp}}", ctx))
    assert.equals([["${prompt_id}"]], exporter.shell_word("{{?id:1}}", ctx))
    assert.equals([["${HOME}"]], exporter.shell_word("{{HOME}}", ctx))
    assert.equals([['it'\''s']], exporter.shell_word("it's", ctx))
  end)

  it("builds jq expressions from capture paths", function()
    assert.equals('.["a"][0]["b c"]', exporter.jq_path("$.a[0]['b c']"))
    assert.equals(".[-1]", exporter.jq_path("$[-1]"))
  end)

  it("exports a script with variables, prompts, captures and redirects", function()
    local lines = {
      "@host = https://x.com",
      "",
      "curl {{host}}/login -d '{\"u\":\"{{?user:bob}}\"}'",
      "@tok <- $.token",
      "| .id",
      ">> ~/out.json",
      "",
      "curl {{host}}/me -H 'Authorization: Bearer {{tok}}'",
    }
    local script, n = exporter.to_shell(lines, "t.curl")
    local s = text(script)
    assert.equals(2, n)
    assert.matches("#!/usr/bin/env bash", s, 1, true)
    assert.matches('host=https://x.com', s, 1, true)
    assert.matches("read -r -p 'user [bob]: ' prompt_user", s, 1, true)
    assert.matches("RESP=$(curl \\\n  -sS", s, 1, true)
    assert.matches([[tok=$(printf '%s' "$RESP" | jq -rc '.["token"] | select(. != null)')]], s, 1, true)
    assert.matches([[| jq .id | tee "$HOME"/out.json]], s, 1, true)
    assert.matches([['Authorization: Bearer '"${tok}"]], s, 1, true)

    local f = vim.fn.tempname() .. ".sh"
    vim.fn.writefile(script, f)
    assert.equals(0, vim.system({ "bash", "-n", f }):wait().code)
  end)
end)

describe("commands", function()
  it("import renders multi-line bodies into a real buffer", function()
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "dirty" })
    require("curlo").import("tests/fixtures/postman.json")
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert.equals("curl", vim.bo.filetype)
    for _, l in ipairs(lines) do
      assert.is_nil(l:find("\n", 1, true))
    end
    local create = parser.extract_all(lines)[2].argv
    assert.is_true(vim.tbl_contains(create, '{\n  "a": 1\n}'))
  end)

  it("export writes an executable script", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir)
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "curl https://x.com/a" })
    local dest = dir .. "/out.sh"
    local written, err, count = export.export_buffer(vim.api.nvim_get_current_buf(), dest)
    assert.is_nil(err)
    assert.equals(1, count)
    assert.equals(dest, written)
    assert.equals(0, vim.system({ "bash", "-n", dest }):wait().code)
    assert.is_true(vim.uv.fs_access(dest, "X"))
  end)
end)

describe("quoted multi-line values", function()
  it("keep newlines, blank lines and trailing continuations", function()
    local lines = {
      "curl -X POST http://x -d '{",
      '  "a": 1,',
      "",
      '  "b": 2',
      "}' \\",
      "  -H 'X: y'",
    }
    local argv = parser.extract_all(lines)[1].argv
    assert.same({ "curl", "-X", "POST", "http://x", "-d", '{\n  "a": 1,\n\n  "b": 2\n}', "-H", "X: y" }, argv)
    assert.same(argv, (parser.find_at_cursor(lines, 2)))
  end)
end)

describe("postman path variables", function()
  it("substitutes :name segments", function()
    local postman = require("curlo.import.postman")
    local doc = postman.convert({
      item = { { name = "x", request = { url = { raw = "h/u/:id/p/:idx", variable = { { key = "id", value = "7" } } } } } },
    }, "t")
    assert.equals("h/u/7/p/:idx", doc.items[1].url)
  end)
end)

describe("postman export", function()
  local lines = {
    "# ──────────────",
    "# Auth",
    "# ──────────────",
    "",
    "@host = https://x.com",
    "",
    "# Login",
    "curl -X POST {{host}}/login?v=1 \\",
    "  -H 'Content-Type: application/json' \\",
    "  -H 'X-Id: {{uuid}}' \\",
    "  -d '{\"u\": \"{{?user:bob}}\"}'",
    "@tok <- $.data.token",
    "@last <- $.items[-1]",
    "| .data",
    "",
    "curl -sSL {{host}}/me -H 'Authorization: Bearer {{tok}}'",
    "",
    "# ──────────────",
    "# Files",
    "# ──────────────",
    "",
    "curl -u me:pw {{host}}/up -F 'a=b' -F 'f=@./x.png'",
  }

  local function convert()
    local out, count, warnings = postman_export.convert(lines, "api.curl")
    return vim.json.decode(table.concat(out, "\n")), count, warnings
  end

  it("builds a v2.1 collection with folders, variables and requests", function()
    local c, count, warnings = convert()
    assert.equals(3, count)
    assert.equals("api", c.info.name)
    assert.matches("v2.1.0", c.info.schema)
    assert.equals(2, #c.item)
    assert.equals("Auth", c.item[1].name)
    assert.equals("Files", c.item[2].name)

    local login = c.item[1].item[1]
    assert.equals("Login", login.name)
    assert.equals("POST", login.request.method)
    assert.equals("{{host}}/login?v=1", login.request.url.raw)
    assert.same({ "login" }, login.request.url.path)
    assert.equals("v", login.request.url.query[1].key)
    assert.equals("{{$guid}}", login.request.header[2].value)
    assert.equals("raw", login.request.body.mode)
    assert.equals("json", login.request.body.options.raw.language)
    assert.equals('{"u": "{{user}}"}', login.request.body.raw)

    local keys = {}
    for _, v in ipairs(c.variable) do
      keys[v.key] = v.value
    end
    assert.equals("https://x.com", keys.host)
    assert.equals("bob", keys.user)

    assert.equals(2, #warnings)
  end)

  it("converts captures into a test script", function()
    local c = convert()
    local exec = table.concat(c.item[1].item[1].event[1].script.exec, "\n")
    assert.matches('pm.collectionVariables.set("tok"', exec, 1, true)
    assert.matches('json["data"]["token"]', exec, 1, true)
    assert.matches('json["items"].at(-1)', exec, 1, true)
  end)

  it("converts auth and form bodies", function()
    local c = convert()
    local me = c.item[1].item[2].request
    assert.equals("GET", me.method)
    assert.equals("bearer", me.auth.type)
    assert.equals("{{tok}}", me.auth.bearer[1].value)
    assert.equals(0, #me.header)
    local up = c.item[2].item[1].request
    assert.equals("POST", up.method)
    assert.equals("me", up.auth.basic[1].value)
    assert.equals("pw", up.auth.basic[2].value)
    assert.equals("formdata", up.body.mode)
    assert.equals("file", up.body.formdata[2].type)
    assert.equals("./x.png", up.body.formdata[2].src)
  end)

  it("round-trips through the postman importer", function()
    local out = postman_export.convert(lines, "api.curl")
    local data = vim.json.decode(table.concat(out, "\n"), { luanil = { object = true, array = true } })
    local doc = require("curlo.import.postman").convert(data, "api.json")
    assert.equals(3, #doc.items)
    assert.equals("Auth", doc.items[1].group)
    assert.equals("Login", doc.items[1].name)
  end)

  it("writes a .postman_collection.json file through :CurloExport", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir)
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "curl https://x.com/a" })
    vim.api.nvim_buf_set_name(0, dir .. "/my.curl")
    local written, err, count = export.export_buffer(0, nil, "postman")
    assert.is_nil(err)
    assert.equals(1, count)
    assert.matches("my.postman_collection.json$", written)
    assert.is_true(pcall(vim.json.decode, table.concat(vim.fn.readfile(written), "\n")))
    local _, err2 = export.export_buffer(0, nil, "nope")
    assert.matches("unknown export format", err2)
  end)
end)
