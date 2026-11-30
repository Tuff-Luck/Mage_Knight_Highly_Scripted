-- Reuse the actual CardEffects evaluator for a deliberately bounded planning
-- subset. The caller supplies observed mana and choice state. No live scan,
-- payment reservation, target processing, UI, or game-action publication.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.CardEffects")
local M={}
local keys={move=true,influence=true,healing=true,attack=true,block=true,ranged=true,siege=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
local allowed={normal=true,powered=true,normalChoices=true,poweredChoices=true,normalPartial=true,
    poweredPartial=true,partial=true,normalTrackerNeutral=true,
    fameRep=true,interactionReward=true,manualSecondary=true,terrainEffects=true}
local sideOptions={{move=1},{block=1},{attack=1},{influence=1}}
function M.ruleAllowed(rule)
    if type(rule)~="table" then return false end
    for key in pairs(rule) do if not allowed[key] then return false end end
    return true
end
function M.new(choices,physical,day)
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
        -- Links are explicitly out of scope. No linked resource boost.
        applyLinkedResourceBonus=function(effect) return effect end,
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
    return function(card,rule,powered,cast)
        if not M.ruleAllowed(rule) then return false,{},false end
        -- The live evaluator reads the canonical global catalog. This caller
        -- must supply real gameCards GUIDs, not a shadow catalog.
        local result=engine.calculateCard(card,powered,nil,{},false,false,nil,nil,nil,nil,nil,nil,cast)
        -- Do not export rewards, conditional combat metadata, or terrain effects.
        local amounts,found={},false
        for key,value in pairs(result.resources or {}) do
            if keys[key] and type(value)=="number" and value>=0 then
                amounts[key]=value found=true
            elseif key~="key" then
                -- Unsupported selected effect is not a valid numeric estimate.
                return false,{},true
            end
        end
        local partial=rule.fameRep~=nil or rule.interactionReward~=nil
            or rule.manualSecondary~=nil or rule.terrainEffects~=nil or rule.partial==true
        return found,amounts,partial
    end
end
return M
