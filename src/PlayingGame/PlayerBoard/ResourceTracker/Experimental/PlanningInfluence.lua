-- Seat-owned Influence role; only an observed Psychic attack enables
-- a new combat choice. No diplomacy or other conversion receipts here.
local M={}
function M.psychic(entry)
    if not entry or not entry.data or entry.hidden or not entry.settled or entry.noAttack then return false end
    local printed=entry.data.attack
    local overrides=entry.perks and entry.perks.attack
    local values=(type(overrides)=="table" and overrides.M) or (type(printed)=="table" and printed.M)
    if type(values)=="table" and #values>0 then return true end
    for _,child in ipairs(entry.summoned or {}) do if M.psychic(child) then return true end end
    return false
end
function M.update(context,records,enemies)
    local roles=context.influenceRoles or {}
    local current,controls={},{}
    local available=false
    for _,entry in ipairs(enemies) do if M.psychic(entry) then available=true break end end
    local interaction,combat=0,0
    for _,record in ipairs(records or {}) do
        local amount=tonumber(record.resources and record.resources.influence) or 0
        if not record.skipped and amount>0 then
            local role=roles[record.guid]
            if role~="combat" and role~="interaction" then role=available and "combat" or "interaction" end
            current[record.guid]=role
            record.influenceRole=role
            if role=="combat" then combat=combat+amount else interaction=interaction+amount end
            if available or role=="combat" then controls[record.guid]=true end
        end
    end
    context.influenceRoles=current
    context.influenceRoleControls=controls
    return interaction,combat
end
function M.toggle(context,guid)
    if context.phaseLock or not (context.influenceRoleControls or {})[guid] then return false end
    local role=context.influenceRoles and context.influenceRoles[guid]
    if role~="combat" and role~="interaction" then return false end
    context.influenceRoles[guid]=role=="combat" and "interaction" or "combat"
    if context.combatDraft and context.combatDraft.assignments then context.combatDraft.assignments[guid.."#influence"]=nil end
    context.pendingTarget=nil
    context.openChoice=nil
    return true
end
return M
