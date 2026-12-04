-- Build a production-shaped candidate from a verified, reversible city
-- draft. No active calculator state, saved ledger or TTS object is changed.
-- Bounded numeric Deeds, contiguous groups and defensive Move/Influence.
-- Supported direct enemy effects and same-target numeric mixes are rebuilt.
-- Printed independent Block/Attack splits and Dodge reductions are supported.
-- Verified ordinary stronger-side/discard links retain physical ownership.
local root="PlayingGame.PlayerBoard.ResourceTracker."
local phase=require(root.."Experimental.PlanningPhase")
local properties=require(root.."Combat.EnemyProperties")
local block=require(root.."Combat.BlockCalculation")
local range=require(root.."Combat.RangeResult")
local groups=require(root.."Combat.EnemyGroups")
local damage=require(root.."Combat.DamageCalculation")
local earlyFactory=require(root.."Combat.EarlyCombatPhase")
local fingerprint=require(root.."Combat.WoundConfirmation").decisionFingerprint
local automatic=require(root.."Combat.AutomaticPools")
local movement=require(root.."Experimental.PlanningMove")
local influence=require(root.."Experimental.PlanningInfluence")
local M={}
local families={"ranged","siege","block","attack"}
local allowedRule={normal=true,powered=true,normalChoices=true,poweredChoices=true,
    enemyEffect=true,separateEffectTarget=true,separateEffectTargetAllSides=true,
    normalTrackerNeutral=true,poweredTargetBonuses=true,dodgeAttackSplit=true,conditionalAttackNoWounds=true}
local effectPolicy=require(root.."Experimental.PlanningEnemyEffects")
local linkCommitment=require(root.."Experimental.CoopLinkCommitment")
local unitCommitment=require(root.."Experimental.CoopUnitCommitment")
function M.build(config,lock,candidate,plan,preview,result,entries,turn,position,cardData,ruleOf,unitRules)
    if not lock or not lock.coopScope or not phase.check(lock,candidate)
        or not plan or not plan.complete or not preview or preview.deferred
        or fingerprint(plan.scope)~=fingerprint(lock.coopScope) then return nil,"Complete verified wound plan required" end
    local unitProof,unitReason=unitCommitment.describe(result,lock.units)
    if not unitProof or fingerprint(unitProof)~=fingerprint(lock.coopDefence.unitProof or {}) then
        return nil,unitReason or "Unit ownership changed"
    end
    local unitSources,unitSourceReason=unitCommitment.validate(unitProof,lock.units,unitRules or function() return nil end,cardData)
    if not unitSources then return nil,unitSourceReason end
    local graph,linkReason=linkCommitment.describe(result)
    if not graph or fingerprint(graph)~=fingerprint(lock.coopDefence.links or {}) then
        return nil,linkReason or "Linked ownership changed"
    end
    local linked,reason=linkCommitment.validate(graph,result,cardData,ruleOf)
    if not linked then return nil,reason end
    local cfg=phase.copy(config)
    cfg.sourceFields={}
    local fieldMap={}
    for _,family in ipairs(families) do
        for _,kind in ipairs(cfg.attackTypes) do
            local field={key=kind[family],family=family,type=kind.label.." "..family,
                typeKey=kind.key,icon=({ranged="MKChoiceRanged",siege="MKChoiceSiege",block="MKChoiceBlock",attack="MKChoiceAttack"})[family]}
            cfg.sourceFields[#cfg.sourceFields+1]=field
            fieldMap[field.key]=field
        end
    end
    local defences=properties.defences(cfg)
    local attackReader=properties.attacks(cfg.attackTypes,defences.hasTrait,defences.fortificationCount)
    local function enemyAttacks(entry)
        return attackReader.enemyAttacks(entry,false,entry.coopAttackChoices)
    end
    local blockResult=block.results(cfg,block.solver(cfg),enemyAttacks,function() return 0 end,function(text) return text end)
    local early=earlyFactory(function(entry,sources) return blockResult(entry,sources,{}) end,
        defences.groupEntry,function(entry,sources) return range.resolve(entry,sources,defences) end,
        defences.rangeGroupEntry,function() return nil end,enemyAttacks,defences.hasTrait,phase.copy)
    local observed,rows,effectRows={}, {}, {}
    for _,record in ipairs(result.observed or {}) do observed[record.guid]=record end
    for _,row in ipairs(preview.rows or {}) do
        if row.effect then effectRows[#effectRows+1]=row end
        if not row.effect or next(row.resources or {}) then
            if not row.target or not row.target.enemy
                or ((row.family=="ranged" or row.family=="siege") and row.target.phase~="range" and row.target.phase~="attack") then
                return nil,"Unsupported source targeting"
            end
            local parts=rows[row.guid] or {}
            if parts[row.family] then return nil,"Duplicate source family" end
            parts[row.family]=row
            rows[row.guid]=parts
        elseif not row.automatic and not row.target then return nil,"Unassigned enemy effect" end
    end
    local liveEntries,indexByGUID,rawEntries={},{},{}
    for _,entry in ipairs(entries or {}) do
        rawEntries[entry.guid]=entry
        if entry.data.defend or (entry.perks or {}).defend or entry.data.monsters or entry.attackOnly
            or entry.preview or entry.bossType then return nil,"Special enemy reconstruction deferred" end
        local pos=position(entry.guid)
        if not pos then return nil,"Enemy position unavailable" end
        local base,elusive=range.armour(entry.data,entry.perks)
        liveEntries[#liveEntries+1]={guid=entry.guid,name=tostring(entry.data.name or "Enemy"),
            data=phase.copy(entry.data),perks=phase.copy(entry.perks),x=pos.x or pos[1],
            armour=tostring(base),unmodifiedArmour=base,baseArmour=base,elusiveArmour=elusive,
            attackOnly=false,preview=false}
    end
    table.sort(liveEntries,function(a,b) if a.x~=b.x then return a.x<b.x end return a.guid<b.guid end)
    for i,entry in ipairs(liveEntries) do indexByGUID[entry.guid]=i end
    defences.prepareFortifications(liveEntries,false)
    local snapshot={seat=lock.coopScope.seat,turn=turn,entries=phase.copy(liveEntries),
        sources={},enemyEffects={},sourceKeys={},objectKeys={},positions={},joined={},targets={},explicit={}}
    local allocated={}
    for i=1,#liveEntries do allocated[i]={sources={},details={}} end
    local effectObjects,slotChecks,dodgeCounts={}, {}, {}
    -- Reapply the actual production effect accumulator with explicit enemy
    -- observations. Derive source keys from the printed rule, not UI row IDs.
    table.sort(effectRows,function(a,b) return a.key<b.key end)
    for _,row in ipairs(effectRows) do
        local record=observed[row.guid]
        local data=cardData(row.guid)
        local rule=data and ruleOf(data.resourceKey)
        if not record or not rule or not rule.enemyEffect
            or record.posture~="upright" or record.linkedBy or record.consumedBy then
            return nil,"Unsupported effect source"
        end
        local dodgeIndex
        if record.dodgeCount then
            local count=record.powered and 2 or 1
            dodgeIndex=tonumber(row.key:match("#effect(%d+)$"))
            if rule.dodgeAttackSplit~=true or rule.conditionalAttackNoWounds~=true
                or count~=record.dodgeCount or not dodgeIndex or dodgeIndex<1 or dodgeIndex>count
                or row.key~=row.guid.."#effect"..dodgeIndex
                or fingerprint(record.enemyEffect)~=fingerprint({attackReduce=2*count})
                or fingerprint(row.effect)~=fingerprint({attackReduce=2}) then
                return nil,"Unsupported conditional reduction"
            end
            local seen=dodgeCounts[row.guid] or {}
            if seen[dodgeIndex] then return nil,"Duplicate conditional reduction" end
            seen[dodgeIndex]=true
            dodgeCounts[row.guid]=seen
        elseif fingerprint(record.enemyEffect)~=fingerprint(row.effect) then return nil,"Effect specification changed" end
        for key in pairs(rule) do if not allowedRule[key] then return nil,"Special effect rule deferred" end end
        local frozen=(lock.coopDefence.effects or {})[row.key]
        if not frozen or frozen.source~=row.guid or frozen.slot~=row.attackSlot
            or fingerprint(frozen.spec)~=fingerprint(row.effect) then return nil,"Effect intent changed" end
        local key=dodgeIndex and row.key or rule.separateEffectTargetAllSides and row.guid.."#effect1"
            or (rule.separateEffectTarget and not record.powered and row.guid.."#effect" or row.guid)
        local target=row.target and row.target.enemy
        local function apply(entry)
            if not effectPolicy.eligible(rawEntries[entry.guid]) then return false end
            local previous=snapshot.enemyEffects[entry.guid]
            local count=previous and #previous.attackReductions or 0
            combatEffectAdd(snapshot.enemyEffects,entry.guid,row.guid,row.effect,key,
                {data=entry.data,perks=entry.perks,late=false})
            local aggregate=snapshot.enemyEffects[entry.guid]
            local reduction=aggregate and aggregate.attackReductions[count+1]
            if reduction then
                if row.effect.all then return false end
                local id=reduction.id or tostring(reduction.source)
                local checks=slotChecks[entry.guid] or {}
                if checks[id] then return false end
                local option
                for _,choice in ipairs(row.attackSlots or {}) do
                    if choice.index==row.attackSlot then option=choice break end
                end
                if row.attackSlot and not option then return false end
                checks[id]={index=row.attackSlot,slot=option and option.slot,key=option and option.key}
                slotChecks[entry.guid]=checks
            elseif row.attackSlot then return false end
            return true
        end
        if row.effect.all then
            if not row.automatic or target then return nil,"Invalid global effect" end
            for _,entry in ipairs(liveEntries) do if not apply(entry) then return nil,"Global effect deferred" end end
        else
            if frozen.target~=target or not indexByGUID[target] or not apply(liveEntries[indexByGUID[target]]) then
                return nil,"Effect target or attack slot unavailable"
            end
            snapshot.targets[key]=target
            snapshot.explicit[key]=true
        end
        effectObjects[row.guid]=true
    end
    for _,entry in ipairs(liveEntries) do
        local effect=snapshot.enemyEffects[entry.guid]
        if effect then
            entry.effect=effect
            entry.attackReductions=attackReader.orderedReductions(effect)
            defences.applyEffects(entry,effect,enemyAttacks)
            entry.noAttack=effect.noAttack==true or (effect.noAttackUnfortified==true
                and (defences.fortificationCount(entry.data,entry.perks)==0 or effect.removeFortify==true))
            entry.removeAbilities=effect.removeAbilities==true
            local checks=slotChecks[entry.guid]
            if checks then
                local requested,seen,valid={},{},true
                for id,choice in pairs(checks) do requested[id]=choice.index end
                attackReader.enemyAttacks(entry,false,requested,function(id,options,selected)
                    local choice=checks[id]
                    if not choice or selected~=choice.index then valid=false return end
                    seen[id]=true
                    if selected then
                        local matched=false
                        for _,option in ipairs(options) do
                            if option.index==selected and option.slot==choice.slot and option.key==choice.key then matched=true end
                        end
                        if not matched then valid=false end
                    end
                end)
                for id in pairs(checks) do if not seen[id] and not entry.noAttack then valid=false end end
                if not valid then return nil,"Production attack slot differs" end
                entry.coopAttackChoices=requested
            end
        end
    end
    snapshot.entries=phase.copy(liveEntries)
    snapshot.coopDodgeSources={}
    for guid,seen in pairs(dodgeCounts) do
        local record=observed[guid]
        for index=1,record.dodgeCount do if not seen[index] then return nil,"Missing conditional reduction" end end
        local expected=lock.damage.heroWounds==0 and record.dodgeCount or 0
        if not record.resources or record.resources.attack~=expected then return nil,"Conditional Attack differs" end
        snapshot.coopDodgeSources[guid]=expected
    end
    local groupIDs,leader,previous={},nil,nil
    for i,entry in ipairs(liveEntries) do
        if (lock.group or {})[entry.guid] then
            if previous and i~=previous+1 then return nil,"Non-contiguous group" end
            if leader then snapshot.joined[entry.guid]=true else leader=entry.guid end
            groupIDs[#groupIDs+1]=entry.guid
            previous=i
        end
    end
    for guid in pairs(lock.group or {}) do if not indexByGUID[guid] then return nil,"Missing group member" end end
    table.sort(groupIDs)
    local groupKey=#groupIDs>=2 and ("group:"..table.concat(groupIDs,",")) or nil
    if groupKey and (not preview.group or preview.group.count~=#groupIDs) then return nil,"Group membership changed" end
    local psychicByIndex={}
    local combatGroups,groupOf=groups.build(liveEntries,snapshot.joined)
    -- Reject nonnumeric or unsupported early modifiers rather than merely
    -- matching the final wound total. Use production physical source GUIDs.
    for guid,record in pairs(observed) do
        local data=cardData(guid)
        if (record.linkedBy and not linked.recipients[guid]) or record.linkedTarget
            or (record.consumedBy and not linked.costs[guid])
            or (record.enemyEffect and not effectObjects[guid]) or (record.dodgeCount and not dodgeCounts[guid]) or record.posture=="skill" or record.posture=="face up"
            or (record.resources and not data) then return nil,"Special resource reconstruction deferred" end
        local rule=data and ruleOf(data.resourceKey)
        if unitSources[guid] then
            if record.rule~="unit" then return nil,"Unit source identity differs" end
        elseif linked.costs[guid] then
            if rows[guid] or next(record.resources or {}) then return nil,"Link cost contributes resources" end
        elseif record.resources and record.posture~="sideways" then
            if not rule or (data.cardType~="Starting" and data.cardType~="Advanced Action"
                and not (data.cardType=="Spell" and effectObjects[guid])) then
                return nil,"Unsupported Deed source"
            end
            if not linked.recipients[guid] then
                for key in pairs(rule) do if not allowedRule[key] then return nil,"Special Deed rule deferred" end end
            end
            if rule.poweredTargetBonuses and record.powered then return nil,"Powered target bonus deferred" end
        elseif record.resources and (not data or not ({Starting=true,["Advanced Action"]=true,Spell=true,Artifact=true})[data.cardType]) then
            return nil,"Unsupported sideways source"
        end
        if rows[guid] then
            local partitions={}
            if record.splitTargets then
                -- A physical split is legal only if the printed basic choice
                -- really defines this exact pair; never invent a split key.
                local matches=0
                for _,choice in ipairs(rule and rule.normalChoices or {}) do
                    if not record.powered and choice.splitTargets and #choice.splitTargets==2
                        and choice.splitTargets[1]=="block" and choice.splitTargets[2]=="attack"
                        and choice.block==record.resources.block and choice.attack==record.resources.attack then matches=matches+1 end
                end
                if matches~=1 or not rows[guid].block or not rows[guid].attack
                    or effectObjects[guid] then return nil,"Unverified printed split" end
                partitions={{key=guid.."#block",part="block",rows={block=rows[guid].block}},
                    {key=guid.."#attack",part="attack",rows={attack=rows[guid].attack}}}
                for family in pairs(rows[guid]) do if family~="block" and family~="attack" then return nil,"Mixed split deferred" end end
            else partitions={{key=guid,rows=rows[guid]}} end
            for _,partition in ipairs(partitions) do
            local parts=partition.rows
            local destination,melee,familyCount=nil,nil,0
            for family,row in pairs(parts) do
                familyCount=familyCount+1
                local target=row.target.enemy
                local offensive=family=="ranged" or family=="siege" or family=="attack"
                if groupKey and target==groupKey then
                    if not offensive then return nil,"Group defence target is not legal" end
                    target=leader
                elseif groupKey and offensive and (lock.group or {})[target] then
                    return nil,"Aim offensive resources at the whole group"
                end
                if destination and destination~=target then return nil,"Independent numeric split deferred" end
                destination=target
                if family=="ranged" or family=="siege" then
                    local late=row.target.phase=="attack"
                    if melee~=nil and melee~=late then return nil,"Mixed R/S phases deferred" end
                    melee=late
                end
            end
            if familyCount>1 and (parts.move or parts.influence or melee) then return nil,"Mixed pool or melee reservation deferred" end
            if snapshot.targets[guid] and snapshot.targets[guid]~=destination then return nil,"Shared effect target differs" end
            local index=indexByGUID[destination]
            local pos=position(guid)
            if not index or not pos then return nil,"Source destination unavailable" end
            local source={guid=guid,key=partition.key,part=partition.part,name=tostring(record.label or record.rule or guid),
                dodgeConditional=record.dodgeCount~=nil,
                kind=unitSources[guid] and "unit" or "card",activationIndex=unitSources[guid] and 1 or nil,
                resources={},details={},attack=0,ranged=0,siege=0,block=0,move=0,psychicInfluence=0}
            if melee then source.planningMeleeOnly=true end
            for key,amount in pairs(record.resources or {}) do
                if type(amount)~="number" or amount<0 then return nil,"Unsupported numeric source" end
                if amount>0 then
                    local field=fieldMap[key]
                    local row=parts[field and field.family or key]
                    if not row then
                        if not record.splitTargets or not field or not rows[guid][field.family] then return nil,"Mixed or noncombat source" end
                    else
                    if key=="move" and row.family=="move" and row.resources.move==amount then
                        if record.moveRole~="combat" or not movement.cumbersome(rawEntries[destination]) then
                            return nil,"Illegal Combat Move destination"
                        end
                        source.move=amount
                        source.autoMovePool=amount
                        source.moveCounts=true
                        source.resources.move=amount
                        source.details[#source.details+1]={key="move",family="move",text="Move "..amount,amount=amount,icon="MKChoiceMove"}
                    elseif key=="influence" and row.family=="influence" and row.resources.influence==amount then
                        if record.influenceRole~="combat" or not influence.psychic(rawEntries[destination])
                            or amount%1~=0 or psychicByIndex[index] then return nil,"Complex Psychic allocation deferred" end
                        -- Multiple Psychic sources require target-event order.
                        -- For this subset require a single source and only
                        -- Psychic attacks, so the production minimum probe
                        -- has an unambiguous completion condition.
                        for _,attack in ipairs(enemyAttacks(liveEntries[index])) do
                            if attack.key~="M" then return nil,"Mixed Psychic attacks deferred" end
                        end
                        source.autoInfluencePool=amount
                        source.autoPsychic=true
                        source.autoPsychicAllocations={}
                        psychicByIndex[index]=source
                    else
                    local field=fieldMap[key]
                    if not field or field.family~=row.family or row.resources[key]~=amount then
                        return nil,"Mixed or noncombat source"
                    end
                    source.resources[key]=amount
                    source[field.family]=source[field.family]+amount
                    source.details[#source.details+1]={key=key,family=field.family,typeKey=field.typeKey,
                        text=field.type.." "..amount,amount=amount,icon=field.icon}
                    end
                    end
                end
            end
            snapshot.sources[#snapshot.sources+1]=source
            snapshot.targets[partition.key]=destination
            snapshot.explicit[partition.key]=true
            snapshot.positions[partition.key]={pos.x or pos[1],pos.y or pos[2],pos.z or pos[3]}
            allocated[index].sources[#allocated[index].sources+1]=source
            end
        elseif record.resources then
            for key,value in pairs(record.resources) do
                if type(value)=="number" and value>0 and fieldMap[key] then return nil,"Missing combat source" end
            end
        end
    end
    for guid in pairs(rows) do
        if not snapshot.targets[guid] and not (snapshot.targets[guid.."#block"] and snapshot.targets[guid.."#attack"]) then
            return nil,"Missing source record"
        end
    end
    table.sort(snapshot.sources,function(a,b) return a.key<b.key end)
    for _,target in ipairs(allocated) do table.sort(target.sources,function(a,b) return a.key<b.key end) end
    -- Mirror automatic Psychic allocation's minimum successful spend.
    -- Range is resolved first; no Influence may be committed to a killed foe.
    for index,source in pairs(psychicByIndex) do
        local group=groupOf[index]
        local members,assigned=groups.collect(group,liveEntries,allocated)
        local _,_,dead=range.resolve(defences.rangeGroupEntry(members),assigned,defences)
        if not dead then
            local function probe(amount)
                local list=allocated[index].sources
                if amount>0 then list[#list+1]=automatic.portion(source,amount,true) end
                local _,_,_,done=blockResult(liveEntries[index],list,{})
                if amount>0 then table.remove(list) end
                return done,true
            end
            local amount=automatic.minimum(source.autoInfluencePool,probe)
            if amount>0 then
                source.autoPsychicAllocations[liveEntries[index].guid]=amount
                automatic.append(allocated,index,automatic.portion(source,amount,true))
            end
            source.psychicInfluence=amount
        end
    end
    local rowBlock=early.resolve(liveEntries,combatGroups,allocated,{sources={},details={}},nil,nil)
    local byGUID={}
    for _,enemy in ipairs(preview.enemies or {preview}) do byGUID[enemy.guid]=enemy end
    for i,entry in ipairs(liveEntries) do
        local expected=byGUID[entry.guid]
        local group=groupOf[i]
        local grouped=#group.members>1
        local expectedRange=grouped and preview.group or expected
        if not expected or not expectedRange or group.rangeDefeated~=(expected.rangeDefeat==true)
            or group.rangeTotal~=expectedRange.range or group.rangeArmour~=expectedRange.rangeArmour
            or (not group.rangeDefeated and (rowBlock[i].allBlocked~=(expected.blocked==true)
                or rowBlock[i].damage~=expected.damage)) then return nil,"Production early result differs" end
        if not group.rangeDefeated then
            local spent=rowBlock[i].sharedSpent or {}
            local move,psychic=0,0
            for _,amount in pairs(spent.move or {}) do move=move+amount end
            for _,amount in pairs(spent.influence or {}) do psychic=psychic+amount end
            if move~=(expected.moveSpent or 0) or psychic~=(expected.influenceSpent or 0) then
                return nil,"Production defensive pool spending differs"
            end
        end
    end
    early.snapshot(liveEntries,combatGroups,groupOf,rowBlock,nil,snapshot)
    -- Capture the authoritative enemy count before any physical damage
    -- consequence or post-damage card can change the board.
    snapshot.coopBlockedEnemies=early.countBlockedEnemies(liveEntries,combatGroups,rowBlock)
    -- Even effects without a numeric source are committed physical objects.
    -- Prevent a spent effect card from being reused as a new late effect.
    for guid in pairs(effectObjects) do snapshot.objectKeys[guid]=true end
    snapshot.coopEffectObjects=effectObjects
    snapshot.coopLinks=phase.copy(graph)
    snapshot.coopLinkCosts=linked.costs
    snapshot.coopLinkedSources={}
    for guid in pairs(graph.objects) do snapshot.objectKeys[guid]=true end
    for guid in pairs(linked.recipients) do
        snapshot.coopLinkedSources[guid]={}
        for _,source in ipairs(snapshot.sources) do
            if source.guid==guid then snapshot.coopLinkedSources[guid][source.key]=phase.copy(source.resources) end
        end
        if not next(snapshot.coopLinkedSources[guid]) then return nil,"Missing linked source" end
    end
    local preparation=damage.preparation(function() return nil end)
    local spec,items=preparation.build(liveEntries,combatGroups,rowBlock,phase.copy(lock.units),{})
    if not preparation.defenseOutcomeMatches(lock.outcome,items) then return nil,"Production damage order or traits differ" end
    local resolver=damage.resolution(function() return nil end,function() return false end,function() return {} end)
    local results=resolver.resolve(items,lock.units,lock.heroArmour,
        function(key) return lock.damageTargets[key] or {} end,nil,nil,false,nil)
    if fingerprint(results)~=fingerprint(lock.damage.results) then return nil,"Production damage results differ" end
    snapshot.damage={attacks=spec.attacks,units=spec.units,targets=phase.copy(lock.damageTargets)}
    snapshot.damageResults=results
    local unitPlan,unitPlanReason=unitCommitment.consequences(plan,results,lock.units)
    if not unitPlan then return nil,unitPlanReason end
    snapshot.coopUnits={proof=phase.copy(unitProof),sources=unitSources,consequences=unitPlan}
    -- Inert plan only. Until the physical transaction exists, no Unit
    -- assignment may be published as a committed production receipt.
    snapshot.coopUnitCommitPending=#unitPlan>0
    for guid in pairs(unitSources) do snapshot.objectKeys[guid]=true end
    snapshot.defenseOutcome=preparation.defenseOutcome(items)
    snapshot.attackDiscards={}
    if plan.consequences.handDiscard then
        -- Use the production classification with a private scan adapter;
        -- never consult the active hero's live card scan or phase state.
        local cards={}
        for guid,record in pairs(observed) do
            if record.resources and record.rule~="unit" then
                cards[guid]={kind="card",complete=not record.skipped and not record.partial,
                    resources=record.resources,links=(result.linkState and result.linkState.links[guid]) or {},
                    enemyGUID=record.enemyEffect and guid or nil}
            end
        end
        local policy=require(root.."Combat.AttackEligibility")({},function() return {cards=cards} end,
            cardData,ruleOf,function(guid) return getObjectFromGUID(guid) end)
        snapshot.coopUnavailableAttack=policy.paralysisAttackCards(snapshot.sources,results,nil,plan.knockout,snapshot)
        snapshot.attackDiscards=policy.knockoutStagedAttackCards(snapshot.sources,snapshot.coopUnavailableAttack,
            snapshot.seat,snapshot)
    end
    local manaCommitment=require(root.."Combat.CoopManaCommitment")
    local payments,paymentReason=manaCommitment.describe(result)
    if not payments then return nil,paymentReason end
    local paid,reason=manaCommitment.validate(payments,result,snapshot,cardData,ruleOf)
    if not paid then return nil,reason end
    snapshot.coopManaPayments=payments
    snapshot.coopPaymentVerified=true
    -- Save evidence for a deliberately bounded post-damage targeting UI.
    -- Only independent, unpaid, single-family Deeds; no early phase source,
    -- linked, wounded Unit, or conditional effect may be retargeted here.
    snapshot.coopLateCards={}
    snapshot.coopPreDamageObjects={}
    for guid in pairs(observed) do snapshot.coopPreDamageObjects[guid]=true end
    snapshot.coopLateNewAllowed=not plan.consequences.handDiscard
    local paidOwners={}
    for _,payment in pairs(payments) do paidOwners[payment.owner]=true end
    do
        for _,source in ipairs(snapshot.sources) do
            local guid=source.guid
            local record=observed[guid]
            if source.kind=="card" and source.key==guid and record and not record.powered
                and not paidOwners[guid] and not snapshot.objectKeys[guid]
                and not (snapshot.coopUnavailableAttack or {})[guid]
                and (source.block or 0)==0 and (source.move or 0)==0
                and (source.psychicInfluence or 0)==0 and not source.autoPsychic then
                local family,count=nil,0
                for _,f in ipairs({"attack","ranged","siege"}) do
                    if (source[f] or 0)>0 then family=f count=count+1 end
                end
                if count==1 and not (snapshot.spentRange or {})[source.key]
                    and (record.posture=="upright" or record.posture=="sideways") then
                    snapshot.coopLateCards[guid]={family=family,posture=record.posture,name=source.name}
                end
            end
        end
    end
    return snapshot
end
return M
