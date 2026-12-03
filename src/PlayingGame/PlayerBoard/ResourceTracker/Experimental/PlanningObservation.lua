-- Recover known released play sources above the shallow trigger.
-- Mana membership is authoritative: only current zone objects can pay.
local M={}
function M.remember(context,obj,deps)
    if not obj or not obj.guid then return end
    local kind=deps.kind(obj)
    if kind=="card" or kind=="skill" or kind=="wound" or kind=="factionReward"
        or kind=="puppet" or deps.enemy(obj) then
        context.playCandidates=context.playCandidates or {}
        context.playCandidates[obj.guid]=true
    end
end
function M.objects(context,zone,deps)
    local objects,seen={},{}
    for _,obj in ipairs(zone.getObjects()) do
        if obj.guid and not seen[obj.guid] then
            seen[obj.guid]=true
            objects[#objects+1]=obj
            M.remember(context,obj,deps)
        end
    end
    for guid in pairs(context.playCandidates or {}) do
        if not seen[guid] then
            local obj=deps.getObject(guid)
            if not obj or (obj.isDestroyed and obj.isDestroyed()) then
                context.playCandidates[guid]=nil
            elseif deps.inside(obj,zone) then
                if deps.ready(obj) and deps.kind(obj)~="mana" then objects[#objects+1]=obj end
            else
                context.playCandidates[guid]=nil
            end
        end
    end
    return objects
end
return M
