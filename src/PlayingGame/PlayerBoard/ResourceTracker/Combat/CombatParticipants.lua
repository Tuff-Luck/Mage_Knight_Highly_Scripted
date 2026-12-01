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
return M
