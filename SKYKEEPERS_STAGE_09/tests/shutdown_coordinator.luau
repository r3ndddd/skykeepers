-- Deterministic scheduler; all storage is an isolated in-memory mock.
local Core=require('../prototype/ProfileCore')
local Service=require('../src/server/PlayerDataService')
local Coordinator=require('../src/server/ShutdownCoordinator')
local Mock=require('./mock_store')
local total,passed=0,0
local latestFixture=nil
local function test(name,fn)
 latestFixture=nil;total+=1;local ok,err=pcall(fn)
 if ok then passed+=1;print('PASS '..name) else print('FAIL '..name..' '..tostring(err)) end
 local f=latestFixture
 if f then
  for index,entry in ipairs(f.tracked) do
   local diag=f.service:diagnostic(entry.player);local record=f.db.data['user_'..tostring(entry.player.UserId)]
   print(('TRACE case=%s profile=test-%d initial=0/0 state=%s revision=%s cloudRevision=%s owner=%s lock=%s cloud=%s/%s writes=%d events=%s'):format(name,index,tostring(diag.state),tostring(diag.revision or '-'),tostring(record and record.Revision or '-'),entry.owner,tostring(record and record.Lock~=nil),tostring(record and record.Profile.Inventory.Cloudwood or '-'),tostring(record and record.Profile.SkyCoins or '-'),f.proxy.writes,table.concat(f.events,',')))
  end
 end
end
local function fixture()
 local db=Mock.new();local now=1000;local current=0;local tasks={};local events={};local tracked={};local proxy={pause=false,fail=0,after=false,writes=0}
 function proxy:UpdateAsync(key,fn)
  if self.pause then coroutine.yield('io') end
  if self.fail>0 then self.fail-=1;error('injected') end
  local result=db:UpdateAsync(key,fn);self.writes+=result and 1 or 0
  if self.after then self.after=false;error('committed-without-response') end
  return result
 end
 local function wait() now+=.1;if coroutine.running() then coroutine.yield('wait') end end
 local service=Service.new(Core,proxy,function()return math.floor(now)end,wait,function()current+=1;return 'owner-'..current end)
 local function spawn(fn)local co=coroutine.create(fn);table.insert(tasks,co);local ok,err=coroutine.resume(co);assert(ok,err)end
 local c=Coordinator.new(service,spawn,wait,function()return now end,function(e,id,reason,status) table.insert(events,e..':'..status) end)
 local function player(id)local p={UserId=id};assert(service:load(p));table.insert(tracked,{player=p,owner=service:diagnostic(p).owner});return p end
 local function run(co,limit)for _=1,limit or 100 do if coroutine.status(co)=='dead' then return end;local ok,err=coroutine.resume(co);assert(ok,err) end end
 local function drain()for _,co in ipairs(tasks) do run(co) end end
 local f={db=db,proxy=proxy,service=service,c=c,player=player,tasks=tasks,run=run,drain=drain,events=events,tracked=tracked};latestFixture=f;return f
end
test('A removal completes before shutdown',function()local f=fixture();local p=f.player(1);local op=f.c:request(p,'remove');assert(op.status=='SUCCEEDED');local status=f.c:shutdown({},2);assert(status=='SUCCEEDED')end)
test('B shutdown waits already running removal',function()local f=fixture();local p=f.player(2);f.proxy.pause=true;local op=f.c:request(p,'remove');assert(op.status=='PENDING');local co=coroutine.create(function()return f.c:shutdown({},10)end);assert(coroutine.resume(co));f.proxy.pause=false;f.drain();local ok,status=coroutine.resume(co);assert(ok and status=='SUCCEEDED' and op.status=='SUCCEEDED')end)
test('C removal joins shutdown request',function()local f=fixture();local p=f.player(3);f.proxy.pause=true;local co=coroutine.create(function()return f.c:shutdown({p},10)end);assert(coroutine.resume(co));local op=f.c:request(p,'remove');assert(op==f.c.operations[p]);f.proxy.pause=false;f.drain();local ok,status=coroutine.resume(co);assert(ok and status=='SUCCEEDED')end)
test('D autosave followed by final snapshot',function()local f=fixture();local p=f.player(4);assert(f.service:award(p,'Cloudwood'));f.proxy.pause=true;local auto=coroutine.create(function()return f.service:save(p,false)end);assert(coroutine.resume(auto));local op=f.c:request(p,'remove');assert(op.status=='PENDING');f.proxy.pause=false;assert(coroutine.resume(auto));f.drain();assert(op.status=='SUCCEEDED' and f.db.data.user_4.Profile.Inventory.Cloudwood==1 and f.db.data.user_4.Lock==nil)end)
test('E duplicate close joins once',function()local f=fixture();local p=f.player(5);f.proxy.pause=true;local first=f.c:request(p,'remove');local second=f.c:request(p,'shutdown');assert(first==second and #f.tasks==1);f.proxy.pause=false;f.drain();assert(first.status=='SUCCEEDED' and f.proxy.writes==2)end)
test('F delayed update tracked',function()local f=fixture();local p=f.player(6);f.proxy.pause=true;local op=f.c:request(p,'remove');assert(op.status=='PENDING' and f.db.data.user_6.Lock~=nil);f.proxy.pause=false;f.drain();assert(op.status=='SUCCEEDED' and f.db.data.user_6.Lock==nil)end)
test('G write errors remain failures',function()local f=fixture();local p=f.player(7);f.proxy.fail=3;local op=f.c:request(p,'remove');f.drain();assert(op.status=='FAILED_OR_UNCERTAIN' and f.db.data.user_7.Lock~=nil)end)
test('H lost acknowledgement is not success',function()local f=fixture();local p=f.player(8);assert(f.service:award(p,'Cloudwood'));f.proxy.after=true;local op=f.c:request(p,'remove');f.drain();assert(op.status=='FAILED_OR_UNCERTAIN' and f.db.data.user_8.Profile.Inventory.Cloudwood==1 and f.db.data.user_8.Lock==nil)end)
test('I sale before closing is saved together',function()local f=fixture();local p=f.player(9);assert(f.service:award(p,'Cloudwood'));assert(f.service:sell(p,'Cloudwood',1,5));assert(f.service:diagnostic(p).revision==2);local op=f.c:request(p,'remove');assert(op.status=='SUCCEEDED');local record=f.db.data.user_9;assert(record.Revision==2 and record.Profile.Inventory.Cloudwood==0 and record.Profile.SkyCoins==5 and record.Lock==nil)end)
test('J sale after close start rejected',function()local f=fixture();local p=f.player(10);assert(f.service:award(p,'Cloudwood'));f.proxy.pause=true;local op=f.c:request(p,'remove');assert(not f.service:sell(p,'Cloudwood',1,5));f.proxy.pause=false;f.drain();assert(op.status=='SUCCEEDED' and f.db.data.user_10.Profile.Inventory.Cloudwood==1 and f.db.data.user_10.Profile.SkyCoins==0)end)
test('K multiple players close independently',function()local f=fixture();local p=f.player(11);local q=f.player(12);assert(f.service:award(p,'Cloudwood'));local status=f.c:shutdown({p,q},10);assert(status=='SUCCEEDED' and f.db.data.user_11.Profile.Inventory.Cloudwood==1 and f.db.data.user_12.Profile.Inventory.Cloudwood==0 and f.db.data.user_11.Lock==nil and f.db.data.user_12.Lock==nil)end)
test('L deadline reports uncertain',function()local f=fixture();local p=f.player(13);f.proxy.pause=true;local op=f.c:request(p,'remove');local co=coroutine.create(function()return f.c:shutdown({},.3)end);f.run(co,20);assert(coroutine.status(co)=='dead' and op.status=='PENDING' and table.concat(f.events,'|'):find('SHUTDOWN_TIMEOUT:TIMEOUT_UNCERTAIN',1,true))end)
test('stale revision is rejected',function()local p=Core.newProfile();local record=Core.acquire(nil,'owner',1000,900);record.Revision=2;assert(Core.save(record,'owner',1001,900,p,false,1)==nil)end)
print(('TOTAL %d PASS %d FAIL %d'):format(total,passed,total-passed));assert(total==passed)
