-- One frame loop for the whole script. Features register named jobs instead of making their own connections:
--   Scheduler.render(name, fn, hz)    RenderStepped, optionally throttled to hz
--   Scheduler.heartbeat(name, fn, hz) Heartbeat, optionally throttled
--   Scheduler.camera(name, fn)        after the game's camera (RenderPriority.Camera + 1): for anything that writes the camera
-- Every job runs in a pcall (one broken job never stops the rest), its cost is averaged, and the first error of each kind is warned once.
-- Scheduler.report() lists the jobs by cost for the Performance panel.
local RunService = game:GetService("RunService")

local Scheduler = {}
local lists = { render = {}, heartbeat = {}, camera = {} }
local conns = {}
local BIND = "ScrdsxFlingCam"

local function add(kind, name, fn, hz)
	local job = { name = name, fn = fn, hz = hz, last = 0, ms = 0, err = nil, kind = kind }
	table.insert(lists[kind], job)
	return job
end
function Scheduler.render(name, fn, hz) return add("render", name, fn, hz) end
function Scheduler.heartbeat(name, fn, hz) return add("heartbeat", name, fn, hz) end
function Scheduler.camera(name, fn) return add("camera", name, fn) end

local function run(list, frameDt)
	local now = os.clock()
	for i = 1, #list do
		local job = list[i]
		local due = not job.hz or (now - job.last) >= 1 / job.hz
		if due then
			local dt = job.hz and math.min(now - job.last, 0.5) or frameDt
			job.last = now
			local t0 = os.clock()
			local ok, err = pcall(job.fn, dt)
			job.ms = job.ms * 0.92 + (os.clock() - t0) * 1000 * 0.08
			if not ok and job.err ~= tostring(err) then
				job.err = tostring(err)
				warn("[Scrdsx Fling] " .. job.name .. ": " .. job.err)
			end
		end
	end
end

function Scheduler.start()
	if #conns > 0 then return end
	conns[1] = RunService.RenderStepped:Connect(function(dt) run(lists.render, dt) end)
	conns[2] = RunService.Heartbeat:Connect(function(dt) run(lists.heartbeat, dt) end)
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, function(dt) run(lists.camera, dt) end)
end

function Scheduler.stop()
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	table.clear(conns)
	pcall(function() RunService:UnbindFromRenderStep(BIND) end)
	for _, l in pairs(lists) do table.clear(l) end
end

-- { {name, kind, ms, hz, err}, ... } most expensive first
function Scheduler.report()
	local out = {}
	for _, l in pairs(lists) do
		for _, j in ipairs(l) do out[#out + 1] = j end
	end
	table.sort(out, function(a, b) return a.ms > b.ms end)
	return out
end

function Scheduler.totalMs()
	local t = 0
	for _, l in pairs(lists) do for _, j in ipairs(l) do t = t + j.ms end end
	return t
end

return Scheduler
