-- Isolated shutdown harness. It does not register or prove Roblox BindToClose.
local Core=require('../prototype/ProfileCore')
local Service=require('../src/server/PlayerDataService')
local Mock=require('../src/server/MockDataStore')
local storage=Mock.new()
local events={}
local pause=false
local proxy={}
function proxy:UpdateAsync(key,fn)
 if pause then table.insert(events,'save-waiting');coroutine.yield('pending-save') end
 local result=storage:UpdateAsync(key,fn)
 table.insert(events,'write-complete')
 return result
end
local service=Service.new(Core,proxy,function()return 1000 end,function()coroutine.yield('close-wait')end,function()return 'test-only-owner' end)
local p={UserId=90001}
assert(service:load(p));assert(service:award(p,'Cloudwood'))
pause=true
local save=coroutine.create(function()return service:save(p,false)end)
local ok,event=coroutine.resume(save);assert(ok and event=='pending-save')
local close=coroutine.create(function()table.insert(events,'close-enter');local result=service:close(p);table.insert(events,'close-complete');return result end)
ok,event=coroutine.resume(close);assert(ok and event=='close-wait')
assert(not service:award(p,'Cloudwood'))
pause=false;ok,event=coroutine.resume(save);assert(ok and event==true)
ok,event=coroutine.resume(close);assert(ok and event==true)
local record=storage.data.user_90001
assert(record.Profile.Inventory.Cloudwood==1 and record.Lock==nil)
print('PASS pending save is observed')
print('PASS close waits for pending save')
print('PASS mutation rejected during save/close')
print('PASS final snapshot saved and lock released')
print('EVENTS '..table.concat(events,','))
print('TOTAL 4 PASS / 0 FAIL; HARNESS ONLY: no Roblox BindToClose invoked')
