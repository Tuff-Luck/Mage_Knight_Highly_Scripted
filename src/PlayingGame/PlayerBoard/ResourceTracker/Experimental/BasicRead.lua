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
local simpleFields={normal=true,powered=true,normalChoices=true,poweredChoices=true}
local function simpleRule(rule)
    if type(rule)~="table" then return false end
    for key in pairs(rule) do if not simpleFields[key] then return false end end
    return true
end
local function printedAmounts(effect)
    if type(effect)~="table" then return nil end
    local out={}
    for key,value in pairs(effect) do
        if key~="key" then
            if not keys[key] or type(value)~="number" or value<0 then return nil end
            out[key]=value
        end
    end
    return next(out)~=nil and out or nil
end
function M.scan(objects,catalog,rules,physical)
    local result={totals={},cards={},observed={},unsupported=0,recognized=0,unsettled=false,hasMana=false}
    local ordered,seen={},{}
    for _,obj in ipairs(objects or {}) do
        if obj.guid~=nil and not seen[obj.guid] then
            seen[obj.guid]=true
            ordered[#ordered+1]=obj
        end
    end
    -- Stable order for the deliberately simple first-option preview.
    table.sort(ordered,function(a,b) return a.guid<b.guid end)
    for _,obj in ipairs(ordered) do
        if obj.type=="Card" then
            local data=catalog[obj.guid]
            local observation={guid=tostring(obj.guid),rule=data~=nil and tostring(data.resourceKey) or "unknown"}
            result.observed[#result.observed+1]=observation
            local action=data~=nil and (data.cardType=="Starting" or data.cardType=="Advanced Action")
            if obj.is_face_down~=true then
                if not physical.readyForXZ(obj) then result.unsettled=true observation.posture="moving"
                elseif action then
                    local posture=physical.cardPosture(obj)
                    observation.posture=posture
                    local amount
                    if posture=="sideways" then
                        -- The ordinary tracker defaults to a resource based on
                        -- context; the probe intentionally uses Move 1 only.
                        if data.resourceTracked~=false then amount={move=1} end
                    elseif posture=="upright" then
                        local rule=rules[data.resourceKey]
                        if simpleRule(rule) and data.resourceTracked~=false
                            and data.resourceAlwaysNeutral~=true then
                            amount=printedAmounts(rule.normalChoices and rule.normalChoices[1] or rule.normal)
                        end
                    end
                    if amount~=nil then
                        result.cards[obj.guid]=amount
                        result.recognized=result.recognized+1
                        observation.resources=amount
                        -- Iterate only the copied, numeric printed effects.
                        -- Raw access avoids a missing-key/metatable fallback;
                        -- count exactly the same fields that were recognised.
                        for key,value in pairs(amount) do
                            local previous=rawget(result.totals,key)
                            rawset(result.totals,key,(type(previous)=="number" and previous or 0)+value)
                        end
                    elseif posture~="discard" then result.unsupported=result.unsupported+1 observation.skipped=true end
                else result.unsupported=result.unsupported+1 observation.skipped=true end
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
    if result.hasMana then status=status.." / mana ignored" end
    if result.unsettled then status=status.." / moving" end
    return "A "..counts.attack.."  B "..counts.block.."  R "..counts.ranged.."  S "..counts.siege
        .."\nI "..counts.influence.."  H "..counts.healing.."  | "..status
end
return M
