-- Independent Move roles and legal Cumbersome destinations. A source
-- first observed before combat remains ordinary Move until explicitly changed.
local M={}
function M.cumbersome(entry)
    return entry and entry.data and (entry.data.cumbersome==true or
        (entry.perks and entry.perks.cumbersome==true)) and not entry.hidden and entry.settled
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
