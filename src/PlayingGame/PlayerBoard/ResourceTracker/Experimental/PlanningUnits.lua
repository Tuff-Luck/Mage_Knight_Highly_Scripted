-- Read-only Unit planning. A spent command at startup is NOT evidence of a
-- new activation. Observe transitions in this seat's own physical snapshot.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Units.UnitEffects")
local choiceFactory=require("PlayingGame.PlayerBoard.ResourceTracker.Units.UnitChoices")
local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
local M={}
local keys={move=true,attack=true,block=true,ranged=true,siege=true,influence=true,healing=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
local display={row=true,key=true,tooltip=true,icon=true,iconOverlay=true,iconOverlayColor=true,buttonLabel=true}
function M.options(abilities,allowPaid)
    local options={}
    if type(abilities)~="table" or abilities.multi then return options end
    for index,ability in ipairs(abilities) do
        local valid,labels=true,{}
        for key,value in pairs(ability) do
            if keys[key] and type(value)=="number" and value>=0 then
                labels[#labels+1]=key:sub(1,1):upper()..key:sub(2).." "..value
            elseif not display[key] and not (allowPaid and key=="manaCost" and type(value)=="string") then valid=false end
        end
        if valid and #labels>0 then
            table.sort(labels)
            options[#options+1]={key="unit:"..index,label=table.concat(labels,"+")
                ..(ability.manaCost and " ("..ability.manaCost..")" or ""),index=index}
        end
    end
    return options
end
-- Live off-turn planning lasts until that hero takes their own turn (reset)
-- or the round changes. Other heroes' turns are not activation boundaries.
function M.epoch(state,live)
    local round=tostring(state.currentRound)..":"..tostring(state.dayRound)
    return live and round or tostring(state.turnNumber)..":"..round
end
function M.observe(context,state,epoch)
    if context.unitEpoch~=epoch then
        context.unitEpoch=epoch
        context.unitPrevious={}
        context.unitActive={}
        context.unitDecisions={}
        context.unitDisplayedChoices={}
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
    context.unitDecisions=context.unitDecisions or {}
    for guid in pairs(context.unitDecisions) do if not active[guid] then context.unitDecisions[guid]=nil end end
end
function M.reset(context)
    context.unitPrevious={}
    context.unitActive={}
    context.unitEpoch=nil
    context.unitDecisions={}
    context.unitDisplayedChoices={}
end
-- Resolve physical ownership once across both overlapping zones. No token
-- may power two Units, or a Unit and an Action in the same planning scan.
function M.payments(state,playObjects,unitObjects,physical)
    local cards,areas,seen,owners,counts={},{},{},{},{}
    for _,entry in ipairs(state and state.units or {}) do
        cards[#cards+1]=entry.unit
        areas[entry.guid]=physical.footprint(entry.unit)
    end
    for _,objects in ipairs({playObjects or {},unitObjects or {}}) do
        for _,obj in ipairs(objects) do
            if not seen[obj.guid] then
                seen[obj.guid]=true
                if physical.readyForXZ(obj) then
                    local color=physical.manaColor(obj)
                    if color~=nil then
                        local owner=payment.bestManaCard(obj,cards,areas,function() return true end)
                        if owner~=nil then
                            owners[obj.guid]=owner.guid
                            local c=counts[owner.guid] or {}
                            c[color]=(c[color] or 0)+1
                            counts[owner.guid]=c
                        end
                    end
                end
            end
        end
    end
    return counts,owners
end
function M.evaluate(context,state,definitions,day,countsByUnit)
    local rows,records={},{}
    context.unitDisplayedChoices={}
    local gold=function() return day end
    local black=function() return not day end
    local function paid(ability,counts)
        return payment.unitAbilityPaid(ability,counts,gold,black)
    end
    local evaluator=factory({totalsKeys=keys},paid,gold)
    local decide=choiceFactory({
        unitManaCounts=function() return {} end,
        unitManaSignature=function(counts) return payment.unitManaSignature(counts,gold,black) end,
        unitAbilityPaid=paid,resourceCardsGoldAllowed=gold
    })
    context.unitDecisions=context.unitDecisions or {}
    for _,entry in ipairs(state and state.units or {}) do
        if context.unitActive[entry.guid] and entry.ready==false and entry.unwounded then
            local abilities=definitions[entry.guid]
            local counts=countsByUnit and countsByUnit[entry.guid] or {}
            local options=M.options(abilities,countsByUnit~=nil)
            local selected=context.selections[entry.guid]
            local selectedKey=selected and selected.effect or nil
            local option=options[1]
            for _,candidate in ipairs(options) do if candidate.key==selectedKey then option=candidate break end end
            local banners=state.bannersByUnit and state.bannersByUnit[entry.guid]
            local resources=nil
            local shown=options
            local ambiguous=false
            if countsByUnit~=nil and abilities~=nil and not abilities.multi then
                local state=context.unitDecisions[entry.guid] or {}
                context.unitDecisions[entry.guid]=state
                -- Only consume a new click once. A free choice supplies the
                -- family hint when multiple paid options become available.
                if state.selectionKey~=selectedKey then
                    state.selectionKey=selectedKey
                    for _,candidate in ipairs(options) do
                        if candidate.key==selectedKey then
                            if abilities[candidate.index].manaCost then state.manaChoice=candidate.index
                            else state.choice=candidate.index end
                            break
                        end
                    end
                end
                if state.choice==nil then
                    for _,candidate in ipairs(options) do
                        if abilities[candidate.index].manaCost==nil then state.choice=candidate.index break end
                    end
                end
                local decision=decide(entry.unit,abilities,state,counts)
                ambiguous=decision.ambiguous and decision.index==nil
                shown={}
                option=nil
                for _,candidate in ipairs(options) do
                    if candidate.index==decision.index then option=candidate end
                    for _,index in ipairs(decision.display) do
                        if candidate.index==index then shown[#shown+1]=candidate break end
                    end
                end
                -- Unsupported paid abilities are not silently replaced with
                -- free abilities. The decision remains visibly unresolved.
            end
            if banners==nil or next(banners)==nil then
                if option then
                    resources=evaluator.unitAbilityResources(abilities[option.index],counts,{},0,false)
                    if resources~=nil then context.unitDisplayedChoices[entry.guid]=option.index end
                end
                if #shown>1 or (not option and #shown>0) then
                    rows[#rows+1]={guid=entry.guid,kind="unit",name=entry.unit.getName(),
                        selected=option and option.key or nil,options=shown}
                end
            end
            records[#records+1]={guid=entry.guid,rule="unit",posture=ambiguous and "choose paid ability" or "activated",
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
