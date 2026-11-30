-- Experimental only. One namespaced XML template and one runtime context per
-- seat. No gameplay callbacks, scans, gStates or turn ownership in this module.
local M={}
local prefix="MKMultiProbe_"
function M.id(seat,id) return prefix..seat.."_"..id end
local function attrs(node) return node.attributes or {} end
local function find(nodes,id)
    for _,node in ipairs(nodes or {}) do
        if type(node)=="table" then
            if attrs(node).id==id then return node end
            local child=find(node.children,id)
            if child~=nil then return child end
        end
    end
end
local function copy(value)
    if type(value)~="table" then return value end
    local result={}
    for key,item in pairs(value) do result[key]=copy(item) end
    return result
end
local function setText(node,text)
    node.attributes.text=nil
    node.value=text
    node.content=nil
end
local function clone(node,seat,color,ids,stats,maxRows)
    local original=attrs(node).id
    local row=original~=nil and tonumber(original:match("^CombatEnemyRow(%d+)$")) or nil
    if maxRows~=nil and row~=nil and row>maxRows then return nil end
    local result={}
    for key,value in pairs(node) do
        if key~="children" then result[key]=copy(value) end
    end
    local a=result.attributes or {}
    result.attributes=a
    stats.nodes=stats.nodes+1
    -- No real game callbacks may escape through a cloned control or a class.
    for key in pairs(a) do
        if type(key)=="string" and key:match("^on[A-Z]") then a[key]=nil end
    end
    a.visibility=nil
    if original~=nil then
        local id=M.id(seat,original)
        assert(not ids[id],"Duplicate probe XML ID: "..id)
        ids[id]=true
        a.id=id
    end
    if result.tag=="Button" or result.tag=="Toggle" or result.tag=="Slider" or result.tag=="InputField" then
        a.interactable="false"
        a.onClick="resourceTrackerExperimentNoop"
        a.onMouseDown="resourceTrackerExperimentNoop"
        a.onMouseUp="resourceTrackerExperimentNoop"
    end
    if original=="ResourceTracker" or original=="CombatEnemyPanel" then
        a.visibility=color
        a.active="true"
        a.offsetXY=original=="ResourceTracker" and "135 -355" or "365 -355"
        a.height=original=="ResourceTracker" and "140" or "125"
    elseif original=="ResourceTrackerDetail" then
        a.active="true"
        a.height="105"
    elseif original=="MovemAmountPlainRow" or original=="CombatEnemyRow1" then
        a.active="true"
    elseif original=="MoveCosts" or original=="CombatEnemyPageControls" or (row~=nil and row~=1) then
        a.active="false"
    elseif original=="DisplayResourceTrackerDetails" or original=="MovemAmountPlainAdjust" then
        a.interactable="true"
        a.onClick="resourceTrackerExperimentClick"
    elseif original=="resourceTrackerText" then
        setText(result,"Seat "..seat.." probe")
    elseif original=="MovemAmountPlainText" then
        setText(result,"Move : "..seat)
    elseif original=="CombatEnemyRow1Name" then
        setText(result,"Probe seat "..seat)
    elseif original=="CombatEnemyRow1Armour" then
        setText(result,tostring(2+seat))
    end
    if node.children~=nil then
        result.children={}
        for _,child in ipairs(node.children) do
            if type(child)=="table" then
                local item=clone(child,seat,color,ids,stats,maxRows)
                if item~=nil then result.children[#result.children+1]=item end
            else
                result.children[#result.children+1]=child
            end
        end
    end
    return result
end
local function count(nodes)
    local total=0
    for _,node in ipairs(nodes or {}) do
        if type(node)=="table" then total=total+1+count(node.children) end
    end
    return total
end
function M.build(xml,seatColors,maxRows)
    assert(type(xml)=="table" and type(seatColors)=="table","Missing XML or seats")
    if maxRows~=nil then
        assert(type(maxRows)=="number" and maxRows>=1 and maxRows==math.floor(maxRows),"Invalid enemy row limit")
    end
    local resource=assert(find(xml,"ResourceTracker"),"Resource Tracker template missing")
    local combat=assert(find(xml,"CombatEnemyPanel"),"Combat template missing")
    local contexts,seenColors,ids,stats={},{},{},{nodes=0,baseNodes=count(xml),seats=0}
    local combined={}
    -- Preserve the original UI nodes without touching their attributes.
    for _,node in ipairs(xml) do combined[#combined+1]=node end
    for seat=1,4 do
        local color=seatColors[seat]
        if color~=nil then
            assert(type(color)=="string" and color~="" and color~="Black" and color~="Grey","Invalid hero colour")
            assert(not seenColors[color],"Duplicate hero colour")
            seenColors[color]=true
            contexts[seat]={seat=seat,color=color,expanded=true,move=seat}
            combined[#combined+1]=clone(resource,seat,color,ids,stats,maxRows)
            combined[#combined+1]=clone(combat,seat,color,ids,stats,maxRows)
            stats.seats=stats.seats+1
        end
    end
    assert(stats.seats>0,"No hero seats selected")
    stats.totalNodes=stats.baseNodes+stats.nodes
    return combined,contexts,stats
end
function M.click(contexts,color,button,id)
    local seat,control=type(id)=="string" and id:match("^"..prefix.."(%d+)_(.+)$")
    -- Lua's and expression only preserves one return value; parse explicitly.
    if type(id)=="string" then seat,control=id:match("^"..prefix.."(%d+)_(.+)$") end
    local context=contexts[tonumber(seat)]
    if context==nil or context.color~=color then return nil end
    if control=="DisplayResourceTrackerDetails" and button=="-1" then
        context.expanded=not context.expanded
    elseif control=="MovemAmountPlainAdjust" and context.expanded and (button=="-1" or button=="-2") then
        context.move=math.max(0,context.move+(button=="-1" and 1 or -1))
    else return nil end
    return context
end
function M.render(ui,context)
    local function set(id,field,value)
        ui.setAttribute(M.id(context.seat,id),field,value)
    end
    set("ResourceTracker","height",context.expanded and "140" or "35")
    set("ResourceTrackerDetail","active",context.expanded and "true" or "false")
    set("CombatEnemyPanel","active",context.expanded and "true" or "false")
    set("MovemAmountPlainText","text","Move : "..context.move)
end
return M
