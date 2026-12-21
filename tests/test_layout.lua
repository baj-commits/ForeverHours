-- No screen may show text that's cut off or runs into other text. Loaded by run.lua.
return function(T)
  local screens = dofile(T.here .. "demo.lua")(T)

  -- where the words themselves are, not the box they sit in
  local function Words(d)
    local f, l, r = d.f, d.l, d.r
    local w = f:GetUnboundedStringWidth()
    if f.__wrap ~= false or w >= r - l then return l, r end
    if f.__justify == "RIGHT" then return r - w, r elseif f.__justify == "LEFT" then return l, l + w end
    return (l + r - w) / 2, (l + r + w) / 2
  end

  local function Problems(W, root)
    local out, seen = {}, {}
    for _, d in ipairs(W:DrawList(root)) do
      local f = d.f
      if f.__type == "FontString" and (f:GetText() or "") ~= "" and d.alpha > 0 then
        local text = f:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        -- item names may end in dots: any length is possible, and pointing at them shows the whole name
        local name = false
        for _, i in pairs(W.items) do if i.name == text then name = true end end
        if f:IsTruncated() and not name then out[#out + 1] = "cut off: " .. text end
        local l, r = Words(d)
        for _, o in ipairs(seen) do
          if l < o.r - 0.5 and r > o.l + 0.5 and d.b < o.t - 2.5 and d.t > o.b + 2.5 then out[#out + 1] = "overlap: " .. text .. " / " .. o.text end
        end
        seen[#seen + 1] = { l = l, r = r, b = d.b, t = d.t, text = text }
      end
    end
    return out
  end

  for _, times in ipairs({ 1, 40 }) do   -- 40: everything costs many gold
    for _, part in ipairs({ "window-1", "window-2", "window-3", "window-4", "window-5", "window-6", "window-7", "window-8", "ah-", "crafting-panel" }) do
      T.test(("no text is cut off or overlaps: %s, prices x%d"):format(part, times), function()
        screens(part, function(name, W, frame)
          W:Check()
          local bad = Problems(W, frame)
          T.eq(table.concat(bad, "\n  "), "", name)
        end, times)
      end)
    end
  end
end
