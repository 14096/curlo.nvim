local runner = require("curlo.runner")
local variables = require("curlo.variables")
local capture = require("curlo.capture")
local formatter = require("curlo.formatter")
local parser = require("curlo.parser")

describe("improvements", function()
  it("detects max-time variants", function()
    assert.is_true(runner._has_max_time({ "curl", "-m30", "x" }))
    assert.is_true(runner._has_max_time({ "curl", "--max-time=5", "x" }))
    assert.is_false(runner._has_max_time({ "curl", "x" }))
  end)

  it("expands nested variables and guards cycles", function()
    local ctx = variables.build_context({ a = "{{b}}/x", b = "http://h", c = "{{d}}", d = "{{c}}" }, {})
    local r, un = variables.resolve_argv({ "{{a}}", "{{missing}}", "{{c}}" }, ctx)
    assert.equals("http://h/x", r[1])
    assert.equals("{{missing}}", r[2])
    assert.same({ "missing" }, un)
  end)

  it("finds .env in parent directories", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/sub", "p")
    vim.fn.writefile({ "FOO=bar" }, root .. "/.env")
    assert.equals("bar", variables.load_env_file(root .. "/sub/x.curl").FOO)
  end)

  it("json_path supports brackets, negatives and quoted keys", function()
    local d = vim.json.decode('{"a":[[1,2],[3,4]],"k.d":{"x":"y"},"l":[1,2,3]}')
    assert.equals("4", capture._json_path(d, "$.a[1][1]"))
    assert.equals("y", capture._json_path(d, "$['k.d'].x"))
    assert.equals("3", capture._json_path(d, "$.l[-1]"))
    assert.is_nil(capture._json_path(d, "$.nope"))
  end)

  it("pretty-prints json natively", function()
    local out = formatter._pretty_json('{"a":[1,2,{"b":"x,}"}],"c":{},"d":[]}')
    assert.equals('{\n  "a": [\n    1,\n    2,\n    {\n      "b": "x,}"\n    }\n  ],\n  "c": {},\n  "d": []\n}\n', out)
  end)

  it("tokenizes quotes and escapes", function()
    local argv = parser.find_at_cursor({ [[curl -H "A: \"b\"" 'x y' z]] }, 1)
    assert.same({ "curl", "-H", 'A: "b"', "x y", "z" }, argv)
  end)
end)

describe("prompt variables", function()
  local orig = vim.ui.input
  after_each(function()
    vim.ui.input = orig
  end)

  it("finds unique prompts with defaults", function()
    local ps = variables.find_prompts({ "curl", "{{?id}}/{{?id}}", "{{?env:dev}}", "{{x}}" })
    assert.equals(2, #ps)
    assert.equals("id", ps[1].name)
    assert.equals("dev", ps[2].default)
  end)

  it("substitutes answers and falls back to default on empty input", function()
    local answers = { "42", "" }
    local n = 0
    vim.ui.input = function(_, cb)
      n = n + 1
      cb(answers[n])
    end
    local argv = { "curl", "a/{{?id}}", "{{?env:dev}}" }
    local got
    variables.ask_prompts(variables.find_prompts(argv), function(a)
      got = a
    end)
    local r = variables.resolve_argv(argv, variables.build_context({}, {}, got))
    assert.equals("a/42", r[2])
    assert.equals("dev", r[3])
  end)

  it("reports cancellation", function()
    vim.ui.input = function(_, cb)
      cb(nil)
    end
    local called, val = false, "x"
    variables.ask_prompts({ { key = "?a", name = "a" } }, function(a)
      called, val = true, a
    end)
    assert.is_true(called)
    assert.is_nil(val)
  end)
end)

describe("jq directive lines", function()
  it("are not parsed as commands and do not hide captures", function()
    local lines = { "curl https://a.com", "| .id", ">> /tmp/x", "@id <- $.id", "", "curl https://b.com" }
    local cmds = parser.extract_all(lines)
    assert.equals(2, #cmds)
    assert.equals(".id", cmds[1].jq_filter)
    assert.equals(1, #capture.find_captures_at_cursor(lines, 1))
  end)
end)
