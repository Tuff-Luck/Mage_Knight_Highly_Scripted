-- Source target recovery, eligibility and fresh row allocation.
-- Caller owns the current assignment state, physical arrows and active player.
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
return function(attackAssignmentsTargetGUIDs,attackAssignmentsClearForObject,
    resourceCardsCombatTargetAcceptsSource,combatGUIDHasCumbersome,combatNearestEnemyGUID,
    attackAssignmentsIsTargeting,attackAssignmentsEnsureTarget,combatSourceArrowKind,
    combatEnemyAttacks,divisibleResources,scanOfActiveSeat,combatSourceKeepsLock)
    local function clearUnavailableMoveTarget(source,state)
        if not source.phaseLocked and not source.autoPsychic and (source.move or 0)>0 and (source.ranged or 0)+(source.siege or 0)
            +(source.block or 0)+(source.attack or 0)+(source.psychicInfluence or 0)==0 then
            state.explicit[source.key]=nil
            state.targets[source.key]=nil
            attackAssignmentsClearForObject(source.key)
            return true
        end
        return false
    end

    local function recoverTarget(source,rowByGUID,combatAssignmentState)
        -- Explicit calculator targets remain authoritative. If none exists,
        -- the saved arrow is recovered below (including after reload).
        local targetGUID=combatAssignmentState.targets[source.key]
        if targetGUID==nil then
            -- Restore the saved visual assignment for every source after a reload.
            -- Persisted/manual assignments win over nearest-enemy defaults.
            local saved=attackAssignmentsTargetGUIDs(source.key)
            local first
            for guid in pairs(saved) do
                if rowByGUID[guid]~=nil and (first==nil or guid<first) then first=guid end
            end
            -- Prefer the persisted primary target when available; otherwise
            -- use a deterministic fallback for older saves.
            local primary=gStates~=nil and gStates.resourceCardPrimaryTargets
                and gStates.resourceCardPrimaryTargets[source.key] or nil
            if gStates~=nil and gStates.resourceCardPrimaryTargets~=nil then
                gStates.resourceCardPrimaryTargets[source.key]=nil
            end
            targetGUID=primary~=nil and rowByGUID[primary]~=nil
                and saved[primary] and primary or first
            if targetGUID~=nil then
                combatAssignmentState.targets[source.key]=targetGUID
                combatAssignmentState.explicit[source.key]=true
            end
        end
        return targetGUID
    end

    local function resolveTarget(source,entries,rowByGUID,combatAssignmentState,combatCumbersomeActive,observation)
        local cumbersome=observation~=nil and observation.cumbersome or combatGUIDHasCumbersome
        local moveOnly=source.ranged+source.siege+source.block+source.attack==0
            and source.psychicInfluence==0 and not source.autoPsychic
        local influenceOnly=source.ranged+source.siege+source.block+source.attack==0
            and (source.psychicInfluence>0 or source.autoPsychic or source.autoInfluencePool~=nil)
            and source.move==0
        local targetGUID=recoverTarget(source,rowByGUID,combatAssignmentState)
        local targetIndex=targetGUID~=nil and rowByGUID[targetGUID] or nil
        if source.autoConversion then
            if targetIndex==nil then
                local saved=attackAssignmentsTargetGUIDs(source.key)
                for guid in pairs(saved) do
                    if rowByGUID[guid]~=nil and (targetGUID==nil or rowByGUID[targetGUID]==nil or guid<targetGUID) then
                        targetGUID=guid
                    end
                end
                targetIndex=targetGUID~=nil and rowByGUID[targetGUID] or nil
            end
            if targetIndex==nil then
                combatAssignmentState.targets[source.key]=nil
                combatAssignmentState.explicit[source.key]=nil
            end
            return targetGUID,targetIndex
        end
        if targetIndex~=nil and source.possessExclude==targetGUID then
            combatAssignmentState.targets[source.key]=nil
            combatAssignmentState.explicit[source.key]=nil
            attackAssignmentsClearForObject(source.key)
            targetGUID,targetIndex=nil,nil
        end
        if (source.forkedLightning or source.flexibleDefense or source.autoInfluencePool~=nil)
            and not source.phaseLocked and targetIndex~=nil
            and not resourceCardsCombatTargetAcceptsSource(source.key,targetGUID,source) then
            combatAssignmentState.targets[source.key]=nil
            combatAssignmentState.explicit[source.key]=nil
            attackAssignmentsClearForObject(source.key)
            targetGUID,targetIndex=nil,nil
        end
        if targetIndex~=nil and entries[targetIndex].attackOnly
            and source.ranged+source.siege+source.attack>0 then
            combatAssignmentState.targets[source.key]=nil
            combatAssignmentState.explicit[source.key]=nil
            attackAssignmentsClearForObject(source.key)
            targetGUID,targetIndex=nil,nil
        end
        if moveOnly and targetGUID~=nil and not cumbersome(targetGUID) then
            -- Move can only be aimed at a Cumbersome enemy.
            combatAssignmentState.targets[source.key]=nil
            combatAssignmentState.explicit[source.key]=nil
            attackAssignmentsClearForObject(source.key)
            targetGUID,targetIndex=nil,nil
        end
        -- Combat-role pools are deliberate phase choices, unlike ordinary
        -- movement/interaction. Use the nearest legal defender target only
        -- until the player has chosen an explicit target or begins retargeting.
        local roleOnly=source.ranged+source.siege+source.block+source.attack==0
        local autoCombatMove=moveOnly and source.move>0 and combatCumbersomeActive
        local autoCombatInfluence=roleOnly and source.autoPsychic
            and (source.autoInfluencePool or 0)>0
        local autoRole=(autoCombatMove or autoCombatInfluence) and not source.phaseLocked
            and not attackAssignmentsIsTargeting(source.key)
        if targetIndex==nil and (autoRole
            or (not moveOnly and not influenceOnly and not (roleOnly and source.autoPsychic))) then
            local eligible
            if autoRole then
                eligible=function(guid)
                    local entry=entries[rowByGUID[guid]]
                    if entry==nil or entry.destroyed then return false end
                    if autoCombatInfluence then
                        return resourceCardsCombatTargetAcceptsSource(source.key,guid,source)
                    end
                    return cumbersome(guid)
                        and (not source.flexibleDefense
                            or resourceCardsCombatTargetAcceptsSource(source.key,guid,source))
                end
            elseif source.flexibleDefense then
                eligible=function(guid)
                    return resourceCardsCombatTargetAcceptsSource(source.key,guid,source)
                end
            end
            targetGUID=combatNearestEnemyGUID(source,entries,
                eligible,observation~=nil and observation.positions or nil)
            combatAssignmentState.targets[source.key]=targetGUID
            combatAssignmentState.explicit[source.key]=autoRole and targetGUID~=nil or nil
            targetIndex=targetGUID~=nil and rowByGUID[targetGUID] or nil
        end
        if targetIndex==nil and targetGUID~=nil then
            combatAssignmentState.targets[source.key]=nil
            combatAssignmentState.explicit[source.key]=nil
        end
        return targetGUID,targetIndex
    end

    -- Trace-only accounting captures original amounts before the divisible
    -- allocator mutates its fresh source records. Unassigned resources are legal;
    -- only allocation above the original source budget is a violation.
    local fields={"ranged","siege","block","attack","move","psychicInfluence"}
    local function addBudget(budgets,source)
        local budget=budgets[source.key] or {}
        budgets[source.key]=budget
        for _,field in ipairs(fields) do
            budget[field]=(budget[field] or 0)+(tonumber(source[field]) or 0)
        end
    end

    local function checkBudget(original,allocated,report)
        local actual={}
        for _,row in pairs(allocated) do
            for _,source in ipairs(row.sources) do addBudget(actual,source) end
        end
        for key,budget in pairs(actual) do
            for _,field in ipairs(fields) do
                local allowed=(original[key] or {})[field] or 0
                if budget[field]>allowed then report(key,field,allowed,budget[field]) end
            end
        end
    end

    local function allocatePass(entries,sources,rowByGUID,combatAssignmentState,combatCumbersomeActive,report,profiler)
        local profile=nil
        if profiler~=nil and profiler.traceEnabled then profile=profiler.profileStart() end
        local allocated,activeSources={},{}
        -- These observations are valid only during this allocation pass.
        -- Later phases can change attacks and the next refresh sees live positions.
        local cumbersomeCache,attackCache={},{}
        local observation={positions={}}
        observation.cumbersome=function(guid)
            if cumbersomeCache[guid]==nil then
                cumbersomeCache[guid]=combatGUIDHasCumbersome(guid)==true
            end
            return cumbersomeCache[guid]
        end
        observation.attacks=function(entry)
            local cached=attackCache[entry]
            if cached==nil then
                cached=combatEnemyAttacks(entry)
                attackCache[entry]=cached
            end
            return cached
        end
        local original=report~=nil and {} or nil
        if original~=nil then
            for _,source in ipairs(sources) do addBudget(original,source) end
        end
        if profiler~=nil and profile~=nil then profile=profiler.profileCheckpoint("allocation.setup",profile) end
        for _,source in ipairs(sources) do
            local targetProfile=nil
            if profiler~=nil and profile~=nil then targetProfile=profiler.profileStart() end
            activeSources[source.key]=true
            local targetGUID,targetIndex=resolveTarget(source,entries,rowByGUID,combatAssignmentState,combatCumbersomeActive,observation)
            if not source.phaseLocked then phasePolicy.apply(source,combatAssignmentState) end
            if profiler~=nil and targetProfile~=nil then targetProfile=profiler.profileCheckpoint("targets.resolve",targetProfile) end
            if targetIndex~=nil then
                -- The arrow follows the lock, and returns if a cancelled retarget removed it.
                if not attackAssignmentsIsTargeting(source.key) then
                    attackAssignmentsEnsureTarget(source.key,targetGUID,combatSourceArrowKind(source))
                end
                if profiler~=nil and targetProfile~=nil then targetProfile=profiler.profileCheckpoint("targets.arrows",targetProfile) end
                local manuallyTargeted=combatAssignmentState.explicit[source.key]==true
                local explicit=manuallyTargeted and observation.cumbersome(targetGUID)
                source.moveCounts=explicit
                source.psychicInfluenceCounts=manuallyTargeted
                    and source.psychicInfluence>0 and (function()
                        for _,attack in ipairs(observation.attacks(entries[targetIndex])) do
                            if attack.key=="M" then return true end
                        end
                        return false
                    end)()
                local target=allocated[targetIndex]
                if target==nil then
                    target={range={},block={},attack={},sources={},details={}}
                    allocated[targetIndex]=target
                end
                if source.dueling then
                    -- A target with no Block phase cannot receive Dueling's later Attack.
                    source.duelingEligible=false
                    for _,attack in ipairs(observation.attacks(entries[targetIndex])) do
                        if not attack.pending then source.duelingEligible=true break end
                    end
                end
                divisibleResources(source,target,targetGUID,explicit,rowByGUID,entries,allocated,observation)
                if profiler~=nil and targetProfile~=nil then profiler.profileFinish("targets.distribute",targetProfile) end
            end
        end
        if profiler~=nil and profile~=nil then profile=profiler.profileCheckpoint("allocation.targets",profile) end
        local effectOnly
        for key in pairs(combatAssignmentState.targets) do
            if activeSources[key]~=true then
                -- Most scans have only active numeric targets. Build the effect
                -- index lazily, once, only if a nonnumeric/stale target exists.
                if effectOnly==nil then
                    effectOnly={}
                    local currentScan=scanOfActiveSeat()
                    for _,record in pairs(currentScan~=nil and currentScan.cards or {}) do
                        for _,effectKey in ipairs(record.enemyEffectTargetKeys or {}) do effectOnly[effectKey]=true end
                    end
                end
                if effectOnly[key]~=true and not combatSourceKeepsLock(key) then
                    phasePolicy.clear(combatAssignmentState,key)
                    combatAssignmentState.targets[key]=nil
                    combatAssignmentState.explicit[key]=nil
                end
            end
        end
        if profiler~=nil and profile~=nil then profile=profiler.profileCheckpoint("allocation.cleanup",profile) end
        if original~=nil then checkBudget(original,allocated,report) end
        if profiler~=nil and profile~=nil then profiler.profileFinish("allocation.audit",profile) end
        return allocated
    end

    local function allocate(...)
        if attackAssignmentsWithTargetBatch~=nil then
            return attackAssignmentsWithTargetBatch(allocatePass,...)
        end
        return allocatePass(...)
    end

    -- Psychic permissions must have their first arrow before the automatic
    -- planner reads the ordered requests, not just during final row rendering.
    local function ensureAutomaticRoleTargets(entries,sources,rowByGUID,state,cumbersomeActive)
        local observation={positions={}}
        for _,source in ipairs(sources) do
            if source.autoPsychic and (source.autoInfluencePool or 0)>0
                and not source.phaseLocked and not attackAssignmentsIsTargeting(source.key) then
                local guid,index=resolveTarget(source,entries,rowByGUID,state,cumbersomeActive,observation)
                if index~=nil then
                    attackAssignmentsEnsureTarget(source.key,guid,combatSourceArrowKind(source))
                end
            end
        end
    end

    return {recoverTarget=recoverTarget,resolveTarget=resolveTarget,allocate=allocate,
        ensureAutomaticRoleTargets=ensureAutomaticRoleTargets,
        clearUnavailableMoveTarget=clearUnavailableMoveTarget}
end
