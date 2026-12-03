-- Direct enemy effects, including bounded mixed numeric plays. Reuse the production accumulator with
-- explicit observations; never inspect authoritative effect commitments.
local M={}
local allowed={choice=true,attackReduce=true,attackIncrease=true,removeOneAttackAbilities=true,
    removeAbilities=true,noAttack=true,noAttackUnfortified=true,armourReduce=true,
    armourReduceFortified=true,armourReduceByResist=true,armourReduceRangedUnfortifiedOnly=true,
    removeFortify=true,removeResist=true,removeFireResist=true,
    stripAttackColor=true,stripAttackTrait=true,
    fireSpell=true,iceSpell=true,all=true,armourBeforeFortificationRemoval=true}
-- Global effects are currently limited to static defensive modifiers. Attack
-- suppression and delayed/destructive effects require separate integration.
local allAllowed={choice=true,all=true,armourReduce=true,armourReduceFortified=true,
    armourReduceByResist=true,armourReduceRangedUnfortifiedOnly=true,
    armourBeforeFortificationRemoval=true,removeFortify=true,removeResist=true,
    removeFireResist=true,fireSpell=true,iceSpell=true}
function M.spec(rule,powered,category)
    if not rule or not rule.enemyEffect then return nil end
    local spec=combatEffectSpec(rule,powered,category)
    if not spec then return nil end
    local fields=spec.all==true and allAllowed or allowed
    for key in pairs(spec) do if not fields[key] then return nil,true end end
    return spec,false
end
function M.effectOnly(choice)
    if type(choice)~="table" then return false end
    for key in pairs(choice) do
        if key~="key" and key~="icon" and key~="iconOverlay" and key~="tooltip" and key~="other" then return false end
    end
    return true
end
-- Strip harmless choice metadata but reject unknown mechanical fields.
local resourceKeys={move=true,influence=true,healing=true,attack=true,block=true,ranged=true,siege=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do resourceKeys[family..suffix]=true end
end
local metadata={key=true,icon=true,iconOverlay=true,iconOverlayColor=true,iconOverlayAlignment=true,
    iconOverlaySize=true,tooltip=true,other=true}
function M.amounts(choice)
    if type(choice)~="table" then return nil end
    local out={}
    for key,value in pairs(choice) do
        if resourceKeys[key] and type(value)=="number" and value>=0 then out[key]=value
        elseif not metadata[key] then return nil end
    end
    return out
end
function M.mode(rule,powered,amounts,spec)
    if not amounts then return nil end
    if spec and spec.all==true then return "separate" end
    if not next(amounts) then return "separate" end
    if rule.separateEffectTargetAllSides or (rule.separateEffectTarget and not powered) then return "separate" end
    -- A shared production source key must not acquire two independent targets.
    -- Only the ordinary Block family is currently supported in this mode.
    local hasBlock=false
    for key,value in pairs(amounts) do
        if value>0 then
            if not key:match("^block") then return nil end
            hasBlock=true
        end
    end
    return hasBlock and "block" or "separate"
end
function M.eligible(entry)
    return entry.settled and not entry.hidden and not entry.attackOnly and not entry.data.monsters
        and not entry.preview
end
function M.prepare(entries,rows,rangeResult,defences,enemyAttacks,draft)
    local byGUID,aggregate,prepared,slotRows={},{},{},{}
    local stored=draft and draft.attackSlots or {}
    local retained={}
    for _,entry in ipairs(entries) do byGUID[entry.guid]=entry end
    local incomplete=false
    for _,row in ipairs(rows) do
        if row.effect then
            local function apply(entry)
                combatEffectAdd(aggregate,entry.guid,row.guid,row.effect,row.key,
                    {data=entry.data,perks=entry.perks,late=false})
            end
            if row.effect.all==true then
                -- Rebuild from the current board each scan. No physical target
                -- assignments are read or created, and no numeric source is copied.
                local seen={}
                for _,entry in ipairs(entries) do
                    if not seen[entry.guid] then
                        seen[entry.guid]=true
                        -- Static defensive modifiers have no bearing on an
                        -- attack-only reminder. Other unsupported entries
                        -- must not silently yield an incomplete global effect.
                        if not entry.attackOnly then
                            if M.eligible(entry) then apply(entry)
                            else incomplete=true end
                        end
                    end
                end
            else
                local entry=row.target and byGUID[row.target.enemy]
                if entry and M.eligible(entry) then
                    local before=aggregate[entry.guid]
                    local count=before and #before.attackReductions or 0
                    apply(entry)
                    -- Use the actual production-generated ID, including repeated
                    -- reductions from one source targeting the same enemy.
                    local after=aggregate[entry.guid]
                    local reduction=after and after.attackReductions[count+1]
                    local spec=row.effect
                    if reduction then
                        local id=reduction.id or tostring(reduction.source)
                        local signature=table.concat({tostring(spec.choice),tostring(spec.stripAttackColor),
                            tostring(spec.stripAttackTrait),tostring(spec.removeOneAttackAbilities),
                            tostring(spec.attackReduce),tostring(spec.attackIncrease)},":")
                        row.slotSignature=signature
                        local map=slotRows[entry.guid] or {}
                        map[id]=row
                        slotRows[entry.guid]=map
                    end
                else incomplete=true end
            end
        end
    end
    for guid,effect in pairs(aggregate) do
        local original=byGUID[guid]
        local copy={}
        for key,value in pairs(original) do copy[key]=value end
        copy.baseArmour,copy.elusiveArmour=rangeResult.armour(copy.data,copy.perks)
        copy.effect=effect
        defences.prepareFortifications({copy},false)
        defences.applyEffects(copy,effect,enemyAttacks)
        copy.noAttack=effect.noAttack==true or (effect.noAttackUnfortified==true
            and (copy.stripFortify or defences.fortificationCount(copy.data,copy.perks)==0))
        copy.removeAbilities=effect.removeAbilities==true
        local map=slotRows[guid]
        if map then
            local requested={}
            for id,row in pairs(map) do
                local old=stored and stored[row.key]
                if old and old.enemy==guid and old.signature==row.slotSignature then requested[id]=old.index end
            end
            -- The production resolver observes each eligible set in reduction
            -- order. Retain only a choice still valid at that exact point.
            local effective={}
            enemyAttacks(copy,false,requested,function(id,options,selected)
                local row=map[id]
                if not row then return end
                row.attackSlots=options
                row.attackSlot=selected
                if requested[id] and selected==requested[id] then
                    effective[id]=selected
                    retained[row.key]={enemy=guid,signature=row.slotSignature,index=selected}
                end
            end)
            copy.planningAttackChoices=effective
        end
        prepared[guid]=copy
    end
    if draft then draft.attackSlots=retained end
    return prepared,incomplete
end
return M
