-- Read-only Unit planning. A spent command at startup is NOT evidence of a
-- new activation. Observe transitions in this seat's own physical snapshot.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Units.UnitEffects")
local M={}
local keys={move=true,attack=true,block=true,ranged=true,siege=true,influence=true,healing=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
local display={row=true,key=true,tooltip=true,icon=true,iconOverlay=true,iconOverlayColor=true,buttonLabel=true}
function M.options(abilities)
    local options={}
    if type(abilities)~="table" or abilities.multi then return options end
    for index,ability in ipairs(abilities) do
        local valid,labels=true,{}
        for key,value in pairs(ability) do
            if keys[key] and type(value)=="number" and value>=0 then
                labels[#labels+1]=key:sub(1,1):upper()..key:sub(2).." "..value
            elseif not display[key] then valid=false end
        end
        if valid and #labels>0 then
            table.sort(labels)
            options[#options+1]={key="unit:"..index,label=table.concat(labels,"+"),index=index}
        end
    end
    return options
end
function M.observe(context,state,epoch)
    if context.unitEpoch~=epoch then
        context.unitEpoch=epoch
        context.unitPrevious={}
        context.unitActive={}
    end
    local previous=context.unitPrevious or {}
    local active=context.unitActive or {}
    local now={}
    for _,entry in ipairs(state and state.units or {}) do
        local guid=entry.guid
        now[guid]={ready=entry.ready==true,unwounded=entry.unwounded==true}
        local old=previous[guid]
        if entry.ready or not entry.unwounded then active[guid]=nil
        elseif old and old.ready and old.unwounded then active[guid]=true end
    end
    for guid in pairs(active) do if now[guid]==nil then active[guid]=nil end end
    context.unitPrevious=now
    context.unitActive=active
end
function M.reset(context)
    context.unitPrevious={}
    context.unitActive={}
    context.unitEpoch=nil
end
function M.evaluate(context,state,definitions,day)
    local rows,records={},{}
    local evaluator=factory({totalsKeys=keys},function(ability) return ability.manaCost==nil end,function() return day end)
    for _,entry in ipairs(state and state.units or {}) do
        if context.unitActive[entry.guid] and entry.ready==false and entry.unwounded then
            local options=M.options(definitions[entry.guid])
            local selected=context.selections[entry.guid]
            local selectedKey=selected and selected.effect or nil
            local option=options[1]
            for _,candidate in ipairs(options) do if candidate.key==selectedKey then option=candidate break end end
            -- Attached Banners are not yet evaluated. Do not claim an exact
            -- numeric ability when an active banner changes its calculation.
            local banners=state.bannersByUnit and state.bannersByUnit[entry.guid]
            local resources=nil
            if option and (banners==nil or next(banners)==nil) then
                resources=evaluator.unitAbilityResources(definitions[entry.guid][option.index],{},{},0,false)
                if #options>1 then
                    rows[#rows+1]={guid=entry.guid,kind="unit",name=entry.unit.getName(),
                        selected=option.key,options=options}
                end
            end
            records[#records+1]={guid=entry.guid,rule="unit",posture="activated",
                resources=resources,skipped=resources==nil}
        end
    end
    table.sort(rows,function(a,b) return a.guid<b.guid end)
    return records,rows
end
function M.append(result,records,rows,withChoices)
    for _,record in ipairs(records) do
        result.observed[#result.observed+1]=record
        if record.skipped then result.unsupported=result.unsupported+1
        else
            result.recognized=result.recognized+1
            for key,value in pairs(record.resources) do
                local previous=result.totals[key]
                if type(previous)=="number" then result.totals[key]=previous+value
                else result.totals[key]=value end
            end
        end
    end
    if withChoices then
        for _,row in ipairs(rows) do result.choiceRows[#result.choiceRows+1]=row end
    end
end
return M
