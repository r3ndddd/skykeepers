-- Stage 0.9: injected backing store. Not enabled for a real DataStore.
local Service = {}
Service.__index = Service
local states=setmetatable({},{__mode="k"})
local outcomes=setmetatable({},{__mode="k"})
local MAX = 9007199254740991
local function integer(n) return type(n)=="number" and n==n and n>=0 and n<=MAX and n%1==0 end
function Service.new(core, store, clock, wait, newOwner, budget, emit)
 local self=setmetatable({core=core,store=store,clock=clock,wait=wait,newOwner=newOwner,budget=budget or function() return true end,emit=emit},Service)
 states[self]={};outcomes[self]=setmetatable({},{__mode="k"});return self
end
function Service:_trace(event,s,reason,status)
 if self.emit then pcall(self.emit,event,s and s.owner or '-',reason,status,{owner=s and s.owner,revision=s and s.revision}) end
end
function Service:_update(key, transform)
 for attempt=1,3 do
  local budgetOk,available=pcall(self.budget)
  if budgetOk and available then
   local ok,result=pcall(function() return self.store:UpdateAsync(key,transform) end)
   if ok then return true,result end
  end
  if attempt<3 then self.wait(attempt) end
 end
 return false,nil
end
function Service:load(player)
 if not player then return false,"player" end
 local userId=player.UserId
 if type(userId)~="number" or userId~=userId or userId==0 or userId%1~=0 or userId>MAX or userId < -MAX or states[self][player] then return false,"player" end
 outcomes[self][player]=nil
 local s={state="LOADING",loading=true,owner=self.newOwner(),key="user_"..tostring(player.UserId)}; states[self][player]=s
 self:_trace('PROFILE_LOAD_STARTED',s,'load','PENDING')
 local ok,record=self:_update(s.key,function(old) return self.core.acquire(old,s.owner,self.clock(),900) end)
 if s.state~="LOADING" then
  local released=ok and not record
  if ok and record then local releaseOk,value=self:_update(s.key,function(old) return self.core.save(old,s.owner,self.clock(),900,record.Profile,true) end);released=releaseOk and value~=nil end
  s.cancelReleased=released;s.loading=false;outcomes[self][player]=released
  states[self][player]=nil; return false,"cancelled"
 end
 s.loading=false
 if not ok or not record then s.state="BLOCKED";self:_trace('PROFILE_LOAD_FAILED',s,'load','FAILED_OR_UNCERTAIN'); return false,"load-failed" end
 s.profile=self.core.copy(record.Profile);s.expires=record.Lock.ExpiresAt;s.state="ACTIVE";s.revision=record.Revision or 0;s.savedRevision=s.revision
 self:_trace('PROFILE_LOAD_SUCCEEDED',s,'load','SUCCEEDED')
 return true
end
function Service:active(player)
 local s=states[self][player]
 if s and s.state=="ACTIVE" and self.clock()<s.expires-30 then return true end
 if s and s.state=="ACTIVE" then s.state="BLOCKED" end
 return false
end
function Service:diagnostic(player)
 local s=states[self][player]
 if not s then return {state='RELEASED'} end
 return {state=s.state,revision=s.revision or 0,savedRevision=s.savedRevision or 0,owner=s.owner}
end
function Service:snapshot(player)
 if not self:active(player) then return nil end
 return self.core.copy(states[self][player].profile)
end
function Service:award(player,id)
 if not self:active(player) then return false end
 if type(id)~="string" then return false end
 local s=states[self][player];local p=s.profile;local amount=p.Inventory[id]
 if not integer(amount) or amount>=MAX then return false end
 p.Inventory[id]=amount+1;s.revision+=1;self:_trace('PROFILE_DIRTY',s,'gather','LOCAL_ONLY');return true
end
function Service:sell(player,id,quantity,price)
 if not self:active(player) then return false,"inactive" end
 if type(id)~="string" then return false,"resource" end
 local s=states[self][player];local p=s.profile;local count=p.Inventory[id]
 if not integer(count) or not integer(p.SkyCoins) or not integer(price) or price==0 then return false,"resource" end
 if quantity=="all" then quantity=count end
 if not integer(quantity) or quantity==0 then return false,"quantity" end
 if quantity>count then return false,"insufficient" end
 if quantity>math.floor((MAX-p.SkyCoins)/price) then return false,"overflow" end
 local earned=quantity*price
 p.Inventory[id]=count-quantity;p.SkyCoins+=earned;s.revision+=1
 self:_trace('PROFILE_DIRTY',s,'sale','LOCAL_ONLY')
 return true,{id=id,quantity=quantity,earned=earned,balance=p.SkyCoins,remaining=p.Inventory[id]}
end
function Service:save(player,release)
 local s=states[self][player]
 if not s or (s.state~="ACTIVE" and s.state~="CLOSING") then return false,"inactive" end
 if not release and s.state~="ACTIVE" then return false,"inactive" end
 if s.state=="ACTIVE" and not self:active(player) then return false,"expired" end
 if release then s.state="CLOSING" else s.state="SAVING" end
 local snapshot=self.core.copy(s.profile);local revision=s.revision
 if not release then self:_trace('AUTOSAVE_STARTED',s,'autosave','PENDING') end
 local ok,record=self:_update(s.key,function(old) return self.core.save(old,s.owner,self.clock(),900,snapshot,release,revision) end)
 if not ok or not record then s.state="BLOCKED";if not release then self:_trace('AUTOSAVE_FAILED',s,'autosave','FAILED_OR_UNCERTAIN') end;return false,"save-failed-or-lock-lost" end
 s.savedRevision=revision
 if not release then self:_trace('AUTOSAVE_SUCCEEDED',s,'autosave','SUCCEEDED') end
 if release then
  s.state="RELEASED";outcomes[self][player]=true;states[self][player]=nil
 else
  s.expires=record.Lock.ExpiresAt;s.state=s.closeRequested and "CLOSING" or "ACTIVE"
  -- A close that timed out cannot report success retroactively. If this
  -- in-flight autosave eventually finishes, nevertheless release its lock
  -- with the same snapshot rather than retaining the departed session.
  if s.closeTimedOut then
   self:_trace('FINAL_SAVE_STARTED',s,'late-autosave','PENDING')
   local released,reason=self:save(player,true)
   self:_trace(released and 'FINAL_SAVE_SUCCEEDED' or 'FINAL_SAVE_FAILED',s,'late-autosave',released and 'SUCCEEDED' or 'FAILED_OR_UNCERTAIN')
   if released then self:_trace('LOCK_RELEASED',s,'late-autosave','SUCCEEDED') end
   if not released then return false,reason end
  end
 end
 return true
end
function Service:beginClose(player)
 local s=states[self][player];if not s then return end
 if s.state=="LOADING" or s.state=="ACTIVE" then s.state="CLOSING" elseif s.state=="SAVING" then s.closeRequested=true end
end
function Service:close(player)
 local s=states[self][player];if not s then local result=outcomes[self][player];if result~=nil then return result end;return true end
 if s.closeBusy then
  for _=1,250 do if s.closeDone then return s.closeResult end;self.wait(.1) end
  return false,"close-timeout-uncertain"
 end
 s.closeBusy=true
 self:beginClose(player)
 if s.loading then
  for _=1,250 do if not s.loading then break end;self.wait(.1) end
  local ok=not s.loading and s.cancelReleased==true
  s.closeDone=true;s.closeResult=ok
  if ok then return true end
  return false,"load-close-uncertain"
 end
 if s.state=="SAVING" then
  s.closeRequested=true
  for _=1,250 do if s.state~="SAVING" then break end;self.wait(.1) end
  if s.state=="SAVING" then s.closeTimedOut=true;s.closeDone=true;s.closeResult=false;return false,"save-timeout-uncertain" end
 end
 if s.state=="ACTIVE" then s.state="CLOSING" end
 if s.state=="CLOSING" then local ok,reason=self:save(player,true);s.closeDone=true;s.closeResult=ok;return ok,reason end
 if s.state=="BLOCKED" then outcomes[self][player]=false;states[self][player]=nil end
 s.closeDone=true;s.closeResult=false
 return false
end
return Service
