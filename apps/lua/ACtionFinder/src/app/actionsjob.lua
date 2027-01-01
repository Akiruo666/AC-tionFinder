-- AC-tionFinder: Overtakes, battles and stunts of the replay that plays (0.43).
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua. Load order: see MODULES in ACtionFinder.lua.
-- The work itself is in src/actions.lua (pure Lua, tested outside the game); this part feeds it
-- the replay data of the lap job and runs it in slices of ACTIONS_BUDGET_S per frame.

return function(App)
setfenv(1, App)

actionsData = { state = 'none', percent = 0, result = nil, message = nil, workS = 0, startedAt = nil }
actionsJob = nil
ACTIONS_BUDGET_S = 0.004

function resetActions()
  actionsJob = nil
  actionsData = { state = 'none', percent = 0, result = nil, message = nil, workS = 0, startedAt = nil }
end

-- Started when the lap job is ready (src/app/replay.lua).
function startActionsJob()
  resetActions()
  if not Actions then
    actionsData.state, actionsData.message = 'failed', 'The module src/actions.lua could not be loaded: '
      .. tostring(ActionsError)
    return
  end
  local positions = lapData.positions
  if not positions or not lapData.sampleS then
    actionsData.state, actionsData.message = 'failed', 'No positions from the replay file.'
    return
  end
  local lengthM = field(sim, 'trackLengthM') or 0
  if lengthM <= 0 then
    actionsData.state, actionsData.message = 'failed', 'This track has no AI line length: overtakes and battles cannot be found.'
    return
  end
  local ctx = { count = lapData.count, sampleS = lapData.sampleS, lengthM = lengthM, exactProgress = true, cars = {} }
  if lapData.startFrame and lapData.step then ctx.startSample = math.floor(lapData.startFrame / lapData.step) end
  local n = 0
  for index, prog in pairs(lapData.progress) do
    local c = positions.cars[index]
    if c then
      ctx.cars[index] = { prog = prog, x = c.x, y = c.y, z = c.z, speed = c.speed, brake = c.brake, dirt = c.dirt,
        air = c.air, tilt = c.tilt, breaks = lapData.breaks and lapData.breaks[index] or {} }
      n = n + 1
    end
  end
  if n < 1 then
    actionsData.state, actionsData.message = 'failed', 'No cars with positions.'
    return
  end
  ctx.yield = function() if clock() > actionsData.deadline then coroutine.yield() end end
  ctx.onProgress = function(fraction) actionsData.percent = math.max(actionsData.percent, fraction * 100) end
  actionsData.state, actionsData.startedAt, actionsData.cars = 'computing', clock(), n
  actionsData.noWheelLoad = true
  for _, c in pairs(ctx.cars) do if c.air then actionsData.noWheelLoad = false end end
  actionsJob = coroutine.create(function()
    actionsData.result = Actions.findAll(ctx)
    actionsData.percent = 100
    actionsData.state = 'ready'
    actionsData.message = string.format('%d overtakes, %d battles, %d stunts (%.1f s of work).',
      #actionsData.result.overtakes, #actionsData.result.battles, #actionsData.result.stunts, actionsData.workS)
  end)
end

function runActionsJob()
  if not actionsJob then return end
  local t0 = clock()
  actionsData.deadline = t0 + ACTIONS_BUDGET_S
  local ok, err = coroutine.resume(actionsJob)
  actionsData.workS = actionsData.workS + (clock() - t0)
  if not ok then
    actionsData.state, actionsData.message = 'failed', 'Finding the overtakes and battles failed: ' .. tostring(err)
    actionsJob = nil
  elseif coroutine.status(actionsJob) == 'dead' then
    actionsJob = nil
  end
end

end
