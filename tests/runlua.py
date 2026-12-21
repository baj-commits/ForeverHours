"""Runs the offline tests without installing Lua (needs: pip install lupa).

  python tests/runlua.py 5.1 tests/run.lua ForeverHours/      one version
  python tests/runlua.py all tests/run.lua ForeverHours/      5.1, 5.2, 5.3, 5.4 side by side
  python tests/runlua.py luacheck <luacheck checkout> <argparse checkout> [paths]
"""
import importlib, os, subprocess, sys, time

def runtime(version):
    mod = importlib.import_module("lupa.lua" + version.replace(".", ""))
    lua = mod.LuaRuntime(unpack_returned_tuples=True)
    lua.globals().HIRES_CLOCK = time.perf_counter
    return lua

def run(version, script, args):
    lua = runtime(version)
    g = lua.globals()
    g.arg = lua.table_from({0: script, **{i + 1: a for i, a in enumerate(args)}})
    lua.execute("""
      os.exit = function(code) error({ exit = (code == true and 0) or (code == false and 1) or code or 0 }) end
    """)
    code = lua.execute("""
      local script = ...
      local fn, err = loadfile(script)
      if not fn then io.stderr:write(err .. "\\n") return 1 end
      local ok, e = xpcall(function() return fn((unpack or table.unpack)(arg)) end, function(e)
        if type(e) == "table" and e.exit then return e end
        return debug.traceback(tostring(e), 2)
      end)
      if ok then return 0 end
      if type(e) == "table" then return e.exit end
      io.stderr:write(tostring(e) .. "\\n")
      return 1
    """, script)
    lua.execute("io.stdout:flush() io.stderr:flush()")
    return int(code or 0)

def luacheck(root, argparse, paths):
    lua = runtime("5.4")
    lua.globals().package.path = ";".join([root + "/src/?.lua", root + "/src/?/init.lua", argparse + "/src/?.lua"])
    fs = lua.table_from({
        "_VERSION": "LuaFileSystem shim",
        "attributes": lambda p, what=None: (lambda m: m if what else lua.table_from({"mode": m, "modification": 0}))(
            "directory" if os.path.isdir(p) else "file") if os.path.exists(p) else None,
        "currentdir": lambda: os.getcwd(),
        "list": lambda p: lua.table_from([".", ".."] + sorted(os.listdir(p))),
        "mkdir": lambda p: os.makedirs(p, exist_ok=True),
    })
    lua.globals().package.loaded["lfs"] = fs
    lua.execute("""local fs = package.loaded.lfs
      fs.dir = function(p) local l, i = fs.list(p), 0 return function() i = i + 1 return l[i] end end""")
    lua.globals().arg = lua.table_from({0: "luacheck", **{i + 1: a for i, a in enumerate(["--no-cache", "--no-color"] + paths)}})
    lua.execute("os.exit = function(c) error({ exit = c }) end")
    return int(lua.execute("""local ok, e = xpcall(function() require("luacheck.main") end, function(e) if type(e) == "table" then return e end return debug.traceback(e, 2) end)
      if type(e) == "table" and e.exit then return e.exit end
      if not ok then print(e) return 9 end return 0"""))

if __name__ == "__main__":
    what, rest = sys.argv[1], sys.argv[2:]
    if what == "luacheck":
        sys.exit(luacheck(rest[0], rest[1], rest[2:] or ["ForeverHours", "tests"]))
    if what == "all":
        procs = [(v, subprocess.Popen([sys.executable, __file__, v] + rest, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))
                 for v in ("5.1", "5.2", "5.3", "5.4")]
        bad = 0
        for v, p in procs:
            out = p.communicate()[0].decode("utf-8", "replace").strip()
            print("== Lua %s (exit %d)\n%s" % (v, p.returncode, out))
            bad = bad or p.returncode
        sys.exit(bad)
    sys.exit(run(what, rest[0], rest[1:]))
