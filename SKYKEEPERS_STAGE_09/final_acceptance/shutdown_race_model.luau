-- Scheduling model of ResourceService's current removal/close coordination.
-- Does not call Roblox BindToClose and does not prove Studio actually used this ordering.
local active={ player=true }
local closeInFlight=false
local remover=coroutine.create(function()
 active.player=nil -- mirrors inventory:leave in PlayerRemoving
 closeInFlight=true
 coroutine.yield() -- models a yielding DataStore write in data:close
 closeInFlight=false
end)
assert(coroutine.resume(remover))
local trackedByShutdown=0
for _ in pairs(active) do trackedByShutdown+=1 end
assert(closeInFlight and trackedByShutdown==0)
print('OBSERVED MODEL: PlayerRemoving save is in flight, BindToClose would track 0 active sessions')
print('RISK CONFIRMED IN MODEL: shutdown coordinator cannot wait for this in-flight operation')
assert(coroutine.resume(remover))
