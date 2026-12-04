-- Read-only first slice of independent card recognition. Uses the actual
-- catalog and shared physical posture rule. Never runs the live scan pipeline,
-- touches gStates, creates object controls, spends mana or publishes rewards.
-- Only plain unpowered printed Actions and generic sideways Actions are
-- supported. The result is explicitly incomplete if other objects/effects
-- may change it. This is a feasibility probe, not a combat verdict.
local M={}
local families={"move","siege","ranged","block","attack","influence","healing"}
local keys={move=true,siege=true,ranged=true,block=true,attack=true,influence=true,healing=true}
for _,family in ipairs({"siege","ranged","block","attack"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
-- Use the same real-hero identity as the turn controller. The dummy can
-- occupy a physical mat numbered 1..4, rather than the logical dummy slot 5.
function M.heroSeats(order,dummyMage,resolveColor)
    local heroes,dummySeats={},{}
    for index,entry in ipairs(order or {}) do
        local seat=entry.seatPos
        if type(seat)=="number" and seat%1==0 and seat>=1 and seat<=4 then
            if dummyMage~=nil and entry.mage==dummyMage then
                dummySeats[seat]=true
            else
                heroes[seat]={mage=entry.mage,color=resolveColor(index)}
            end
        end
    end
    return heroes,dummySeats
end
-- normalPartial marks an unresolved option, not an extra payment. Selecting
-- the first printed option resolves it for this deliberately limited probe.
local simpleFields={normal=true,powered=true,normalChoices=true,poweredChoices=true,normalPartial=true}
local function simpleRule(rule)
    if type(rule)~="table" then return false end
    for key in pairs(rule) do if not simpleFields[key] then return false end end
    return true
end
local function printedAmounts(effect)
    if type(effect)~="table" then return false,{} end
    local out={}
    local found=false
    for key,value in pairs(effect) do
        if key~="key" then
            if not keys[key] or type(value)~="number" or value<0 then return false,{} end
            out[key]=value
            found=true
        end
    end
    return found,out
end
local enemyEffects=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningEnemyEffects")
local function collectChoices(result,planning,observation,data,rule,side)
    if not planning or not planning.choiceControls then return end
    local powered=observation.powered==true
    local options=planning.choices.options(rule,powered,side)
    if type(options)~="table" then return end
    local row={guid=observation.guid,name=type(data.name)=="table" and data.name[1] or observation.rule,
        sideways=side,powered=powered,options={}}
    local _,selected=planning.choices.effect(row.guid,rule,powered,side)
    row.selected=selected
    for _,effect in ipairs(options) do
        local accepted,amount=printedAmounts(effect)
        local key=planning.choices.category(effect)
        local spec,deferred
        if not side then spec,deferred=enemyEffects.spec(rule,powered,key) end
        local mixed=spec and enemyEffects.amounts(effect)
        if mixed and enemyEffects.mode(rule,powered,mixed,spec) and type(key)=="string" then
            local parts={}
            for resource,value in pairs(mixed) do
                parts[#parts+1]=resource:sub(1,1):upper()..resource:sub(2).." "..value
            end
            table.sort(parts)
            parts[#parts+1]=key=="other" and "Enemy effect" or key
            row.options[#row.options+1]={key=key,label=table.concat(parts,"+"),
                mark=effect.iconOverlay,all=spec.all==true}
        elseif accepted and not spec and not deferred and type(key)=="string" then
            local parts={}
            for resource,value in pairs(amount) do
                parts[#parts+1]=resource:sub(1,1):upper()..resource:sub(2).." "..value
            end
            table.sort(parts)
            row.options[#row.options+1]={key=key,label=table.concat(parts,"+")}
        end
    end
    if #row.options>1 then result.choiceRows[#result.choiceRows+1]=row end
end
function M.scan(objects,catalog,rules,physical,planning)
    local result={totals={},cards={},observed={},choiceRows={},unsupported=0,recognized=0,unsettled=false,hasMana=false}
    local ordered,seen={},{}
    local ruleAllowed=simpleRule
    if planning and planning.ruleAllowed then ruleAllowed=planning.ruleAllowed end
    if planning~=nil then
        result.manaEvaluated=true
        result.powered,result.manaAssigned,result.manaDeferred,result.spellCast=planning.powered(objects,catalog,rules,physical,planning.day,ruleAllowed,planning.sharedEffects~=nil,planning.passiveSkill,planning.linkedSkill)
    end
    if planning and planning.resolveLinks and not result.manaDeferred then
        result.linkState=planning.resolveLinks(objects,catalog,rules,physical,result.powered,ruleAllowed)
    end
    if planning and planning.resolveSkillLinks and not result.manaDeferred then
        result.skillLinks=planning.resolveSkillLinks(objects,catalog,result.manaAssigned)
        for guid,link in pairs(result.skillLinks.byMana) do result.manaAssigned[guid]=link.targetGUID end
    end
    for _,obj in ipairs(objects or {}) do
        if obj.guid~=nil and not seen[obj.guid] then
            seen[obj.guid]=true
            ordered[#ordered+1]=obj
        end
    end
    local function accumulate(amount)
        for key in pairs(keys) do
            local value=amount[key]
            if type(value)=="number" then
                local previous=result.totals[key]
                if type(previous)=="number" then result.totals[key]=previous+value
                else result.totals[key]=value end
            end
        end
    end
    -- Stable order for the deliberately simple first-option preview.
    table.sort(ordered,function(a,b) return a.guid<b.guid end)
    for _,obj in ipairs(ordered) do
        if planning and planning.linkedSkill and planning.linkedSkill(obj) then
            local target=result.skillLinks and result.skillLinks.bySkill[obj.guid]
            local observation={guid=obj.guid,rule="linked skill",posture="skill",linkedTarget=target}
            result.observed[#result.observed+1]=observation
            if not physical.readyForXZ(obj) then result.unsettled=true observation.posture="moving"
            elseif target then result.recognized=result.recognized+1
            else result.unsupported=result.unsupported+1 observation.skipped=true end
        elseif planning and planning.passiveSkill and planning.passiveSkill(obj) then
            local observation={guid=obj.guid,rule="skill",posture=obj.is_face_down==true and "flipped" or "face up"}
            result.observed[#result.observed+1]=observation
            if physical.readyForXZ(obj) then
                local accepted,amount,row=planning.skillEffect(obj,planning.skillRules[obj.guid])
                if accepted then
                    result.recognized=result.recognized+1
                    observation.resources=amount
                    accumulate(amount)
                    if row and planning.choiceControls then result.choiceRows[#result.choiceRows+1]=row end
                else result.unsupported=result.unsupported+1 observation.skipped=true end
            else result.unsettled=true observation.posture="moving" end
        elseif obj.type=="Card" then
            local data=catalog[obj.guid]
            local observation={guid=tostring(obj.guid),rule=data~=nil and tostring(data.resourceKey) or "unknown"}
            result.observed[#result.observed+1]=observation
            local skillLink=result.skillLinks and result.skillLinks.byTarget[obj.guid]
            local linkedWound=skillLink~=nil and physical.resourceObjectKind and physical.resourceObjectKind(obj)=="wound"
            -- Sideways eligibility is independent of upright tracking and
            -- printed-effect support, matching the production deed-card rule.
            local sidewaysDeed=data~=nil and (data.cardType=="Starting" or data.cardType=="Advanced Action"
                or data.cardType=="Spell" or data.cardType=="Artifact")
            local action=data~=nil and (data.cardType=="Starting" or data.cardType=="Advanced Action"
                or (planning~=nil and planning.sharedEffects~=nil and data.cardType=="Spell"))
            if obj.is_face_down~=true then
                if not physical.readyForXZ(obj) then result.unsettled=true observation.posture="moving"
                else
                    local posture=physical.cardPosture(obj)
                    observation.posture=posture
                    -- Explicit false/table defaults avoid using an unset local
                    -- as the success sentinel in the TTS interpreter.
                    local accepted,amount=false,{}
                    if result.linkState and result.linkState.discarded[obj.guid]~=nil then
                        observation.consumedBy=result.linkState.discarded[obj.guid]
                        accepted=true
                    elseif posture=="sideways" and (sidewaysDeed or linkedWound) then
                        -- Upright resourceTracked/resourceAlwaysNeutral flags
                        -- must never suppress a legal sideways contribution.
                        do
                            if planning~=nil then
                                accepted,amount=printedAmounts(planning.choices.effect(obj.guid,nil,false,true))
                                if skillLink then
                                    for key,value in pairs(amount) do amount[key]=value*skillLink.sidewaysValue end
                                    observation.linkedBy=skillLink.skillGUID
                                end
                                collectChoices(result,planning,observation,data or {name={"Wound"}},nil,true)
                                if skillLink and result.choiceRows[#result.choiceRows] and result.choiceRows[#result.choiceRows].guid==obj.guid then
                                    local row=result.choiceRows[#result.choiceRows]
                                    for _,option in ipairs(row.options) do option.label=option.label:gsub(" 1$"," "..skillLink.sidewaysValue) end
                                end
                            else accepted=true amount={move=1} end
                        end
                    elseif posture=="upright" and action then
                        local rule=rules[data.resourceKey]
                        if ruleAllowed(rule) and data.resourceTracked~=false
                            and data.resourceAlwaysNeutral~=true then
                            local effect=rule.normal
                            if type(rule.normalChoices)=="table" then effect=rule.normalChoices[1] end
                            if planning~=nil then
                                observation.powered=result.powered[obj.guid]==true
                                if result.linkState then
                                    observation.linkedBy=result.linkState.boostSource[obj.guid]
                                    if observation.linkedBy then observation.powered=true end
                                end
                                effect=planning.choices.effect(obj.guid,rule,observation.powered,false)
                                collectChoices(result,planning,observation,data,rule,false)
                            end
                            if planning and planning.sharedEffects then
                                local cast=result.spellCast and result.spellCast[obj.guid]==true
                                accepted,amount,observation.partial,observation.enemyEffect,observation.effectFamily,observation.dodgeCount,observation.splitTargets=planning.sharedEffects(obj,rule,observation.powered,cast,result.linkState)
                                if data.cardType=="Spell" and not cast then observation.uncast=true end
                            else accepted,amount=printedAmounts(effect) end
                        end
                    end
                    if accepted==true then
                        result.cards[obj.guid]=amount
                        result.recognized=result.recognized+1
                        observation.resources=amount
                        if observation.partial then result.partial=(result.partial or 0)+1 end
                        -- Check both operands at the point of use. Avoid
                        -- compact and/or arithmetic or rawset with a missing
                        -- value; TTS previously raised userdata arithmetic.
                        accumulate(amount)
                    elseif posture~="discard" then result.unsupported=result.unsupported+1 observation.skipped=true end
                end
            else observation.posture="face down" end
        elseif physical.isMana(obj) then result.hasMana=true
        elseif physical.isOtherEffect(obj) then result.unsupported=result.unsupported+1 end
    end
    return result
end
function M.familyTotal(result,family)
    local amount=0
    for key,value in pairs(result.totals or {}) do
        if type(value)=="number" and (key==family or key:sub(1,#family)==family and keys[key]) then
            amount=amount+value
        end
    end
    return amount
end
function M.summary(result)
    local counts={}
    for _,family in ipairs(families) do counts[family]=M.familyTotal(result,family) end
    local status=tostring(result.recognized).." read / "..result.unsupported.." skipped"
    if result.hasMana then
        if not result.manaEvaluated then status=status.." / mana ignored"
        elseif result.manaDeferred then status=status.." / mana deferred"
        else status=status.." / mana read" end
    end
    if result.partial then status=status.." / "..result.partial.." partial" end
    if result.unsettled then status=status.." / moving" end
    return "A "..counts.attack.."  B "..counts.block.."  R "..counts.ranged.."  S "..counts.siege
        .."\nI "..counts.influence.."  H "..counts.healing.."  | "..status
end
return M
