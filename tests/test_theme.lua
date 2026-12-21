-- The theme is the only place with colours, and everything on it can be read. Loaded by run.lua.
return function(T)
  local test, eq = T.test, T.eq
  local theme = T.pure.Theme
  test("text can be read on every background (contrast 4.5 or more)", function()
    for _, back in ipairs({ "window", "panel", "input", "hover", "selected", "stripe" }) do
      for _, c in ipairs({ "text", "muted", "label", "accent", "good", "bad", "warn", "cheap", "dear", "gold", "silver", "copper" }) do
        local r = theme.Contrast(c, back)
        assert(r >= 4.5, ("%s on %s is only %.2f"):format(c, back, r))
      end
    end
    assert(theme.Contrast("onAccent", "accent") >= 4.5) assert(theme.Contrast("onAccent", "danger") >= 4.5)
  end)
  test("text can be read inside Blizzard's window too", function()
    for _, back in ipairs({ "window", "panel", "input", "selected", "stripe" }) do
      for _, c in ipairs({ "text", "muted", "label", "accent", "good", "bad", "warn", "cheap", "dear" }) do
        local r = theme.Contrast(c, back, true)
        assert(r >= 4.5, ("%s on %s is only %.2f"):format(c, back, r))
      end
      assert(theme.Contrast("title", back) >= 4.5)
    end
  end)
  test("no colour values outside Theme.lua", function()
    local bad = {}
    for line in io.lines(T.dir .. "ForeverHours.toc") do
      local file = line:gsub("\\", "/"):gsub("%s+$", "")
      if file:match("%.lua$") and file ~= "Theme.lua" then
        local n = 0
        for l in io.lines(T.dir .. file) do
          n = n + 1
          local code = l:gsub("%-%-.*$", "")
          if code:find("|cff%x%x") or code:find("SetColorTexture%(%s*[%d%.]") or code:find("SetTextColor%(%s*[%d%.]") or code:find("SetVertexColor%(%s*[%d%.]")
            or code:find("AddLine%(.*,%s*[%d%.]+,%s*[%d%.]+,%s*[%d%.]+%)") or code:find("Tex%([^)]*,%s*[%d%.]+,%s*[%d%.]+,") then bad[#bad + 1] = file .. ":" .. n end
        end
      end
    end
    eq(table.concat(bad, " "), "")
  end)
end
