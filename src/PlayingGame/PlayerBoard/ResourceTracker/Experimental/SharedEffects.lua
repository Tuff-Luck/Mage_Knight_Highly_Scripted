-- Reuse the actual CardEffects evaluator for a deliberately bounded planning
-- subset. The caller supplies observed mana and choice state. No live scan,
-- payment reservation, target processing, UI, or game-action publication.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.CardEffects")
local applyLinkedResourceBonus=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.LinkedBonus")
local enemyEffects=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningEnemyEffects")
local M={}
local keys={move=true,influence=true,healing=true,attack=true,block=true,ranged=true,siege=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
local allowed={normal=true,powered=true,normalChoices=true,poweredChoices=true,normalPartial=true,
    poweredPartial=true,partial=true,normalTrackerNeutral=true,
    fameRep=true,interactionReward=true,manualSecondary=true,terrainEffects=true,enemyEffect=true,
    separateEffectTarget=true,separateEffectTargetAllSides=true,
    dodgeAttackSplit=true,conditionalAttackNoWounds=true,poweredTargetBonuses=true}
local sideOptions={{move=1},{block=1},{attack=1},{influence=1}}
function M.ruleAllowed(rule)
    if type(rule)~="table" then return false end
    if (rule.dodgeAttackSplit or rule.conditionalAttackNoWounds) and not (rule.dodgeAttackSplit==true and rule.conditionalAttackNoWounds==true) then return false end
    for key in pairs(rule) do if not allowed[key] then return false end end
    return true
end
function M.linkedRuleAllowed(rule)
    if type(rule)~="table" then return false end
    if (rule.dodgeAttackSplit or rule.conditionalAttackNoWounds) and not (rule.dodgeAttackSplit==true and rule.conditionalAttackNoWounds==true) then return false end
    for key in pairs(rule) do
        if not allowed[key] and key~="poweredLink" and key~="requiredLink" then return false end
    end
    if rule.poweredLink~=nil and rule.poweredLink.mode~="stronger" then return false end
    if rule.requiredLink~=nil and rule.requiredLink.mode~="discard" then return false end
    return true
end
function M.new(choices,physical,day,allowLinks)
    local engine=factory({
        trackerPrivate={totalsKeys=keys,sidewaysChoices=sideOptions,
            bannerAttachedCardResult=function() return nil end},
        combatConfig={},
        chosenEffect=function(guid,powered,options,sideways)
            return choices.choose(guid,powered,options,sideways)
        end,
        cardPosture=physical.cardPosture,
        cardCanPlaySideways=function(card) return card.type=="Card" and card.is_face_down~=true end,
        sideChoices=function(rule,powered) return choices.options(rule,powered,false) end,
        currentLandBlockValue=function() return nil end,
        resourceCardsUsesDayMana=function() return day end,
        applyLinkedResourceBonus=applyLinkedResourceBonus,
        effectHasTrackedResource=function(effect)
            for key,value in pairs(effect or {}) do
                if keys[key] and type(value)=="number" and value~=0 then return true end
            end
            return false
        end,
        cardTerrainEffects=function() return {} end,
        terrainEffectActive=function() return false end,
        choiceCategory=choices.category,
        resourceCardsMoveRole=function() return nil end
    })
    return function(card,rule,powered,cast,linkState)
        local allowedRule=M.ruleAllowed
        if allowLinks then allowedRule=M.linkedRuleAllowed end
        if not allowedRule(rule) then return false,{},false end
        -- Basic Tempered Steel has genuine split targets. Its powered
        -- enemy-dependent bonuses require a different production pass.
        if rule.poweredTargetBonuses and powered then return false,{},true end
        local guid=card.guid
        local boost,links,discarded,paid=nil,{},false,false
        if allowLinks and linkState then
            boost=linkState.boostBy[guid]
            links=linkState.links[guid] or {}
            discarded=linkState.discarded[guid]~=nil
            paid=linkState.hasDiscard[guid]==true
        end
        -- The live evaluator reads the canonical global catalog. This caller
        -- must supply real gameCards GUIDs, not a shadow catalog.
        local result=engine.calculateCard(card,powered,boost,links,discarded,paid,nil,nil,nil,nil,nil,nil,cast)
        -- A successfully linked neutral source or a consumed discard is
        -- understood but does not contribute its own numeric resources.
        if discarded or (rule.poweredLink~=nil and #links>0) then return true,{},false end
        local selected=choices.effect(guid,rule,powered,false)
        local category=selected and choices.category(selected)
        local spec,deferred=enemyEffects.spec(rule,powered,category)
        if spec and result.complete and not boost and #links==0 and not discarded then
            local amounts=enemyEffects.amounts(result.resources)
            local mode=enemyEffects.mode(rule,powered,amounts,spec)
            if mode then
                local count
                if rule.dodgeAttackSplit then
                    count=powered and 2 or 1
                    if spec.attackReduce~=2*count or amounts.attack~=count or result.dodgeConditional~=true then return false,{},true end
                    for key in pairs(amounts) do if key~="attack" then return false,{},true end end
                    for key in pairs(spec) do if key~="attackReduce" then return false,{},true end end
                end
                local partial=rule.fameRep~=nil or rule.interactionReward~=nil
                    or rule.manualSecondary~=nil or rule.terrainEffects~=nil or rule.partial==true
                return true,amounts,partial,spec,mode=="block" and "block" or nil,count
            end
        end
        if spec or deferred then return false,{},true end
        -- Do not export rewards, conditional combat metadata, or terrain effects.
        local amounts,found={},false
        local split
        if selected and selected.splitTargets then
            if not result.complete or result.compositeAction or #links>0 or discarded
                or #selected.splitTargets~=2 or selected.splitTargets[1]~="block"
                or selected.splitTargets[2]~="attack" then return false,{},true end
            split=true
        end
        for key,value in pairs(result.resources or {}) do
            if keys[key] and type(value)=="number" and value>=0 then
                amounts[key]=value found=true
            elseif key~="key" and not (split and (key=="splitTargets" or key=="stackedIcons" or key=="icon")) then
                -- Unsupported selected effect is not a valid numeric estimate.
                return false,{},true
            end
        end
        local partial=rule.fameRep~=nil or rule.interactionReward~=nil
            or rule.manualSecondary~=nil or rule.terrainEffects~=nil or rule.partial==true
        return found,amounts,partial,nil,nil,nil,split
    end
end
return M
