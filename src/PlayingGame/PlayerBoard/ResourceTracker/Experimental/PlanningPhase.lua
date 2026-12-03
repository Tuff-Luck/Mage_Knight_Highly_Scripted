-- Conservative, reversible test lock. Never invokes the authoritative wound
-- ledger or commits physical wounds. Only plain Lua snapshots are retained.
local damage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.DamageCalculation").preparation(function() return nil end)
local targeting=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningTargets")
local M={}
function M.copy(value)
    if type(value)~="table" then return value end
    local out={}
    for key,item in pairs(value) do out[key]=M.copy(item) end
    return out
end
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for key,value in pairs(a) do if not equal(value,b[key]) then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
local function earlyFields(resources)
    local out={}
    for key,value in pairs(resources or {}) do
        if type(key)=="string" and type(value)=="number" and value~=0
            and (key:match("^block") or key:match("^ranged") or key:match("^siege")) then
            out[key]=value
        end
    end
    return out
end
function M.candidate(preview,result,combatDraft,damageDraft,units,heroArmour,epoch)
    if not preview or preview.deferred or not preview.damagePreview then return nil,"No supported fight" end
    if (result.unsupported or 0)>0 or result.partial~=nil or result.manaDeferred or result.unsettled
        or result.unitManaDeferred or preview.damagePreview.partial then return nil,"Partial or moving inputs" end
    if preview.group and (preview.group.rangeConflict or preview.group.attackConflict) then return nil,"Group conflict" end
    -- Effect intent is not yet transferred or frozen by the production
    -- commitment path. A preview with it is not a committable defence draft.
    for _,row in ipairs(preview.rows or {}) do
        if row.effect or row.family=="effect" then return nil,"Enemy effect draft only" end
    end
    local early,targets,enemies={},{},{}
    for _,record in ipairs(result.observed or {}) do
        local fields=earlyFields(record.resources)
        if record.moveRole=="combat" and record.resources then fields.move=record.resources.move end
        if record.influenceRole=="combat" and record.resources then fields.influence=record.resources.influence end
        if next(fields)~=nil then early[record.guid]=fields end
    end
    for _,row in ipairs(preview.rows or {}) do
        if row.target and (row.target.phase=="range" or row.target.phase=="block" or row.target.phase=="move" or row.target.phase=="influence") then
            targets[row.key]=row.target.key
        end
    end
    for i,enemy in ipairs(preview.enemies or {preview}) do
        if enemy.incomplete then return nil,"Partial enemy result" end
        if enemy.preview then return nil,"Leader preview only" end
        enemies[i]={guid=enemy.guid,armour=enemy.armour,range=enemy.range,
            bossLevel=enemy.bossLevel,bossRangeLevels=enemy.bossLevel and enemy.bossRangeLevels or nil,
            rangeDefeat=enemy.rangeDefeat==true,blocked=enemy.blocked==true,damage=enemy.damage}
    end
    local group={}
    for guid,chosen in pairs(combatDraft.group or {}) do if chosen then group[guid]=true end end
    return {epoch=epoch,early=early,earlyTargets=targets,enemies=enemies,group=group,
        units=M.copy(units),heroArmour=heroArmour,damageTargets=M.copy(damageDraft.targets or {}),
        outcome=damage.defenseOutcome(preview.damagePreview.items),
        damage=M.copy(preview.damagePreview)}
end
function M.check(lock,candidate)
    if not lock or not candidate then return false end
    for _,key in ipairs({"epoch","early","earlyTargets","enemies","group","units","heroArmour","damageTargets"}) do
        if not equal(lock[key],candidate[key]) then return false end
    end
    return damage.defenseOutcomeMatches(lock.outcome,candidate.damage.items)
end
function M.begin(candidate)
    if not candidate then return nil end
    return M.copy(candidate)
end
-- The regular Attack selector must never offer early-phase destinations.
-- Keep the original full rows available to the arrow projection.
function M.attackRows(preview)
    local rows={}
    for _,row in ipairs(preview and preview.rows or {}) do
        if row.family~="block" and row.family~="move" and row.family~="influence" and row.family~="effect" and (not row.target or row.target.phase~="range") then
            local copy=M.copy(row)
            copy.options={}
            for _,option in ipairs(row.options) do
                if not option.enemy or option.phase=="attack" then copy.options[#copy.options+1]=option end
            end
            if #copy.options>1 then rows[#rows+1]=copy end
        end
    end
    return rows
end
function M.targetLabel(rows,draft) return targeting.label(rows,draft) end
function M.clickTarget(rows,draft,button) return targeting.click(rows,draft,button) end
return M
