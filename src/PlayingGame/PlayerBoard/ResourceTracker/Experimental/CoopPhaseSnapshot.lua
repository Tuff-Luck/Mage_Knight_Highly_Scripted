-- Build a production-shaped candidate from a verified, reversible city
-- draft. No active calculator state, saved ledger or TTS object is changed.
-- Initial subset: ordinary single-family numeric Deed cards, no grouping,
-- direct effects, conversions, linked resources or special defence rules.
local root="PlayingGame.PlayerBoard.ResourceTracker."
local phase=require(root.."Experimental.PlanningPhase")
local properties=require(root.."Combat.EnemyProperties")
local block=require(root.."Combat.BlockCalculation")
local range=require(root.."Combat.RangeResult")
local groups=require(root.."Combat.EnemyGroups")
local damage=require(root.."Combat.DamageCalculation")
local earlyFactory=require(root.."Combat.EarlyCombatPhase")
local fingerprint=require(root.."Combat.WoundConfirmation").decisionFingerprint
local M={}
local families={"ranged","siege","block","attack"}
local allowedRule={normal=true,powered=true,normalChoices=true,poweredChoices=true}
function M.build(config,lock,candidate,plan,preview,result,entries,turn,position,cardData,ruleOf)
    if not lock or not lock.coopScope or not phase.check(lock,candidate)
        or not plan or not plan.complete or not preview or preview.deferred
        or fingerprint(plan.scope)~=fingerprint(lock.coopScope) then return nil,"Complete verified wound plan required" end
    if next(lock.group or {}) or next(lock.coopDefence.effects or {}) then
        return nil,"Grouped or enemy-effect phase reconstruction deferred"
    end
    if plan.consequences.handDiscard or plan.consequences.destroyCount>0
        or plan.consequences.unitAssignments>0 then return nil,"Physical discard or Unit commitment deferred" end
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
    local function enemyAttacks(entry) return attackReader.enemyAttacks(entry) end
    local blockResult=block.results(cfg,block.solver(cfg),enemyAttacks,function() return 0 end,function(text) return text end)
    local early=earlyFactory(function(entry,sources) return blockResult(entry,sources,{}) end,
        defences.groupEntry,function(entry,sources) return range.resolve(entry,sources,defences) end,
        defences.rangeGroupEntry,function() return nil end,enemyAttacks,defences.hasTrait,phase.copy)
    local observed,rows={},{}
    for _,record in ipairs(result.observed or {}) do observed[record.guid]=record end
    for _,row in ipairs(preview.rows or {}) do
        if row.effect or not row.target or not row.target.enemy or row.family=="move" or row.family=="influence"
            or ((row.family=="ranged" or row.family=="siege") and row.target.phase~="range") then
            return nil,"Unsupported source targeting"
        end
        if rows[row.guid] then return nil,"Mixed source reconstruction deferred" end
        rows[row.guid]=row
    end
    local liveEntries,indexByGUID={},{}
    for _,entry in ipairs(entries or {}) do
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
    -- Reject nonnumeric or unsupported early modifiers rather than merely
    -- matching the final wound total. Use production physical source GUIDs.
    for guid,record in pairs(observed) do
        local data=cardData(guid)
        if record.linkedBy or record.linkedTarget or record.consumedBy or record.enemyEffect
            or record.dodgeCount or record.posture=="skill" or record.posture=="face up"
            or (record.resources and not data) then return nil,"Special resource reconstruction deferred" end
        if record.resources and record.posture~="sideways" then
            local rule=data and ruleOf(data.resourceKey)
            if not rule or (data.cardType~="Starting" and data.cardType~="Advanced Action") then
                return nil,"Unsupported Deed source"
            end
            for key in pairs(rule) do if not allowedRule[key] then return nil,"Special Deed rule deferred" end end
        elseif record.resources and (not data or not ({Starting=true,["Advanced Action"]=true,Spell=true,Artifact=true})[data.cardType]) then
            return nil,"Unsupported sideways source"
        end
        if rows[guid] then
            local row=rows[guid]
            local index=indexByGUID[row.target.enemy]
            local pos=position(guid)
            if not index or not pos then return nil,"Source destination unavailable" end
            local source={guid=guid,key=guid,name=tostring(record.label or record.rule or guid),
                resources={},details={},attack=0,ranged=0,siege=0,block=0,move=0,psychicInfluence=0}
            for key,amount in pairs(record.resources or {}) do
                if type(amount)~="number" or amount<0 then return nil,"Unsupported numeric source" end
                if amount>0 then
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
            snapshot.sources[#snapshot.sources+1]=source
            snapshot.targets[guid]=row.target.enemy
            snapshot.explicit[guid]=true
            snapshot.positions[guid]={pos.x or pos[1],pos.y or pos[2],pos.z or pos[3]}
            allocated[index].sources[#allocated[index].sources+1]=source
        elseif record.resources then
            for key,value in pairs(record.resources) do
                if type(value)=="number" and value>0 and fieldMap[key] then return nil,"Missing combat source" end
            end
        end
    end
    for guid in pairs(rows) do if not snapshot.targets[guid] then return nil,"Missing source record" end end
    table.sort(snapshot.sources,function(a,b) return a.key<b.key end)
    for _,target in ipairs(allocated) do table.sort(target.sources,function(a,b) return a.key<b.key end) end
    local combatGroups,groupOf=groups.build(liveEntries,{})
    local rowBlock=early.resolve(liveEntries,combatGroups,allocated,{sources={},details={}},nil,nil)
    local byGUID={}
    for _,enemy in ipairs(preview.enemies or {preview}) do byGUID[enemy.guid]=enemy end
    for i,entry in ipairs(liveEntries) do
        local expected=byGUID[entry.guid]
        local group=groupOf[i]
        if not expected or group.rangeDefeated~=(expected.rangeDefeat==true)
            or group.rangeTotal~=expected.range or group.rangeArmour~=expected.rangeArmour
            or (not group.rangeDefeated and (rowBlock[i].allBlocked~=(expected.blocked==true)
                or rowBlock[i].damage~=expected.damage)) then return nil,"Production early result differs" end
    end
    early.snapshot(liveEntries,combatGroups,groupOf,rowBlock,nil,snapshot)
    local preparation=damage.preparation(function() return nil end)
    local spec,items=preparation.build(liveEntries,combatGroups,rowBlock,phase.copy(lock.units),{})
    if not preparation.defenseOutcomeMatches(lock.outcome,items) then return nil,"Production damage order or traits differ" end
    local resolver=damage.resolution(function() return nil end,function() return false end,function() return {} end)
    local results=resolver.resolve(items,lock.units,lock.heroArmour,
        function(key) return lock.damageTargets[key] or {} end,nil,nil,false,nil)
    if fingerprint(results)~=fingerprint(lock.damage.results) then return nil,"Production damage results differ" end
    snapshot.damage={attacks=spec.attacks,units=spec.units,targets=phase.copy(lock.damageTargets)}
    snapshot.damageResults=results
    snapshot.defenseOutcome=preparation.defenseOutcome(items)
    snapshot.attackDiscards={}
    return snapshot
end
return M
