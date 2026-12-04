-- Pure commitment description for the ordinary stronger-side and discard
-- links already supported by the independent ActionLinks reader.
local M={}
local function copy(t)
    local out={}
    for k,v in pairs(t or {}) do out[k]=type(v)=="table" and copy(v) or v end
    return out
end
local function empty(t)
    for _,v in pairs(t or {}) do if v~=0 then return false end end
    return true
end
function M.describe(result)
    local state=result.linkState or {}
    local graph={boost={},discard={},objects={},payments={},records={}}
    local observed={}
    for _,record in ipairs(result.observed or {}) do observed[record.guid]=record end
    local function hasLink(a,b)
        local count=0
        for _,guid in ipairs((state.links or {})[a] or {}) do if guid==b then count=count+1 end end
        return count==1
    end
    local function edge(source,target)
        return source~=target and observed[source] and observed[target]
            and hasLink(source,target) and hasLink(target,source)
    end
    for target,source in pairs(state.boostSource or {}) do
        local s,t=observed[source],observed[target]
        if not edge(source,target) or not s or not t or s.posture~="upright" or t.posture~="upright"
            or t.linkedBy~=source or not t.powered or not (result.powered or {})[source]
            or not empty(s.resources) or graph.objects[source] or graph.objects[target]
            or not (state.boostBy or {})[target] then return nil,"Unverified stronger-side link" end
        graph.boost[target]=source
        graph.objects[source]=true graph.objects[target]=true
    end
    for cost,target in pairs(state.discarded or {}) do
        local c,t=observed[cost],observed[target]
        if not edge(target,cost) or not c or not t or c.posture~="discard" or t.posture~="upright"
            or c.consumedBy~=target or not empty(c.resources)
            or graph.objects[cost] or graph.discard[target]
            or not (state.hasDiscard or {})[target] then return nil,"Unverified discard link" end
        graph.discard[target]=cost
        graph.objects[cost]=true graph.objects[target]=true
    end
    for guid,record in pairs(observed) do
        if record.linkedBy and graph.boost[guid]~=record.linkedBy
            or record.consumedBy and graph.discard[record.consumedBy]~=guid then
            return nil,"Unsupported link ownership"
        end
        if graph.objects[guid] then
            graph.records[guid]={posture=record.posture,powered=record.powered==true,
                resources=copy(record.resources),rule=record.rule,linkedBy=record.linkedBy,consumedBy=record.consumedBy}
        end
    end
    for guid,owner in pairs(result.manaAssigned or {}) do
        if graph.objects[owner] then graph.payments[guid]=owner end
    end
    for _,source in pairs(graph.boost) do
        local paid=false
        for _,owner in pairs(graph.payments) do if owner==source then paid=true break end end
        if not paid then return nil,"Supporting mana not observed" end
    end
    for guid,links in pairs(state.links or {}) do
        for _,other in ipairs(links) do
            if graph.boost[guid]~=other and graph.boost[other]~=guid
                and graph.discard[guid]~=other and graph.discard[other]~=guid then
                return nil,"Unsupported additional link"
            end
        end
    end
    return graph
end

local function numeric(effect)
    local values={}
    for key,value in pairs(effect or {}) do
        if key~="key" then
            if type(value)~="number" or value<0 then return nil end
            if value>0 then values[key]=value end
        end
    end
    return values
end
local function same(a,b)
    for k,v in pairs(a or {}) do if v~=(b or {})[k] then return false end end
    for k,v in pairs(b or {}) do if v~=(a or {})[k] then return false end end
    return true
end
local bonus=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.LinkedBonus")
function M.validate(graph,result,cardData,ruleOf)
    local observed,recipients,costs={},{},{}
    for _,r in ipairs(result.observed or {}) do observed[r.guid]=r end
    local function rule(guid)
        local data=cardData(guid)
        if not data or (data.cardType~="Starting" and data.cardType~="Advanced Action") then return nil end
        return ruleOf(data.resourceKey)
    end
    for target,source in pairs(graph.boost) do
        local r=rule(source)
        if not r or not r.poweredLink or r.poweredLink.mode~="stronger"
            or not same(r.poweredLink.bonusFor,(result.linkState.boostBy[target] or {}).bonusFor)
            or r.poweredLink.bonus~=(result.linkState.boostBy[target] or {}).bonus
            or graph.discard[source] or graph.boost[source] then return nil,"Unsupported stronger-side rule" end
        costs[source]=true recipients[target]=true
    end
    for target,cost in pairs(graph.discard) do
        local r=rule(target)
        local data=cardData(cost)
        if not r or not r.requiredLink or r.requiredLink.mode~="discard"
            or costs[target] or not data or data.full~=nil
            or not ({Starting=true,["Advanced Action"]=true,Spell=true})[data.cardType] then
            return nil,"Unsupported discard-cost rule"
        end
        costs[cost]=true recipients[target]=true
    end
    for guid in pairs(recipients) do
        local record,r=observed[guid],rule(guid)
        if not r or not record or record.enemyEffect or record.splitTargets or record.dodgeCount
            or record.partial or record.uncast then return nil,"Complex linked recipient deferred" end
        for key in pairs(r) do
            if not ({normal=true,powered=true,normalChoices=true,poweredChoices=true,
                normalPartial=true,poweredPartial=true,requiredLink=true})[key] then
                return nil,"Special linked rule deferred"
            end
        end
        if r.requiredLink and not graph.discard[guid] then return nil,"Discard payment missing" end
        local options=record.powered and r.poweredChoices or not record.powered and r.normalChoices
        local base=record.powered and r.powered or not record.powered and r.normal
        if not options then options={base} end
        local actual=numeric(record.resources)
        local count=0
        for _,choice in ipairs(options) do
            local values=numeric(choice)
            if values and graph.boost[guid] then values=bonus(values,rule(graph.boost[guid]).poweredLink) end
            if values and actual and same(values,actual) then count=count+1 end
        end
        if count~=1 or not next(actual or {}) then return nil,"Linked printed value differs" end
    end
    return {costs=costs,recipients=recipients}
end
-- The production resolver can still recognize the original link, but cannot
-- assign a committed physical card to a different partner.
function M.allows(graph,source,target,mode)
    if not graph or not (graph.objects[source] or graph.objects[target]) then return true end
    if mode=="stronger" then return graph.boost[target]==source end
    if mode=="discard" then return graph.discard[source]==target end
    return false
end
-- Only a reconstructed cooperative phase carries coopLinks. Ordinary
-- production combat keeps its existing live linking policy. Original verified
-- ordinary Action edges are allowed; all other new links involving a frozen
-- defence object (including unlinked sources) are deferred.
function M.allowsPhase(lock,source,target,mode)
    if not lock or not lock.coopLinks then return true end
    local graph=lock.coopLinks
    if not M.allows(graph,source,target,mode) then return false end
    if mode=="stronger" and graph.boost[target]==source then return true end
    if mode=="discard" and graph.discard[source]==target then return true end
    local objects=lock.objectKeys or {}
    return not (objects[source] or objects[target])
end
return M
