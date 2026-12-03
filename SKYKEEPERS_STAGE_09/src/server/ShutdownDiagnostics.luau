-- No player identifiers, profile contents, credentials, or datastore keys.
local runId=game:GetService('HttpService'):GenerateGUID(false)
local D={}
function D.emit(event,id,reason,status,meta)
 print(('[SK09_SHUTDOWN] run=%s event=%s profile=%s revision=%s owner=%s reason=%s status=%s time=%.3f'):format(runId,event,tostring(id or '-'),tostring(meta and meta.revision or '-'),tostring(meta and meta.owner or '-'),tostring(reason or '-'),tostring(status or '-'),os.clock()))
end
return D
