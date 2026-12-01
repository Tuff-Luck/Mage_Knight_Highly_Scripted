-- Adapter for the read-only shared ActionLinks resolver. Only stronger-side
-- grants and single ordinary discard costs are admitted by SharedEffects.
-- Never run this with an incomplete payment picture: unobserved special
-- cards/skills could change which object is available as a payment.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.ActionLinks")
local M={}
function M.resolve(objects,catalog,rules,physical,powered,ruleAllowed)
    local cards,footprints,seen={},{},{}
    for _,obj in ipairs(objects or {}) do
        local data=catalog[obj.guid]
        if obj.type=="Card" and not seen[obj.guid] and data~=nil
            and (data.cardType=="Starting" or data.cardType=="Advanced Action" or data.cardType=="Spell")
            and obj.is_face_down~=true and physical.readyForXZ(obj)
            and (physical.cardPosture(obj)=="discard"
                or (physical.cardPosture(obj)=="upright" and ruleAllowed(rules[data.resourceKey]))) then
            seen[obj.guid]=true
            cards[#cards+1]=obj
            footprints[obj.guid]=physical.footprint(obj)
        end
    end
    table.sort(cards,function(a,b) return a.guid<b.guid end)
    local resolve=factory({
        overlapArea=physical.overlapArea,cardPosture=physical.cardPosture,
        linkedColorChoices=function() return nil end,
        canPayDiscard=function(card) return card.is_face_down~=true and physical.cardPosture(card)=="discard" end,
        -- Artifact objects are deliberately excluded from this probe.
        resourceCardsArtifactBroken=function() return false end
    })
    -- Exclude unsupported rule-bearing tilted cost cards from the resolver's
    -- source paths by posture (all source paths here require upright).
    local links,boostBy,boostSource,discarded,hasDiscard=resolve(cards,{},footprints,powered,{})
    return {links=links,boostBy=boostBy,boostSource=boostSource,discarded=discarded,hasDiscard=hasDiscard}
end
return M
