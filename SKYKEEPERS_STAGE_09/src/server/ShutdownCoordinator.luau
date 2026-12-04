-- One owner for each closing task. Dependencies allow deterministic isolated tests.
local Coordinator={};Coordinator.__index=Coordinator
function Coordinator.new(data,spawn,wait,clock,emit)
 return setmetatable({data=data,spawn=spawn,wait=wait,clock=clock,emit=emit or function()end,operations=setmetatable({},{__mode='k'}),sequence=0,failures=0},Coordinator)
end
function Coordinator:request(player,reason)
 local existing=self.operations[player]
 if existing then self.emit('CLOSE_JOINED',existing.id,reason,existing.status,existing.diagnostic);return existing end
 self.sequence+=1
 local op={id=self.sequence,status='PENDING',reason=reason,diagnostic=self.data:diagnostic(player)};self.operations[player]=op
 self.emit('CLOSE_REQUESTED',op.id,reason,op.status,op.diagnostic)
 self.data:beginClose(player)
 self.spawn(function()
  self.emit('FINAL_SAVE_STARTED',op.id,reason,op.status,op.diagnostic)
  local success,result,detail=pcall(function() return self.data:close(player) end)
  op.status=success and result==true and 'SUCCEEDED' or 'FAILED_OR_UNCERTAIN'
  if op.status~='SUCCEEDED' then self.failures+=1 end
  op.detail=success and detail or 'internal-error'
  self.emit(op.status=='SUCCEEDED' and 'FINAL_SAVE_SUCCEEDED' or 'FINAL_SAVE_FAILED',op.id,reason,op.status,op.diagnostic)
  if op.status=='SUCCEEDED' and op.diagnostic.revision~=nil then self.emit('LOCK_RELEASED',op.id,reason,op.status,op.diagnostic) end
 end)
 return op
end
function Coordinator:waitFor(op,deadline)
 while op.status=='PENDING' and self.clock()<deadline do self.wait(.1) end
 if op.status=='PENDING' then return false,'TIMEOUT_UNCERTAIN' end
 return op.status=='SUCCEEDED',op.status
end
function Coordinator:shutdown(players,timeout)
 self.emit('SHUTDOWN_STARTED',0,'server','PENDING')
 for _,player in ipairs(players) do self:request(player,'BindToClose') end
 local deadline=self.clock()+timeout
 local pending,failed=0,0
 repeat
  pending=0;failed=self.failures
  for _,op in pairs(self.operations) do
   if op.status=='PENDING' then pending+=1 end
  end
  if pending>0 and self.clock()<deadline then self.wait(.1) end
 until pending==0 or self.clock()>=deadline
 local status=pending>0 and 'TIMEOUT_UNCERTAIN' or (failed>0 and 'FAILED_OR_UNCERTAIN' or 'SUCCEEDED')
 self.emit(pending>0 and 'SHUTDOWN_TIMEOUT' or 'SHUTDOWN_COMPLETED',0,'server',status)
 return status,pending,failed
end
return Coordinator
