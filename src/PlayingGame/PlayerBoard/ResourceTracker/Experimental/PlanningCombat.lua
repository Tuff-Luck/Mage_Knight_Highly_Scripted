-- Read-only single-enemy planning checkpoint. Uses the production attack
-- resistance and block allocation algorithms, without targeting/commitment.
local properties=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.EnemyProperties")
local blocks=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.BlockCalculation")
local targeting=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningTargets")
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
local defence=properties.defences(config)
local attacks=properties.attacks(config.attackTypes,defence.hasTrait,defence.fortificationCount)
local solver=blocks.solver(config)
local ordinary={green=true,grey=true,gray=true,brown=true,tan=true,yellow=true,violet=true,purple=true,white=true,red=true}
local perkKeys={armour=true,attack=true,boost=true,elemental=true,fortified=true,wallFortified=true,
    unfortified=true,pResist=true,fResist=true,iResist=true,mResist=true,swiftness=true,brutal=true,
    poison=true,paralyse=true,assassination=true,cumbersome=true}
function M.isEnemy(obj,catalog)
    local data=obj and catalog[obj.guid]
    return data~=nil and data.name~="Ruin"
end
function M.observe(objects,catalog,perks,ready)
    local list,seen={},{}
    for _,obj in ipairs(objects or {}) do
        if M.isEnemy(obj,catalog) and not seen[obj.guid] then
            seen[obj.guid]=true
            list[#list+1]={guid=obj.guid,data=catalog[obj.guid],perks=perks and perks[obj.guid],
                hidden=obj.is_face_down==true,settled=ready(obj)}
        end
    end
    table.sort(list,function(a,b) return a.guid<b.guid end)
    return list
end
local function supported(entry)
    local data,perks=entry.data,entry.perks
    if entry.hidden or not entry.settled then return false,"Enemy hidden or moving" end
    if not ordinary[data.pugType] or type(data.attack)~="table" or type(data.armour)~="number"
        or data.monsters or data.elusive or data.vampiric or data.defend or data.arcaneImmunity
        or data.cumbersome then return false,"Special enemy rules deferred" end
    for key,value in pairs(perks or {}) do
        if not perkKeys[key] and value~=false then return false,"Special enemy modifiers deferred" end
    end
    if perks and perks.cumbersome then return false,"Cumbersome Move deferred" end
    return true
end
local function calculateEnemy(e,result,assigned)
    local ok,reason=supported(e)
    if not ok then return {text=reason,deferred=true} end
    local data,perks=e.data,e.perks
    local armour=data.armour+(tonumber(perks and perks.armour) or 0)
    local enemyAttacks=attacks.printed(data,perks,false,e.guid)
    local sources,items={},{}
    local records=assigned or result.observed or {}
    for _,record in ipairs(records) do
        if record.resources~=nil then
            local source={key=record.guid,resources=record.resources,phase=record.phase}
            sources[#sources+1]=source
            for _,kind in ipairs(config.attackTypes) do
                local value=record.resources[kind.block]
                if type(value)=="number" and value>0 then
                    items[#items+1]={key=kind.block,value=value,source=source}
                end
            end
        end
    end
    local function total(families,phase)
        local groups={}
        for _,category in ipairs(families) do
            local eligible={}
            for _,source in ipairs(sources) do
                if source.phase==nil or source.phase==phase then eligible[#eligible+1]=source end
            end
            groups[#groups+1]={category=category,sources=eligible}
        end
        return defence.attackTotal(groups,data,perks,phase)
    end
    local forts=defence.fortificationCount(data,perks)
    local range=forts==0 and total({"ranged","siege"},"range")
        or forts==1 and total({"siege"},"range") or 0
    local attack=total({"attack","ranged","siege"},"attack")
    local killed=range>=armour
    local damage,blocked,lines=0,true,{}
    if not killed then
        local plan,solved=solver.solve(enemyAttacks,items,0)
        for i,a in ipairs(enemyAttacks) do
            local step=plan[i]
            local need=a.value*(a.swift and 2 or 1)
            local spent=solver.spent(a,solved,step.used)
            if not step.blocked then
                damage=damage+a.value*(a.brutal and 2 or 1)
                blocked=false
            end
            lines[#lines+1]=a.key.." "..spent.."/"..need..(step.blocked and " blocked" or " unblocked")
        end
    end
    local incomplete=result.unsupported>0 or result.partial~=nil or result.manaDeferred or result.unsettled
    local text=data.name.." | Armour "..armour.."\nR/S "..range.." | Attack "..attack.."\n"
    if killed then text=text.."R/S defeat"
    else text=text..table.concat(lines,", ").."\nDamage "..damage..(attack>=armour and " | Attack sufficient" or " | Attack short") end
    if incomplete then text=text.."\nPartial resources" end
    return {guid=e.guid,name=data.name,armour=armour,range=range,attack=attack,damage=damage,
        blocked=blocked,rangeDefeat=killed,attackSufficient=attack>=armour,incomplete=incomplete,text=text}
end
-- Keep the established single-enemy preview; multi-enemy planning requires
-- explicit phase assignments so a Ranged source cannot be spent twice.
function M.calculate(entries,result,draft)
    if #entries<=1 then
        if draft then draft.assignments={} draft.cursor=nil draft.enemy=nil end
        if #entries==0 then return nil end
        return calculateEnemy(entries[1],result)
    end
    if not draft then return {text="Multiple enemies: targeting pending",deferred=true} end
    for _,e in ipairs(entries) do
        local ok,reason=supported(e)
        if not ok then return {text=reason,deferred=true} end
    end
    draft.assignments=draft.assignments or {}
    local rows=targeting.rows(entries,result.observed,draft)
    local recordsByEnemy,unassigned={},0
    for _,row in ipairs(rows) do
        if row.target then
            local records=recordsByEnemy[row.target.enemy] or {}
            records[#records+1]={guid=row.key,resources=row.resources,phase=row.target.phase}
            recordsByEnemy[row.target.enemy]=records
        else unassigned=unassigned+1 end
    end
    local results,totalDamage={},0
    for _,e in ipairs(entries) do
        local r=calculateEnemy(e,result,recordsByEnemy[e.guid] or {})
        results[#results+1]=r
        totalDamage=totalDamage+r.damage
    end
    local focus=1
    for i,r in ipairs(results) do if r.guid==draft.enemy then focus=i break end end
    draft.enemy=results[focus].guid
    local row=results[focus]
    local status=row.rangeDefeat and "R/S defeat" or ("Damage "..row.damage..(row.attackSufficient and " | Attack sufficient" or " | Attack short"))
    local text=focus.."/"..#results.." "..row.name.." | Armour "..row.armour.."\nR/S "..row.range.." | Attack "..row.attack.." | "..status
        .."\nTotal damage "..totalDamage.." | "..unassigned.." unassigned"..(row.incomplete and " | Partial" or "")
    return {text=text,multi=true,rows=rows,enemies=results,damage=totalDamage,unassigned=unassigned,
        targetLabel=targeting.label(rows,draft),enemyLabel="Enemy "..focus.."/"..#results}
end
function M.click(preview,draft,action,button)
    if not preview or not preview.multi then return false end
    if action=="target" then return targeting.click(preview.rows,draft,button) end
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
