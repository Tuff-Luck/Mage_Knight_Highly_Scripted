-- Initial private runtime state for one Resource Tracker instance.
-- A factory preserves the coordinator's ownership and never stores derived
-- observations in gStates. Lifecycle resets remain in CardRecognition.
return function()
    local trackerPrivate={}
    -- Seat-owned draft/visual state. The legacy coordinator binds one seat at
    -- a time; this factory never reads turnOrder, UI or the saved game.
    -- Game-action transactions and the physical arrow/UI registry remain shared.
    -- Calculation cache fields have seat owners; the live coordinator retains
    -- raw aliases so ordinary Lua field access has no proxy/metatable overhead.
    trackerPrivate.runtimeBySeat={}
    -- Draft offsets are deliberately not stored in gStates. The active hero's
    -- live pool remains the existing save-compatible authoritative table.
    -- Planning must never alias another hero's actual spending or terrain state.
    trackerPrivate.resourceDraftBySeat={}
    trackerPrivate.resourceTrackerForSeat=function(seat)
        local active=turnOrder~=nil and gStates~=nil and turnOrder[gStates.turnNumber] or nil
        if active~=nil and active.seatPos==seat then
            return gStates.resourceTracker
        end
        if type(seat)~="number" or seat%1~=0 or seat<1 or seat>4 then return nil end
        local draft=trackerPrivate.resourceDraftBySeat[seat]
        if draft==nil then
            -- No map movement spending, terrain costs, Reputation or city
            -- modifiers in a combat-planning pool.
            draft={move={move=0},influence={generated=0},healing={healing=0}}
            trackerPrivate.resourceDraftBySeat[seat]=draft
        end
        return draft
    end
    -- Include nullable cache keys in these explicit lists. pairs() alone
    -- would fail to clear a previous seat's nil/default cache on activation.
    trackerPrivate.seatCalculationConfigKeys={"amuletMana","artifactCombat","bowSourceModes",
        "slotBowFamilies","effectSources","blockedEnemyCounts","resultRowCache",
        "slotSelection","lastSimpleScanKey","scanAwaitingRescan","phasePreview"}
    trackerPrivate.seatCalculationPrivateKeys={"combatBlockResultCache","singleAutoEnemyGUID","renderCombatNight"}
    trackerPrivate.captureSeatCalculation=function(runtime,config)
        if runtime==nil then return end
        for _,key in ipairs(trackerPrivate.seatCalculationConfigKeys) do runtime.calculation.config[key]=config[key] end
        for _,key in ipairs(trackerPrivate.seatCalculationPrivateKeys) do runtime.calculation.private[key]=trackerPrivate[key] end
    end
    trackerPrivate.activateSeatCalculation=function(runtime,config)
        for _,key in ipairs(trackerPrivate.seatCalculationConfigKeys) do config[key]=runtime.calculation.config[key] end
        for _,key in ipairs(trackerPrivate.seatCalculationPrivateKeys) do trackerPrivate[key]=runtime.calculation.private[key] end
    end
    trackerPrivate.newSeatRuntime=function()
        return {
            shown={},
            selectedResourceByGUID={},
            choiceExpandedByGUID={},
            choiceButtonShown={},
            combatAssignmentState={seat=nil,selected=nil,targets={},explicit={}},
            combatAssignmentJoined={},
            combatAssignmentSlotSources={},
            combatAssignmentRowTargets={},
            combatEnemyPage=1,
            combatAssignmentRowIndices={},
            combatExpandedResults={},
            combatReductionAttackChoice={},
            combatReductionActiveSource={},
            combatAttackChoiceByRow={},
            combatTrackedSeat=nil,
            combatTrackedEnemies={},
            combatCalcOn=false,
            combatEnemyInPlay=false,
            combatCumbersomeActive=false,
            combatPsychicActive=false,
            combatDefeatFameRep={fame=0,rep=0},
            calculation={
                config={amuletMana={gold=false,black=false},
                    artifactCombat={sword=false,bow=false,bowMode="double",swordFame=false,bowFame=false},
                    bowSourceModes={},slotBowFamilies={},effectSources={},blockedEnemyCounts={},
                    resultRowCache={},slotSelection={},lastSimpleScanKey=nil,scanAwaitingRescan=false},
                private={combatBlockResultCache={},singleAutoEnemyGUID=nil,renderCombatNight=nil},
            },
        }
    end
    trackerPrivate.seatRuntimeAt=function(seat)
        if type(seat)~="number" or seat%1~=0 or seat<1 or seat>4 then
            return trackerPrivate.newSeatRuntime()
        end
        local runtime=trackerPrivate.runtimeBySeat[seat]
        if runtime==nil then
            runtime=trackerPrivate.newSeatRuntime()
            trackerPrivate.runtimeBySeat[seat]=runtime
        end
        return runtime
    end
    -- Read without allocating a draft for absent or dummy seats. A phase
    -- from an earlier turn must not become a new combat confirmation.
    trackerPrivate.seatPhasePreview=function(seat,turn)
        local runtime=trackerPrivate.runtimeBySeat[seat]
        local phase=runtime~=nil and runtime.calculation.config.phasePreview or nil
        if type(phase)~="table" or phase.seat~=seat or phase.turn~=turn then return nil end
        return phase
    end
    trackerPrivate.clearSeatPhasePreview=function(seat)
        local runtime=trackerPrivate.runtimeBySeat[seat]
        if runtime~=nil then runtime.calculation.config.phasePreview=nil end
    end
    trackerPrivate.retireSeatRuntime=function(seat)
        if type(seat)=="number" and seat>=1 and seat<=4 then
            trackerPrivate.runtimeBySeat[seat]=nil
            trackerPrivate.resourceDraftBySeat[seat]=nil
        end
    end
    -- Small module-private state tables live here to keep sufficient headroom
    -- beneath Lua 5.2's 200-active-local limit when this module is bundled.
    trackerPrivate.generation={}
    -- One settling watcher per object and one render request per seat. A moving
    -- crystal must not block a second, already-settled card from updating.
    trackerPrivate.pendingSeatSettles={}
    trackerPrivate.pendingSeatRender={}
    -- Mana crystal figurines are still read for powering cards, but should never
    -- receive Resource Tracker highlights. Avoid repeated highlightOff calls.
    trackerPrivate.crystalHighlightCleared={}
    trackerPrivate.bySeat={}
    -- Known play sources survive transient shallow-zone exits while a card is
    -- lifted or still falling above the mat. Rebuilt from entries/scans, not saved.
    trackerPrivate.playCandidatesBySeat={}
    -- Protect explicit options and targets from half-complete relocation scans.
    trackerPrivate.playCardMovements={}
    trackerPrivate.playCandidateKind=function(kind)
        return kind=="card" or kind=="skill" or kind=="factionReward"
    end
    -- A choice lasts for one play; delayed departure checks must not race a return.
    trackerPrivate.choiceResetGenerationByGUID={}
    -- Highlights show how confidently the tracker understands the selected effect.
    -- Blue is a deliberate neutral/not-calculated state, not an illegal-play warning.
    -- Purple takes precedence when objects are linked; brightness indicates power.
    trackerPrivate.palette={
        green={{0.10,0.55,0.14},{0.35,1.00,0.38}},
        yellow={{0.62,0.48,0.08},{1.00,0.94,0.19}},
        blue={{0.08,0.34,0.64},{0.26,0.66,1.00}},
        purple={{0.47,0.19,0.62},{0.92,0.43,1.00}}
    }
    -- Distinguish elemental and physical damage. Otherwise a Ranged Fire Attack
    -- would be incorrectly added to the Physical Ranged field.
    trackerPrivate.totalsKeys={move=true,ranged=true,siege=true,attack=true,block=true,influence=true,healing=true,
        rangedFire=true,rangedIce=true,rangedColdFire=true,rangedPsychic=true,
        siegeFire=true,siegeIce=true,siegeColdFire=true,siegePsychic=true,
        attackFire=true,attackIce=true,attackColdFire=true,attackPsychic=true,
        blockFire=true,blockIce=true,blockColdFire=true,blockPsychic=true}
    return trackerPrivate
end
