-- Eligibility is not permission to run the calculator or transfer cards.
-- The existing turn engine owns combat completion and rewards.
local M={}
local function validSeat(seat)
    return type(seat)=="number" and seat%1==0 and seat>=1 and seat<=4
end
local function heroAt(state,order,index,seat)
    local hero=type(order)=="table" and order[index] or nil
    local dummy=state and state.positionMageKnight and state.positionMageKnight[5]
    return type(hero)=="table" and validSeat(seat)
        and hero.seatPos==seat and hero.mage~="Dummy"
        and (dummy==nil or hero.mage~=dummy)
end
function M.activeIndex(state,order,seat)
    local index=state and state.turnNumber
    if type(index)=="number" and heroAt(state,order,index,seat) then return index end
    return nil
end
-- Initially support only ordinary distributed city combat. Shared leaders,
-- Dragon heads, Horsemen and Volkare need their own consequence policies.
-- The roster is keyed by turn-order index, NOT physical hero seat.
function M.pendingCoopIndex(state,order,seat,observe)
    if not validSeat(seat) or type(state)~="table" or type(order)~="table"
        or state.coopAssaultPhase~="combat" or state.coopAssaultType~="city"
        or state.coopAssaultCityGUID==nil or state.preEndTurn==true
        or state.coopCombatHandoffReady==true
        or type(state.coopAssaultParticipants)~="table"
        or type(state.skipTurn)~="table" or type(observe)~="function" then return nil end
    for index,participant in pairs(state.coopAssaultParticipants) do
        if type(index)=="number" and index~=state.turnNumber
            and type(participant)=="table" and heroAt(state,order,index,seat)
            and state.skipTurn[index]==nil then
            local observed=observe(index,order[index])
            -- Match the existing coopAssaultPendingCombat predicate:
            -- reserved face-down turn token, no skip marker, active hero.
            if type(observed)=="table" and observed.inactive==false
                and observed.tokenFaceDown==true then return index end
        end
    end
    return nil
end
-- Black/multihand retains its active-turn-only editing behavior. The
-- caller supplies the actual seated-colour and legalPlayerCheck results.
function M.editorIndex(state,order,seat,color,allowCoop,activeEditor,observe,offTurnEditor)
    if type(color)~="string" or color=="Grey" or color=="" then return nil end
    local active=M.activeIndex(state,order,seat)
    if active~=nil then
        if type(activeEditor)=="function" and activeEditor(color)==true then return active end
        return nil
    end
    if allowCoop~=true or color=="Black" or type(offTurnEditor)~="function" then return nil end
    local pending=M.pendingCoopIndex(state,order,seat,observe)
    if pending~=nil and offTurnEditor(color,seat)==true then return pending end
    return nil
end
-- Persist only the original assignment identity on the existing saved
-- participant record. The staging lists are cleared after deployment.
function M.captureCityScope(state,index,hero,assigned)
    if state.coopAssaultType~="city" or not heroAt(state,{[index]=hero},index,hero.seatPos)
        or not state.coopAssaultCityGUID or type(assigned)~="table" or assigned.joined~=true then return nil end
    local defenders={}
    for _,army in ipairs({"primary","secondary"}) do
        for _,guid in pairs(assigned[army] or {}) do
            if type(guid)~="string" or guid=="" or defenders[guid] then return nil end
            defenders[guid]=true
        end
    end
    if next(defenders)==nil then return nil end
    return {index=index,seat=hero.seatPos,hero=hero.mage,city=state.coopAssaultCityGUID,
        round=state.currentRound,day=state.dayRound,initiator=state.coopAssaultInitiator,defenders=defenders}
end

-- Eligibility alone is not an authorization to commit. Require an exact
-- match between the saved assigned defenders and fresh physical observations.
-- Deliberately defer summons, shared bosses, extra test tokens and old saves
-- without the assignment snapshot. Do not recover identity by guessing.
function M.cityScope(state,order,index,entries)
    local hero=order and order[index]
    local participant=state and state.coopAssaultParticipants and state.coopAssaultParticipants[index]
    local saved=participant and participant.planningCityScope
    if not hero or not saved or state.coopAssaultPhase~="combat" or state.coopAssaultType~="city"
        or state.preEndTurn==true or state.coopCombatHandoffReady==true
        or not heroAt(state,order,index,hero.seatPos)
        or saved.index~=index or saved.seat~=hero.seatPos or saved.hero~=hero.mage
        or saved.city~=state.coopAssaultCityGUID or saved.round~=state.currentRound
        or saved.day~=state.dayRound or saved.initiator~=state.coopAssaultInitiator
        or type(saved.defenders)~="table" or next(saved.defenders)==nil then
        return nil,"No verified city assignment"
    end
    local seen,ids={},{}
    for _,entry in ipairs(entries or {}) do
        if not saved.defenders[entry.guid] or seen[entry.guid] or entry.hidden
            or not entry.settled or entry.attackOnly or entry.preview or entry.bossType
            or not entry.data or entry.data.monsters or entry.data.trap then
            return nil,"Defenders not settled or outside assignment"
        end
        seen[entry.guid]=true
        ids[#ids+1]=entry.guid
    end
    for guid in pairs(saved.defenders) do
        if not seen[guid] then return nil,"Assigned defenders missing" end
    end
    -- Do not authorize an enemy assigned to two participants, even if a
    -- malformed save still has only one visible physical copy.
    for otherIndex,other in pairs(state.coopAssaultParticipants) do
        local scope=other.planningCityScope
        if otherIndex~=index and scope and scope.defenders then
            for guid in pairs(scope.defenders) do
                if seen[guid] then return nil,"Defender assignment conflict" end
            end
        end
    end
    table.sort(ids)
    return {index=index,seat=saved.seat,hero=saved.hero,city=saved.city,
        round=saved.round,day=saved.day,initiator=saved.initiator,enemies=ids}
end
return M
