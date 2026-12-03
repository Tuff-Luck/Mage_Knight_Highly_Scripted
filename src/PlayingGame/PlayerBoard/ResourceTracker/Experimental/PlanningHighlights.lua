-- Read-only planning highlights. Use the production palette but never
-- modify the production tracker cache, history or its live resource records.
local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Core.HighlightPolicy")
local M={}
local owners={}
local function contributes(resources)
    for _,value in pairs(resources or {}) do
        if type(value)=="number" and value>0 then return true end
    end
    return false
end
function M.project(result,objects,deps)
    local desired,records,choiceRows={}, {}, {}
    for _,row in ipairs(result.choiceRows or {}) do choiceRows[row.guid]=row end
    for _,record in ipairs(result.observed or {}) do
        records[record.guid]=record
        local object=deps.getObject(record.guid)
        if object and deps.ready(object) and record.posture~="moving" and record.posture~="face down" then
            local kind=deps.kind(object)
            local data=deps.cardData(record.guid)
            local linked=record.linkedBy or record.linkedTarget or record.consumedBy
                or (result.linkState and result.linkState.links and #(result.linkState.links[record.guid] or {})>0)
            local status
            if linked then status="purple"
            elseif kind=="wound" or kind==nil or record.posture=="discard" then status=nil
            elseif record.uncast or record.partial or (record.rule=="unit" and record.skipped) then status="yellow"
            elseif record.skipped then
                if data and (data.resourceAlwaysNeutral or data.resourceTracked==false) then status="blue"
                else status=policy.certainty(kind=="skill" or data~=nil,false) end
            elseif record.resources then status=policy.contribution(contributes(record.resources)) end
            if status then
                -- Production Unit activation highlights are not brightened by mana.
                desired[record.guid]={kind=status,powered=record.rule~="unit" and (record.powered==true or record.linkedBy~=nil or record.linkedTarget~=nil)}
            end
        end
    end
    for _,obj in ipairs(objects or {}) do
        if deps.ready(obj) and not deps.crystal(obj) then
            local kind=deps.kind(obj)
            if kind=="mana" then
                local target=(result.manaAssigned or {})[obj.guid]
                local unitTarget=(result.unitManaOwners or {})[obj.guid]
                local record=records[target or unitTarget]
                desired[obj.guid]={kind=record and contributes(record.resources) and "green" or "yellow",
                    powered=target~=nil or unitTarget~=nil}
            elseif not desired[obj.guid] and not records[obj.guid]
                and (kind=="skill" or kind=="factionReward" or kind=="puppet") then
                desired[obj.guid]={kind="yellow",powered=false}
            end
        end
    end
    return desired
end
-- The production scanner takes ownership before it writes its own colour.
-- Invalidate the draft cache without turning the outline off underneath it.
function M.relinquish(guid)
    local prior=owners[guid]
    if not prior then return false end
    owners[guid]=nil
    if prior.context.planningHighlights then prior.context.planningHighlights[guid]=nil end
    return true
end
local function clearOne(context,guid,deps)
    local prior=owners[guid]
    if not prior or prior.context~=context then return end
    M.relinquish(guid)
    if not deps.productionOwns(guid) then
        local obj=deps.getObject(guid)
        if obj then obj.highlightOff() end
    end
end
function M.clear(context,deps)
    local previous=context.planningHighlights or {}
    local guids={}
    for guid in pairs(previous) do guids[#guids+1]=guid end
    for _,guid in ipairs(guids) do clearOne(context,guid,deps) end
    context.planningHighlights={}
end
function M.sync(context,desired,deps)
    if not context.live or not context.visible or not context.expanded or not context.ready then M.clear(context,deps) return end
    local previous=context.planningHighlights or {}
    local stale={}
    for guid in pairs(previous) do
        if not desired[guid] or deps.productionOwns(guid) then stale[#stale+1]=guid end
    end
    for _,guid in ipairs(stale) do clearOne(context,guid,deps) end
    context.planningHighlights=previous
    for guid,spec in pairs(desired) do
        local obj=deps.getObject(guid)
        if obj and deps.ready(obj) and not deps.crystal(obj) and not deps.productionOwns(guid)
            and deps.belongs(context,obj) then
            local token=spec.kind..(spec.powered and "Bright" or "Normal")
            local prior=owners[guid]
            if not prior or prior.context~=context or prior.token~=token then
                local color=deps.color(spec.kind,spec.powered)
                if color then
                    M.relinquish(guid)
                    obj.highlightOn(color)
                    owners[guid]={context=context,token=token}
                    previous[guid]=token
                end
            end
        else clearOne(context,guid,deps) end
    end
end
return M
