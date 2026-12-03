-- Pure routing: physical seats own planning preferences, not turn-order indices.
local M={}
function M.eligible(state,order,resolveColor,isSeated)
    local result,seen={},{}
    if not state or state.firstStarted~=true or (state.playerCount or 0)<2 then return result end
    local dummy=state.positionMageKnight and state.positionMageKnight[5]
    local current=order and order[state.turnNumber]
    if not current then return result end
    local count=0
    for index,hero in ipairs(order) do
        local seat=hero.seatPos
        if type(seat)=="number" and seat%1==0 and seat>=1 and seat<=4
            and hero.mage and hero.mage~="Dummy" and hero.mage~=dummy then
            local color=resolveColor(index)
            if type(color)=="string" and color~="" and color~="Black" and color~="Grey" and isSeated(color) then
                if seen[color] or result[seat] then return {} end
                seen[color]=true
                result[seat]={seat=seat,color=color,hero=hero.mage,
                    offturn=index~=state.turnNumber,
                    canSwitch=index~=state.turnNumber and current.mage~=nil
                        and current.mage~="Dummy" and current.mage~=dummy
                        and type(current.seatPos)=="number" and current.seatPos>=1 and current.seatPos<=4}
                count=count+1
            end
        end
    end
    return count>=2 and result or {}
end

function M.update(context,entry)
    local previousColor,previousVisible=context.color,context.visible
    if previousColor~=entry.color or not entry.canSwitch then context.view="own" end
    context.view=context.view or "own"
    context.color=entry.color
    context.offturn=entry.offturn
    context.canSwitch=entry.canSwitch
    context.visible=entry.offturn and context.view=="own"
    return previousColor~=entry.color or previousVisible~=context.visible
end

function M.toggle(context,entry,color,button)
    if not context or not entry or not context.ready or not entry.canSwitch
        or not context.canSwitch or context.color~=color or entry.color~=color or button~="-1"
        or context.hero~=entry.hero then return false end
    context.view=context.view=="current" and "own" or "current"
    return true
end
return M
