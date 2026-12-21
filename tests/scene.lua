-- Every screen, for tests/render.py:   python tests/render.py tests/scene.lua <out folder> [name filter]
local T = { test = function() end, eq = function(a, b, m) assert(a == b, m) end, dir = "ForeverHours/", here = "tests/" }
dofile("tests/test_game.lua")(T)
local out = {}
dofile("tests/demo.lua")(T)(RENDER_FILTER, function(name, W, frame)
  W:Check()
  out[#out + 1] = { name = name, world = W, frame = frame }
end)
return out
