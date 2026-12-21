-- ForeverHours: long work done in small slices, so no frame is ever held up. Created by Baj.
-- A job is an ordinary function that calls pause() inside its loops. pause() returns at once until the
-- frame's time budget is used up, then waits for the next frame.
-- Two rules for code inside a job: never call pause() inside pcall or a table.sort comparison, and never
-- walk a shared table with pairs() across a pause (copy its keys first).
local _, ns = ...
ns = ns or {}

local floor = math.floor

ns.FRAME_MS = 3   -- time all jobs together may use in one frame

local clock
if GetTimePreciseSec then clock = function() return GetTimePreciseSec() * 1000 end
elseif debugprofilestop then clock = debugprofilestop
else clock = function() return os.clock() * 1000 end end
ns.Clock = clock

local function Seconds() return GetTime and GetTime() or clock() / 1000 end

local co_create, co_resume, co_status, co_yield = coroutine.create, coroutine.resume, coroutine.status, coroutine.yield
local jobs, byName, deadline, frame = {}, {}, 0, nil

function ns.NoPause() end

local function Pause()
  if clock() >= deadline then co_yield() end
end

-- Inside a job: do nothing for some seconds.
function ns.JobWait(seconds) co_yield(seconds) end

local function Remove(job)
  job.dead = true
  if byName[job.name] == job then byName[job.name] = nil end
  for i = 1, #jobs do if jobs[i] == job then table.remove(jobs, i) break end end
end

local function Resume(job)
  local ok, wait = co_resume(job.co, Pause)
  if not ok then
    Remove(job)
    if job.onFail then job.onFail() end
    local text = "ForeverHours (" .. job.name .. "): " .. tostring(wait)
    if geterrorhandler then geterrorhandler()(text) else error(text, 0) end
  elseif co_status(job.co) == "dead" then
    Remove(job)
  else
    job.wakeAt = type(wait) == "number" and Seconds() + wait or nil
  end
end

-- A window was just redrawn: that's enough work for this frame, jobs carry on in the next one.
local resting = false
function ns.RestJobs() resting = true end

-- One frame's worth of work. Jobs take turns at going first.
function ns.RunJobs()
  if resting then resting = false return end
  deadline = clock() + ns.FRAME_MS
  for _ = 1, #jobs do
    local job = jobs[1]
    if not job then break end
    table.remove(jobs, 1)
    jobs[#jobs + 1] = job
    if not job.wakeAt or Seconds() >= job.wakeAt then
      Resume(job)
      if clock() >= deadline then break end
    end
  end
  if #jobs == 0 and frame then frame:Hide() end
end

-- Start a job. One with the same name that is still running is dropped first. onFail runs if it breaks.
function ns.Job(name, fn, onFail)
  if byName[name] then Remove(byName[name]) end
  local job = { name = name, co = co_create(fn), onFail = onFail }
  jobs[#jobs + 1], byName[name] = job, job
  if CreateFrame then
    if not frame then
      frame = CreateFrame("Frame")
      frame:SetScript("OnUpdate", function() ns.RunJobs() end)
    end
    frame:Show()
  end
  return job
end

function ns.JobRunning(name) return byName[name] ~= nil end
function ns.CancelJob(name) if byName[name] then Remove(byName[name]) end end

-- Finish a job right now, however long it takes (only for logging out).
function ns.FinishJob(name)
  local job = byName[name]
  while job and not job.dead do
    deadline = math.huge
    Resume(job)
  end
end

-- The n items with the highest item[field], best first, without sorting the rest. Changes list. pause: in a job.
function ns.Best(list, n, field, pause)
  local function less(a, b) return a[field] > b[field] end
  if #list <= n then table.sort(list, less) return list end
  local heap = {}   -- worst of the best so far on top
  local function sink(i)
    local item, size = heap[i], #heap
    while true do
      local c = 2 * i
      if c > size then break end
      if c < size and heap[c + 1][field] < heap[c][field] then c = c + 1 end
      if heap[c][field] >= item[field] then break end
      heap[i] = heap[c]
      i = c
    end
    heap[i] = item
  end
  for i = 1, n do heap[i] = list[i] end
  for i = floor(n / 2), 1, -1 do sink(i) end
  for i = n + 1, #list do
    if pause then pause() end
    if list[i][field] > heap[1][field] then heap[1] = list[i] sink(1) end
  end
  table.sort(heap, less)
  return heap
end

-- Merge sort that can pause. less(a, b) as for table.sort; equal items keep their order.
function ns.Sort(list, less, pause)
  local n = #list
  if not pause or n < 200 then
    table.sort(list, less)
    return list
  end
  local from, to, width = list, {}, 1
  while width < n do
    for lo = 1, n, 2 * width do
      local mid, hi = math.min(lo + width, n + 1), math.min(lo + 2 * width, n + 1)
      local i, j = lo, mid
      for k = lo, hi - 1 do
        if i < mid and (j >= hi or not less(from[j], from[i])) then to[k] = from[i] i = i + 1
        else to[k] = from[j] j = j + 1 end
        if k % 64 == 0 then pause() end
      end
    end
    from, to, width = to, from, width * 2
  end
  if from ~= list then for i = 1, n do list[i] = from[i] end end
  return list
end

return ns
