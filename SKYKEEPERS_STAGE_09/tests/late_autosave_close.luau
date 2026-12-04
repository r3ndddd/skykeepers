-- A close may time out while an autosave is still inside UpdateAsync.
local Core = require('../prototype/ProfileCore')
local Data = require('../src/server/PlayerDataService')
local Mock = require('../src/server/MockDataStore')
local backing = Mock.new()
local pause = false
local proxy = {}
function proxy:UpdateAsync(key, transform)
 if pause then pause = false; coroutine.yield('pending-autosave') end
 return backing:UpdateAsync(key, transform)
end
local service = Data.new(Core, proxy, function() return 1000 end,
 function() coroutine.yield('waiting-close') end, function() return 'late-owner' end)
local player = {UserId = 9999}
assert(service:load(player) and service:award(player, 'Cloudwood'))
pause = true
local saving = coroutine.create(function() return service:save(player, false) end)
local ok, phase = coroutine.resume(saving)
assert(ok and phase == 'pending-autosave')
local closing = coroutine.create(function() return service:close(player) end)
while coroutine.status(closing) ~= 'dead' do
 local resumed, value = coroutine.resume(closing)
 assert(resumed, value)
 if coroutine.status(closing) == 'dead' then assert(value == false) end
end
assert(service:diagnostic(player).state == 'SAVING')
local resumed, result = coroutine.resume(saving)
assert(resumed and result, 'late autosave/final release failed')
assert(backing.data.user_9999.Profile.Inventory.Cloudwood == 1)
assert(backing.data.user_9999.Lock == nil, 'late autosave left lock held')
assert(service:diagnostic(player).state == 'RELEASED', 'late autosave left session retained')
print('PASS late autosave after close timeout releases session')

local store2 = Mock.new()
local paused2, failRelease = false, false
local proxy2 = {}
function proxy2:UpdateAsync(key, transform)
 if paused2 then paused2 = false; coroutine.yield('pending-autosave'); failRelease = true
 elseif failRelease then error('injected final write failure') end
 return store2:UpdateAsync(key, transform)
end
local service2 = Data.new(Core, proxy2, function() return 1000 end,
 function() coroutine.yield('wait') end, function() return 'failure-owner' end)
local player2 = {UserId = 9998}
assert(service2:load(player2) and service2:award(player2, 'Cloudwood'))
paused2 = true
local saving2 = coroutine.create(function() return service2:save(player2, false) end)
assert(coroutine.resume(saving2))
local closing2 = coroutine.create(function() return service2:close(player2) end)
while coroutine.status(closing2) ~= 'dead' do assert(coroutine.resume(closing2)) end
local last
while coroutine.status(saving2) ~= 'dead' do
 local resumed2, result2 = coroutine.resume(saving2)
 assert(resumed2, result2); last = result2
end
assert(last == false, 'failed late release was reported as success')
assert(service2:diagnostic(player2).state == 'BLOCKED')
assert(store2.data.user_9998.Lock ~= nil)
print('PASS late final failure remains blocked and uncertain')
