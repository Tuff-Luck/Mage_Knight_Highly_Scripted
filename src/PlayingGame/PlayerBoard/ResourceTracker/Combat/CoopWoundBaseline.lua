-- Saved wound history for verified cooperative city assistants.
-- This service observes physical cards; it never deals or destroys them.
local M={}
local function record(state,order,index)
    local hero=order and order[index]
    local p=state and state.coopAssaultParticipants and state.coopAssaultParticipants[index]
    local scope=type(p)=="table" and p.planningCityScope
    if not hero or type(scope)~="table" or state.coopAssaultPhase~="combat"
        or state.coopAssaultType~="city" or scope.index~=index or scope.seat~=hero.seatPos
        or scope.hero~=hero.mage or scope.city~=state.coopAssaultCityGUID
        or scope.round~=state.currentRound or scope.day~=state.dayRound
        or scope.initiator~=state.coopAssaultInitiator then return nil end
    return p,hero
end
local function inspect(objects,seen)
    if type(objects)~="table" then return false end
    for _,obj in ipairs(objects) do
        if obj.type=="Card" then
            if type(obj.getGMNotes)~="function" or type(obj.guid)~="string" then return false end
            if obj.getGMNotes()=="Wound" then seen[obj.guid]=true end
        elseif obj.type=="Deck" then
            if type(obj.getObjects)~="function" then return false end
            local cards=obj.getObjects()
            if type(cards)~="table" then return false end
            for _,card in ipairs(cards) do
                if type(card.guid)~="string" then return false end
                if card.gm_notes=="Wound" then seen[card.guid]=true end
            end
        end
    end
    return true
end
local function readZone(zone)
    if not zone or type(zone.getObjects)~="function" then return nil end
    local ok,objects=pcall(zone.getObjects,true)
    if not ok then ok,objects=pcall(zone.getObjects) end
    return ok and type(objects)=="table" and objects or nil
end
local function collect(deps,index,seat,initial)
    local seen={}
    local function read()
        for _,kind in ipairs(initial and {"hand","play","deed","discard"} or {"hand","play"}) do
            if not inspect(readZone(deps.zone(kind,seat)),seen) then return false end
        end
        -- The scripted hand can miss native TTS HandTrigger cards.
        if not inspect(deps.hand(index),seen) then return false end
        return true
    end
    local ok,complete=pcall(read)
    if not ok or not complete then return nil end
    return seen
end
function M.capture(state,order,index,deps)
    local p,hero=record(state,order,index)
    if not p or index==state.coopAssaultInitiator or p.planningWoundBaseline~=nil
        or type(hero.deadDeckInventory)~="table" then return false end
    local initial=collect(deps,index,hero.seatPos,true)
    if not initial then return false end
    -- All already-owned deed GUIDs are old, even if temporarily outside a
    -- scripting zone. Only physical Wound cards can be counted subsequently.
    for _,guid in ipairs(hero.deadDeckInventory) do
        if type(guid)~="string" then return false end
        initial[guid]=true
    end
    p.planningWoundBaseline={initial=initial,observed={},excluded={}}
    return true
end
local function baseline(state,order,index)
    local p,hero=record(state,order,index)
    local b=p and p.planningWoundBaseline
    if type(b)~="table" or type(b.initial)~="table"
        or type(b.observed)~="table" or type(b.excluded)~="table" then return nil end
    return b,hero
end
local function add(b,guid)
    if not b.initial[guid] and not b.excluded[guid] then b.observed[guid]=true end
end
function M.observe(state,order,index,deps,ledger)
    local b,hero=baseline(state,order,index)
    if not b then return nil,"Pre-combat wound baseline unavailable" end
    local seen=collect(deps,index,hero.seatPos,false)
    if not seen then return nil,"Wound zones unavailable" end
    for guid in pairs(seen) do
        if not (ledger and ledger.cards and ledger.cards[guid]) then add(b,guid) end
    end
    local count,filtered=0,{}
    for guid in pairs(b.observed) do
        if not b.excluded[guid] and not (ledger and ledger.cards and ledger.cards[guid]) then
            count=count+1 filtered[guid]=true
        end
    end
    return count,b,filtered
end
-- Scripted bag draws can be acknowledged before cards settle or are healed.
-- Enemy damage and Poison discard GUIDs never count as self-inflicted wounds.
function M.drawn(state,order,seat,guid,destination,ledger)
    if type(guid)~="string" then return end
    for index,hero in ipairs(order or {}) do
        if hero.seatPos==seat then
            local b=baseline(state,order,index)
            if b then
                if destination=="discard" or (ledger and ledger.cards and ledger.cards[guid]) then
                    b.excluded[guid]=true
                    b.observed[guid]=nil
                elseif destination=="hand" then add(b,guid) end
            end
            return
        end
    end
end
-- Production and private calculators share one observation history. A failed
-- read must not silently turn an unavailable baseline into zero Wounds.
function M.liveDeps()
    return {zone=function(kind,seat)
        local zones=({hand=handZones,play=playerPlayAreas,deed=deedDeckZones,discard=deedDeckDiscardZones})[kind]
        local guid=zones and zones[seat]
        return guid and getObjectFromGUID(guid) or nil
    end,hand=function(index)
        local color=positionToColor and positionToColor(index)
        local player=color and Player and Player[color]
        if not player or player.seated~=true or type(player.getHandObjects)~="function" then return nil end
        return player.getHandObjects()
    end}
end
return M
