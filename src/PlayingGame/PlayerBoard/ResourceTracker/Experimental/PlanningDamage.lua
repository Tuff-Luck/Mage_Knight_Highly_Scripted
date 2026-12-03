-- Damage drafts contain GUIDs and ordered choices only. The shared production
-- resolver performs the arithmetic; this adapter never applies wounds.
local damage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.DamageCalculation")
local consequences=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConsequences")
local M={}
local resistKeys={Physical="P",Fire="F",Ice="I"}
function M.heroArmour(level,nativeCommands)
    level=math.max(1,math.floor(tonumber(level) or 1))
    return math.max(2+math.floor((level+1)/4),2+math.floor(math.max(0,tonumber(nativeCommands) or 0)/2))
end
function M.units(state,catalog)
    local units={}
    for _,entry in ipairs(state and state.units or {}) do
        local data=catalog[entry.guid]
        local banners=state.bannersByUnit and state.bannersByUnit[entry.guid]
        -- Banner effects and site-specific Unit limits are not modeled in
        -- this slice; do not offer a Unit whose defence would be incomplete.
        if data and tonumber(data.armour) and entry.unwounded and (not banners or next(banners)==nil) then
            local resist={}
            for _,name in ipairs(data.resistance or {}) do resist[resistKeys[name] or name]=true end
            units[entry.guid]={guid=entry.guid,name=type(data.name)=="table" and tostring(data.name[1]) or tostring(data.name),
                armour=tonumber(data.armour),level=math.max(1,tonumber(data.level) or 1),
                resist=resist,wounded=false,arcaneImmunity=data.arcaneImmunity==true,
                arcaneVulnerability=data.arcaneVulnerability==true}
        end
    end
    return units
end
function M.calculate(preview,draft,units,heroArmour,catalog)
    if not preview or preview.deferred then
        draft.targets={} draft.attack=nil draft.unit=nil draft.mode=false
        return nil
    end
    local items,valid={},{}
    for _,enemy in ipairs(preview.enemies or {preview}) do
        for _,item in ipairs(enemy.damageItems or {}) do
            items[#items+1]=item
            valid[item.key]=item
        end
    end
    draft.targets=draft.targets or {}
    local used={}
    -- Prune in resolution order: one Unit cannot be reserved by two attacks.
    for _,item in ipairs(items) do
        local keep={}
        if not item.assassination then
            for _,guid in ipairs(draft.targets[item.key] or {}) do
                if units[guid] and not used[guid] then keep[#keep+1]=guid used[guid]=true end
            end
        end
        draft.targets[item.key]=keep
    end
    for key in pairs(draft.targets) do if not valid[key] then draft.targets[key]=nil end end
    local resolver=damage.resolution(function(guid) return catalog[guid] end,function() return false end,function() return {} end)
    local results=resolver.resolve(items,units,heroArmour,function(key) return draft.targets[key] or {} end,nil,nil,false,nil)
    local hero,unitWounds,discard,paralyse=0,0,0,false
    for _,item in ipairs(items) do
        local r=results[item.key]
        hero=hero+r.heroWounds unitWounds=unitWounds+r.unitWounds discard=discard+r.discard
        paralyse=paralyse or r.paralyse
    end
    if not valid[draft.attack] then draft.attack=items[1] and items[1].key or nil end
    local focused=valid[draft.attack]
    local candidates={}
    if focused and not focused.assassination then
        local owned={}
        for _,guid in ipairs(draft.targets[focused.key] or {}) do owned[guid]=true end
        for guid,unit in pairs(units) do
            if not used[guid] or owned[guid] then candidates[#candidates+1]=unit end
        end
        table.sort(candidates,function(a,b) return a.guid<b.guid end)
    end
    local selected=nil
    for _,unit in ipairs(candidates) do if unit.guid==draft.unit then selected=unit break end end
    selected=selected or candidates[1]
    draft.unit=selected and selected.guid or nil
    local partial=preview.incomplete==true
    for _,enemy in ipairs(preview.enemies or {}) do if enemy.incomplete then partial=true end end
    local text="Hero Armour "..heroArmour.." | Wounds "..hero.." | Unit Wounds "..unitWounds
        .."\nDiscard "..discard..(paralyse and " | Paralyse" or "")..(partial and " | Partial" or "")
    local unitLabel="No eligible Unit"
    if focused then
        local r=results[focused.key]
        local names={}
        for _,entry in ipairs(r.units) do
            names[#names+1]=entry.unit.name..(entry.destroyed and " destroyed" or entry.wounded and " W"..entry.wounds or " resisted")
        end
        text=text.."\n"..focused.name.." "..focused.type.." "..focused.damage..": Hero W"..r.heroWounds
        if #names>0 then text=text.."\n"..table.concat(names,", ") end
        if selected then
            local assigned=false
            for _,guid in ipairs(draft.targets[focused.key]) do if guid==selected.guid then assigned=true end end
            unitLabel=(assigned and "- " or "+ ")..selected.name.." (Armour "..selected.armour..")"
        elseif focused.assassination then unitLabel="Assassination: Hero only" end
    else text=text.."\nNo unblocked attacks" end
    -- Use the same consequence accounting as Give Wounds, but only on a
    -- disposable ledger. Never import this draft into saved combat state.
    -- Knockout, prior self-wounds and staged hand-card discards are not
    -- modeled here: this is intentionally not a complete commit plan.
    local shadow={}
    consequences.record(shadow,items,results,false,0,{})
    local _,pendingHand,pendingDiscard,_,effects=consequences.pending(shadow)
    return {items=items,results=results,candidates=candidates,focused=focused and focused.key,
        heroWounds=hero,unitWounds=unitWounds,discard=discard,paralyse=paralyse,partial=partial,text=text,unitLabel=unitLabel,
        consequenceDraft={hand=pendingHand,discard=pendingDiscard,
            unitAssignments=effects.unitAssignments,destroyCount=effects.destroyCount,
            paralyseCount=effects.paralyseCount,handDiscard=effects.handDiscard,
            complete=false}}
end
function M.click(preview,draft,action,button)
    if not preview then return false end
    if action=="damageMode" then
        if button~="-1" then return false end
        draft.mode=not draft.mode
        return true
    end
    if not draft.mode then return false end
    if action=="damageAttack" then
        if #preview.items==0 then return false end
        local index=1
        for i,item in ipairs(preview.items) do if item.key==draft.attack then index=i break end end
        draft.attack=preview.items[(index-1+(button=="-2" and -1 or 1))%#preview.items+1].key
        return true
    end
    if action~="damageUnit" or #preview.candidates==0 or not preview.focused then return false end
    local index=1
    for i,unit in ipairs(preview.candidates) do if unit.guid==draft.unit then index=i break end end
    if button=="-2" then
        draft.unit=preview.candidates[index%#preview.candidates+1].guid
        return true
    end
    if button~="-1" then return false end
    local guid=preview.candidates[index].guid
    local targets=draft.targets[preview.focused]
    for i,target in ipairs(targets) do
        if target==guid then table.remove(targets,i) return true end
    end
    targets[#targets+1]=guid
    return true
end
return M
