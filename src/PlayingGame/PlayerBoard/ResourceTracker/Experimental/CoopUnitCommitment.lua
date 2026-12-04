-- Seat-local Unit proof. Never activate, wound, move or destroy a Unit.
local M={}
local function copy(t)
    local out={}
    for k,v in pairs(t or {}) do out[k]=type(v)=="table" and copy(v) or v end
    return out
end
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local fields={move=true,influence=true,healing=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"","Fire","Ice","ColdFire","Psychic"}) do fields[family..suffix]=true end
end
local display={row=true,key=true,tooltip=true,icon=true,iconOverlay=true,iconOverlayColor=true,buttonLabel=true}
local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
function M.observe(state,context,counts,owners,day)
    if not state then return nil end
    local proof={units={},payments=copy(owners),day=day==true,nativeCommandCount=state.nativeCommandCount}
    for _,entry in ipairs(state.units or {}) do
        local banners=(state.bannersByUnit or {})[entry.guid]
        proof.units[entry.guid]={ready=entry.ready==true,unwounded=entry.unwounded==true,
            woundCount=entry.woundCount or 0,attached=banners~=nil and next(banners)~=nil,
            commandGUID=entry.commandGUID,commandSettled=entry.commandSettled==true,
            active=(context.unitActive or {})[entry.guid]==true,
            ability=(context.unitDisplayedChoices or {})[entry.guid],
            counts=copy((counts or {})[entry.guid])}
    end
    return proof
end
function M.describe(result,eligible)
    local proof=result.coopUnitObservation
    local records={}
    for _,r in ipairs(result.observed or {}) do
        if r.rule=="unit" then
            if records[r.guid] then return nil,"Duplicate Unit activation" end
            records[r.guid]=r
        end
    end
    if not proof then
        if next(records) or next(eligible or {}) then return nil,"Unit ownership unavailable" end
        return {}
    end
    local out=copy(proof)
    out.resources={}
    for guid,record in pairs(records) do
        local unit=proof.units[guid]
        if not unit or not unit.active or unit.ready or not unit.unwounded or unit.attached
            or record.posture~="activated" or record.skipped or type(unit.ability)~="number"
            or type(record.resources)~="table" then return nil,"Unverified Unit activation" end
        out.resources[guid]=copy(record.resources)
    end
    for guid in pairs(eligible or {}) do
        local unit=proof.units[guid]
        if not unit or not unit.unwounded or unit.attached then return nil,"Unverified damage Unit" end
    end
    for guid,unit in pairs(proof.units) do
        if unit.active and not records[guid] then return nil,"Missing activated Unit" end
    end
    return out
end
function M.validate(proof,units,unitRules,cardData)
    local sources={}
    for guid,resources in pairs(proof.resources or {}) do
        local u=proof.units[guid]
        local abilities=unitRules(guid)
        local ability=abilities and not abilities.multi and abilities[u.ability]
        if not ability or not units[guid] then return nil,"Unit ability unavailable" end
        local numeric={}
        for key,value in pairs(ability) do
            if fields[key] and type(value)=="number" and value>=0 then numeric[key]=value
            elseif not display[key] and key~="manaCost" then return nil,"Special Unit ability deferred" end
        end
        if not same(numeric,resources) then return nil,"Unit resources differ from printed ability" end
        if ability.manaCost then
            if not payment.unitAbilityPaid(ability,u.counts,function() return proof.day end,function() return not proof.day end) then
                return nil,"Unit mana payment missing"
            end
            local total,assigned=0,0
            for _,amount in pairs(u.counts) do total=total+amount end
            for _,owner in pairs(proof.payments or {}) do if owner==guid then assigned=assigned+1 end end
            if assigned==0 or assigned~=total then return nil,"Unit mana ownership differs" end
        end
        sources[guid]={ability=u.ability,resources=copy(resources),counts=copy(u.counts)}
    end
    local resistKeys={Physical="P",Fire="F",Ice="I"}
    for guid,unit in pairs(units or {}) do
        local data=cardData(guid)
        local resist={}
        for _,name in ipairs(data and data.resistance or {}) do resist[resistKeys[name] or name]=true end
        if not data or unit.guid~=guid or unit.wounded or unit.fortitudeGUID
            or unit.armour~=tonumber(data.armour) or unit.level~=math.max(1,tonumber(data.level) or 1)
            or not same(unit.resist,resist) or unit.arcaneImmunity~=(data.arcaneImmunity==true)
            or unit.arcaneVulnerability~=(data.arcaneVulnerability==true) then
            return nil,"Unit defence differs from printed values"
        end
    end
    return sources
end
function M.consequences(plan,results,units)
    local out,seen={},{}
    for key,result in pairs(results or {}) do
        for _,entry in ipairs(result.units or {}) do
            local guid=entry.unit and entry.unit.guid
            if not guid or seen[guid] or not units[guid] or entry.fortitudePrevented or entry.alreadyApplied then
                return nil,"Unsupported Unit consequence"
            end
            seen[guid]=true
            local wounds=entry.wounded and entry.wounds or 0
            if type(wounds)~="number" or wounds<0 or wounds>2 or wounds%1~=0 then return nil,"Invalid Unit wound count" end
            out[#out+1]={guid=guid,attackKey=key,wounds=wounds,destroyed=entry.destroyed==true,
                absorbed=entry.absorbed}
        end
    end
    table.sort(out,function(a,b) return a.guid<b.guid end)
    local expected=copy(plan.units)
    table.sort(expected,function(a,b) return a.guid<b.guid end)
    if not same(out,expected) then return nil,"Unit consequence plan differs" end
    return out
end
-- Previously activated, surviving independent offensive Units. This is
-- read-only evidence, not a new activation or permission to reuse a Unit.
function M.lateSources(lock,layout,definitions,ready,commandAllowed,choices,manaForUnit,day)
    local out={}
    local units=lock and lock.coopUnits
    if not units or not layout then return out end
    local live,injured={},{}
    for _,entry in ipairs(layout.units or {}) do live[entry.guid]=entry end
    for _,entry in ipairs(units.consequences or {}) do
        if entry.destroyed or (entry.wounds or 0)>0 then injured[entry.guid]=true end
    end
    local destinations=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CommittedDestinations").resolve(lock)
    for _,source in ipairs(lock.sources or {}) do
        local guid=source.guid
        local saved=(units.sources or {})[guid]
        local observed=((units.proof or {}).units or {})[guid]
        local entry=live[guid]
        local abilities=definitions(guid)
        local ability=saved and abilities and not abilities.multi and abilities[saved.ability]
        local target=(lock.targets or {})[source.key]
        if source.kind=="unit" and source.key==guid and source.activationIndex==1
            and saved and observed and observed.active and not observed.ready and observed.unwounded
            and not observed.attached and saved.ability==observed.ability
            and ability and not ability.manaCost and entry and entry.ready==false
            and entry.unwounded==true and ready(entry.unit) and not injured[guid]
            and not next((layout.bannersByUnit or {})[guid] or {})
            and not (lock.sourceKeys or {})[guid] and not (lock.spentRange or {})[guid]
            and not source.noAttackPhase and destinations[target] then
            local numeric,valid={},true
            for key,value in pairs(ability) do
                if fields[key] and type(value)=="number" and value>=0 then numeric[key]=value
                elseif not display[key] then valid=false end
            end
            local family,count=nil,0
            for _,f in ipairs({"attack","ranged","siege"}) do
                if (source[f] or 0)>0 then family=f count=count+1 end
            end
            for key,value in pairs(numeric) do
                if value>0 and (not family or key:sub(1,#family)~=family) then valid=false end
            end
            if valid and count==1 and same(numeric,saved.resources)
                and same(numeric,source.resources) then
                out[guid]={source=copy(source),target=target,family=family,ability=saved.ability}
            end
        end
    end
    -- A previously Ready Unit may now have its own command on its card.
    -- Paid abilities take priority over free choices, as in production.
    -- Only a verified single physical payment is supported in this slice.
    if commandAllowed then
        local targets={}
        for guid in pairs(destinations) do targets[#targets+1]=guid end
        table.sort(targets)
        local pre=(units.proof or {}).units or {}
        for guid,entry in pairs(live) do
            local observed=pre[guid]
            if not out[guid] and observed and observed.ready and observed.unwounded
                and not observed.active and not observed.attached and observed.commandSettled
                and observed.commandGUID and observed.commandGUID==entry.commandGUID
                and entry.commandOnUnit and entry.commandSettled and entry.ready==false
                and entry.unwounded==true and ready(entry.unit) and not injured[guid]
                and not next((layout.bannersByUnit or {})[guid] or {})
                and not (units.sources or {})[guid] and not (lock.objectKeys or {})[guid]
                and not (lock.sourceKeys or {})[guid] and not (lock.spentRange or {})[guid]
                and targets[1] and commandAllowed(entry.commandGUID,guid) then
                local abilities=definitions(guid)
                local options,records={},{}
                local counts=manaForUnit and manaForUnit(guid,entry) or nil
                local valid=abilities~=nil and not abilities.multi and (not manaForUnit or counts~=nil)
                local paid={}
                for index,ability in ipairs(abilities or {}) do
                    if ability.manaCost then
                        if not manaForUnit then valid=false break end
                        if counts and payment.unitAbilityPaid(ability,counts,function() return day==true end,function() return day~=true end) then
                            paid[index]=true
                        end
                    end
                end
                for index,ability in ipairs(abilities or {}) do
                    local eligible=next(paid) and paid[index] or (not next(paid) and not ability.manaCost)
                    local numeric,family,total,pure={},nil,0,true
                    for key,value in pairs(ability) do
                        if fields[key] and type(value)=="number" and value>=0 then
                            if value>0 then
                                local f=key:match("^(attack)") or key:match("^(ranged)") or key:match("^(siege)")
                                if not f or (family and family~=f) then pure=false
                                else family=f total=total+value numeric[key]=value end
                            end
                        elseif not display[key] and key~="manaCost" then pure=false end
                    end
                    -- A payable non-offensive/complex ability can override
                    -- the preview; defer instead of hiding that conflict.
                    if paid[index] and not (pure and family and total>0) then valid=false end
                    if eligible and pure and family and total>0 then
                        records[index]={source={guid=guid,key=guid,kind="unit",activationIndex=1,
                            name=guid,resources=numeric,[family]=total},target=targets[1],
                            family=family,ability=index,commandGUID=entry.commandGUID,newActivation=true}
                        local labels={}
                        for key,value in pairs(numeric) do labels[#labels+1]=key.." "..value end
                        table.sort(labels)
                        options[#options+1]={key="unit:"..index,index=index,label=table.concat(labels," + ")}
                    end
                end
                if valid and #options>0 then
                    local wanted=(choices or {})[guid]
                    local selected=records[wanted] or records[options[1].index]
                    selected.options=options
                    out[guid]=selected
                end
            end
        end
    end
    return out
end
-- Observe only the two seat-local zones. Count an isolated, settled token
-- centred on exactly one Unit; ambiguous or reserved overlap invalidates
-- that Unit's proof, rather than treating it as an unpaid activation.
function M.observeLateMana(state,seat,layout,objects,physical)
    local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment")
    local counts,invalid,seen,areas,cards={},{},{},{},{}
    for _,entry in ipairs(layout and layout.units or {}) do
        areas[entry.guid]=physical.footprint(entry.unit)
        counts[entry.guid]={}
    end
    for _,obj in ipairs(objects or {}) do
        if obj.type=="Card" and not areas[obj.guid] then cards[#cards+1]=physical.footprint(obj) end
    end
    for _,obj in ipairs(objects or {}) do
        if not seen[obj.guid] then
            seen[obj.guid]=true
            local color=physical.manaColor(obj)
            if color or obj.type=="Dice" then
                local footprint=physical.footprint(obj)
                local owners={}
                for guid,area in pairs(areas) do
                    if physical.overlaps(footprint,area) then owners[#owners+1]=guid end
                end
                if #owners>0 then
                    local owner=owners[1]
                    local area=areas[owner]
                    local ambiguous=#owners~=1 or math.abs(footprint.x-area.x)>=area.halfX
                        or math.abs(footprint.z-area.z)>=area.halfZ
                    for _,card in ipairs(cards) do
                        if physical.overlaps(footprint,card) then ambiguous=true break end
                    end
                    local claim=(state.manaClaimHeldDice or {})[obj.guid]
                    local available=color and physical.readyForXZ(obj)
                        and not policy.reserved(state,obj.guid) and not policy.heldForReturn(state,obj.guid)
                        and not (claim and claim.round==state.currentRound)
                        and (obj.type~="Dice" or policy.sourcePaymentReady(state,seat,obj.guid))
                    if ambiguous or not available or next(counts[owner]) then
                        for _,guid in ipairs(owners) do invalid[guid]=true end
                    else counts[owner][color]=1 end
                end
            end
        end
    end
    for guid in pairs(invalid) do counts[guid]=nil end
    return counts
end
function M.liveLateSources(lock,state,seat,layout,definitions,physical,choices)
    if not layout then return {} end
    local objects,seen={},{}
    for _,zones in ipairs({playerUnitAreas or {},playerPlayAreas or {}}) do
        local zone=zones[seat] and getObjectFromGUID(zones[seat])
        if not zone then return {} end
        for _,obj in ipairs(zone.getObjects()) do
            if not seen[obj.guid] and physical.zoneFootprintContainsXZ(obj,zone) then
                seen[obj.guid]=true objects[#objects+1]=obj
            end
        end
    end
    local counts=M.observeLateMana(state,seat,layout,objects,physical)
    local day=state.dayRound==true
    for _,hero in ipairs(turnOrder or {}) do
        if hero.seatPos==seat and (hero.avatarLocation=="dungeon" or hero.avatarLocation=="tomb") then day=false end
    end
    return M.lateSources(lock,layout,definitions,physical.readyForXZ,
        function(token,guid) return M.commandAvailable(state,token,guid) end,choices,
        function(guid) return counts[guid] end,day)
end
function M.lateChoiceRows(records)
    local rows={}
    for guid,record in pairs(records or {}) do
        if record.newActivation and #(record.options or {})>1 then
            rows[#rows+1]={guid=guid,kind="unit",lateUnit=true,selected="unit:"..record.ability,
                options=copy(record.options)}
        end
    end
    table.sort(rows,function(a,b) return a.guid<b.guid end)
    return rows
end
function M.selectLateChoice(receipt,row,key)
    if not receipt or receipt.status~="complete" or not row or not row.lateUnit then return false end
    for _,option in ipairs(row.options or {}) do
        if option.key==key then
            receipt.lateUnitChoices=receipt.lateUnitChoices or {}
            receipt.lateUnitChoices[row.guid]=option.index
            return true
        end
    end
    return false
end
-- Read existing round-scoped command ownership without mutating history.
function M.commandAvailable(state,token,guid)
    local spent=state and state.unitSpentCommandTokens
    if not spent or spent.round~=(tonumber(state.currentRound) or 0) then return true end
    return not (spent.tokens or {})[token]
        and (not (spent.owners or {})[token] or spent.owners[token]==guid)
end
return M
