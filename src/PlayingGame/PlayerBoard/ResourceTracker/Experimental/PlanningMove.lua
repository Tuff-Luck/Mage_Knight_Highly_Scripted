-- Independent Move roles and legal Cumbersome destinations. A source
-- first observed before combat remains ordinary Move until explicitly changed.
local M={}
function M.cumbersome(entry)
    if not entry or not entry.data or entry.hidden or not entry.settled or entry.noAttack then return false end
    local function eligible(e)
        local trait=e.data.cumbersome==true or (e.perks and e.perks.cumbersome==true)
        if not trait then return false end
        local base=e.data.attack or {}
        local override=e.perks and e.perks.attack or {}
        if type(override)~="table" then override={} end
        for _,kind in ipairs({"P","F","I","IF"}) do
            local values=override[kind] or base[kind]
            if type(values)=="table" and #values>0 then return true end
        end
        return false
    end
    if eligible(entry) then return true end
    for _,child in ipairs(entry.summoned or {}) do if eligible(child) then return true end end
    return false
end
function M.update(context,records,enemies)
    local roles=context.moveRoles or {}
    local current,combat,total={},{},0
    local inCombat=#enemies>0
    local combatTotal=0
    for _,record in ipairs(records or {}) do
        local amount=tonumber(record.resources and record.resources.move) or 0
        if not record.skipped and amount>0 then
            local role=roles[record.guid]
            if role~="combat" and role~="movement" then role=inCombat and "combat" or "movement" end
            current[record.guid]=role
            record.moveRole=role
            if role=="combat" then combatTotal=combatTotal+amount else total=total+amount end
            if inCombat or role=="combat" then combat[record.guid]=true end
        end
    end
    context.moveRoles=current
    context.moveRoleControls=combat
    return total,combatTotal
end
function M.toggle(context,guid)
    if context.phaseLock or not (context.moveRoleControls or {})[guid] then return false end
    local role=context.moveRoles and context.moveRoles[guid]
    if role~="combat" and role~="movement" then return false end
    context.moveRoles[guid]=role=="combat" and "movement" or "combat"
    if context.combatDraft then context.combatDraft.assignments[guid.."#move"]=nil end
    context.pendingTarget=nil
    context.openChoice=nil
    return true
end
return M
