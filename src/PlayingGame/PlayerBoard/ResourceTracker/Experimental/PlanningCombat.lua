-- Read-only single-enemy planning checkpoint. Uses the production attack
-- resistance and block allocation algorithms, without targeting/commitment.
local properties=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.EnemyProperties")
local blocks=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.BlockCalculation")
local rangeResult=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangeResult")
local bossFactory=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.BossAllocation")
local bossGroup=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningBossGroup")
local enemyEffects=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningEnemyEffects")
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
local defend=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningDefend")
local targeting=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningTargets")
local summons=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningSummons")
local movement=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningMove")
local vampiricArmour=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.VampiricArmour")
local influence=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningInfluence")
local M={}
local config={
    attackTypes={
        {key="P",label="Physical",attack="attack",ranged="ranged",siege="siege",block="block"},
        {key="F",label="Fire",attack="attackFire",ranged="rangedFire",siege="siegeFire",block="blockFire"},
        {key="I",label="Ice",attack="attackIce",ranged="rangedIce",siege="siegeIce",block="blockIce"},
        {key="IF",label="Cold Fire",attack="attackColdFire",ranged="rangedColdFire",siege="siegeColdFire",block="blockColdFire"},
        {key="M",label="Psychic",attack="attackPsychic",ranged="rangedPsychic",siege="siegePsychic",block="blockPsychic"}
    },
    COMBAT_EFFICIENT_BLOCKS={
        P={block=true,blockFire=true,blockIce=true,blockColdFire=true},
        F={blockIce=true,blockColdFire=true},I={blockFire=true,blockColdFire=true},
        IF={blockColdFire=true},M={blockPsychic=true}
    },
    artifactCombat={bow=false,sword=false}
}
-- Use exactly the same pure combat configuration for a production-format
-- candidate. Never bind the active calculator's mutable artifact modes.
function M.productionSnapshot(...)
    return require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopPhaseSnapshot").build(config,...)
end
local defence=properties.defences(config)
local attacks=properties.attacks(config.attackTypes,defence.hasTrait,defence.fortificationCount)
local solver=blocks.solver(config)
local boss=bossFactory(defence.hasTrait)
local ordinary={green=true,grey=true,gray=true,brown=true,tan=true,yellow=true,violet=true,purple=true,white=true,red=true}
local perkKeys={armour=true,attack=true,boost=true,elemental=true,fortified=true,wallFortified=true,
    unfortified=true,pResist=true,fResist=true,iResist=true,mResist=true,swiftness=true,brutal=true,
    poison=true,paralyse=true,assassination=true,cumbersome=true,elusive=true,defend=true,vampiric=true}
-- Receipt-backed, read-only melee projection. Use the production resistance
-- arithmetic and frozen early-phase armour; never derive Damage again from
-- the physical board. The bounded rows do not represent all possible late
-- cards or Unit/Skill effects, so this is a verified subtotal, not a verdict.
function M.committedAttackPreview(lock,receipt,scope,available,lateUnits,lateSkills)
    local phase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
    if not lock or not receipt or receipt.status~="complete" or not scope
        or require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConfirmation").decisionFingerprint(scope)
            ~=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConfirmation").decisionFingerprint(receipt.scope)
        or type(lock.earlyGroups)~="table"
        or type(lock.earlyEntries)~="table" or type(lock.rowBlock)~="table" then return nil end
    local rows=phase.committedAttackRows(lock,receipt,scope,available,true)
    local saved,allocated,editable={},{},{}
    for _,source in ipairs(lock.sources or {}) do saved[source.key]=source end
    for guid,proof in pairs(receipt.lateAddedCards or {}) do
        if not saved[guid] then
            saved[guid]={key=guid,guid=guid,kind="card",resources=phase.copy(proof.resources),[proof.family]=proof.amount}
        end
    end
    for _,row in ipairs(rows) do
        local source=saved[row.guid]
        if source and source.kind=="card" and source.guid==row.guid
            and (source[row.family] or 0)>0 then
            local list=allocated[row.target.enemy] or {}
            allocated[row.target.enemy]=list
            -- Copy the exact committed resource vector; the calculator
            -- applies resistance to the aggregate, not card by card.
            list[#list+1]=phase.copy(source)
            if #row.options>1 then editable[#editable+1]=row end
        end
    end
    -- The same bounded melee targeting UI can move an existing Unit's
    -- offensive allocation without changing its saved ability or activation.
    local unitCount=0
    local destinations=phase.committedDestinations(lock)
    local lateEffects={}
    for guid,record in pairs(lateUnits or {}) do lateEffects[guid]=record end
    for guid,record in pairs(lateSkills or {}) do if not lateEffects[guid] then lateEffects[guid]=record end end
    for guid,record in pairs(lateEffects) do
        local key=guid.."#"..record.family
        local wanted=(receipt.lateTargets or {})[key] or record.target
        local row={guid=guid,key=key,family=record.family,kind=record.source.kind,
            label=record.source.name or guid,options={}}
        for _,enemy in ipairs(scope.enemies or {}) do
            if destinations[enemy] then
                local option={enemy=enemy,phase="attack",key=enemy.."#attack",label=destinations[enemy]}
                row.options[#row.options+1]=option
                if enemy==wanted then row.target=option end
            end
        end
        if not row.target then
            for _,option in ipairs(row.options) do
                if option.enemy==record.target then row.target=option break end
            end
        end
        if row.target then
            local target=row.target.enemy
            local list=allocated[target] or {}
            allocated[target]=list
            list[#list+1]=phase.copy(record.source)
            rows[#rows+1]=row
            if #row.options>1 then editable[#editable+1]=row end
            if record.source.kind=="unit" then unitCount=unitCount+1 end
        end
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    table.sort(editable,function(a,b) return a.key<b.key end)
    local bonuses=vampiricArmour.byOwner(lock.defenseOutcome,lock.damageResults)
    local enemies={}
    for _,group in ipairs(lock.earlyGroups) do
        if #(group.members or {})==0 or group.bossSpecial or not group.entry
            or type(group.attackArmour)~="number" then return nil end
        local leader,names=nil,{}
        local armour,damage=group.attackArmour,0
        local dead=group.rangeDefeated==true
        local destroyed=group.destroyed==true
        for _,index in ipairs(group.members) do
            local entry=lock.earlyEntries[index]
            local block=lock.rowBlock[index]
            if not entry or not block or entry.attackOnly or entry.preview then return nil end
            leader=leader or entry.guid
            names[#names+1]=entry.name or entry.data.name or entry.guid
            -- Partial group destruction needs the full late-phase rebuild;
            -- do not show a misleading frozen subtotal for a changed group.
            if #group.members>1 and not dead and not destroyed and
                (entry.rangeDead or entry.destroyed or entry.attackPhaseDestroyed) then return nil end
            if #group.members==1 then
                dead=dead or entry.rangeDead==true
                destroyed=destroyed or entry.destroyed==true or entry.attackPhaseDestroyed==true
            end
            if not dead and not destroyed and not entry.removeAbilities
                and defence.hasTrait(entry.data,entry.perks,"vampiric") then
                armour=armour+(bonuses[entry.guid] or 0)
            end
            if not dead and not destroyed then damage=damage+(block.damage or 0) end
        end
        local sources=allocated[leader] or {}
        local total=destinations[leader] and defence.attackTotal({
            {sources=sources,category="attack"},
            {sources=sources,category="ranged"},
            {sources=sources,category="siege"}},group.entry.data,group.entry.perks,"attack") or 0
        enemies[#enemies+1]={guid=leader,name=table.concat(names," + "),
            armour=armour,range=group.rangeTotal or 0,rangeDefeat=dead,
            printedAttacks="Locked",blockAmounts="Locked",damage=damage,
            attack=total,attackSufficient=false,groupSize=#group.members,
            committedResult=dead and "R/S defeat" or destroyed and "Defeated (locked)"
                or ("Verified "..total.."/"..armour)}
    end
    return {enemies=enemies,rows=rows,attackRows=editable,locked=true,coopLocked=true,
        committedSubtotal=true,multi=#enemies>1 or #editable>0,
        text="Wounds committed | Verified melee subtotal ("..unitCount.." Units); additional effects checked on active turn."}
end
function M.isEnemy(obj,catalog,bossLookup)
    local data=obj and catalog[obj.guid]
    if data~=nil then return data.name~="Ruin" end
    return obj~=nil and bossLookup~=nil and bossLookup(obj)~=nil
end
function M.observe(objects,catalog,perks,ready,summonState,bossLookup)
    local list,seen={},{}
    for _,obj in ipairs(objects or {}) do
        if not seen[obj.guid] then
            local identity=bossLookup and bossLookup(obj)
            local data=identity and identity.data or catalog[obj.guid]
            if data and data.name~="Ruin" then
                seen[obj.guid]=true
                list[#list+1]={guid=obj.guid,data=data,perks=perks and perks[obj.guid],
                    hidden=obj.is_face_down==true,settled=ready(obj),
                    bossType=identity and identity.bossType,bossLevel=identity and identity.bossLevel,
                    bossHead=identity and identity.bossHead,preview=identity and identity.preview,
                    attackOnly=(identity and identity.attackOnly==true) or data.attackOnly==true}
            end
        end
    end
    table.sort(list,function(a,b) return a.guid<b.guid end)
    return summons.observe(list,summonState)
end
local function supported(entry)
    local data,perks=entry.data,entry.perks
    if entry.hidden or not entry.settled then return false,"Enemy hidden or moving" end
    local levelBoss=(entry.bossType=="leader" or entry.bossType=="dragon")
        and type(entry.bossLevel)=="number" and entry.bossLevel>0
    local attackOnly=entry.attackOnly==true
    if (not ordinary[data.pugType] and not levelBoss and not attackOnly)
        or (type(data.attack)~="table" and not data.monsters
            and not (attackOnly and perks and type(perks.attack)=="table"))
        or (not attackOnly and type(data.armour)~="number")
        or (data.monsters and not entry.summonObserved)
        or (data.arcaneImmunity and not levelBoss and not attackOnly) then
        return false,"Special enemy rules deferred"
    end
    for key,value in pairs(perks or {}) do
        local bossMetadata=(entry.bossType=="dragon" or entry.bossType=="control") and
            (key=="dragonGround" or key=="dragonGroundLevel" or key=="dragonLevelFame" or key=="dragonControlBonus")
        if not perkKeys[key] and not bossMetadata and value~=false then return false,"Special enemy modifiers deferred" end
    end
    for _,child in ipairs(entry.summoned or {}) do
        -- A summoned token contributes attacks only; its defensive traits
        -- cannot modify the summoner Armour. Defer unsupported special effects.
        if child.data.monsters or child.data.arcaneImmunity or not supported(child) then
            return false,"Special summoned enemy rules deferred"
        end
    end
    return true
end
local function calculateEnemy(e,result,assigned,groupRangeDefeat,groupAttackDefeat,live,prepared)
    local ok,reason=supported(e)
    if not ok then return {text=reason,deferred=true} end
    local data,perks=e.data,e.perks
    local baseArmour,elusiveArmour=rangeResult.armour(data,perks)
    local entry=prepared or {guid=e.guid,data=data,perks=perks,baseArmour=baseArmour,elusiveArmour=elusiveArmour}
    local enemyAttacks=attacks.enemyAttacks(entry.effect and entry or e,false,entry.planningAttackChoices)
    local names={[e.guid]=data.name}
    for _,child in ipairs(e.summoned or {}) do names[child.guid]=child.data.name end
    local sources,items={},{}
    local movePool=0
    local records=assigned or result.observed or {}
    for _,record in ipairs(records) do
        if record.resources~=nil then
            local source={key=record.guid,resources=record.resources,phase=record.phase}
            sources[#sources+1]=source
            if record.phase=="move" then movePool=movePool+math.max(0,tonumber(record.resources.move) or 0) end
            if record.phase=="influence" then
                -- Production splits converted Influence into independent points.
                -- These can only be assigned to Psychic attacks by the solver.
                for point=1,math.max(0,math.floor(tonumber(record.resources.influence) or 0)) do
                    items[#items+1]={source=source,key="blockPsychic",value=1,part=point}
                end
            end
            for _,kind in ipairs(config.attackTypes) do
                local value=record.resources[kind.block]
                if type(value)=="number" and value>0 then
                    items[#items+1]={key=kind.block,value=value,source=source}
                end
            end
        end
    end
    local bossRangeLevels,rangeSpent,rangeFortification=0,false,0
    local function total(families,phase,fallback)
        local groups={}
        for _,category in ipairs(families) do
            local eligible={}
            for _,source in ipairs(sources) do
                local earlier=source.phase==nil or source.phase=="range"
                local spent=rangeSpent and earlier and phasePolicy.legal(category,rangeFortification)
                if not spent and (source.phase==nil or source.phase==phase or (fallback and source.phase=="range")) then
                    eligible[#eligible+1]=source
                end
            end
            groups[#groups+1]={category=category,sources=eligible}
        end
        -- Match grouped and R/S calculations: stripped defensive traits must
        -- also be absent from an individual enemy's regular Attack total.
        if entry.effect then
            local effective=defence.groupEntry({entry},{},false)
            return defence.attackTotal(groups,effective.data,effective.perks,phase)
        end
        return defence.attackTotal(groups,data,perks,phase)
    end
    local rangeSources={}
    for _,source in ipairs(sources) do
        if source.phase==nil or source.phase=="range" then rangeSources[#rangeSources+1]=source end
    end
    local rangeEntry=(entry.defendMeleeBonus or entry.effect) and defence.rangeGroupEntry({entry}) or entry
    local range,rangeArmour,rangeDefeat,fortification=rangeResult.resolve(rangeEntry,rangeSources,defence)
    rangeFortification=fortification
    local bossLevel=not e.attackOnly and e.bossLevel or nil
    if bossLevel then
        bossRangeLevels=boss.levelCount(range,rangeArmour,bossLevel)
        rangeSpent=bossRangeLevels>0
        rangeDefeat=bossRangeLevels>=bossLevel
    end
    if e.attackOnly then range,rangeDefeat=0,false end
    local killed=not e.attackOnly and (groupRangeDefeat==true or rangeDefeat)
    -- Match the production fallback: unspent R/S can be used in Attack.
    -- Recompute combined resistance rather than adding rounded phase totals.
    local attack=e.attackOnly and 0 or total({"attack","ranged","siege"},"attack",live and not killed)
    local damage,blocked,lines,damageItems,printedAttacks,blockAmounts=0,true,{},{},{},{}
    local moveSpent,influenceSpent=0,0
    local summonPending=not killed and e.summonUnresolved==true
    if not killed then
        -- Pending zero-value placeholders are not actual Block or Damage.
        -- Preserve known attack results but never lock an incomplete summon.
        for index=#enemyAttacks,1,-1 do
            if enemyAttacks[index].pending then table.remove(enemyAttacks,index) end
        end
        local plan,solved=solver.solve(enemyAttacks,items,movePool)
        for i,a in ipairs(enemyAttacks) do
            local step=plan[i]
            local reduction=step.reduction or 0
            moveSpent=moveSpent+reduction
            local need=math.max(0,a.value-reduction)*(a.swift and 2 or 1)
            local spent=solver.spent(a,solved,step.used)
            local psychicPoints=0
            if step.blocked then
                for j,item in ipairs(solved) do
                    if step.used[j] and item.source.phase=="influence" then psychicPoints=psychicPoints+item.value end
                end
            end
            influenceSpent=influenceSpent+psychicPoints
            printedAttacks[#printedAttacks+1]=a.key.." "..a.value
            blockAmounts[#blockAmounts+1]=tostring(spent).."/"..need..(reduction>0 and " (-"..reduction.." M)" or "")
                ..(psychicPoints>0 and " ("..psychicPoints.." I)" or "")
            if not step.blocked then
                local value=math.max(0,(a.damageValue or a.value)-reduction)*(a.brutal and 2 or 1)
                damage=damage+value
                blocked=false
                damageItems[#damageItems+1]={key=a.owner..":"..a.slot,owner=a.owner,name=names[a.owner] or data.name,type=a.key,
                    damage=value,poison=a.poison,paralyse=a.paralyse,assassination=a.assassination}
            end
            lines[#lines+1]=a.key.." "..spent.."/"..need..(step.blocked and " blocked" or " unblocked")
        end
    end
    -- Elusive uses its higher Armour in Range and in Attack unless
    -- every printed attack was blocked. Printed Armour bonuses apply once.
    if summonPending then
        blocked=false
        printedAttacks[#printedAttacks+1]="Summon pending"
        blockAmounts[#blockAmounts+1]="?"
    end
    local _,attackArmour=defence.groupEntry({entry},{[e.guid]=blocked},false)
    local armour=killed and rangeArmour or attackArmour
    local bossAttackLevels=bossLevel and (not killed and not summonPending
        and boss.levelCount(attack,attackArmour,bossLevel-bossRangeLevels) or 0) or nil
    local sufficient=not e.attackOnly and not summonPending and (bossLevel and (bossRangeLevels+bossAttackLevels>=bossLevel)
        or (not bossLevel and (groupAttackDefeat==true or attack>=armour)))
    local incomplete=summonPending or (result.unsupported or 0)>0 or result.partial~=nil or result.manaDeferred or result.unsettled
    local text=data.name.." | Armour "..armour.."\nR/S "..range.." | Attack "..attack.."\n"
    if e.attackOnly then
        text=data.name.." | Defence only\n"..table.concat(lines,", ").."\nDamage "..damage
    elseif killed then text=text.."R/S defeat"
    else text=text..table.concat(lines,", ").."\nDamage "..damage..(sufficient and " | Attack sufficient" or " | Attack short") end
    if bossLevel then text=text.."\nLevels "..(bossRangeLevels+bossAttackLevels).."/"..bossLevel end
    if incomplete then text=text.."\nPartial resources" end
    return {guid=e.guid,name=data.name,armour=armour,rangeArmour=rangeArmour,attackArmour=attackArmour,
        bossType=e.bossType,bossLevel=bossLevel,bossRangeLevels=bossRangeLevels,bossAttackLevels=bossAttackLevels,
        rangeFortification=rangeFortification,preview=e.preview,attackOnly=e.attackOnly==true,
        range=range,attack=attack,damage=damage,damageItems=damageItems,
        defendBonus=entry.defendBonus,defendMeleeBonus=entry.defendMeleeBonus,moveSpent=moveSpent,influenceSpent=influenceSpent,
        vampiric=defence.hasTrait(data,perks,"vampiric"),preVampiricAttackArmour=attackArmour,
        summonPending=summonPending,blocked=blocked,rangeDefeat=killed,attackSufficient=sufficient,incomplete=incomplete,text=text,
        printedAttacks=table.concat(printedAttacks,", "),blockAmounts=table.concat(blockAmounts,", ")}
end
-- Live planning uses the same row/arrow path for one or several enemies.
-- The disposable manual probe retains its original capacity-only behavior.
local function defaultTargetFor(live)
    if not live then return nil end
    return function(row,entries)
        local best,distance
        local source=live.position(row.guid)
        for _,entry in ipairs(entries) do
            if not entry.hidden and entry.settled
                and targeting.eligible(entry,row.family) and (row.family~="move" or movement.cumbersome(entry))
                and (row.family~="influence" or influence.psychic(entry)) then
                local pos=live.position(entry.guid)
                local d=source and pos and ((source.x or source[1])-(pos.x or pos[1]))^2
                    +((source.z or source[3])-(pos.z or pos[3]))^2 or math.huge
                if not best or d<distance or (d==distance and entry.guid<best.guid) then
                    best,distance=entry,d
                end
            end
        end
        if not best then return nil end
        local family=row.family
        if family=="ranged" or family=="siege" then
            -- Store early intent even against fortifications. Resolve the
            -- current fortification and automatic Attack fallback each scan.
            family=live.locked and "attack" or "range"
        end
        return best.guid.."#"..family
    end
end

function M.calculate(entries,result,draft,live)
    if #entries==0 or (#entries==1 and not live) then
        if draft then draft.assignments={} draft.manualMelee={} draft.attackSlots={} draft.cursor=nil draft.enemy=nil draft.group={} end
        if #entries==0 then return nil end
        local e=entries[1]
        local ok,reason=supported(e)
        if not ok then return {text=reason,deferred=true} end
        for _,record in ipairs(result.observed or {}) do
            if record.enemyEffect then return {text="Enemy effect needs live targeting",deferred=true} end
        end
        local prepared=defend.prepare(entries,{[e.guid]=result.observed or {}},{},nil,defence)
        return calculateEnemy(e,result,nil,nil,nil,nil,prepared[e.guid])
    end
    if not draft then return {text="Multiple enemies: targeting pending",deferred=true} end
    if live then
        -- Match production left-to-right ordering without changing caller data.
        local ordered={}
        for _,entry in ipairs(entries) do ordered[#ordered+1]=entry end
        table.sort(ordered,function(a,b)
            local ap,bp=live.position(a.guid),live.position(b.guid)
            local x=ap and (ap.x or ap[1]) or 0
            local y=bp and (bp.x or bp[1]) or 0
            if x~=y then return x<y end
            return a.guid<b.guid
        end)
        entries=ordered
    end
    local defaultTarget=defaultTargetFor(live)
    for _,e in ipairs(entries) do
        local ok,reason=supported(e)
        if not ok then
            -- Target intent is still useful even if the draft cannot model
            -- this enemy. Do not calculate or lock a misleading wound total.
            if not live then return {text=reason,deferred=true} end
            local visible={}
            for _,entry in ipairs(entries) do
                if not entry.hidden and entry.settled then visible[#visible+1]=entry end
            end
            draft.assignments=draft.assignments or {}
            local rows=targeting.rows(visible,result.observed,draft,nil,defaultTarget)
            return {text=reason.." - targeting only; combat totals unavailable",
                deferred=true,targetOnly=true,rows=rows}
        end
    end
    draft.assignments=draft.assignments or {}
    if #entries==1 then draft.group={} end
    local members,groupKey,groupReason=targeting.group(entries,draft)
    local rows=targeting.rows(entries,result.observed,draft,groupKey,defaultTarget)
    if groupReason then
        return {text=groupReason.." - right-click Group to clear",deferred=true,targetOnly=true,multi=true,
            rows=rows,enemies=entries,targetLabel=targeting.label(rows,draft),enemyLabel="Enemy",groupLabel="Clear group (R)"}
    end
    local joinedBoss=false
    local memberSet={}
    if groupKey then
        for _,entry in ipairs(members) do
            memberSet[entry.guid]=true
            if entry.bossLevel then joinedBoss=true end
        end
    end
    -- Joined members are one offensive destination in production. Normalize
    -- previously individual Attack/R/S intents to the declared group, while
    -- retaining the chosen phase and all individual defensive targets.
    if joinedBoss then
        for _,row in ipairs(rows) do
            if row.target and memberSet[row.target.enemy]
                and (row.family=="attack" or row.family=="ranged" or row.family=="siege") then
                local key=groupKey.."#"..row.target.phase
                for _,option in ipairs(row.options) do
                    if option.key==key then
                        row.target=option draft.assignments[row.key]=key
                        break
                    end
                end
            end
        end
    end
    local recordsByEnemy,unassigned={},0
    for _,row in ipairs(rows) do
        if row.target then
            local records=recordsByEnemy[row.target.enemy] or {}
            records[#records+1]={guid=row.key,resources=row.resources,phase=row.target.phase}
            recordsByEnemy[row.target.enemy]=records
        elseif not row.automatic then unassigned=unassigned+1 end
    end
    local effectEntries,effectIncomplete=enemyEffects.prepare(entries,rows,rangeResult,defence,attacks.enemyAttacks,draft)
    local prepared,reason=defend.prepare(entries,recordsByEnemy,members,groupKey,defence,effectEntries)
    if not prepared then return {text=reason,deferred=true,targetOnly=true,rows=rows} end
    if effectIncomplete then
        return {text="Enemy effect needs a supported target",deferred=true,targetOnly=true,rows=rows}
    end
    local group=nil
    if joinedBoss then
        group,reason=bossGroup.prepare(members,entries,prepared,recordsByEnemy[groupKey] or {},
            live and live.position,defence,boss)
        if not group then
            return {text=reason.." - right-click Group to clear",deferred=true,targetOnly=true,multi=true,
                rows=rows,enemies=entries,targetLabel=targeting.label(rows,draft),enemyLabel="Enemy",groupLabel="Clear group (R)"}
        end
    elseif groupKey then
        local memberSet,groupEntries={},{}
        for _,e in ipairs(members) do
            memberSet[e.guid]=true
            local base,elusive=rangeResult.armour(e.data,e.perks)
            groupEntries[#groupEntries+1]=prepared[e.guid] or {guid=e.guid,data=e.data,perks=e.perks,
                baseArmour=base,elusiveArmour=elusive}
        end
        local blockedAll={}
        for _,e in ipairs(members) do
            local individual=calculateEnemy(e,result,recordsByEnemy[e.guid] or {},nil,nil,live,prepared[e.guid])
            blockedAll[e.guid]=individual.blocked
        end
        local shared,attackArmour=defence.groupEntry(groupEntries,blockedAll,false)
        local rangeEntry=defence.rangeGroupEntry(groupEntries)
        local fort=defence.fortificationCount(rangeEntry.data,rangeEntry.perks)
        local groupRecords=recordsByEnemy[groupKey] or {}
        local function phaseGroups(phase,fallback)
            local groups={}
            local categories=phase=="range" and {"ranged","siege"} or {"attack","ranged","siege"}
            for _,category in ipairs(categories) do
                if phase~="range" or (fort<2 and (category~="ranged" or fort==0)) then
                    local sources={}
                    for _,record in ipairs(groupRecords) do
                        if record.phase==phase or (fallback and record.phase=="range") then
                            sources[#sources+1]={key=record.guid,resources=record.resources}
                        end
                    end
                    groups[#groups+1]={category=category,sources=sources}
                end
            end
            return groups
        end
        group={members=memberSet,count=#members,armour=attackArmour,preVampiricArmour=attackArmour,
            rangeArmour=rangeEntry.fullLevelArmour,rangeAssigned=false,attackAssigned=false}
        for _,record in ipairs(groupRecords) do
            if record.phase=="range" then group.rangeAssigned=true
            elseif record.phase=="attack" then group.attackAssigned=true end
        end
        for _,e in ipairs(members) do
            for _,record in ipairs(recordsByEnemy[e.guid] or {}) do
                if record.phase=="range" and group.rangeAssigned then group.rangeConflict=true end
                if record.phase=="attack" and group.attackAssigned then group.attackConflict=true end
            end
        end
        local rangeSources={}
        for _,record in ipairs(groupRecords) do
            if record.phase=="range" then
                rangeSources[#rangeSources+1]={key=record.guid,resources=record.resources}
            end
        end
        local range,_,rangeDefeat=rangeResult.resolve(rangeEntry,rangeSources,defence)
        group.range=range
        group.rangeDefeat=group.rangeAssigned and not group.rangeConflict and rangeDefeat
        local fallback=live and group.rangeAssigned and not group.rangeDefeat and not group.rangeConflict
        if fallback then group.attackAssigned=true end
        if live and group.attackAssigned and not group.rangeDefeat then
            for _,e in ipairs(members) do
                local records=recordsByEnemy[e.guid] or {}
                local individual=calculateEnemy(e,result,records,nil,nil,live,prepared[e.guid])
                for _,record in ipairs(records) do
                    if record.phase=="attack" or (record.phase=="range" and not individual.rangeDefeat) then
                        group.attackConflict=true
                    end
                end
            end
        end
        group.attack=defence.attackTotal(phaseGroups("attack",fallback),shared.data,shared.perks,"attack")
        -- If a member is defeated in range, a later group attack containing
        -- that member is stale. Do not silently shrink the declared group.
        if group.attackAssigned and group.rangeDefeat then group.attackConflict=true end
        if group.attackAssigned and not group.rangeDefeat then
            for _,e in ipairs(members) do
                local r=calculateEnemy(e,result,recordsByEnemy[e.guid] or {},nil,nil,live,prepared[e.guid])
                if r.rangeDefeat then group.attackConflict=true end
            end
        end
        group.attackDefeat=group.attackAssigned and not group.attackConflict and group.attack>=group.armour
    end
    local results,totalDamage={},0
    for _,e in ipairs(entries) do
        local member=group and group.members[e.guid]
        local rangeKilled=member and (group.bossSpecial and group.rangeKilled[e.guid] or group.rangeDefeat)
        local r=calculateEnemy(e,result,recordsByEnemy[e.guid] or {},
            rangeKilled,member and group.attackDefeat,live,prepared[e.guid])
        r.groupRange=rangeKilled or false
        r.groupAttack=member and group.attackDefeat or false
        results[#results+1]=r
        totalDamage=totalDamage+r.damage
    end
    if group and group.bossSpecial then
        bossGroup.late(group,results,defence,boss,live~=nil)
    elseif group then
        for _,enemy in ipairs(results) do
            if group.members[enemy.guid] and enemy.summonPending then
                group.attackDefeat=false
                for _,member in ipairs(results) do
                    if group.members[member.guid] then member.groupAttack=false member.attackSufficient=false end
                end
                break
            end
        end
    end
    if live then
        local byGUID={}
        for _,enemy in ipairs(results) do byGUID[enemy.guid]=enemy end
        for _,row in ipairs(rows) do
            if row.target and row.target.phase=="range" then
                local target=row.target.enemy
                local defeated=target==groupKey and group and group.rangeDefeat
                    or byGUID[target] and byGUID[target].rangeDefeat
                local targetEnemy=byGUID[target]
                local spent=(targetEnemy and targetEnemy.bossLevel and targetEnemy.bossRangeLevels>0
                    and phasePolicy.legal(row.family,targetEnemy.rangeFortification))
                    or (target==groupKey and group and group.bossSpecial and group.rangeSpent
                        and phasePolicy.legal(row.family,group.fortification))
                row.resolvedPhase=(defeated or spent) and "range" or "attack"
            elseif row.target then row.resolvedPhase=row.target.phase end
        end
    end
    local focus=1
    for i,r in ipairs(results) do if r.guid==draft.enemy then focus=i break end end
    draft.enemy=results[focus].guid
    local row=results[focus]
    local status=row.attackOnly and ("Defence only | Damage "..row.damage) or row.rangeDefeat and (row.groupRange and "Group R/S defeat" or "R/S defeat")
        or ("Damage "..row.damage..(row.groupAttack and " | Group Attack sufficient" or row.attackSufficient and " | Attack sufficient" or " | Attack short"))
    local text=focus.."/"..#results.." "..row.name.." | Armour "..row.armour.."\nR/S "..row.range.." | Attack "..row.attack.." | "..status
        .."\nTotal damage "..totalDamage.." | "..unassigned.." unassigned"..(row.incomplete and " | Partial" or "")
    if group then
        local rangeStatus=group.rangeConflict and "conflict" or (group.range.."/"..group.rangeArmour)
        local attackStatus=group.attackConflict and "conflict" or (group.attack.."/"..group.armour)
        text=text.."\nGroup R/S "..rangeStatus.." | A "..attackStatus
    end
    local selected=draft.group and draft.group[row.guid]==true
    if #entries==1 then
        row.rows=rows
        row.unassigned=unassigned
        return row
    end
    return {text=text,multi=true,rows=rows,enemies=results,damage=totalDamage,unassigned=unassigned,group=group,
        targetLabel=targeting.label(rows,draft),enemyLabel="Enemy "..focus.."/"..#results,focus=focus,
        groupLabel=row.attackOnly and "Defence only" or (selected and "- Group" or "+ Group").." ("..#members..")"}
end
-- Remove only the conditional late Attack, never the independent reductions.
-- Fresh physical observations restore the printed resource on the next scan.
function M.resolveDodge(result,damage)
    if damage and not damage.partial and (result.unsupported or 0)==0 and not result.partial
        and not result.manaDeferred and not result.unsettled and not result.unitManaDeferred
        and damage.heroWounds==0 then return false end
    local changed=false
    for _,record in ipairs(result.observed or {}) do
        if record.dodgeCount and record.resources then
            local amount=tonumber(record.resources.attack) or 0
            if amount>0 then
                record.resources.attack=0
                if result.cards and result.cards[record.guid] then result.cards[record.guid].attack=0 end
                if result.totals then result.totals.attack=math.max(0,(result.totals.attack or 0)-amount) end
                changed=true
            end
        end
    end
    return changed
end
-- Complete the late Armour pass only after the actual draft damage resolver
-- has allocated wounds. Never change early Armour, R/S kills or Block results.
-- Idempotent: a subsequent damage allocation replaces rather than adds growth.
function M.applyVampiric(preview,damage)
    if not preview or preview.deferred or not damage then return end
    local enemies=preview.enemies or {preview}
    local gains=vampiricArmour.byOwner(damage.items,damage.results)
    local group=preview.group
    local groupGain,any=0,false
    for _,enemy in ipairs(enemies) do
        if enemy.vampiric and not enemy.attackOnly then
            any=true
            local bonus=not enemy.rangeDefeat and (gains[enemy.guid] or 0) or 0
            enemy.vampiricBonus=bonus
            enemy.attackArmour=enemy.preVampiricAttackArmour+bonus
            if not enemy.rangeDefeat then enemy.armour=enemy.attackArmour end
            if group and group.members[enemy.guid] then groupGain=groupGain+bonus end
        end
    end
    if not any then return end
    if group and group.bossSpecial then
        bossGroup.late(group,enemies,defence,boss,true)
    elseif group then
        group.armour=group.preVampiricArmour+groupGain
        group.attackDefeat=group.attackAssigned and not group.attackConflict
            and not group.rangeDefeat and group.attack>=group.armour
        for _,enemy in ipairs(enemies) do
            if group.members[enemy.guid] and enemy.summonPending then group.attackDefeat=false end
        end
    end
    for _,enemy in ipairs(enemies) do
        if not enemy.attackOnly and not (group and group.bossSpecial and group.members[enemy.guid]) then
        enemy.groupAttack=group and group.members[enemy.guid] and group.attackDefeat or false
        if enemy.bossLevel then
            enemy.bossAttackLevels=not enemy.rangeDefeat and not enemy.summonPending
                and boss.levelCount(enemy.attack,enemy.attackArmour,enemy.bossLevel-enemy.bossRangeLevels) or 0
            enemy.attackSufficient=not enemy.summonPending
                and enemy.bossRangeLevels+enemy.bossAttackLevels>=enemy.bossLevel
        else
            enemy.attackSufficient=not enemy.summonPending and (enemy.groupAttack or enemy.attack>=enemy.armour)
        end
        end
    end
    local row=enemies[preview.focus or 1]
    local status=row.attackOnly and ("Defence only | Damage "..row.damage) or row.rangeDefeat and (row.groupRange and "Group R/S defeat" or "R/S defeat")
        or ("Damage "..row.damage..(row.groupAttack and " | Group Attack sufficient" or row.attackSufficient and " | Attack sufficient" or " | Attack short"))
    local prefix=preview.multi and ((preview.focus or 1).."/"..#enemies.." ") or ""
    preview.text=prefix..row.name.." | Armour "..row.armour.."\nR/S "..row.range.." | Attack "..row.attack.." | "..status
    if row.bossLevel then preview.text=preview.text.."\nLevels "..(row.bossRangeLevels+row.bossAttackLevels).."/"..row.bossLevel end
    if preview.multi then
        preview.text=preview.text.."\nTotal damage "..preview.damage.." | "..preview.unassigned.." unassigned"
    end
    if row.incomplete then preview.text=preview.text.." | Partial" end
    if group then
        preview.text=preview.text.."\nGroup R/S "..(group.rangeConflict and "conflict" or group.range.."/"..group.rangeArmour)
            .." | A "..(group.attackConflict and "conflict" or group.attack.."/"..group.armour)
    end
end
function M.click(preview,draft,action,button)
    if not preview or not preview.multi then return false end
    if action=="target" then return targeting.click(preview.rows,draft,button) end
    if action=="group" then
        draft.group=draft.group or {}
        if button=="-2" then draft.group={}
        elseif button=="-1" and draft.enemy~=nil then
            for _,entry in ipairs(preview.enemies or {}) do
                if entry.guid==draft.enemy and entry.attackOnly then return false end
            end
            draft.group[draft.enemy]=not draft.group[draft.enemy] or nil
        else return false end
        return "changed"
    end
    if action=="enemy" then
        local index=1
        for i,e in ipairs(preview.enemies) do if e.guid==draft.enemy then index=i break end end
        local nextIndex=(index-1+(button=="-2" and -1 or 1))%#preview.enemies+1
        draft.enemy=preview.enemies[nextIndex].guid
        return "navigate"
    end
    return false
end
return M
