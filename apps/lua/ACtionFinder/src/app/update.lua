-- AC-tionFinder: What runs every frame (script.update).
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- update

wasReplay = false

function script.update(dt)
  simClock = simClock + (field(sim, 'dt') or dt or 0)
  checkSession()
  local replay = replayActive()
  if replay ~= wasReplay then
    wasReplay = replay
    resetTracking()
    if replay then
      if rf.source ~= 'chosen by hand' then findReplay() end
      readReplay()                     -- laps from the file (SPEC 4)
    else
      lapJob, lapData.state, lapData.progress = nil, 'none', {}
      resetActions()
    end
  end
  runLapJob()
  if not lapJob then runActionsJob() end
  checkJump()
  updateTower()
  local now = clock()
  if now - cls.updated >= 0.1 then
    cls.updated = now
    local ok, err = pcall(updateClassification)
    if not ok then notice = 'Classification failed: ' .. tostring(err) end
  end
end

end
