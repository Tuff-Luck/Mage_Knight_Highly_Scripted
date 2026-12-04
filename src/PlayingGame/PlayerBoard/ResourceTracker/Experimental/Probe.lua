-- Manual opt-in feasibility probe. NEVER run while playing a real game:
-- Global UI.setXmlTable rebuilds the entire UI. Reload a disposable save after.
local panels=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.SeatPanels")
local reading=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.BasicRead")
local physical=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.PhysicalObjects")
local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPolicies")
local shared=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.SharedEffects")
local links=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningLinks")
local skills=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningSkills")
local skillLinks=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningSkillLinks")
local units=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningUnits")
local combatRead=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local visual=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningVisuals")
local damageRead=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningDamage")
local phase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
local coopWounds=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopWoundPlan")
local coopBaseline=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopWoundBaseline")
local woundStorage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
local delivery=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopWoundDelivery")
local fingerprint=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConfirmation").decisionFingerprint
local scheduler=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.ReadScheduler")
local choices=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.ChoiceControls")
local movement=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningMove")
local influence=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningInfluence")
local liveViews=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.LiveViews")
local objectControls=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningObjectControls")
local highlights=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningHighlights")
local observation=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningObservation")
local handoff=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningHandoff")
local participants=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CombatParticipants")
local originalXml,contexts=nil,nil
local liveMode,liveWaiting,liveXmlKnown=false,false,false
local objectDeps={getObject=function(guid) return getObjectFromGUID(guid) end,
    xml=resourceObjectUiXmlTable,setXml=resourceObjectUiSetTable,same=resourceObjectUiSameXML,
    removePrefixes=resourceObjectUiRemovePrefixes,icon=resourceCardsChoiceIcon,assets=resourceCardsChoiceAssetsFor,
    posture=physical.cardPosture,kind=physical.resourceObjectKind,ready=physical.readyForXZ,owner=Global}
local highlightDeps={
    getObject=objectDeps.getObject,ready=physical.readyForXZ,kind=physical.resourceObjectKind,
    crystal=function(obj) return isManaTokenFigurine(obj) end,
    cardData=function(guid) return gameCards[guid] end,
    productionOwns=function(guid) return resourceCardsProductionHighlightOwns(guid) end,
    color=function(kind,powered) return resourceCardsProductionHighlightColor(kind,powered) end,
    belongs=function(context,obj)
        local playGUID=playerPlayAreas and playerPlayAreas[context.seat]
        local unitGUID=playerUnitAreas and playerUnitAreas[context.seat]
        local play=playGUID and getObjectFromGUID(playGUID)
        local unit=unitGUID and getObjectFromGUID(unitGUID)
        return context.members and context.members[obj.guid]
            and (physical.zoneFootprintContainsXZ(obj,play) or physical.zoneFootprintContainsXZ(obj,unit))
    end
}
function resourceTrackerExperimentRelinquishHighlight(guid)
    return highlights.relinquish(guid)
end
local function clearPlanningObjects(context)
    objectControls.clear(context,objectDeps)
    highlights.clear(context,highlightDeps)
    context.desiredHighlights=nil
end
local function syncObjectControls(context)
    if context.live then
        objectControls.sync(context,objectDeps)
        highlights.sync(context,context.desiredHighlights or {},highlightDeps)
    end
end

local function publishVisuals(context)
    if resourceTrackerExperimentVisualSpecs==nil or not context.combatRead then return end
    local preview=context.combatPreview
    resourceTrackerExperimentVisualSpecs[context.seat]=context.expanded and (not context.live or context.visible) and not (preview and preview.lockInvalid) and visual.specs(preview) or nil
    attackAssignmentsRefreshExperimentVisuals()
end

local observationDeps={getObject=objectDeps.getObject,kind=physical.resourceObjectKind,
    ready=physical.readyForXZ,inside=physical.zoneFootprintContainsXZ,
    enemy=function(obj) return combatRead.isEnemy(obj,monsterPugs or {},resourceTrackerExperimentBossObservation) end}
local function coopIndex(context)
    if not context.live or not context.offturn or not context.visible
        or type(resourceCardsCoopPlanningIndex)~="function" then return nil end
    return resourceCardsCoopPlanningIndex(context.seat,context.color)
end
local function committedReceipt(context)
    if not context.live or not context.offturn then return nil end
    local ledger=woundStorage.peek(gStates,context.seat)
    local quarantined=gStates and gStates.coopWoundQuarantine and gStates.coopWoundQuarantine[tostring(context.seat)]
    if quarantined then return "rewind" end
    if ledger and ledger.coopCommit then
        return ledger.coopCommit.status=="complete" and "complete" or "rewind"
    end
end
local function readBasic(context)
    if context.basicRead~=true or not context.expanded or (context.live and not context.visible) then return false end
    context.coopIndex=coopIndex(context)
    context.coopScope=nil
    context.coopScopeReason=nil
    context.coopWoundPlan=nil
    context.coopWoundReason=nil
    context.coopProductionPhase=nil
    context.coopProductionReason=nil
    context.coopOtherWounds=nil
    context.coopBaselineReason=nil
    context.coopCommitReady=false
    context.coopCommitStatus=committedReceipt(context)
    if context.coopCommitStatus then
        -- Do not recalculate committed damage from now-wounded Units. Offer
        -- only independently verified pre-existing late target preferences.
        context.phaseCandidate=nil
        local rows,projection={},nil
        local lateChoices={}
        local lateCardChoices={}
        local ledger=woundStorage.peek(gStates,context.seat)
        if context.coopCommitStatus=="complete" and context.coopIndex
            and woundStorage.validCoopReceipt(gStates,turnOrder,ledger) then
            local zoneGUID=playerPlayAreas[context.seat]
            local zone=zoneGUID and getObjectFromGUID(zoneGUID)
            if zone then
                local objects=zone.getObjects()
                local enemies=combatRead.observe(objects,monsterPugs or {},gStates.monsterPerks,
                    physical.readyForXZ,gStates,resourceTrackerExperimentBossObservation)
                local scope=participants.cityScope(gStates,turnOrder,context.coopIndex,enemies)
                local onMat={}
                for _,obj in ipairs(objects) do onMat[obj.guid]=obj end
                local function physicalProof(guid,posture)
                    local obj=onMat[guid]
                    if not obj or obj.type~="Card" or obj.is_face_down
                        or not physical.readyForXZ(obj) or physical.cardPosture(obj)~=posture
                        or not physical.zoneFootprintContainsXZ(obj,zone) then return false end
                    -- Only the previously verified unpowered, independent
                    -- card is counted. Overlapping cards/mana/Skills might
                    -- change the resource vector; defer rather than guess.
                    local footprint=physical.footprint(obj)
                    local mana=nil
                    for _,other in ipairs(objects) do
                        if other.guid~=guid and (other.type=="Card" or other.type=="Dice"
                            or physical.manaColor(other)~=nil or (skillTokens or {})[other.guid])
                            and physical.overlaps(footprint,physical.footprint(other)) then
                            local color=physical.readyForXZ(other) and physical.manaColor(other)
                            if posture~="upright" or not color or mana
                                or not physical.zoneFootprintContainsXZ(other,zone)
                                or not phase.lateManaAvailable(gStates,context.seat,other.guid,other.type) then return false end
                            -- A token overlapping multiple cards is ambiguous.
                            for _,card in ipairs(objects) do
                                if card.guid~=guid and card.type=="Card"
                                    and physical.overlaps(physical.footprint(card),physical.footprint(other)) then return false end
                            end
                            mana={guid=other.guid,color=color,kind=other.type}
                        end
                    end
                    return true,mana
                end
                local function available(guid,proof)
                    local ok,mana=physicalProof(guid,proof.posture)
                    return ok and fingerprint(mana)==fingerprint(proof.mana)
                end
                if scope and fingerprint(scope)==fingerprint(ledger.coopCommit.scope) then
                    local additions={}
                    for guid,obj in pairs(onMat) do
                        local data=(gameCards or {})[guid]
                        local rule=data and (cardResourceDefinitions or {})[data.resourceKey]
                        if obj.type=="Card" and not obj.is_face_down and physical.readyForXZ(obj) then
                            local posture=physical.cardPosture(obj)
                            local ok,mana=physicalProof(guid,posture)
                            local hero=turnOrder[context.coopIndex]
                            local day=gStates.dayRound==true and hero.avatarLocation~="dungeon" and hero.avatarLocation~="tomb"
                            local proof=ok and phase.newLateCard(ledger.phaseLock,ledger.coopCommit,guid,data,rule,posture,mana,day)
                            if proof then additions[guid]=proof end
                        end
                    end
                    -- Persist only current independent observations. Removed
                    -- or newly powered cards must no longer count.
                    ledger.coopCommit.lateAddedCards=additions
                    lateCardChoices=phase.lateCardChoiceRows(additions)
                end
                local lateUnits=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment").liveLateSources(
                    ledger.phaseLock,gStates,context.seat,unitLayoutResourceState(context.seat),
                    function(guid) return (unitResourceDefinitions or {})[guid] end,physical,ledger.coopCommit.lateUnitChoices)
                if scope and fingerprint(scope)==fingerprint(ledger.coopCommit.scope) then
                    lateChoices=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment").lateChoiceRows(lateUnits)
                end
                local lateSkills=skills.liveLateSources(ledger.phaseLock,gStates,context.coopIndex,zone,physical)
                projection=combatRead.committedAttackPreview(ledger.phaseLock,ledger.coopCommit,scope,available,lateUnits,lateSkills)
                rows=projection and projection.attackRows
                    or phase.committedAttackRows(ledger.phaseLock,ledger.coopCommit,scope,available)
            end
        end
        context.combatDraft=context.combatDraft or {assignments={}}
        for _,row in ipairs(rows) do
            context.combatDraft.assignments[row.key]=row.target.key
            context.combatDraft.manualMelee=context.combatDraft.manualMelee or {}
            context.combatDraft.manualMelee[row.key]=row.family~="attack" or nil
        end
        context.combatPreview=projection or {locked=true,lockInvalid=#rows==0,coopLocked=true,
            multi=#rows>0,deferred=true,targetOnly=true,rows=rows,attackRows=rows,
            text=context.coopCommitStatus=="complete" and (#rows>0
                and "Wounds committed. Adjust verified attack targets; totals checked on your active turn."
                or "Wounds committed. Further attack adjustments resume on your active turn.")
                or "Incomplete cooperative damage receipt. Use Rewind Time."}
        context.combatPreview.targetLabel=phase.targetLabel(rows,context.combatDraft)
        -- Record default destinations as well as edits for newly added cards.
        if ledger and projection then
            for _,row in ipairs(projection.rows or {}) do
                if (ledger.coopCommit.lateAddedCards or {})[row.guid] then
                    context.combatDraft.assignments[row.key]=row.target.key
                end
            end
            phase.saveCommittedAttackTarget(ledger.coopCommit,projection.rows,context.combatDraft)
        end
        context.lastRead=nil
        context.move=0
        for _,row in ipairs(lateCardChoices) do lateChoices[#lateChoices+1]=row end
        context.choiceRows=lateChoices
        context.moveRoleControls={}
        context.influenceRoleControls={}
        highlights.clear(context,highlightDeps)
        context.desiredHighlights=nil
        -- Retain a pending melee selection across fresh observations. sync()
        -- removes stale controls if the source or legal destination vanished.
        if context.coopCommitStatus=="complete" and not context.coopCommitPending then
            objectControls.sync(context,objectDeps)
        else
            objectControls.clear(context,objectDeps)
        end
        publishVisuals(context)
        panels.render(UI,context)
        return true
    end
    if context.coopIndex then
        local count,detail=coopBaseline.observe(gStates,turnOrder,context.coopIndex,coopBaseline.liveDeps(),
            woundStorage.peek(gStates,context.seat))
        context.coopOtherWounds=count
        if count==nil then context.coopBaselineReason=detail end
    end
    context.readCount=(context.readCount or 0)+1
    local epoch=tostring(gStates.turnNumber)..":"..tostring(gStates.currentRound)..":"..tostring(gStates.dayRound)
    if context.phaseEpoch~=epoch then
        context.phaseEpoch=epoch
        context.phaseLock=nil
        context.phaseCandidate=nil
    end
    local guid=playerPlayAreas~=nil and playerPlayAreas[context.seat] or nil
    local zone=guid~=nil and getObjectFromGUID(guid) or nil
    if zone==nil then
        context.desiredHighlights=nil
        context.readingText="No play area for this seat"
        context.move=0
        context.phaseCandidate=nil
        context.combatPreview=context.phaseLock and {locked=true,lockInvalid=true,text="Draft locked: play area missing",damagePreview=context.phaseLock.damage,damageMode=context.damageDraft.mode==true} or nil
        choices.setRows(context,{})
        context.choiceLabel=choices.label(context)
        context.lastRead={seat=context.seat,hero=context.hero,refresh=context.readCount,error="No play area"}
    else
        local objects=context.live and observation.objects(context,zone,observationDeps) or zone.getObjects()
        local manaCommitment=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment")
        objects=manaCommitment.partition(gStates,context.seat,objects)
        local highlightObjects={}
        if context.live then for _,obj in ipairs(objects) do highlightObjects[#highlightObjects+1]=obj end end
        local unitState=nil
        local unitManaDeferred=false
        local unitCounts,unitOwners=nil,nil
        local observedMembers={}
        for _,obj in ipairs(objects) do if obj.guid~=nil then observedMembers[obj.guid]=true end end
        if context.unitRead then
            unitState=unitLayoutResourceState(context.seat)
            -- Preserve observed activations across other heroes' turns;
            -- a round change or the hero's completed turn resets the draft.
            units.observe(context,unitState,units.epoch(gStates,context.live))
            local filtered={}
            local unitGUIDs,areas={},{}
            if context.unitManaRead then
                local unitGUID=playerUnitAreas and playerUnitAreas[context.seat]
                local unitZone=unitGUID and getObjectFromGUID(unitGUID)
                local unitObjects=unitZone and unitZone.getObjects() or {}
                unitObjects=manaCommitment.partition(gStates,context.seat,unitObjects)
                for _,obj in ipairs(unitObjects) do
                    if obj.guid~=nil then observedMembers[obj.guid]=true end
                    if context.live then highlightObjects[#highlightObjects+1]=obj end
                end
                unitCounts,unitOwners=units.payments(unitState,objects,unitObjects,physical)
            end
            for _,entry in ipairs(unitState and unitState.units or {}) do
                unitGUIDs[entry.guid]=true
                areas[#areas+1]=physical.footprint(entry.unit)
            end
            -- A Unit-area card is never an ordinary Action. Mana directly
            -- over a Unit is reserved out of this unpaid-ability slice.
            for _,obj in ipairs(objects) do
                local onUnit=false
                if physical.manaColor(obj)~=nil then
                    local pos=obj.getPosition()
                    for _,area in ipairs(areas) do
                        if math.abs((pos.x or pos[1])-area.x)<=area.halfX
                            and math.abs((pos.z or pos[3])-area.z)<=area.halfZ then onUnit=true break end
                    end
                end
                if context.unitManaRead then onUnit=unitOwners[obj.guid]~=nil end
                if onUnit then
                    if not context.unitManaRead then unitManaDeferred=true end
                elseif not unitGUIDs[obj.guid] then filtered[#filtered+1]=obj end
            end
            objects=filtered
        end
        context.members=observedMembers
        local playMembers={}
        for _,obj in ipairs(objects) do if obj.guid~=nil then playMembers[obj.guid]=true end end
        context.inventoryRead=false
        local planning=nil
        if context.poweredRead then
            local day=gStates~=nil and gStates.dayRound==true
            for _,entry in ipairs(turnOrder or {}) do
                if entry.seatPos==context.seat and (entry.avatarLocation=="dungeon" or entry.avatarLocation=="tomb") then day=false end
            end
            planning={day=day,choices=policy.newChoices(context.selections,physical.cardPosture),powered=policy.powered,
                choiceControls=context.choiceControls}
            if context.sharedRead then
                planning.ruleAllowed=shared.ruleAllowed
                if context.linkedRead then
                    planning.ruleAllowed=shared.linkedRuleAllowed
                    planning.resolveLinks=links.resolve
                end
                planning.sharedEffects=shared.new(planning.choices,physical,day,context.linkedRead)
                if context.skillRead then
                    local rules=skillResourceDefinitions or {}
                    planning.skillRules=rules
                    if context.skillLinkRead then
                        planning.linkedSkill,planning.resolveSkillLinks=skillLinks.new(planning.choices,day,physical,rules)
                    end
                    planning.passiveSkill=function(obj)
                        return physical.resourceObjectKind(obj)=="skill" and skills.allowed(rules[obj.guid],unitState~=nil)
                    end
                    for _,obj in ipairs(objects) do
                        if planning.passiveSkill(obj) and rules[obj.guid].inventoryDistinctColors~=nil then
                            context.inventoryRead=true break
                        end
                    end
                    local inventory={}
                    if context.inventoryRead then
                        local crystalGUID=playerCrystalAreas and playerCrystalAreas[context.seat]
                        local crystalZone=crystalGUID and getObjectFromGUID(crystalGUID)
                        if crystalZone~=nil then
                            inventory=skills.inventory(crystalZone.getObjects(),playMembers,isManaTokenFigurine,manaTokenColor)
                        end
                    end
                    planning.skillEffect=skills.new(planning.choices,day,inventory,unitState)
                end
            end
        end
        local result=reading.scan(objects,gameCards or {},cardResourceDefinitions or {},{
            readyForXZ=physical.readyForXZ,cardPosture=physical.cardPosture,
            footprint=physical.footprint,manaColor=physical.manaColor,overlapArea=physical.overlapArea,
            resourceObjectKind=physical.resourceObjectKind,
            isMana=function(obj) return physical.manaColor(obj)~=nil end,
            isOtherEffect=function(obj)
                local kind=physical.resourceObjectKind(obj)
                return kind=="skill" or kind=="factionReward" or kind=="unit" or kind=="puppet"
            end
        },planning)
        if context.unitRead and unitState~=nil then
            local records,rows=units.evaluate(context,unitState,unitResourceDefinitions or {},planning.day,unitCounts)
            units.append(result,records,rows,context.choiceControls)
        end
        if context.combatRead then
            local enemies=combatRead.observe(objects,monsterPugs or {},gStates.monsterPerks,physical.readyForXZ,gStates,
                resourceTrackerExperimentBossObservation)
            if context.coopIndex then
                context.coopScope,context.coopScopeReason=participants.cityScope(gStates,turnOrder,context.coopIndex,enemies)
            end
            if context.live then
                result.totals.move,result.totals.combatMove=movement.update(context,result.observed,enemies)
                result.totals.influence,result.totals.combatInfluence=influence.update(context,result.observed,enemies)
            end
            for _,record in ipairs(result.observed or {}) do
                local obj=getObjectFromGUID(record.guid)
                if obj~=nil then record.label=obj.getName() end
            end
            local combatDraft=context.phaseLock and phase.copy(context.combatDraft) or context.combatDraft
            local damageDraft=context.phaseLock and phase.copy(context.damageDraft) or context.damageDraft
            local liveTargeting=context.live and {locked=context.phaseLock~=nil,
                position=function(guid)
                    local obj=getObjectFromGUID(guid)
                    return obj and obj.getPosition() or nil
                end} or nil
            context.combatPreview=combatRead.calculate(enemies,result,combatDraft,liveTargeting)
            local level=1
            for _,entry in ipairs(turnOrder or {}) do if entry.seatPos==context.seat then level=entry.level break end end
            local eligible=damageRead.units(unitState,gameCards or {})
            -- Site-restricted fights and unsupported enemy modifiers already defer in combatRead.
            local heroArmour=damageRead.heroArmour(level,unitState and unitState.nativeCommandCount)
            local damage=damageRead.calculate(context.combatPreview,damageDraft,eligible,heroArmour,gameCards or {})
            result.unitManaDeferred=unitManaDeferred
            if #enemies>0 and combatRead.resolveDodge(result,damage) then
                context.combatPreview=combatRead.calculate(enemies,result,combatDraft,liveTargeting)
                damage=damageRead.calculate(context.combatPreview,damageDraft,eligible,heroArmour,gameCards or {})
            end
            if damage and context.coopScope and context.coopOtherWounds~=nil then
                local hero=turnOrder[context.coopScope.index]
                local handLimit=hero and tonumber(hero.baseHand)
                if handLimit and handLimit>0 then
                    damage.otherWounds=context.coopOtherWounds
                    damage.knockout=damage.heroWounds+context.coopOtherWounds>=handLimit
                    damage.text=damage.text.."\nOther combat Wounds "..context.coopOtherWounds
                        ..(damage.knockout and " | Knockout" or "")
                end
            end
            if context.combatPreview then
                combatRead.applyVampiric(context.combatPreview,damage)
                context.combatPreview.damagePreview=damage
                context.combatPreview.damageMode=damageDraft.mode==true
            end
            result.unitManaDeferred=unitManaDeferred
            result.unitManaOwners=unitOwners
            if context.coopScope then
                result.coopManaObservation=manaCommitment.observe(objects,physical)
                result.coopManaDay=planning and planning.day==true
                result.coopUnitObservation=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment").observe(
                    unitState,context,unitCounts,unitOwners,planning and planning.day)
            end
            local candidate,reason
            -- A pending co-op participant with an unverified defender set
            -- must not be offered even a reversible cooperative lock.
            if (context.coopIndex or (context.phaseLock and context.phaseLock.coopScope))
                and not context.coopScope then
                reason=context.coopScopeReason or "Co-op permission changed"
            else
                candidate,reason=phase.candidate(context.combatPreview,result,combatDraft,damageDraft,
                    eligible,heroArmour,epoch,context.coopScope,enemies)
            end
            if candidate and candidate.coopScope then candidate.coopOtherWounds=context.coopOtherWounds end
            context.phaseCandidate=candidate
            if context.phaseLock then
                if phase.check(context.phaseLock,candidate) then
                    context.combatDraft=combatDraft
                    context.combatPreview.locked=true
                    context.combatPreview.coopLocked=context.phaseLock.coopScope~=nil
                    if context.phaseLock.coopScope then
                        -- First compute an inert consequence candidate;
                        -- derive staged discards from the production source
                        -- partition, then bind the actual list to the plan.
                        local hero=turnOrder[context.phaseLock.coopScope.index]
                        context.coopWoundPlan,context.coopWoundReason=coopWounds.prepare(
                            context.phaseLock,candidate,hero,context.coopOtherWounds,{})
                        if context.coopWoundPlan and context.coopWoundPlan.complete then
                            local rebuilt,snapshot,rebuildReason=pcall(combatRead.productionSnapshot,
                                context.phaseLock,candidate,context.coopWoundPlan,context.combatPreview,result,enemies,gStates.turnNumber,
                                function(guid)
                                    local obj=getObjectFromGUID(guid)
                                    return obj and obj.getPosition() or nil
                                end,function(guid) return (gameCards or {})[guid] end,
                                function(key) return (cardResourceDefinitions or {})[key] end,
                                function(guid) return (unitResourceDefinitions or {})[guid] end)
                            if rebuilt then
                                context.coopProductionPhase,context.coopProductionReason=snapshot,rebuildReason
                            else
                                context.coopProductionPhase=nil
                                context.coopProductionReason="Production reconstruction failed: "..tostring(snapshot)
                            end
                            if context.coopProductionPhase then
                                local staged=context.coopProductionPhase.attackDiscards or {}
                                context.coopWoundPlan,context.coopWoundReason=coopWounds.prepare(
                                    context.phaseLock,candidate,hero,context.coopOtherWounds,staged)
                                if not context.coopWoundPlan or not context.coopWoundPlan.complete then
                                    context.coopProductionPhase=nil
                                end
                            end
                        end
                    end
                    context.combatPreview.damagePreview=phase.copy(context.phaseLock.damage)
                    context.combatPreview.damageMode=context.damageDraft.mode==true
                    context.combatPreview.attackRows=phase.attackRows(context.combatPreview)
                    context.combatPreview.targetLabel=phase.targetLabel(context.combatPreview.attackRows,context.combatDraft)
                else
                    -- Keep the frozen damage even when a physical change makes
                    -- the new calculation invalid. No new verdict or arrows.
                    context.combatPreview={locked=true,lockInvalid=true,
                        coopLocked=context.phaseLock.coopScope~=nil,
                        text="Draft locked: defence or authorization changed\nRestore early resources or reset draft",
                        damagePreview=phase.copy(context.phaseLock.damage),damageMode=context.damageDraft.mode==true}
                end
            elseif context.combatPreview then
                context.combatPreview.canLock=candidate~=nil
                context.combatPreview.lockReason=reason
            end
        end
        if context.live then
            result.unitManaOwners=unitOwners
            context.desiredHighlights=highlights.project(result,highlightObjects,highlightDeps)
        end
        context.move=reading.familyTotal(result,"move")
        context.readingText=reading.summary(result)..(unitManaDeferred and " / unit mana deferred" or "")
        choices.setRows(context,result.choiceRows)
        context.choiceLabel=choices.label(context)
        -- The TTS console abbreviates deeply nested report tables. Flatten
        -- each observed card so its posture and exact resources remain visible.
        local details={}
        for _,entry in ipairs(result.observed) do
            local fields={}
            for key,value in pairs(entry.resources or {}) do fields[#fields+1]=key.."="..tostring(value) end
            table.sort(fields)
            details[#details+1]=entry.guid.." "..entry.rule.." "..tostring(entry.posture or "unsupported")
                ..(entry.powered and " powered" or "").." "..table.concat(fields," ")..(entry.skipped and " skipped" or "")
                ..(entry.uncast and " uncast" or "")..(entry.partial and " partial" or "")
                ..(entry.linkedBy and " boosted by "..entry.linkedBy or "")
                ..(entry.linkedTarget and " linked to "..entry.linkedTarget or "")
                ..(entry.consumedBy and " discarded by "..entry.consumedBy or "")
        end
        context.lastRead={seat=context.seat,hero=context.hero,zone=guid,refresh=context.readCount,
            recognized=result.recognized,skipped=result.unsupported,partial=result.partial,totals=result.totals,
            cards=table.concat(details,"; "),unsettled=result.unsettled,
            manaDeferred=result.manaDeferred,manaAssigned=result.manaAssigned,unitManaDeferred=unitManaDeferred,unitManaOwners=unitOwners,combat=context.combatPreview}
        if not context.live then
            local cards={}
            for _,obj in ipairs(objects) do
                if obj.type=="Card" then cards[#cards+1]=tostring(obj.guid)..":"..tostring(obj.getName()) end
            end
            print("Multiplayer read: seat "..context.seat.." / "..tostring(context.hero or "UNUSED")
                .." zone="..tostring(guid).." cards=["..table.concat(cards,", ").."] "
                .."read="..result.recognized.." skipped="..result.unsupported)
        end
    end
    context.coopCommitReady=context.coopIndex~=nil and context.phaseLock~=nil
        and context.coopProductionPhase~=nil and phase.check(context.phaseLock,context.phaseCandidate)
        and delivery.canOffer(gStates,turnOrder,context.seat,context.coopWoundPlan,context.coopProductionPhase)
    publishVisuals(context)
    panels.render(UI,context)
    syncObjectControls(context)
    return true
end

local function refreshBasic(context)
    if context.basicRead~=true or not context.expanded or (context.live and not context.visible) then return false end
    local ok,result=pcall(readBasic,context)
    if ok then return result end
    context.coopScope=nil
    context.coopScopeReason="Read failed"
    context.coopCommitReady=false
    context.coopWoundPlan=nil
    context.coopWoundReason="Read failed"
    context.coopProductionPhase=nil
    context.coopProductionReason="Read failed"
    context.move=0
    context.readingText=context.live and "Read failed; see multiplayer status" or "Read failed; see console"
    context.phaseCandidate=nil
    context.combatPreview=context.phaseLock and {locked=true,lockInvalid=true,text="Draft locked: read failed",damagePreview=phase.copy(context.phaseLock.damage),damageMode=context.damageDraft.mode==true} or nil
    choices.setRows(context,{})
    context.choiceLabel=choices.label(context)
    context.lastRead={seat=context.seat,hero=context.hero,refresh=context.readCount,error=tostring(result)}
    publishVisuals(context)
    panels.render(UI,context)
    if context.live then clearPlanningObjects(context) end
    if not context.live then
        print("Multiplayer read failed: seat "..context.seat.." / "..tostring(context.hero)..": "..tostring(result))
    end
    return false
end

local eventDeps={
    valid=function(context)
        return contexts~=nil and contexts[context.seat]==context and context.autoRead==true
            and context.ready==true and context.expanded==true and (not context.live or context.visible) and not UI.loading
    end,
    getObject=function(guid) return getObjectFromGUID(guid) end,
    ready=physical.readyForXZ,
    dieFace=function(obj) return physical.manaColor(obj) end,
    wait=function(callback,frames) safeWaitFrames("MultiplayerCalculatorProbe",callback,frames) end,
    refresh=refreshBasic,
    unitRelevant=function(context,obj)
        return context.unitRead==true and (unitLayoutIsUnit(obj) or unitLayoutIsCommand(obj) or unitLayoutIsWound(obj)
            or physical.manaColor(obj)~=nil)
    end,
    inventoryRelevant=function(context,obj)
        return context.inventoryRead==true and isManaTokenFigurine(obj)
    end,
    rememberPlay=function(context,obj)
        if not context.live then return end
        local guid=playerPlayAreas and playerPlayAreas[context.seat]
        local zone=guid and getObjectFromGUID(guid)
        if zone and physical.zoneFootprintContainsXZ(obj,zone) then
            observation.remember(context,obj,observationDeps)
        end
    end,
    relevant=function(obj)
        return obj.type=="Card" or obj.type=="Dice" or physical.resourceObjectKind(obj)~=nil
            or unitLayoutIsCommand(obj) or unitLayoutIsWound(obj) or combatRead.isEnemy(obj,monsterPugs or {},resourceTrackerExperimentBossObservation)
    end,
    inside=function(context,obj)
        local guid=playerPlayAreas~=nil and playerPlayAreas[context.seat] or nil
        local zone=guid~=nil and getObjectFromGUID(guid) or nil
        if zone~=nil and physical.zoneFootprintContainsXZ(obj,zone) then return true end
        if context.unitRead and (unitLayoutIsUnit(obj) or unitLayoutIsCommand(obj) or unitLayoutIsWound(obj)
            or physical.manaColor(obj)~=nil) then
            local unitGUID=playerUnitAreas and playerUnitAreas[context.seat]
            local unitZone=unitGUID and getObjectFromGUID(unitGUID)
            if unitZone~=nil and physical.zoneFootprintContainsXZ(obj,unitZone) then return true end
        end
        if context.inventoryRead and isManaTokenFigurine(obj) then
            local crystalGUID=playerCrystalAreas and playerCrystalAreas[context.seat]
            local crystalZone=crystalGUID and getObjectFromGUID(crystalGUID)
            return crystalZone~=nil and physical.zoneFootprintContainsXZ(obj,crystalZone)
        end
        return false
    end
}

function resourceTrackerExperimentNoop() end

function resourceTrackerExperimentStart(options)
    if originalXml~=nil or liveMode then return false,"Calculator already running" end
    options=type(options)=="table" and options or {}
    local seats=options.seatColors
    local dummyMage=gStates~=nil and gStates.positionMageKnight~=nil and gStates.positionMageKnight[5] or nil
    local heroes,dummySeats=reading.heroSeats(turnOrder,dummyMage,positionToColor)
    if seats~=nil and (options.basicRead==true or options.poweredRead==true) then
        local filtered={}
        for seat,color in pairs(seats) do
            if heroes[seat]~=nil and not dummySeats[seat] then filtered[seat]=color
            else print("Multiplayer probe: ignoring non-hero seat "..tostring(seat)) end
        end
        seats=filtered
    end
    if seats==nil then
        seats={}
        for seat,hero in pairs(heroes) do
            local color=hero.color
            if color~="Black" and color~="Grey" then seats[seat]=color
            elseif options.showAllOnBlack==true then
                -- Black-only fallback for an occupied mat without a resolved
                -- player colour. Unique synthetic labels are not TTS colours,
                -- so use Black visibility only (handled by SeatPanels).
                seats[seat]="Black"
            end
        end
    end
    local xml=UI.getXmlTable()
    local ok,combined,newContexts,stats=pcall(panels.build,xml,seats,options.maxEnemyRows,options.showAllOnBlack,options.poweredRead==true and options.choiceControls==true,options.poweredRead==true and options.combatRead==true)
    if not ok then print("Multiplayer probe: "..tostring(combined)) return false end
    originalXml,contexts=xml,newContexts
    if options.poweredRead==true and options.combatRead==true then resourceTrackerExperimentVisualSpecs={} end
    for seat,context in pairs(newContexts) do
        context.basicRead=options.basicRead==true or options.poweredRead==true
        context.poweredRead=options.poweredRead==true
        context.sharedRead=context.poweredRead and options.sharedRead==true
        context.linkedRead=context.sharedRead and options.linkedRead==true
        context.skillRead=context.sharedRead and options.skillRead==true
        context.skillLinkRead=context.skillRead and options.skillLinkRead==true
        context.unitRead=context.sharedRead and options.unitRead==true
        context.unitManaRead=context.unitRead and options.unitManaRead==true
        context.combatRead=context.poweredRead and options.combatRead==true
        context.combatDraft={assignments={}}
        context.damageDraft={targets={}}
        context.phaseLock=nil
        units.reset(context)
        context.autoRead=options.autoRead==true and context.basicRead
        context.choiceControls=context.poweredRead and options.choiceControls==true
        context.selections={}
        context.members={}
        context.ready=false
        context.hero=heroes[seat]~=nil and heroes[seat].mage or nil
        print("Multiplayer probe: seat "..seat.." / "..tostring(context.hero or "UNUSED")
            .." / "..context.color.." / zone "..tostring(playerPlayAreas~=nil and playerPlayAreas[seat] or nil))
        if heroes[seat]==nil then print("Multiplayer probe: WARNING requested seat "..seat.." is not in turnOrder") end
    end
    local applied,err=pcall(UI.setXmlTable,combined)
    if not applied or err==false then
        print("Multiplayer probe UI failed: "..tostring(err))
        resourceTrackerExperimentStop()
        return false
    end
    print("Multiplayer probe: "..stats.seats.." seats, "..stats.baseNodes.." original nodes + "..stats.nodes.." probe nodes = "..stats.totalNodes)
    -- TTS explicitly warns that attributes are stale while UI.loading is true.
    -- Wait for the rebuild, not a fixed number of frames.
    safeWaitCondition("MultiplayerCalculatorProbe",function()
        if contexts~=newContexts then return end
        for seat,context in pairs(newContexts) do
            local root=UI.getAttribute(panels.id(seat,"ResourceTracker"),"visibility")
            local combat=UI.getAttribute(panels.id(seat,"CombatEnemyPanel"),"visibility")
            if root~=context.visibility or combat~=context.visibility then
                print("Multiplayer probe: seat "..seat.." UI missing or visibility mismatch; reload the test save")
            else
                panels.initialize(UI,context)
                context.ready=true
                if context.basicRead then refreshBasic(context) end
                print("Multiplayer probe: seat "..seat.." ("..context.visibility..") roots found")
                local diagnosticIDs={"ResourceTrackerDetail","resourceTrackerText","MovemAmountPlainText","Canary"}
                if not context.combatRead then diagnosticIDs[#diagnosticIDs+1]="CombatEnemyRow1Name" end
                for _,id in ipairs(diagnosticIDs) do
                    local qualified=panels.id(seat,id)
                    print("  "..id.." active="..tostring(UI.getAttribute(qualified,"active"))
                        .." text="..tostring(UI.getAttribute(qualified,"text")))
                end
            end
        end
    end,function() return contexts~=newContexts or UI.loading~=true end,15,function()
        if contexts==newContexts then print("Multiplayer probe: UI rebuild still loading; reload the disposable save") end
    end)
    if options.autoRead==true then
        -- Install the hook only for an explicitly started probe. Ordinary
        -- games pay only a nil check at the existing object event boundaries.
        resourceTrackerExperimentEvents={
            zone=function(ctx) if contexts~=nil then scheduler.zone(contexts,ctx,eventDeps) end end,
            moved=function(obj) if contexts~=nil then scheduler.object(contexts,obj,false,eventDeps) end end,
            randomized=function(obj) if contexts~=nil then scheduler.object(contexts,obj,true,eventDeps) end end
        }
    end
    return stats
end

-- Compact opt-in entry point. Default is the single-machine Black test.
-- Separate-client tests can pass {showAllOnBlack=false}; neither mode
-- grants game-action authority or makes an experimental draft authoritative.
function resourceTrackerExperimentStartAll(options)
    local showAllOnBlack=type(options)~="table" or options.showAllOnBlack~=false
    return resourceTrackerExperimentStart({maxEnemyRows=1,showAllOnBlack=showAllOnBlack,
        poweredRead=true,autoRead=true,choiceControls=true,sharedRead=true,
        linkedRead=true,skillRead=true,unitRead=true,unitManaRead=true,skillLinkRead=true,combatRead=true})
end

-- Static live UI: no setXmlTable, no snapshot restore, no off-turn authority.
local function liveEligible()
    return liveViews.eligible(gStates,turnOrder,positionToColor,function(color)
        return Player[color]~=nil and Player[color].seated==true
    end)
end

local function liveContext(entry)
    local context={seat=entry.seat,hero=entry.hero,live=true,expanded=true,move=0,
        basicRead=true,poweredRead=true,sharedRead=true,linkedRead=true,skillRead=true,
        skillLinkRead=true,unitRead=true,unitManaRead=true,combatRead=true,autoRead=true,
        choiceControls=true,combatDraft={assignments={}},damageDraft={targets={}},
        selections={},members={},ready=true,view="own"}
    units.reset(context)
    return context
end

local function liveModes()
    local modes={}
    for _,context in pairs(contexts or {}) do
        if context.live and context.offturn then modes[context.color]=context.visible and "own" or "current" end
    end
    return modes
end

local function staticXmlAvailable()
    if liveXmlKnown then return true end
    local ok,attribute=pcall(UI.getAttribute,panels.id(1,"ViewSwitch",true),"visibility")
    liveXmlKnown=ok and type(attribute)=="string" and attribute~=""
    return liveXmlKnown
end

-- TTS may save runtime XML attributes. Hide any previously visible static
-- panel before restoring current seats, including solo/setup/Black saves.
function resourceTrackerExperimentOnLoad()
    if originalXml~=nil or liveMode then return end
    if UI.loading then
        safeWaitCondition("MultiplayerCalculatorLiveLoad",resourceTrackerExperimentOnLoad,
            function() return not UI.loading end,15)
        return
    end
    if staticXmlAvailable() then
        for seat=1,4 do panels.liveVisibility(UI,seat,nil) end
        if gStates and (gStates.playerCount or 0)>1 then objectControls.cleanupSaved(getAllObjects(),objectDeps) end
    end
    resourceTrackerRefreshViewerVisibility()
end

function resourceTrackerExperimentSyncLive()
    if originalXml~=nil then return nil end -- disposable manual probe retains its original behavior
    local eligible=liveEligible()
    if next(eligible)==nil and not liveMode then return nil end
    if UI.loading then
        if not liveWaiting then
            liveWaiting=true
            safeWaitCondition("MultiplayerCalculatorLive",function()
                liveWaiting=false
                resourceTrackerRefreshViewerVisibility()
            end,function() return not UI.loading end,15,function() liveWaiting=false end)
        end
        return liveMode and liveModes() or nil
    end
    -- An old save/bundle may lack the new static XML. Fail closed, retaining the original viewer.
    if not liveMode then
        if not staticXmlAvailable() then return nil end
        liveMode=true
        contexts={}
        resourceTrackerExperimentVisualSpecs={}
        resourceTrackerExperimentEvents={
            zone=function(ctx) if contexts then scheduler.zone(contexts,ctx,eventDeps) end end,
            moved=function(obj) if contexts then scheduler.object(contexts,obj,false,eventDeps) end end,
            randomized=function(obj) if contexts then scheduler.object(contexts,obj,true,eventDeps) end end
        }
    end
    local cleared=false
    local epoch=tostring(gStates.turnNumber)..":"..tostring(gStates.currentRound)..":"..tostring(gStates.dayRound)
    for seat=1,4 do
        local entry,context=eligible[seat],contexts[seat]
        if context and (not entry or context.hero~=entry.hero) then
            clearPlanningObjects(context)
            scheduler.cancel(context)
            resourceTrackerExperimentVisualSpecs[seat]=nil
            cleared=true
            contexts[seat]=nil
            context=nil
        end
        if entry then
            local created=context==nil
            if created then context=liveContext(entry) contexts[seat]=context end
            local changed=liveViews.update(context,entry)
            local currentCoop=coopIndex(context)
            if context.coopIndex~=currentCoop then
                context.coopIndex=currentCoop
                context.coopScope=nil
                context.coopScopeReason=nil
                context.coopWoundPlan=nil
                context.coopWoundReason=nil
                context.coopProductionPhase=nil
                context.coopProductionReason=nil
                changed=true
            end
            panels.liveVisibility(UI,seat,context)
            if context.visible then
                if created or changed or context.liveEpoch~=epoch then
                    scheduler.cancel(context)
                    context.liveEpoch=epoch
                    panels.initialize(UI,context)
                    if context.expanded then refreshBasic(context) end
                else
                    panels.render(UI,context)
                end
            else
                clearPlanningObjects(context)
                scheduler.cancel(context)
                if resourceTrackerExperimentVisualSpecs[seat]~=nil then
                    resourceTrackerExperimentVisualSpecs[seat]=nil
                    cleared=true
                end
            end
        else
            panels.liveVisibility(UI,seat,nil)
        end
    end
    if cleared then attackAssignmentsRefreshExperimentVisuals() end
    if next(eligible)==nil then
        resourceTrackerExperimentEvents=nil
        resourceTrackerExperimentVisualSpecs=nil
        contexts=nil
        liveMode=false
        return nil
    end
    return liveModes()
end

-- Read-only console diagnostic, usable without starting the disposable probe.
function resourceTrackerExperimentStatus()
    local status={live=liveMode,manual=originalXml~=nil,loading=UI.loading==true,
        started=gStates~=nil and gStates.firstStarted==true,
        playerCount=gStates and gStates.playerCount or 0,
        turn=gStates and gStates.turnNumber or 0,
        seats={}}
    local eligible=liveEligible()
    for index,entry in ipairs(turnOrder or {}) do
        local seat=entry.seatPos
        local color=positionToColor(index)
        local context=contexts and contexts[seat]
        local registered=eligible[seat]
        local function attr(id,field)
            local ok,value=pcall(UI.getAttribute,panels.id(seat,id,true),field)
            return ok and tostring(value) or "unavailable"
        end
        status.seats[#status.seats+1]={seat=seat,hero=entry.mage,color=color,
            seated=Player[color]~=nil and Player[color].seated==true,
            eligible=registered~=nil,view=context and context.view or "none",
            switch=attr("ViewSwitch","active"),panel=attr("ResourceTracker","active"),
            visibility=attr("ResourceTracker","visibility"),
            coopIndex=context and coopIndex(context) or nil,
            coopScope=context and context.coopIndex==coopIndex(context) and context.coopScope or nil,
            coopScopeReason=context and context.coopScopeReason or nil,
            coopDefenceLocked=context and context.phaseLock~=nil and context.phaseLock.coopScope~=nil
                and phase.check(context.phaseLock,context.phaseCandidate) and coopIndex(context)==context.phaseLock.coopScope.index or false,
            coopWoundPlan=context and context.coopWoundPlan and context.coopIndex==coopIndex(context)
                and context.coopIndex~=nil and {
                    hand=context.coopWoundPlan.hand,discard=context.coopWoundPlan.discard,
                    units=context.coopWoundPlan.units,knockout=context.coopWoundPlan.knockout,
                    paralyse=context.coopWoundPlan.paralyse,complete=context.coopWoundPlan.complete,
                    reason=context.coopWoundPlan.reason,physicalCommitEnabled=context.coopCommitReady==true and not context.coopCommitPending} or nil,
            coopWoundReason=context and context.coopWoundReason or nil,
            coopProductionReady=context and context.coopIndex~=nil and context.coopIndex==coopIndex(context)
                and context.coopProductionPhase~=nil and phase.check(context.phaseLock,context.phaseCandidate) or false,
            coopProductionReason=context and context.coopProductionReason or nil,
            coopCommitStatus=context and committedReceipt(context) or nil,
            coopOtherWounds=context and context.coopIndex~=nil and context.coopIndex==coopIndex(context)
                and context.coopOtherWounds or nil,
            coopBaselineReason=context and context.coopBaselineReason or nil,
            lastRead=context and context.lastRead or nil}
    end
    status.xml=not status.loading and staticXmlAvailable() or false
    return status
end

-- Called from the production tracker layout only when its height changes.
function resourceTrackerExperimentBeforeTurnHandoff(nextSeat)
    if not liveMode or not contexts then return nil end
    local current=turnOrder and turnOrder[gStates.turnNumber]
    if current and current.seatPos==nextSeat then return nil end
    local context=contexts[nextSeat]
    -- Committed late preferences are imported directly from the saved
    -- wound receipt by production, not via this disposable planning context.
    local snapshot=handoff.capture(context,gStates)
    if context then clearPlanningObjects(context) scheduler.cancel(context) end
    -- A completed active turn must not seed that hero's next planning draft.
    local outgoing=current and contexts[current.seatPos]
    if outgoing then
        clearPlanningObjects(outgoing)
        scheduler.cancel(outgoing)
        outgoing.selections={}
        outgoing.moveRoles={}
        outgoing.moveRoleControls={}
        outgoing.influenceRoles={}
        outgoing.influenceRoleControls={}
        outgoing.combatDraft={assignments={}}
        outgoing.damageDraft={targets={}}
        outgoing.phaseLock=nil
        outgoing.phaseCandidate=nil
        outgoing.coopIndex=nil
        outgoing.coopScope=nil
        outgoing.coopScopeReason=nil
        outgoing.coopWoundPlan=nil
        outgoing.coopWoundReason=nil
        outgoing.coopProductionPhase=nil
        outgoing.coopProductionReason=nil
        outgoing.combatPreview=nil
        outgoing.choiceRows={}
        outgoing.playCandidates={}
        outgoing.lastRead=nil
        units.reset(outgoing)
    end
    return snapshot
end

local function planningOwner(seat,color)
    if not liveMode or not contexts or UI.loading then return nil end
    local context=contexts[seat]
    local entry=liveEligible()[seat]
    if not context or not entry or not entry.offturn or entry.color~=color or entry.hero~=context.hero
        or context.color~=color or not context.visible or not context.expanded or not context.ready then return nil end
    return context
end

-- Refresh before applying a physical click: a card can have changed mana,
-- orientation, or mat since the previous rendered control.
function resourceTrackerExperimentObjectClicked(player,button,id)
    if not player or (button~="-1" and button~="-2") then return end
    local seat,guid,action=objectControls.parse(id)
    local context=seat and planningOwner(seat,player.color)
    if not context or context.coopCommitPending
        or not context.planningControlObjects or not context.planningControlObjects[guid] then return end
    local committed=committedReceipt(context)
    if committed and (committed~="complete" or not (action:match("^target_")
        or action=="options" or action:match("^choose_"))) then return end
    if context.pendingRead then scheduler.cancel(context) refreshBasic(context) return end
    if not refreshBasic(context) or not context.planningControlObjects[guid] then return end
    if committed then
        if committedReceipt(context)~="complete" then return end
        local choice=objectControls.choice(context,guid)
        if action=="options" and choice and (choice.lateUnit or choice.lateCard) then
            context.openChoice=context.openChoice~=guid and guid or nil
            context.pendingTarget=nil
            objectControls.sync(context,objectDeps)
            return
        end
        local key=action:match("^choose_(.+)$")
        if key and button=="-1" and choice and (choice.lateUnit or choice.lateCard) and context.openChoice==guid then
            local ledger=woundStorage.peek(gStates,seat)
            local selectChoice=choice.lateCard and phase.selectLateCardChoice
                or require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment").selectLateChoice
            if ledger and woundStorage.validCoopReceipt(gStates,turnOrder,ledger)
                and selectChoice(ledger.coopCommit,choice,key) then
                context.openChoice=nil
                context.pendingTarget=nil
                refreshBasic(context)
            end
            return
        end
        local family=action:match("^target_(.+)$")
        if committedReceipt(context)=="complete" and family
            and objectControls.beginTarget(context,guid,family,button) then
            objectControls.sync(context,objectDeps)
        end
        return
    end
    if action=="options" then
        if not objectControls.choice(context,guid) then return end
        if context.openChoice==guid then context.openChoice=nil else context.openChoice=guid end
        context.pendingTarget=nil
        syncObjectControls(context)
        return
    end
    if action=="moveRole" then
        if button=="-1" and movement.toggle(context,guid) then refreshBasic(context) end
        return
    end
    if action=="influenceRole" then
        if button=="-1" and influence.toggle(context,guid) then refreshBasic(context) end
        return
    end
    local key=action:match("^choose_(.+)$")
    local family=action:match("^target_(.+)$")
    local slotFamily=action:match("^slot_(.+)$")
    if key then
        if button~="-1" or context.openChoice~=guid or not objectControls.select(context,guid,key) then return end
    elseif slotFamily then
        if not objectControls.cycleAttackSlot(context,guid,slotFamily,button) then return end
    elseif family then
        if not objectControls.beginTarget(context,guid,family,button) then return end
    else return end
    refreshBasic(context)
end

function resourceTrackerExperimentEnemyClicked(obj,color,alt)
    if not liveMode or not obj then return end
    for seat,context in pairs(contexts or {}) do
        local committed=committedReceipt(context)
        if not context.coopCommitPending and (not committed or committed=="complete")
            and context.color==color and context.planningEnemyObjects and context.planningEnemyObjects[obj.guid]
            and planningOwner(seat,color)==context then
            if context.pendingRead then scheduler.cancel(context) refreshBasic(context) return end
            if refreshBasic(context) and context.planningEnemyObjects[obj.guid]
                and objectControls.finishTarget(context,obj.guid,alt==true) then
                if committed then
                    local ledger=woundStorage.peek(gStates,seat)
                    if committedReceipt(context)=="complete" and ledger and ledger.coopCommit
                        and woundStorage.validCoopReceipt(gStates,turnOrder,ledger) then
                        phase.saveCommittedAttackTarget(ledger.coopCommit,context.combatPreview.attackRows,context.combatDraft)
                    end
                end
                refreshBasic(context)
            end
            return
        end
    end
end

function resourceTrackerExperimentActiveLayoutChanged(height)
    if not liveMode or UI.loading then return end
    for _,context in pairs(contexts or {}) do
        if context.canSwitch and context.view=="current" then panels.switchPosition(UI,context,height) end
    end
end

function resourceTrackerExperimentViewerMode(color)
    if not liveMode then return nil end
    return liveModes()[color]
end

function resourceTrackerExperimentViewClick(player,button,id)
    if not liveMode or not player or type(id)~="string" or UI.loading then return end
    local seat=tonumber(id:match("^MKMultiLive_(%d+)_ViewSwitch$"))
    local context=seat and contexts[seat]
    local entry=seat and liveEligible()[seat]
    if context and context.coopCommitPending then return end
    if liveViews.toggle(context,entry,player.color,button) then
        resourceTrackerRefreshViewerVisibility()
    end
end

local function giveCoopWounds(context,color)
    if context.coopCommitPending or committedReceipt(context) or not context.coopCommitReady
        or context.pendingRead or not planningOwner(context.seat,color) then return end
    local displayedPlan=context.coopWoundPlan
    local displayedPhase=context.coopProductionPhase
    if not displayedPlan or not displayedPhase then return end
    local signature=displayedPlan.signature
    local snapshotSignature=fingerprint(displayedPhase)
    local function readFresh()
        if planningOwner(context.seat,color)~=context or coopIndex(context)==nil
            or committedReceipt(context) then return nil end
        if not refreshBasic(context) or not context.coopCommitReady then return nil end
        if context.coopWoundPlan.signature~=signature
            or fingerprint(context.coopProductionPhase)~=snapshotSignature then return nil end
        return context.coopWoundPlan,context.coopProductionPhase
    end
    if not readFresh() then return end -- changed display: require a new click
    context.coopCommitPending=true
    context.openChoice=nil
    context.pendingTarget=nil
    panels.render(UI,context)
    local started,reason=resourceCardsStartCoopWoundDelivery(context.seat,color,readFresh,function()
        context.coopCommitPending=false
        if contexts and contexts[context.seat]==context then refreshBasic(context) end
    end)
    if not started then
        context.coopCommitPending=false
        if reason then safeBroadcastToColor("Co-op Wounds: "..tostring(reason),color,warningColor) end
        refreshBasic(context)
    end
end

function resourceTrackerExperimentClick(player,button,id)
    if contexts==nil or player==nil or UI.loading then return end
    if liveMode then
        local seat=type(id)=="string" and tonumber(id:match("^MKMultiLive_(%d+)_")) or nil
        local entry=seat and liveEligible()[seat]
        local owner=seat and contexts[seat]
        if not entry or not owner or not entry.offturn or entry.color~=player.color or entry.hero~=owner.hero or owner.coopCommitPending then return end
    end
    local context,action=panels.click(contexts,player.color,button,id)
    if context~=nil then
        if action~=nil and context.coopCommitPending then return end
        local committed=committedReceipt(context)
        if committed and action~=nil then
            if committed~="complete" or action~="target" or context.pendingRead then return end
            if not refreshBasic(context) then return end
            local rows=context.combatPreview and context.combatPreview.attackRows or {}
            if #rows==0 then return end
            local ledger=woundStorage.peek(gStates,context.seat)
            if not ledger or not ledger.coopCommit then return end
            if phase.clickTarget(rows,context.combatDraft,button) then
                phase.saveCommittedAttackTarget(ledger.coopCommit,rows,context.combatDraft)
                refreshBasic(context)
            end
            return
        end
        if action=="phaseLock" then
            if context.phaseLock then
                if button=="-2" then context.phaseLock=nil
                elseif button=="-1" and context.live and context.phaseLock.coopScope then
                    giveCoopWounds(context,player.color)
                    return
                else return end
            else
                if button~="-1" or context.pendingRead~=nil then return end
                local displayed=context.phaseCandidate
                if not displayed then return end
                -- Refresh the current physical snapshot before locking.
                if not refreshBasic(context) or not phase.check(displayed,context.phaseCandidate) then return end
                if displayed.coopScope and coopIndex(context)~=displayed.coopScope.index then return end
                context.phaseLock=phase.begin(context.phaseCandidate)
                context.pendingTarget=nil
                context.openChoice=nil
                context.damageDraft.mode=false
            end
        elseif context.phaseLock and action=="damageMode" then
            if button~="-1" then return end
            context.damageDraft.mode=not context.damageDraft.mode
        elseif context.phaseLock and (action=="damageAttack" or action=="damageUnit" or action=="group") then
            return
        elseif context.phaseLock and action=="target" then
            local preview=context.combatPreview
            if not preview or preview.lockInvalid or context.pendingRead~=nil then return end
            phase.clickTarget(preview.attackRows,context.combatDraft,button)
        elseif action=="damageMode" or action=="damageAttack" or action=="damageUnit" then
            if context.pendingRead~=nil then scheduler.cancel(context) refreshBasic(context) return end
            damageRead.click(context.combatPreview and context.combatPreview.damagePreview,context.damageDraft,action,button)
        elseif action=="target" or action=="enemy" or action=="group" then
            if context.pendingRead~=nil then
                scheduler.cancel(context)
                refreshBasic(context)
                return -- stale display: require a click on the refreshed rows
            end
            combatRead.click(context.combatPreview,context.combatDraft,action,button)
        elseif action=="choice" then
            local function valid(row)
                if row.kind=="unit" then
                    if not context.unitRead or not context.unitActive[row.guid] then return false end
                    local state=unitLayoutResourceState(context.seat)
                    for _,entry in ipairs(state and state.units or {}) do
                        if entry.guid==row.guid then return not entry.ready and entry.unwounded end
                    end
                    return false
                end
                local guid=playerPlayAreas[context.seat]
                local zone=guid~=nil and getObjectFromGUID(guid) or nil
                if zone==nil then return false end
                for _,obj in ipairs(zone.getObjects()) do
                    if obj.guid==row.guid and physical.readyForXZ(obj) then
                        if row.kind=="skill" then
                            return context.skillRead and physical.resourceObjectKind(obj)=="skill"
                                and skills.allowed(skillResourceDefinitions[obj.guid],context.unitRead)
                                and (obj.is_face_down==true)==row.faceDown
                        end
                        if obj.type=="Card" and obj.is_face_down~=true then
                            return physical.cardPosture(obj)==(row.sideways and "sideways" or "upright")
                        end
                    end
                end
                return false
            end
            local changed=choices.click(context,button,valid)
            if changed=="navigate" then
                context.choiceLabel=choices.label(context)
                panels.render(UI,context)
                return
            end
            -- Invalid/stale choice: refresh without mutating a different card.
        end
        scheduler.cancel(context)
        if context.basicRead and context.expanded then refreshBasic(context)
        else
            if context.unitRead and not context.expanded and not context.phaseLock then units.reset(context) end
            publishVisuals(context)
            panels.render(UI,context)
            syncObjectControls(context)
        end
    end
end

-- Console/test-script convenience only; no automatic scanning or polling.
function resourceTrackerExperimentRefresh()
    if contexts==nil or UI.loading then return false end
    local report={}
    for seat=1,4 do
        local context=contexts[seat]
        if context~=nil and context.basicRead then
            if context.expanded and (not context.live or context.visible) then
                scheduler.cancel(context)
                refreshBasic(context)
                report[#report+1]=context.lastRead
            else
                report[#report+1]={seat=seat,hero=context.hero,minimized=true}
            end
        end
    end
    -- Return plain Lua data: TTS's Lua console displays Global.call results
    -- even when ordinary script print messages are not visible in game chat.
    return report
end

-- Manual test command only: set a seat-owned choice without invoking an
-- object callback or saving a card choice into the actual game.
function resourceTrackerExperimentSelect(options)
    if contexts==nil or type(options)~="table" or UI.loading then return false end
    local context=contexts[options.seat]
    if liveMode or context==nil or not context.poweredRead or type(options.guid)~="string"
        or type(options.effect)~="string" then return false end
    local zoneGUID=playerPlayAreas[context.seat]
    local zone=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
    if zone==nil then return false end
    local found=false
    for _,obj in ipairs(zone.getObjects()) do
        if obj.guid==options.guid and obj.type=="Card" then found=true break end
    end
    if not found then return false end
    local selected=context.selections[options.guid] or {}
    if options.sideways==true then selected.sideways=options.effect else selected.effect=options.effect end
    context.selections[options.guid]=selected
    refreshBasic(context)
    return context.lastRead
end

function resourceTrackerExperimentStop()
    if originalXml==nil then return false end
    local xml=originalXml
    resourceTrackerExperimentEvents=nil
    if resourceTrackerExperimentVisualSpecs~=nil then
        resourceTrackerExperimentVisualSpecs=nil
        attackAssignmentsRefreshExperimentVisuals()
    end
    for _,context in pairs(contexts or {}) do scheduler.cancel(context) end
    originalXml,contexts=nil,nil
    local ok,err=pcall(UI.setXmlTable,xml)
    if not ok then print("Multiplayer probe restore failed: "..tostring(err)) end
    return ok
end


-- Static and manual UI callbacks share the ordinary error-report boundary.
publishPublicUICallbacks({
    resourceTrackerExperimentClick=resourceTrackerExperimentClick,
    resourceTrackerExperimentViewClick=resourceTrackerExperimentViewClick,
    resourceTrackerExperimentNoop=resourceTrackerExperimentNoop,
    resourceTrackerExperimentObjectClicked=resourceTrackerExperimentObjectClicked,
    resourceTrackerExperimentEnemyClicked=resourceTrackerExperimentEnemyClicked
})
