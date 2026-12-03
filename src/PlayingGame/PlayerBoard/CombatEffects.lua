-- Enemy-targeted effects of Combat Actions (e.g. Ice Shield's Armor reduction).
-- Runtime only: targets are recomputed from the physical table on every
-- Resource Tracker scan, so re-choosing a card's option re-links it at once.

-- Vampiric gains one Armor for each Wound added to the Hero's hand, plus
-- one for each Unit wounded (not each Unit Wound card). Poison's extra discard
-- Wounds do not contribute. Arcane Immunity prevents the additional effect;
-- Arcane Vulnerability permits it even if resistance avoided the Wound.
function combatVampiricArmourGain(result)
    return require("PlayingGame.PlayerBoard.ResourceTracker.Combat.VampiricArmour").gain(result)
end
-- The enemy physically under the card wins; otherwise the nearest face-up one.
function combatEffectNearestEnemy(cardArea,monsters,enemyAreaOf,overlapOf,eligible)
    local best,bestArea,bestDistance=nil,-1,math.huge
    for guid,enemy in pairs(monsters) do
        if enemy.is_face_down~=true and (eligible==nil or eligible(enemy,guid)) then
            local enemyArea=enemyAreaOf(enemy)
            local area=overlapOf(cardArea,enemyArea)
            local distance=(cardArea.x-enemyArea.x)^2+(cardArea.z-enemyArea.z)^2
            if area>bestArea or (area==bestArea and (distance<bestDistance
                or (distance==bestDistance and best~=nil and guid<best.guid))) then
                best,bestArea,bestDistance=enemy,area,distance
            end
        end
    end
    return best
end

-- Returns the effect for the played side, if the selected option applies.
function combatEffectSpec(rule,powered,chosenCategory)
    local sides=rule~=nil and rule.enemyEffect or nil
    local spec=nil
    if sides~=nil then
        if powered then spec=sides.powered else spec=sides.normal end
    end
    if spec==nil then return nil end
    -- A powered play never falls back to the normal effect: the sides are distinct effects.
    -- A side may list one spec per option; the selected option picks the matching one.
    if spec[1]~=nil then
        for _,candidate in ipairs(spec) do
            if candidate.choice==nil or candidate.choice==chosenCategory then return candidate end
        end
        return nil
    end
    if spec.choice~=nil and spec.choice~=chosenCategory then return nil end
    return spec
end

-- Spec fields: noAttackUnfortified, armourReduce, armourReduceFortified (replaces it against a fortified enemy),
-- armourReduceByResist (per resistance), noAttack, removeAbilities, removeFortify,
-- removeResist, removeFireResist, destroy, destroyDuringAttack, destroyIfBlocked (Spell Block),
-- destroyIfFullyBlocked (Delphana Masters: all attacks of the target), attackReduce, firstDamageUnit,
-- armourReduceRangedUnfortifiedOnly (does not reduce Armour in Ranged/Siege on a fortified enemy),
-- all (every face-up enemy instead of one).
-- Arcane Immunity ignores non-attack effects; directly changing an Attack remains legal.
-- Shared by the effect resolver and Banner of Fear's Fame calculation.
-- This must be a global function: CardRecognition.lua is a separate module.
function combatEffectImmune(enemyGUID)
    local pug=monsterPugs[enemyGUID]
    local perks=gStates~=nil and gStates.monsterPerks~=nil and gStates.monsterPerks[enemyGUID] or nil
    return (pug~=nil and pug.arcaneImmunity==true) or (perks~=nil and perks.arcaneImmunity==true)
end

-- Unlike a Spell that destroys with its own successful Block, Delphana
-- Masters' red ability destroys the enemy only if every one of its
-- attacks was blocked (including multiple attacks). A prevented or
-- non-existent attack never counts as a successful Block.
function combatEffectDestroysFullyBlocked(applied,allBlocked,hasAttack)
    return applied~=nil and applied.effective~=nil
        and applied.effective.destroyIfFullyBlocked==true
        and allBlocked==true and hasAttack==true
end

-- One visual classification for effect buttons and both targeting interfaces.
-- Requested effects retain their colour even when immunity prevents application.
function combatEffectArrowKind(spec)
    return spec~=nil and "other" or nil
end

-- Target legality is independent of visual colour. Attack-only reminders
-- have no Armour, Fortification or defensive traits to modify.
function combatEffectRequiresDefence(spec)
    return type(spec)=="table" and (
        (tonumber(spec.armourReduce) or 0)>0
        or (tonumber(spec.armourReduceFortified) or 0)>0
        or (tonumber(spec.armourReduceByResist) or 0)>0
        or spec.removeFortify==true or spec.removeResist==true
        or spec.removeFireResist==true or spec.destroy==true
        or spec.destroyDuringAttack==true or spec.destroyIfFullyBlocked==true)
end

-- Index only independently targetable effect keys. Numeric resource arrows
-- and unrelated physical links must keep their normal resource classification.
function combatEffectArrowKinds(records,enemyEffects)
    local eligible,kinds,defence,prevention={},{},{},{}
    for _,record in pairs(records or {}) do
        for _,key in ipairs(record.enemyEffectTargetKeys or {}) do
            eligible[key]=true
            -- Damage mitigation has no applied enemy-effect descriptor.
            -- Do not override ordinary resource colours for unresolved keys.
            if (record.enemyEffectTargetGUIDs or {})[key]~=nil then
                kinds[key]="other"
                defence[key]=false
            end
            -- Explosive Bolt has a calculated follow-up rather than an applied spec.
            if key:match("#explosiveAttack$") then
                kinds[key]="other"
                defence[key]=true
            end
        end
    end
    for _,effect in pairs(enemyEffects or {}) do
        for _,applied in ipairs(effect.applied or {}) do
            if eligible[applied.key] then
                kinds[applied.key]=combatEffectArrowKind(applied.spec)
                defence[applied.key]=combatEffectRequiresDefence(applied.spec)
                if combatEffectPreventionOnly(applied.spec) then prevention[applied.key]=applied.spec end
            end
        end
    end
    return kinds,defence,prevention
end

-- A summon is an attack, not a second enemy whose attack can be prevented.
-- Once the summon action is committed, only its revealed attack may be modified.
function combatEffectPreventsAttack(spec)
    return spec~=nil and (spec.cancelOneAttack==true or spec.noAttack==true
        or spec.noAttackUnfortified==true)
end

function combatEffectSummonPreventionLegal(guid,spec)
    if not combatEffectPreventsAttack(spec) then return true end
    local states=gStates~=nil and gStates.summonStates or {}
    if states[guid]=="summoned" then return false end
    if states[guid]~="SummonDone" then return true end
    -- A mixed enemy can still have an ordinary printed attack to cancel.
    if spec.cancelOneAttack==true and not spec.noAttack and not spec.noAttackUnfortified then
        local pug=monsterPugs[guid]
        local perks=gStates~=nil and gStates.monsterPerks~=nil and gStates.monsterPerks[guid] or nil
        for _,values in pairs(pug~=nil and pug.attack or {}) do
            if type(values)=="table" and #values>0 then return true end
        end
        for _,values in pairs(perks~=nil and perks.attack or {}) do
            if type(values)=="table" and #values>0 then return true end
        end
    end
    return false
end

function combatEffectPreventionOnly(spec)
    return combatEffectPreventsAttack(spec) and not combatEffectRequiresDefence(spec)
        and not spec.removeAbilities and not spec.removeOneAttackAbilities
        and not spec.stripAttackTrait and not spec.stripAttackColor
        and not spec.removeTrait and not spec.convertAttack and not spec.grantCumbersome
        and (tonumber(spec.attackReduce) or 0)==0 and (tonumber(spec.attackIncrease) or 0)==0
end

-- Once tokens have been drawn (or deliberately skipped), the source cannot be
-- recycled onto a different enemy. Save this alongside the turn's summon state.
function combatEffectSummonCommitment(sourceKey)
    return gStates~=nil and gStates.summonPreventionSources~=nil
        and gStates.summonPreventionSources[sourceKey] or nil
end

function combatEffectAdd(enemyEffects,enemyGUID,sourceGUID,spec,sourceKey,observation)
    local commitment
    if observation==nil then commitment=combatEffectSummonCommitment(sourceKey or sourceGUID) end
    if commitment~=nil and not commitment.targets[enemyGUID] then return end
    local committed=commitment~=nil and commitment.committed[enemyGUID]==true
    local late
    if observation~=nil then late=observation.late==true
    else late=not combatEffectSummonPreventionLegal(enemyGUID,spec) end
    local entry=enemyEffects[enemyGUID]
    if entry==nil then
        entry={armourReduce=0,armourReduceFortified=0,armourReduceByResist=0,
            armourReduceRangedUnfortifiedOnly=0,armourReduceAttackOnly=0,noAttack=false,destroy=false,
            destroyDuringAttack=false,destroyIfBlocked=false,destroyIfFullyBlocked=false,
            grantCumbersome=false,attackReductions={},
            removeAbilities=false,removeFortify=false,removeResist=false,removeFireResist=false,removedPrinted={},attackConversions={},sources={},applied={},
            armourBeforeFortificationRemoval=0}
        enemyEffects[enemyGUID]=entry
    end
    -- Keep each original, targeted effect for the shared Combat Calculator
    -- button renderer. Numerical resource totals are unaffected by these.
    local requested=spec
    local immune,pug,perks
    if observation~=nil then
        pug,perks=observation.data,observation.perks
        immune=(pug~=nil and pug.arcaneImmunity==true) or (perks~=nil and perks.arcaneImmunity==true)
    else
        immune=combatEffectImmune(enemyGUID)
        pug=monsterPugs[enemyGUID]
        perks=gStates~=nil and gStates.monsterPerks~=nil
            and gStates.monsterPerks[enemyGUID] or nil
    end
    local fireResistant=requested.fireSpell==true
        and ((pug~=nil and pug.fResist==true) or (perks~=nil and perks.fResist==true))
    local iceResistant=requested.iceSpell==true
        and ((pug~=nil and pug.iResist==true) or (perks~=nil and perks.iResist==true))
    if spec.insufficientMove==true then
        spec={} -- Keep a red Wings target button, but apply no suppression.
    elseif fireResistant or iceResistant then
        -- Elemental Resistance blocks the non-Attack/Block effects of a matching Spell.
        if fireResistant then entry.fireResistIgnored=true end
        if iceResistant then entry.iceResistIgnored=true end
        spec={}
    elseif immune then
        -- Attack manipulation (including one attack losing its abilities)
        -- still works against Arcane Immunity; do not report it as ignored.
        if spec.removeOneAttackAbilities~=true and spec.removeAbilities~=true
            and spec.stripAttackTrait==nil and spec.stripAttackColor==nil then
            entry.immuneIgnored=true
        end
        spec={removeAbilities=spec.removeAbilities,
            removeOneAttackAbilities=spec.removeOneAttackAbilities,
            stripAttackTrait=spec.stripAttackTrait,stripAttackColor=spec.stripAttackColor,
            attackReduce=spec.attackReduce,
            attackIncrease=spec.attackIncrease,grantCumbersome=spec.grantCumbersome,
            firstDamageUnit=spec.firstDamageUnit}
    end
    if committed or late then
        -- Preserve independent Armour/trait effects on a mixed effect; only
        -- the already committed or too-late prevention is removed.
        local remaining={}
        for key,value in pairs(spec) do remaining[key]=value end
        remaining.cancelOneAttack=nil
        remaining.noAttack=nil
        remaining.noAttackUnfortified=nil
        spec=remaining
    end
    if requested.all~=true then
        entry.applied=entry.applied or {}
        entry.applied[#entry.applied+1]={source=sourceGUID,key=sourceKey or sourceGUID,
            spec=requested,effective=spec,immune=immune,fireResistant=fireResistant,
            iceResistant=iceResistant,committedPrevention=committed}
    end
    local attackAdjust=(tonumber(spec.attackReduce) or 0)-(tonumber(spec.attackIncrease) or 0)
    if attackAdjust~=0 or spec.removeOneAttackAbilities==true or spec.cancelOneAttack==true
        or spec.stripAttackTrait~=nil or spec.stripAttackColor~=nil then
        local ordinal=1
        for _,previous in ipairs(entry.attackReductions) do
            if previous.source==sourceGUID then ordinal=ordinal+1 end
        end
        local id=(spec.cancelOneAttack==true or spec.stripAttackTrait~=nil or spec.stripAttackColor~=nil)
            and tostring(sourceKey or sourceGUID)
            or (tostring(sourceGUID)..(ordinal>1 and ("#"..tostring(ordinal)) or ""))
        entry.attackReductions[#entry.attackReductions+1]={amount=attackAdjust,
            cancelAttack=spec.cancelOneAttack==true,
            stripAbilities=spec.removeOneAttackAbilities==true,
            stripTrait=spec.stripAttackTrait,stripColor=spec.stripAttackColor,
            stripOwner=(spec.stripAttackTrait~=nil or spec.stripAttackColor~=nil) and enemyGUID or nil,
            source=sourceGUID,id=id,
            firstDamageUnit=spec.firstDamageUnit==true and sourceGUID or nil}
    end
    entry.destroy=entry.destroy or spec.destroy==true
    entry.destroyDuringAttack=entry.destroyDuringAttack or spec.destroyDuringAttack==true
    entry.destroyIfBlocked=entry.destroyIfBlocked or spec.destroyIfBlocked==true
    entry.destroyIfFullyBlocked=entry.destroyIfFullyBlocked or spec.destroyIfFullyBlocked==true
    entry.armourReduce=entry.armourReduce+(spec.armourReduce or 0)
    entry.armourReduceFortified=entry.armourReduceFortified+(spec.armourReduceFortified or spec.armourReduce or 0)
    -- Only the player's explicit '1st' Earthquake mode preserves the extra
    -- fortified reduction after another effect removes fortification.
    if spec.armourBeforeFortificationRemoval==true then
        entry.armourBeforeFortificationRemoval=entry.armourBeforeFortificationRemoval
            +math.max(0,(spec.armourReduceFortified or 0)-(spec.armourReduce or 0))
    end
    if spec.armourSetIfBlocked~=nil then
        entry.armourSetIfBlocked=math.min(entry.armourSetIfBlocked or math.huge,spec.armourSetIfBlocked)
    end
    entry.armourReduceByResist=entry.armourReduceByResist+(spec.armourReduceByResist or 0)
    entry.armourReduceRangedUnfortifiedOnly=entry.armourReduceRangedUnfortifiedOnly
        +(spec.armourReduceRangedUnfortifiedOnly or 0)
    entry.armourReduceAttackOnly=entry.armourReduceAttackOnly
        +(spec.armourReduceAttackOnly or 0)
    if spec.removeTrait~=nil then entry.removedPrinted[spec.removeTrait]=true end
    if spec.convertAttack~=nil then
        entry.attackConversions[#entry.attackConversions+1]=spec.convertAttack
    end
    entry.grantCumbersome=entry.grantCumbersome or spec.grantCumbersome==true
    entry.noAttack=entry.noAttack or spec.noAttack==true
    entry.noAttackUnfortified=entry.noAttackUnfortified or spec.noAttackUnfortified==true
    entry.removeAbilities=entry.removeAbilities or spec.removeAbilities==true
    entry.removeFortify=entry.removeFortify or spec.removeFortify==true
    entry.removeResist=entry.removeResist or spec.removeResist==true
    entry.removeFireResist=entry.removeFireResist or spec.removeFireResist==true
    entry.sources[#entry.sources+1]=sourceGUID
end


-- After Damage, newly played enemy effects may only influence the later
-- Attack phase. Reject sources that already existed at the commitment point:
-- moving or replaying a committed effect cannot grant it a second activation.
-- This only discovers new effects; the caller resolves their Attack-only part.
function combatEffectPostDamageSpecs(latest,committed,committedSources)
    local seen={}
    for _,item in ipairs(committed~=nil and committed.applied or {}) do
        seen[tostring(item.source)..":"..tostring(item.key or item.source)]=true
    end
    local additions={}
    for _,item in ipairs(latest~=nil and latest.applied or {}) do
        local key=tostring(item.source)..":"..tostring(item.key or item.source)
        if not seen[key] and not (committedSources or {})[item.source] then
            additions[#additions+1]=item
        end
    end
    return additions
end
