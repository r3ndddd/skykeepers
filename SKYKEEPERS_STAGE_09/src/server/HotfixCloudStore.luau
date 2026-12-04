-- Dedicated hotfix datastore: never uses the earlier evidence store.
local Adapter={}
function Adapter.open(expectedUniverseId)
 assert(expectedUniverseId==10779228953 and game.GameId==expectedUniverseId,'hotfix test universe mismatch')
 local service=game:GetService('DataStoreService')
 local store=service:GetDataStore('SK09_SHUTDOWN_HOTFIX_V1')
 local proxy={}
 function proxy:UpdateAsync(key,transform)
  assert(type(key)=='string' and (key:match('^user_%d+$') or key:match('^user_%-%d+$')),'invalid test key')
  return store:UpdateAsync('hotfix_'..key,function(value,keyInfo)
   local nextValue=transform(value)
   if nextValue==nil then return nil end
   return nextValue,keyInfo and keyInfo:GetUserIds() or {},keyInfo and keyInfo:GetMetadata() or {}
  end)
 end
 local function budget()
  return service:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardRead)>0 and service:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardWrite)>0
 end
 return proxy,budget
end
return Adapter
