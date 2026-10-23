local parser = require("curlo.parser")
local capture = require("curlo.capture")

describe("curlo.parser", function()
  describe("find_at_cursor", function()
    it("finds a simple single-line curl command", function()
      local lines = {
        "curl https://example.com",
      }
      local argv = parser.find_at_cursor(lines, 1)
      assert.is_not_nil(argv)
      assert.equals("curl", argv[1])
      assert.equals("https://example.com", argv[2])
    end)

    it("finds a multi-line curl command (continuation lines)", function()
      local lines = {
        "curl \\",
        "  -H 'Accept: application/json' \\",
        "  https://api.example.com/v1/users",
      }
      local argv = parser.find_at_cursor(lines, 2)
      assert.is_not_nil(argv)
      assert.equals("curl", argv[1])
      -- should contain the header flag and URL
      local found_h = false
      local found_url = false
      for _, t in ipairs(argv) do
        if t == "-H" then
          found_h = true
        end
        if t == "https://api.example.com/v1/users" then
          found_url = true
        end
      end
      assert.is_true(found_h)
      assert.is_true(found_url)
    end)

    it("returns nil for a cursor on a blank line", function()
      local lines = {
        "curl https://example.com",
        "",
        "curl https://other.com",
      }
      local argv = parser.find_at_cursor(lines, 2)
      assert.is_nil(argv)
    end)

    it("returns nil for a cursor on a comment line", function()
      local lines = {
        "# This is a comment",
        "curl https://example.com",
      }
      local argv = parser.find_at_cursor(lines, 1)
      assert.is_nil(argv)
    end)

    it("distinguishes two separate commands", function()
      local lines = {
        "curl https://first.com",
        "",
        "curl https://second.com",
      }
      local argv1 = parser.find_at_cursor(lines, 1)
      local argv2 = parser.find_at_cursor(lines, 3)
      assert.is_not_nil(argv1)
      assert.is_not_nil(argv2)
      assert.equals("https://first.com", argv1[2])
      assert.equals("https://second.com", argv2[2])
    end)

    it("returns output_file from >> directive after command", function()
      local lines = {
        "curl https://example.com",
        ">> /tmp/result.json",
      }
      local argv, output_file = parser.find_at_cursor(lines, 1)
      assert.is_not_nil(argv)
      assert.equals("/tmp/result.json", output_file)
    end)

    it("returns nil output_file when no >> directive", function()
      local lines = { "curl https://example.com" }
      local argv, output_file = parser.find_at_cursor(lines, 1)
      assert.is_not_nil(argv)
      assert.is_nil(output_file)
    end)

    it("finds >> after capture directives (capture then redirect)", function()
      local lines = {
        "curl https://example.com",
        "@token <- $.access_token",
        ">> /tmp/out.json",
      }
      local argv, output_file = parser.find_at_cursor(lines, 1)
      assert.is_not_nil(argv)
      assert.equals("/tmp/out.json", output_file)
    end)

    it("finds >> before capture directives (redirect then capture)", function()
      local lines = {
        "curl https://example.com",
        ">> /tmp/out.json",
        "@token <- $.access_token",
      }
      local argv, output_file = parser.find_at_cursor(lines, 1)
      assert.is_not_nil(argv)
      assert.equals("/tmp/out.json", output_file)
    end)
  end)

  describe("extract_all", function()
    it("extracts multiple commands", function()
      local lines = {
        "curl https://one.com",
        "",
        "curl https://two.com",
        "# comment",
        "curl https://three.com",
      }
      local cmds = parser.extract_all(lines)
      assert.equals(3, #cmds)
    end)

    it("extracts zero commands from blank/comment-only buffer", function()
      local lines = { "", "# only a comment", "" }
      local cmds = parser.extract_all(lines)
      assert.equals(0, #cmds)
    end)

    it("prepends 'curl' when missing", function()
      local lines = { "https://example.com -X POST" }
      local cmds = parser.extract_all(lines)
      assert.equals(1, #cmds)
      assert.equals("curl", cmds[1].argv[1])
    end)

    it("captures >> redirect path", function()
      local lines = {
        "curl https://example.com",
        "",
        ">> /tmp/out.json",
      }
      local cmds = parser.extract_all(lines)
      assert.equals(1, #cmds)
      assert.equals("/tmp/out.json", cmds[1].output_file)
    end)

    it("output_file is nil when no redirect is present", function()
      local lines = { "curl https://example.com" }
      local cmds = parser.extract_all(lines)
      assert.equals(1, #cmds)
      assert.is_nil(cmds[1].output_file)
    end)

    it("finds >> after capture directives in extract_all", function()
      local lines = {
        "curl https://example.com",
        "@token <- $.access_token",
        ">> /tmp/out.json",
      }
      local cmds = parser.extract_all(lines)
      assert.equals(1, #cmds)
      assert.equals("/tmp/out.json", cmds[1].output_file)
    end)
  end)
end)

describe("curlo.capture", function()
  describe("find_captures_at_cursor", function()
    it("finds a capture directive after the command", function()
      local lines = {
        "curl https://example.com",
        "@token <- $.access_token",
      }
      local caps = capture.find_captures_at_cursor(lines, 1)
      assert.equals(1, #caps)
      assert.equals("token", caps[1].var)
    end)

    it("finds captures when >> comes before them (redirect then capture)", function()
      local lines = {
        "curl https://example.com",
        ">> /tmp/out.json",
        "@token <- $.access_token",
      }
      local caps = capture.find_captures_at_cursor(lines, 1)
      assert.equals(1, #caps)
      assert.equals("token", caps[1].var)
    end)

    it("finds captures when >> comes after them (capture then redirect)", function()
      local lines = {
        "curl https://example.com",
        "@token <- $.access_token",
        ">> /tmp/out.json",
      }
      local caps = capture.find_captures_at_cursor(lines, 1)
      assert.equals(1, #caps)
      assert.equals("token", caps[1].var)
    end)

    it("finds multiple captures with >> in the middle", function()
      local lines = {
        "curl https://example.com",
        "@token <- $.access_token",
        ">> /tmp/out.json",
        "@expires <- $.expires_in",
      }
      local caps = capture.find_captures_at_cursor(lines, 1)
      assert.equals(2, #caps)
      assert.equals("token", caps[1].var)
      assert.equals("expires", caps[2].var)
    end)

    it("does not bleed captures into the next command block", function()
      local lines = {
        "curl https://first.com",
        "@token <- $.access_token",
        "",
        "",
        "curl https://second.com",
      }
      local caps = capture.find_captures_at_cursor(lines, 1)
      assert.equals(1, #caps)
    end)
  end)
end)

describe("curlo setup", function()
  it("setup merges config correctly", function()
    local curlo = require("curlo")
    local config = require("curlo.config")
    curlo.setup({ keymap = "<leader>cr", result_win_width = 100 })
    assert.equals("<leader>cr", config.values.keymap)
    assert.equals(100, config.values.result_win_width)
    -- defaults preserved
    assert.equals(true, config.values.format_json)
  end)
end)

describe("curlo.parser start_row", function()
  local parser = require("curlo.parser")
  it("returns start rows for each command", function()
    local lines = {
      "@a = 1",
      "# c",
      "curl \\",
      "  -H 'X: 1' \\",
      "  https://one.com",
      "",
      "curl https://two.com",
      ">> /tmp/x",
      "",
      "curl https://three.com",
    }
    local cmds = parser.extract_all(lines)
    assert.equals(3, #cmds)
    assert.equals(3, cmds[1].start_row)
    assert.equals(7, cmds[2].start_row)
    assert.equals(10, cmds[3].start_row)
  end)
end)

describe("curlo.runner", function()
  local runner = require("curlo.runner")
  local window = require("curlo.window")
  local info = runner._extract_request_info

  describe("extract_request_info", function()
    it("defaults to GET", function()
      local url, method = info({ "curl", "https://a.com" })
      assert.equals("https://a.com", url)
      assert.equals("GET", method)
    end)
    it("honours explicit methods", function()
      assert.equals("PUT", select(2, info({ "curl", "-X", "PUT", "https://a.com" })))
      assert.equals("PATCH", select(2, info({ "curl", "-XPATCH", "https://a.com" })))
      assert.equals("DELETE", select(2, info({ "curl", "--request=DELETE", "https://a.com" })))
    end)
    it("infers POST from body flags and HEAD from -I", function()
      assert.equals("POST", select(2, info({ "curl", "-d", "x=1", "https://a.com" })))
      assert.equals("POST", select(2, info({ "curl", "-F", "a=b", "https://a.com" })))
      assert.equals("POST", select(2, info({ "curl", "-sSd", "x", "https://a.com" })))
      assert.equals("HEAD", select(2, info({ "curl", "-I", "https://a.com" })))
      assert.equals("HEAD", select(2, info({ "curl", "-sI", "https://a.com" })))
      assert.equals("GET", select(2, info({ "curl", "-X", "GET", "-d", "x", "https://a.com" })))
    end)
    it("finds --url and scheme-less URLs", function()
      assert.equals("https://a.com", (info({ "curl", "--url", "https://a.com" })))
      assert.equals("https://a.com", (info({ "curl", "--url=https://a.com" })))
      assert.equals("localhost:3000/x", (info({ "curl", "localhost:3000/x" })))
    end)
    it("does not mistake flag values for the URL", function()
      local url = info({ "curl", "-H", "Accept: x", "-o", "out.txt", "-u", "a:b", "-d", "body", "example.com/p" })
      assert.equals("example.com/p", url)
    end)
    it("prefers a scheme URL over other positionals", function()
      assert.equals("https://a.com", (info({ "curl", "--resolve", "a.com:443:1.2.3.4", "https://a.com" })))
    end)
  end)

  describe("argv_to_str", function()
    it("leaves plain tokens bare and quotes the rest", function()
      assert.equals(
        "curl -H 'A: b' 'https://a.com/x?y=1'",
        runner._argv_to_str({ "curl", "-H", "A: b", "https://a.com/x?y=1" })
      )
    end)
    it("escapes embedded single quotes", function()
      local out = runner._argv_to_str({ "curl", "-d", "it's" })
      assert.equals(vim.fn.shellescape("it's"), out:match("-d (.*)$"))
    end)
  end)

  describe("run", function()
    local orig_system, orig = vim.system, {}
    local captured, shown, finished, spinner_cancelled

    local function fake_system(result)
      vim.system = function(argv, _, cb)
        captured = argv
        local handle = { killed = false }
        function handle.kill(self)
          self.killed = true
        end
        captured.handle = handle
        if result then
          cb(result)
        end
        return handle
      end
    end

    before_each(function()
      shown, finished, spinner_cancelled = nil, nil, 0
      for _, k in ipairs({ "show_loading", "show_error", "show_result" }) do
        orig[k] = window[k]
      end
      window.show_loading = function()
        return function()
          spinner_cancelled = spinner_cancelled + 1
        end
      end
      window.show_error = function(msg)
        shown = { err = msg }
      end
      window.show_result = function(body)
        shown = { body = body }
      end
    end)

    after_each(function()
      vim.system = orig_system
      runner.cancel()
      for k, v in pairs(orig) do
        window[k] = v
      end
    end)

    local cfg = { max_time = 30 }
    local function done(ok)
      finished = ok
    end

    it("shows the result and reports success", function()
      fake_system({ code = 0, stdout = "hi", stderr = "" })
      runner.run({ "curl", "https://a.com" }, cfg, {}, nil, nil, done)
      vim.wait(200, function()
        return finished ~= nil
      end)
      assert.equals("hi", shown.body)
      assert.is_true(finished)
    end)

    it("reports failure with partial output", function()
      fake_system({ code = 28, stdout = "part", stderr = "timeout" })
      runner.run({ "curl", "https://a.com" }, cfg, {}, nil, nil, done)
      vim.wait(200, function()
        return finished ~= nil
      end)
      assert.is_false(finished)
      assert.truthy(shown.err:find("code 28"))
      assert.truthy(shown.err:find("part", 1, true))
    end)

    it("reports spawn failures", function()
      vim.system = function()
        error("ENOENT")
      end
      runner.run({ "curl", "https://a.com" }, cfg, {}, nil, nil, done)
      assert.is_false(finished)
      assert.truthy(shown.err:find("Failed to start"))
    end)

    it("injects --max-time unless already present or disabled", function()
      fake_system(nil)
      runner.run({ "curl", "https://a.com" }, cfg)
      assert.is_true(vim.tbl_contains(captured, "--max-time"))
      runner.run({ "curl", "-m", "5", "https://a.com" }, cfg)
      assert.is_false(vim.tbl_contains(captured, "--max-time"))
      runner.run({ "curl", "https://a.com" }, { max_time = 0 })
      assert.is_false(vim.tbl_contains(captured, "--max-time"))
    end)

    it("cancel kills the process and suppresses the callback", function()
      local cb
      vim.system = function(argv, _, c)
        cb = c
        return {
          kill = function(self)
            self.killed = true
          end,
        }
      end
      runner.run({ "curl", "https://a.com" }, cfg, {}, nil, nil, done)
      assert.is_true(runner.cancel())
      assert.is_false(runner.cancel())
      cb({ code = 143, stdout = "", stderr = "" })
      vim.wait(50)
      assert.is_nil(finished)
      assert.is_nil(shown)
    end)
  end)
end)
