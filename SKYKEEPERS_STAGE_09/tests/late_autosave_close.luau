-- A close may time out while an autosave is still inside UpdateAsync.
local Core = require('../prototype/ProfileCore')
local Data = require('../src/server/PlayerDataService')
local Mock = require('../src/server/MockDataStore')
local backing = Mock.new()
local pause = false
local releases = 0
local proxy = {}
function proxy:UpdateAsync(key, transform)
 if pause then pause = false; coroutine.yield('pending-autosave') end
 local before = backing.data[key]
 local result = backing:UpdateAsync(key, transform)
 if before and before.Lock and result and not result.Lock then releases += 1 end
 return result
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
assert(releases == 1, 'late final lock release did not occur exactly once')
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

-- A delayed older owner must not overwrite a newer owner/revision.
local store3 = Mock.new()
local paused3 = false
local proxy3 = {}
function proxy3:UpdateAsync(key, transform)
 if paused3 then paused3 = false; coroutine.yield('pending-autosave') end
 return store3:UpdateAsync(key, transform)
end
local service3 = Data.new(Core, proxy3, function() return 1000 end,
 function() coroutine.yield('wait') end, function() return 'stale-owner' end)
local player3 = {UserId = 9997}
assert(service3:load(player3) and service3:award(player3, 'Cloudwood'))
paused3 = true
local saving3 = coroutine.create(function() return service3:save(player3, false) end)
assert(coroutine.resume(saving3))
local closing3 = coroutine.create(function() return service3:close(player3) end)
while coroutine.status(closing3) ~= 'dead' do assert(coroutine.resume(closing3)) end
local newer = store3.data.user_9997
newer.Lock = {Owner = 'new-owner', ExpiresAt = 1900}
newer.Revision = 2
newer.Profile.SkyCoins = 20
local resumed3, result3 = coroutine.resume(saving3)
assert(resumed3 and result3 == false)
assert(store3.data.user_9997.Lock.Owner == 'new-owner' and store3.data.user_9997.Revision == 2)
assert(store3.data.user_9997.Profile.SkyCoins == 20 and service3:diagnostic(player3).state == 'BLOCKED')
print('PASS delayed stale owner cannot overwrite newer profile')
