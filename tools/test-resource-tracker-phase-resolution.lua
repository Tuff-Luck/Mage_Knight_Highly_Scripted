package.path="src/?.lua;"..package.path
-- Integration of the extracted phase helpers with deterministic combat inputs.
local root="src/PlayingGame/PlayerBoard/ResourceTracker/"
local function eq(a,b,label) assert(a==b,label..": expected "..tostring(b)..", got "..tostring(a)) end
local function copy(value)
    if type(value)~="table" then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
end
local groupsEngine=dofile(root.."Combat/EnemyGroups.lua")
local function groupEntry(members,blocked)
    local armour=0
    for _,member in ipairs(members) do armour=armour+member.baseArmour end
    return {data={},perks={},baseArmour=armour},armour
end
local function rangeGroup(members)
    local armour=0
    for _,member in ipairs(members) do armour=armour+(member.rangeBaseArmour or member.baseArmour) end
    return {baseArmour=armour}
end
local function range(entry,sources)
    local total=0
    for _,source in ipairs(sources) do total=total+(source.ranged or 0) end
    return total,entry.baseArmour,total>=entry.baseArmour,0
end
local function block(entry)
    return {},0,1,entry.blocked,{},false,entry.unblocked or {},nil,nil,
        entry.bash or {},entry.spent or {},entry.moves or {}
end
local function attacks(entry) return entry.attacks or {} end
local function trait(data,perks,key) return data[key]==true end
local function boss() return nil end
local early=dofile(root.."Combat/EarlyCombatPhase.lua")(block,groupEntry,range,rangeGroup,boss,attacks,trait,copy)
local prep=dofile(root.."Combat/DamageCalculation.lua").preparation(function() return {damageMitigation={physical=2,nonphysical=1}} end)
local late=dofile(root.."Combat/LateCombatPhase.lua")(groupEntry,trait,function() return 0 end,
    function(result) return result and result.heroWounds or 0 end,
    function(latest,committed,seen)
        local result={}
        for _,effect in ipairs(latest and latest.applied or {}) do
            if not seen[effect.source] then result[#result+1]=effect end
        end
        return result
    end,copy,
    function(sources,wounded,paralysis)
        local out={}
        for _,source in ipairs(sources) do
            if not wounded[source.guid] and not paralysis[source.guid] then out[#out+1]=source end
        end
        return out
    end,
    function(pools)
        local n=0
        for _,pool in ipairs(pools) do
            for _,source in ipairs(pool.sources) do n=n+(source.resources[pool.category] or 0) end
        end
        return n
    end,boss)
local function enemy(guid,armour,fields)
    local e={guid=guid,data={},baseArmour=armour,elusiveArmour=armour}
    for k,v in pairs(fields or {}) do e[k]=v end
    return e
end
local function source(guid,attack,ranged)
    return {guid=guid,key=guid,attack=attack,ranged=ranged,siege=0,resources={attack=attack,ranged=ranged}}
end
local a,b,c=source("ranged",0,3),source("blocker",2,0),source("melee",4,0)
local entries={enemy("rangedEnemy",3,{blocked=true,attacks={{value=2}}}),
    enemy("diseaseEnemy",6,{blocked=true,attacks={{value=3}},effect={armourSetIfBlocked=3},spent={blocker=true}}),
    enemy("bashEnemy",5,{blocked=true,attacks={{value=3}},bash={bashEnemy=2}}),
    enemy("vampire",4,{data={vampiric=true},unblocked={[2]={attack={owner="vampire",slot=2,key="P"},damage=3}}})}
local groups,of=groupsEngine.build(entries,{})
local allocated={{sources={a}},{sources={b}},{sources={c}}}
local row=early.resolve(entries,groups,allocated,{sources={},details={}},nil)
eq(groups[1].rangeDefeated,true,"Ranged defeat resolved first")
eq(entries[2].baseArmour,3,"Disease sets later Armour")
eq(entries[2].rangeBaseArmour,6,"Disease preserves ranged Armour")
eq(entries[3].baseArmour,3,"Shield Bash reduces own target")
eq(entries[3].rangeBaseArmour,5,"Shield Bash preserves ranged Armour")
eq(early.countBlockedEnemies(entries,groups,row),2,"Only surviving fully blocked enemies count")
local preview={sources={a,b,c}}
early.snapshot(entries,groups,of,row,nil,preview)
eq(preview.spentRange.ranged,true,"Ranged spend captured")
eq(preview.sourceKeys.blocker,true,"Successful Block captured")
eq(preview.sourceKeys.melee,nil,"Unspent Attack not committed")

eq(preview.rangeSourceKeys.ranged,true,"Spent Range is permanently protected")
eq(preview.rangeObjectKeys.ranged,true,"Spent Range physical object protected")
eq(preview.defenseSourceKeys.blocker,true,"Successful Block separately identified")
eq(preview.defenseObjectKeys.blocker,true,"Defensive physical object separately identified")
eq(preview.defenseSourceKeys.ranged,nil,"Range cannot be released as defense")
eq(preview.rangeSourceKeys.blocker,nil,"Block is not spent Range")
eq(preview.defenseSourceKeys.melee,nil,"Unspent Attack is not defensive")
-- One physical card/Unit may provide separate Ranged and Block source keys.
-- Both committed effects must remain protected when the Ranged effect was spent.
local mixedRange=source("mixed",0,3)
mixedRange.key="mixed#attack"
local mixedBlock=source("mixed",0,0)
mixedBlock.key="mixed#block"
local move=source("mover",0,0)
local mixedEntries={enemy("rangeTarget",3,{blocked=true}),
    enemy("blockTarget",4,{blocked=true,spent={["mixed#block"]=true},moves={mover=true}})}
local mixedGroups,mixedOf=groupsEngine.build(mixedEntries,{})
local mixedRow=early.resolve(mixedEntries,mixedGroups,
    {{sources={mixedRange}},{sources={mixedBlock,move}}},{sources={},details={}},nil)
local mixedPreview={sources={mixedRange,mixedBlock,move}}
early.snapshot(mixedEntries,mixedGroups,mixedOf,mixedRow,nil,mixedPreview)
eq(mixedPreview.spentRange["mixed#attack"],true,"Ranged sub-source spent")
eq(mixedPreview.spentRange["mixed#block"],nil,"Block sub-source did not spend Range")
eq(mixedPreview.rangeSourceKeys["mixed#attack"],true,"Spent range key protected")
eq(mixedPreview.rangeSourceKeys["mixed#block"],true,"Shared physical card remains protected")
eq(mixedPreview.rangeObjectKeys.mixed,true,"Shared physical object cannot be recovered")
eq(mixedPreview.defenseSourceKeys["mixed#block"],nil,"Cannot release the sibling Block")
eq(mixedPreview.defenseSourceKeys.mover,true,"Independent spent Combat Move is defensive")
eq(mixedPreview.defenseObjectKeys.mover,true,"Move physical source identified")
eq(mixedPreview.sourceKeys["mixed#block"],true,"Existing strict source lock retained")
eq(mixedPreview.objectKeys.mixed,true,"Existing strict object lock retained")

entries[2].baseArmour=99
groups[1].rangeDefeated=false
row=early.snapshot(entries,groups,of,row,preview,nil)
eq(entries[2].baseArmour,3,"Frozen earlier Armour restored")
eq(groups[1].rangeDefeated,true,"Frozen ranged result restored")
local units={wounded={wounded=false},ready={wounded=false}}
local spec,items=prep.build(entries,groups,row,units,{wounded=true})
eq(spec.units.wounded,nil,"Self-wounded Unit cannot absorb damage")
eq(spec.units.ready,true,"Ready Unit eligible")
eq(#items,1,"Only surviving unblocked attack included")
eq(items[1].key,"vampire:2","Sparse attack slot retained")
eq(row[4].damageItems[2],items[1],"Row links exact damage item")
local scan={cards={["0688d8"]={enemyGUID="vampire"},["ae8673"]={enemyGUID="vampire"}}}
local mitigation,element=prep.mitigationFor(scan,items,{battleHardenedAttackKey="blocked:1",elementalResistanceAttackKey="vampire:2"})
eq(mitigation.attackKey,nil,"Blocked attack cannot consume mitigation")
eq(element.attackKey,"vampire:2","Valid selected attack retained")
local frozenDamage={["vampire:2"]={prevented=2,heroWounds=1},
    ["other:1"]={elementPrevented=1,heroWounds=0}}
prep.restoreMitigations(frozenDamage,mitigation,element)
eq(mitigation.appliedKey,"vampire:2","Committed mitigation display retains actual attack")
eq(mitigation.used,true,"Committed Battle Hardened remains used")
eq(element.appliedKey,"other:1","Elemental mitigation uses committed result rather than live target")
eq(element.used,true,"Committed Elemental Resistance remains used")
late.vampiric(entries,groups,row,items,{["vampire:2"]={heroWounds=2}})
eq(entries[4].baseArmour,6,"Vampiric gains late Armour")
eq(groups[4].attackArmour,6,"Group late Armour recomputed")
local effectScan={enemyEffects={vampire={applied={{source="old",effective={armourReduce=3}},
    {source="new",effective={armourReduce=2}}}}}}
late.lateEffects(entries,groups,row,{sources={{guid="old"}}},effectScan,true)
eq(entries[4].baseArmour,4,"Only new late effect reduces Armour")
eq(entries[4].effect.applied[1].phaseAfterDamage,true,"Late effect tagged")
eq(groups[4].attackArmour,4,"Late group Armour recomputed")
local dodge=source("dodge",2,0)
dodge.dodgeConditional=true
late.dodgeAfterDamage({dodge},{a={heroWounds=1}})
eq(dodge.attack,0,"Hero wound removes Dodge Attack")
eq(dodge.resources.attack,0,"Resource removed as well")
local fame,rep=late.resolve(entries,groups,row,{melee=true},{},nil)
eq(groups[3].attackTotal,0,"Wounded source excluded from melee")
eq(groups[3].defeated,false,"Wounded source cannot defeat enemy")
eq(groups[1].defeated,true,"Earlier ranged defeat remains valid")
eq(late.defeatedCount(entries,groups[1],true),1,"Ranged kill counted once")
eq(fame,0,"No reward source grants no extra Fame")
eq(rep,0,"No reward source grants no extra Reputation")
-- A single destroyed member of a joined group is a real defeat even
-- when the surviving members have not been defeated by melee.
local partialEntries={enemy("destroyed",4,{attackPhaseDestroyed=true}),enemy("survivor",5)}
local partial={members={1,2},defeated=false,rangeDefeated=false}
eq(late.enemyDefeated(partialEntries[1],partial,false),true,"Destroyed member marked")
eq(late.enemyDefeated(partialEntries[2],partial,false),false,"Living member not marked")
eq(late.defeatedCount(partialEntries,partial,false),1,"Partial group counts individual defeat")
eq(late.defeatedCount(partialEntries,partial,true),0,"Attack destruction is not ranged defeat")
partial.defeated=true
eq(late.defeatedCount(partialEntries,partial,false),2,"Defeated group counts each enemy once")
print("Early, Damage and late Attack phase resolution passed")
