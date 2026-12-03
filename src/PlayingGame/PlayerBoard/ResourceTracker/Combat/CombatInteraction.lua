-- Explicit combat control decisions. Assignment tables and caches are supplied live by the
-- coordinator on every call; this module never owns, replaces or snapshots them.
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
local M={}

function M.selectOneUnit(guid,combatUnitSiteRestriction,combatOneUnitSelect)
    local player=turnOrder~=nil and gStates~=nil and turnOrder[gStates.turnNumber] or nil
    if player==nil or guid==nil then return false end
    local mode,site=combatUnitSiteRestriction(player.seatPos)
    if mode~="one" then return false end
    combatOneUnitSelect(player.seatPos,site,guid)
    return true
end

function M.assignSource(sourceGUID,enemyGUID,combatConfig,combatAssignmentState)
    if combatConfig~=nil and combatConfig.phaseKeyLocked~=nil
        and combatConfig.phaseKeyLocked(sourceGUID) then return end
    if not resourceCardsCombatTargetAcceptsSource(sourceGUID,enemyGUID) then return end
    if gStates~=nil and combatAssignmentState.targets[sourceGUID]~=enemyGUID then
        if sourceGUID=="0688d8" then gStates.battleHardenedAttackKey=nil end
        if sourceGUID=="ae8673" then gStates.elementalResistanceAttackKey=nil end
    end
    phasePolicy.clear(combatAssignmentState,sourceGUID)
    combatAssignmentState.targets[sourceGUID]=enemyGUID
    combatAssignmentState.explicit[sourceGUID]=true
    resourceCardsRefreshCombatEnemies()
    resourceCardsSourceChanged()
end

function M.cycleAttack(row,nextSource,combatPhaseLock,combatAssignmentActiveSeat,combatAssignmentRowTargets,combatAttackChoiceByRow,combatReductionActiveSource,combatReductionAttackChoice)
    if combatPhaseLock~=nil and combatPhaseLock(combatAssignmentActiveSeat())~=nil then return end
    local guid=combatAssignmentRowTargets[row]
    local selector=combatAttackChoiceByRow[row]
    if guid==nil or selector==nil or #selector.options<2 then return end
    local reductions=selector.reductions
    local active=combatReductionActiveSource[guid] or (reductions[1].id or tostring(reductions[1].source))
    if nextSource then
        for i,reduction in ipairs(reductions) do
            if (reduction.id or tostring(reduction.source))==active then
                local following=reductions[i%#reductions+1]
                combatReductionActiveSource[guid]=following.id or tostring(following.source)
                break
            end
        end
    else
        local selected=combatReductionAttackChoice[guid] or {}
        local previous=selected[active]
        local options=selector.optionsBySource~=nil and selector.optionsBySource[active] or selector.options
        if #options==0 then return end
        local nextIndex=options[1]
        for i,index in ipairs(options) do
            if previous==index then nextIndex=options[i+1] break end
        end
        selected[active]=nextIndex
        combatReductionAttackChoice[guid]=next(selected)~=nil and selected or nil
    end
    resourceCardsRefreshCombatEnemies()
end

function M.toggleGroup(row,combatPhaseLock,combatAssignmentActiveSeat,combatAssignmentRowTargets,combatAssignmentRowIndices,combatEnemyData,combatAssignmentJoined)
    if combatPhaseLock~=nil and combatPhaseLock(combatAssignmentActiveSeat())~=nil then return end
    local guid=combatAssignmentRowTargets[row]
    local index=combatAssignmentRowIndices[row]
    if guid==nil or index==nil or index<2 then return end
    local data=combatEnemyData(guid)
    if data~=nil and data.attackOnly then return end
    combatAssignmentJoined[guid]=combatAssignmentJoined[guid]~=true or nil
    resourceCardsRefreshCombatEnemies()
end

function M.toggleResult(row,combatAssignmentRowTargets,combatConfig,combatExpandedResults)
    local guid=combatAssignmentRowTargets[row]
    if guid==nil then return end
    local cache=combatConfig.resultRowCache[row]
    if cache==nil or cache.guid~=guid then
        combatExpandedResults[guid]=not combatExpandedResults[guid]
        resourceCardsRefreshCombatEnemies()
        return
    end
    if not cache.hasDetails then return end
    combatExpandedResults[guid]=not combatExpandedResults[guid]
    combatConfig.refreshResultRowOnly(row)
end

function M.forgetSource(sourceGUID,replacementTargetGUID,combatConfig,combatAssignmentState)
    if combatConfig~=nil and combatConfig.phaseKeyLocked~=nil
        and combatConfig.phaseKeyLocked(sourceGUID) then return end
    -- Deleting one of several arrows must not wipe the remaining allocations.
    -- The caller passes a deterministic replacement only when the primary
    -- arrow itself has disappeared; nil still clears the source entirely.
    phasePolicy.clear(combatAssignmentState,sourceGUID)
    combatAssignmentState.targets[sourceGUID]=replacementTargetGUID
    combatAssignmentState.explicit[sourceGUID]=replacementTargetGUID~=nil or nil
end

function M.forgetPhysicalSourceTargets(unitGUID,combatAssignmentState,exactSource)
    local prefix=unitGUID.."#"
    for key in pairs(combatAssignmentState.targets) do
        if key==unitGUID or (not exactSource and key:sub(1,#prefix)==prefix) then
            phasePolicy.clear(combatAssignmentState,key)
            combatAssignmentState.targets[key]=nil
            combatAssignmentState.explicit[key]=nil
        end
    end
    local selected=combatAssignmentState.selected
    if type(selected)=="string"
        and (selected==unitGUID or (not exactSource and selected:sub(1,#prefix)==prefix)) then
        combatAssignmentState.selected=nil
    end
end

function M.assignmentClick(id,mouseButton,combatAssignmentSlotSources,combatConfig,combatAssignmentRowTargets,combatAssignmentState,combatAssignmentSources,combatGUIDHasCumbersome,combatSourceArrowKind)
    local lockedSource=combatAssignmentSlotSources[id]
    if lockedSource~=nil and combatConfig~=nil and combatConfig.phaseKeyLocked~=nil
        and combatConfig.phaseKeyLocked(lockedSource) then return end
    if tostring(mouseButton)=="-2" and combatConfig.artifactCombat.bow then
        local key=combatAssignmentSlotSources[id]
        local family=combatConfig.slotBowFamilies[id]
        if key~=nil and family~=nil then
            local modeKey=key.."#"..family
            local old=combatConfig.bowSourceModes[modeKey]
                or (family=="ranged" and "double" or "none")
            combatConfig.bowSourceModes[modeKey]=family=="ranged"
                and (old=="double" and "siege" or "double")
                or (old=="none" and "ranged" or "none")
            resourceCardsSourceChanged()
            return
        end
    end
    local row=id:match("^CombatSourceSlot(%d+)")
    local index=row~=nil and tonumber(row) or nil
    local targetGUID=index~=nil and combatAssignmentRowTargets[index] or nil
    if targetGUID==nil then return end
    local sourceGUID=combatAssignmentSlotSources[id]
    local moved=combatAssignmentState.selected
    if moved~=nil and combatConfig~=nil and combatConfig.phaseKeyLocked~=nil
        and combatConfig.phaseKeyLocked(moved) then
        combatAssignmentState.selected=nil
        combatConfig.refreshSelectedSlots()
        return
    end
    if moved~=nil then
        if sourceGUID==moved then
            combatAssignmentState.selected=nil
            combatConfig.refreshSelectedSlots()
            return
        else
            local movedSource=nil
            for _,candidate in ipairs(combatAssignmentSources(combatAssignmentState.seat)) do
                if candidate.key==moved then movedSource=candidate break end
            end
            local effectSource=combatConfig.effectSources[moved]
            if effectSource==nil and movedSource~=nil and not movedSource.autoConversion
                and not movedSource.autoPsychic and (movedSource.psychicInfluence or 0)==0
                and (movedSource.move or 0)>0
                and movedSource.ranged+movedSource.siege+movedSource.block+movedSource.attack==0
                and not combatGUIDHasCumbersome(targetGUID) then
                combatAssignmentState.selected=nil
                combatConfig.refreshSelectedSlots()
                return
            end
            if not resourceCardsCombatTargetAcceptsSource(moved,targetGUID) then
                combatAssignmentState.selected=nil
                combatConfig.refreshSelectedSlots()
                return
            end
            phasePolicy.clear(combatAssignmentState,moved)
            combatAssignmentState.targets[moved]=targetGUID
            combatAssignmentState.explicit[moved]=true
            combatAssignmentState.selected=nil
            attackAssignmentsSetSourceTarget(moved,targetGUID,
                effectSource~=nil and effectSource.arrow
                or movedSource~=nil and combatSourceArrowKind(movedSource) or nil,true)
            resourceCardsSourceChanged()
        end
        resourceCardsRefreshCombatEnemies()
        return
    end
    if sourceGUID~=nil then combatAssignmentState.selected=sourceGUID end
    combatConfig.refreshSelectedSlots()
end

function M.forkedLightningPhaseClicked(player,value,id)
    if id~="ResourceCardChoice_d01b70_forkPhase"
        or not resourceCardsPanelOpen()
        or not resourceCardsPlayerCanEdit(player~=nil and player.color or nil) then return end
    gStates.forkedLightningPhase=gStates.forkedLightningPhase=="attack" and "range" or "attack"
    resourceCardsSourceChanged()
end

function M.battleHardenedAttackClicked(player,value,id,combatAssignmentState,combatHardenedAttackOptions)
    if not resourceCardsPanelOpen() or not resourceCardsPlayerCanEdit(player~=nil and player.color or nil) then return end
    local guid=type(id)=="string" and id:match("^ResourceCardChoice_([0-9a-f]+)_hardenedCycle$") or nil
    if guid~="0688d8" and guid~="ae8673" then return end
    local stateKey=guid=="ae8673" and "elementalResistanceAttackKey" or "battleHardenedAttackKey"
    local target=combatAssignmentState.targets[guid]
    local options=combatHardenedAttackOptions(target)
    if #options<2 then return end
    local current=gStates~=nil and gStates[stateKey] or nil
    local index=1
    for i,option in ipairs(options) do if option.key==current then index=i break end end
    gStates[stateKey]=options[index%#options+1].key
    resourceCardsSourceChanged()
end

function M.conversionClicked(player,value,id,combatAssignmentActiveSeat,combatConfig,choiceExpandedByGUID)
    if not resourceCardsPanelOpen()
        or not resourceCardsPlayerCanEdit(player~=nil and player.color or nil) then return end
    local guid,part,useIndex=nil,nil,nil
    if type(id)=="string" then
        guid,part,useIndex=id:match(
            "^ResourceCardChoice_([0-9a-f]+)_convert([%a]+)(%d*)$")
    end
    if guid~="8c3de6" or (part~="Fire" and part~="Ice") then return end
    if combatConfig.phaseObjectLocked~=nil and combatConfig.phaseObjectLocked(guid) then return end
    local seat=combatAssignmentActiveSeat()
    local conversion,_,valid,record=combatConfig.conversionFor(seat,"diplomacy")
    if not valid or record==nil or conversion==nil then return end
    local index=useIndex~="" and tonumber(useIndex) or nil
    if index~=nil and (record.repeatLink==nil
        or index<1 or index>record.repeatLink.count) then return end
    if record.powered~=true or choiceExpandedByGUID==nil then return end
    local repeated=record.repeatLink~=nil and record.repeatLink.count>1
    if repeated~=(index~=nil) then return end
    local row="convertElement"..(index~=nil and tostring(index) or "")
    local selected=index~=nil and ((conversion.elementUses or {})[index] or "F") or conversion.element
    local element=part=="Ice" and "I" or "F"
    if choiceExpandedByGUID[guid]~=row then
        -- As with ordinary card options, the first click only opens the row.
        if element~=(selected=="I" and "I" or "F") then return end
        choiceExpandedByGUID[guid]=row
    else
        if index~=nil then
            conversion.elementUses=conversion.elementUses or {}
            conversion.elementUses[index]=element
        else
            conversion.element=element
        end
        choiceExpandedByGUID[guid]=nil
    end
    resourceCardsSourceChanged()
end

return M
