-- One-way handover of planning intent. No draft amounts, phase locks,
-- damage decisions, payment receipts, reward effects or Unit activations are
-- promoted to authoritative state. The live scanner revalidates the intent.
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
local influence=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningInfluence")
local M={}
local families={attack=true,block=true,ranged=true,siege=true,move=true,influence=true}
local function amount(source,family)
    if family=="influence" then return source.autoPsychic and (tonumber(source.autoInfluencePool) or 0) or 0 end
    return tonumber(source[family]) or 0
end
function M.capture(context,state)
    if not context or not context.live or not context.offturn or not context.ready then return nil end
    local result={seat=context.seat,hero=context.hero,round=state.currentRound,day=state.dayRound,
        choices={},unitChoices={},moveRoles={},influenceRoles={},assignments={},manualMelee={},group={},candidates={},effects={},effectSlots={}}
    if not (context.lastRead and context.lastRead.error) then
        for guid,role in pairs(context.moveRoles or {}) do
            if role=="combat" or role=="movement" then result.moveRoles[guid]=role end
        end
        for guid,role in pairs(context.influenceRoles or {}) do
            if role=="combat" or role=="interaction" then result.influenceRoles[guid]=role end
        end
    end
    if not (context.lastRead and context.lastRead.error) and context.unitEpoch==tostring(state.currentRound)..":"..tostring(state.dayRound) then
        for guid,index in pairs(context.unitDisplayedChoices or {}) do
            if context.unitActive and context.unitActive[guid] and type(index)=="number" and index>=1 and index%1==0 then
                result.unitChoices[guid]=index
            end
        end
    end
    for guid,selection in pairs(context.selections or {}) do
        local copy={}
        if type(selection.effect)=="string" and not selection.effect:match("^unit:") then copy.effect=selection.effect end
        if type(selection.sideways)=="string" then copy.sideways=selection.sideways end
        if next(copy) then result.choices[guid]=copy end
    end
    -- Preserve displayed defaults too, unless the card has an explicit
    -- preference for that posture. The production choice policy still
    -- checks that the preference exists among the live legal options.
    for _,row in ipairs(context.choiceRows or {}) do
        if row.kind~="unit" and type(row.selected)=="string" then
            local copy=result.choices[row.guid] or {}
            local field=row.sideways and "sideways" or "effect"
            if copy[field]==nil then copy[field]=row.selected end
            result.choices[row.guid]=copy
        end
    end
    for key,target in pairs(context.combatDraft and context.combatDraft.assignments or {}) do
        if type(key)=="string" and type(target)=="string" then result.assignments[key]=target end
    end
    for key,chosen in pairs(context.combatDraft and context.combatDraft.manualMelee or {}) do
        if chosen==true and result.assignments[key] and result.assignments[key]:match("#attack$") then
            result.manualMelee[key]=true
        end
    end
    -- Capture only resolved, bounded direct-effect intent. Never copy an
    -- aggregate, resources, damage, or an immunity outcome into live state.
    if not (context.lastRead and context.lastRead.error) then
        local preview=context.combatPreview
        if preview and not preview.deferred and not preview.lockInvalid then
            for _,row in ipairs(preview.rows or {}) do
                if row.effect and not row.effect.all and row.target and row.target.enemy then
                    local spec={}
                    for key,value in pairs(row.effect) do
                        if type(value)=="number" or type(value)=="string" or type(value)=="boolean" then spec[key]=value end
                    end
                    local intent={source=row.guid,enemy=row.target.enemy,spec=spec}
                    local preference=context.combatDraft and context.combatDraft.attackSlots
                        and context.combatDraft.attackSlots[row.key]
                    if preference and preference.enemy==intent.enemy and preference.index==row.attackSlot
                        and preference.signature==row.slotSignature then
                        for _,option in ipairs(row.attackSlots or {}) do
                            if option.index==row.attackSlot then
                                intent.slot={index=option.index,slot=option.slot,key=option.key}
                                break
                            end
                        end
                    end
                    result.effects[row.key]=intent
                end
            end
        end
    end
    for guid,chosen in pairs(context.combatDraft and context.combatDraft.group or {}) do
        if chosen==true then result.group[guid]=true end
    end
    for guid in pairs(context.playCandidates or {}) do result.candidates[guid]=true end
    return result
end
local function sameSpec(a,b)
    if not a or not b then return false end
    for key,value in pairs(a) do if b[key]~=value then return false end end
    for key,value in pairs(b) do if a[key]~=value then return false end end
    return true
end
-- Called only for a currently paid, upright, non-repeated live card effect.
-- Map the private row key to the actual production key at the call site.
function M.claimEffect(snapshot,draftKey,source,spec,existing,eligible)
    local intent=snapshot and snapshot.effects and snapshot.effects[draftKey]
    if not intent then return nil end
    snapshot.effects[draftKey]=nil
    if existing or intent.source~=source or not sameSpec(intent.spec,spec)
        or not eligible(intent.enemy) then return nil end
    return intent
end
function M.recordEffectSlot(snapshot,intent,aggregate,previousCount)
    if not snapshot or not intent or not intent.slot or not aggregate then return end
    local reduction=aggregate.attackReductions[previousCount+1]
    if not reduction or reduction.source~=intent.source then return end
    local byEnemy=snapshot.effectSlots[intent.enemy] or {}
    snapshot.effectSlots[intent.enemy]=byEnemy
    byEnemy[reduction.id or tostring(reduction.source)]={source=intent.source,slot=intent.slot}
end
-- The production-generated reduction IDs may differ from draft row IDs.
-- Walk the actual ordered reductions, validating each request after earlier
-- choices have taken effect. Existing live choices are never replaced.
function M.restoreEffectSlots(snapshot,entry,choices,enemyAttacks)
    local pending=snapshot and snapshot.effectSlots and snapshot.effectSlots[entry.guid]
    if not pending or entry.destroyed or entry.preview or entry.attackOnly or entry.data.monsters then return end
    snapshot.effectSlots[entry.guid]=nil
    local selected=choices[entry.guid] or {}
    for _,reduction in ipairs(entry.attackReductions or {}) do
        local id=reduction.id or tostring(reduction.source)
        local intent=pending[id]
        if intent and intent.source==reduction.source and selected[id]==nil then
            local requested={}
            for key,value in pairs(selected) do requested[key]=value end
            requested[id]=intent.slot.index
            local valid=false
            enemyAttacks(entry,false,requested,function(key,options,index)
                if key==id and index==intent.slot.index then
                    for _,option in ipairs(options) do
                        if option.index==index and option.slot==intent.slot.slot and option.key==intent.slot.key then valid=true break end
                    end
                end
            end)
            if valid then selected[id]=intent.slot.index end
        end
    end
    if next(selected) then choices[entry.guid]=selected end
end
function M.matches(snapshot,hero,state)
    return snapshot and hero and hero.seatPos==snapshot.seat and hero.mage==snapshot.hero
        and snapshot.round==state.currentRound and snapshot.day==state.dayRound
end
function M.choices(snapshot,selected,objects,placements,eligible)
    for guid,choice in pairs(snapshot.choices) do
        local obj=objects[guid]
        if obj and placements[guid]=="play" and eligible(obj) then
            local current=selected[guid] or {}
            for field,value in pairs(choice) do
                if current[field]==nil then current[field]=value end
            end
            selected[guid]=current
        end
    end
end
-- Preserve the physical role preference only for sources observed again
-- on this player's production board. The production scan determines amounts.
function M.moveRoles(snapshot,roles,objects,placements,eligible)
    for guid,role in pairs(snapshot.moveRoles or {}) do
        local obj=objects[guid]
        if obj and placements[guid]=="play" and eligible(obj) and roles[guid]==nil then
            roles[guid]=role
        end
    end
end
function M.unitMoveRole(snapshot,roles,unit,recordKey,activation)
    local role=snapshot.moveRoles and snapshot.moveRoles[unit.guid]
    if (role=="combat" or role=="movement") and activation
        and activation.seatPos==snapshot.seat and not activation.priorTurnSpent
        and not activation.callOffer and not activation.frozenCounts and not activation.bannerFearSelected
        and roles[recordKey]==nil then
        roles[recordKey]=role
    end
end
function M.influenceRoles(snapshot,roles,objects,placements,eligible)
    for guid,role in pairs(snapshot.influenceRoles or {}) do
        local obj=objects[guid]
        if obj and placements[guid]=="play" and eligible(obj) and roles[guid]==nil
            and (role=="interaction" or role=="combat") then roles[guid]=role end
    end
end
function M.unitInfluenceRole(snapshot,roles,unit,recordKey,activation)
    local role=snapshot.influenceRoles and snapshot.influenceRoles[unit.guid]
    if (role=="combat" or role=="interaction") and activation
        and activation.seatPos==snapshot.seat and not activation.priorTurnSpent
        and not activation.callOffer and not activation.frozenCounts and not activation.bannerFearSelected
        and roles[recordKey]==nil then roles[recordKey]=role end
end
-- A planning preference is never an activation receipt. Try it against
-- the production Unit choice policy on a disposable copy, and only apply
-- a selection that the current real activation can legally produce.
function M.unitChoice(snapshot,unit,abilities,activation,counts,decide)
    local index=snapshot and snapshot.unitChoices and snapshot.unitChoices[unit.guid]
    if index==nil then return false end
    snapshot.unitChoices[unit.guid]=nil
    if not activation or activation.seatPos~=snapshot.seat or activation.priorTurnSpent
        or activation.callOffer or activation.frozenCounts~=nil or activation.bannerFearSelected
        or abilities.multi or not abilities[index] then return false end
    local trial={}
    for key,value in pairs(activation) do trial[key]=value end
    if abilities[index].manaCost then
        trial.manaChoice=index
        trial.lastPaidIndex=nil
    else
        trial.choice=index
        trial.manaChoice=nil
        trial.lastPaidIndex=nil
    end
    local decision=decide(unit,abilities,trial,counts)
    if decision.index~=index then return false end
    activation.choice=trial.choice
    activation.manaChoice=trial.manaChoice
    activation.lastPaidIndex=trial.lastPaidIndex
    activation.manaSignature=decision.signature
    return true
end
-- The production calculator joins adjacent enemy rows; the prototype can
-- group arbitrary enemies. Transfer only an exact contiguous group.
local function groupTarget(snapshot,entries,joined)
    local count,first,last=0,nil,nil
    for guid in pairs(snapshot.group) do count=count+1 end
    if count<2 then return nil end
    local actual=0
    for i,entry in ipairs(entries) do
        if snapshot.group[entry.guid] then
            if entry.attackOnly or entry.preview or entry.destroyed then return nil end
            first=first or i last=i actual=actual+1
        end
    end
    if actual~=count or last-first+1~=count then return nil end
    local ids={}
    for i=first,last do ids[#ids+1]=entries[i].guid end
    table.sort(ids)
    for i=first+1,last do joined[entries[i].guid]=true end
    return "group:"..table.concat(ids,","),entries[first].guid
end
function M.targets(snapshot,sources,entries,state,joined,accepts)
    local live={}
    for _,entry in ipairs(entries) do
        if not entry.preview and not entry.destroyed then live[entry.guid]=entry end
    end
    local groupKey,groupLeader=groupTarget(snapshot,entries,joined)
    -- Production may split one object into more than one source. Only
    -- transfer an unambiguous mapping, rather than inventing a split or
    -- overwriting a different target that the production scan already set.
    local candidate,conflicts,sourceCount,reservations={},{},{},{}
    for _,source in ipairs(sources) do
        for family in pairs(families) do
            if amount(source,family)>0 then
                local key=source.guid.."#"..family
                sourceCount[key]=(sourceCount[key] or 0)+1
            end
        end
    end
    for _,source in ipairs(sources) do
        for family in pairs(families) do
            local key=source.guid.."#"..family
            local raw=snapshot.assignments[key]
            if type(raw)=="string" and sourceCount[key]==1 and amount(source,family)>0 then
                local target,phase=raw:match("^(.+)#([^#]+)$")
                if target==groupKey then target=groupLeader end
                if target and live[target] and (phase==family
                    or ((family=="ranged" or family=="siege") and (phase=="attack" or phase=="range")))
                    and (not live[target].attackOnly or family=="block" or family=="move" or family=="influence")
                    and (family~="move" or (snapshot.moveRoles and snapshot.moveRoles[source.guid]=="combat"
                        and ((live[target].data and live[target].data.cumbersome==true)
                            or (live[target].perks and live[target].perks.cumbersome==true))))
                    and (family~="influence" or (snapshot.influenceRoles and snapshot.influenceRoles[source.guid]=="combat"
                        and influence.psychic({data=live[target].data,perks=live[target].perks,settled=true})))
                    and accepts(source,target) then
                    if candidate[source.key] and candidate[source.key]~=target then conflicts[source.key]=true end
                    candidate[source.key]=target
                    if phase=="attack" and snapshot.manualMelee and snapshot.manualMelee[key]
                        and phasePolicy.canReserve(source,family) then
                        reservations[source.key]={target=target,family=family}
                    end
                end
            end
        end
    end
    for key,target in pairs(candidate) do
        if not conflicts[key] and state.targets[key]==nil then
            state.targets[key]=target
            state.explicit[key]=true
            if reservations[key] then
                state.rangeMelee=state.rangeMelee or {}
                state.rangeMelee[key]=reservations[key]
            end
        end
    end
    for _,source in ipairs(sources) do phasePolicy.apply(source,state) end
end
-- Apply a committed participant's late target intent directly from the
-- saved receipt, independently of the disposable private UI context.
-- Call only on the first fresh active-seat production scan, before late
-- sources are decorated with damagePhaseWound. Never modify the phase lock.
function M.committedTargets(ledger,sources,entries,state,available,accepts,clearArrow,lateUnits,lateSkills)
    local receipt=ledger and ledger.coopCommit
    local lock=ledger and ledger.phaseLock
    if not receipt or receipt.status~="complete" or receipt.lateTargetsImported
        or not lock then return false end
    local live,original,byKey,duplicate={},{},{},{}
    local survivors=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase").committedDestinations(lock)
    for _,entry in ipairs(entries or {}) do
        if not entry.preview and not entry.attackOnly and not entry.destroyed then live[entry.guid]=true end
    end
    for _,source in ipairs(lock.sources or {}) do original[source.key]=source end
    for _,source in ipairs(sources or {}) do
        if byKey[source.key] then duplicate[source.key]=true end
        byKey[source.key]=source
    end
    local assigned={}
    for _,enemy in ipairs(receipt.scope and receipt.scope.enemies or {}) do assigned[enemy]=true end
    local latePhase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
    for guid,proof in pairs(latePhase.committedLateProofs(lock,receipt)) do
        local family=proof.family
        local key=guid.."#"..tostring(family)
        local target=(receipt.lateTargets or {})[key] or (lock.targets or {})[guid]
        local source,saved=byKey[guid],original[guid]
        if not saved and (receipt.lateAddedCards or {})[guid] then
            saved={guid=guid,resources=proof.resources,[family]=proof.amount}
        end
        if target and assigned[target] and live[target] and survivors[target]
            and not duplicate[guid] and source and saved
            and source.guid==guid and source.kind=="card" and saved.guid==guid
            and not (lock.objectKeys or {})[guid] and not (lock.sourceKeys or {})[guid]
            and not (lock.coopUnavailableAttack or {})[guid]
            and not (lock.spentRange or {})[guid]
            and (family=="attack" or family=="ranged" or family=="siege")
            and (tonumber(source[family]) or 0)>0 and source[family]==saved[family]
            and available(guid,proof,source) and accepts(source,target)
            and not state.explicit[guid] then
            local same=true
            for field,value in pairs(source.resources or {}) do
                if value~=(saved.resources or {})[field] then same=false end
            end
            for field,value in pairs(saved.resources or {}) do
                if value~=(source.resources or {})[field] then same=false end
            end
            for _,other in ipairs({"attack","ranged","siege","block","move","psychicInfluence"}) do
                if other~=family and (tonumber(source[other]) or 0)>0 then same=false end
            end
            if same and (family=="attack" or phasePolicy.canReserve(source,family)) then
                if clearArrow then clearArrow(guid) end
                state.targets[guid]=target
                state.explicit[guid]=true
                if family~="attack" then
                    state.rangeMelee=state.rangeMelee or {}
                    state.rangeMelee[guid]={target=target,family=family}
                    phasePolicy.apply(source,state)
                end
            end
        end
    end
    for guid,record in pairs(lateUnits or {}) do
        local source=byKey[guid]
        local saved=record.source
        local target=(receipt.lateTargets or {})[guid.."#"..record.family] or record.target
        if not assigned[target] or not survivors[target] then target=record.target end
        if not duplicate[guid] and source and source.kind=="unit" and source.guid==guid
            and source.activationIndex==1 and saved and live[target] and assigned[target] and survivors[target]
            and not state.explicit[guid] and accepts(source,target)
            and sameSpec(source.resources or {},saved.resources or {})
            and (record.family=="attack" or phasePolicy.canReserve(source,record.family)) then
            if clearArrow then clearArrow(guid) end
            state.targets[guid]=target
            state.explicit[guid]=true
            if record.family~="attack" then
                state.rangeMelee=state.rangeMelee or {}
                state.rangeMelee[guid]={target=target,family=record.family}
                phasePolicy.apply(source,state)
            end
        end
    end
    for guid,record in pairs(lateSkills or {}) do
        local source=byKey[guid]
        local saved=record.source
        local target=(receipt.lateTargets or {})[guid.."#"..record.family] or record.target
        if not assigned[target] or not survivors[target] then target=record.target end
        if not duplicate[guid] and source and source.kind=="skill" and source.guid==guid
            and saved and live[target] and assigned[target] and survivors[target]
            and not state.explicit[guid] and accepts(source,target)
            and sameSpec(source.resources or {},saved.resources or {})
            and (record.family=="attack" or phasePolicy.canReserve(source,record.family)) then
            if clearArrow then clearArrow(guid) end
            state.targets[guid]=target
            state.explicit[guid]=true
            if record.family~="attack" then
                state.rangeMelee=state.rangeMelee or {}
                state.rangeMelee[guid]={target=target,family=record.family}
                phasePolicy.apply(source,state)
            end
        end
    end
    -- Do not overwrite later active-player edits or repeat the import on reload.
    receipt.lateTargetsImported=true
    return true
end
return M
