-- Experimental only. One namespaced XML template and one runtime context per
-- seat. No gameplay callbacks, scans, gStates or turn ownership in this module.
local M={}
local prefix="MKMultiProbe_"
local livePrefix="MKMultiLive_"
function M.id(seat,id,live) return (live and livePrefix or prefix)..seat.."_"..id end
local function attrs(node) return node.attributes or {} end
local function find(nodes,id)
    for _,node in ipairs(nodes or {}) do
        if type(node)=="table" then
            if attrs(node).id==id then return node end
            local child=find(node.children,id)
            if child~=nil then return child end
        end
    end
end
local function copy(value)
    if type(value)~="table" then return value end
    local result={}
    for key,item in pairs(value) do result[key]=copy(item) end
    return result
end
local function setText(node,text)
    node.attributes.text=text
    node.attributes.color="White"
    node.value=nil
    node.content=nil
end
local function clone(node,seat,visibility,ids,stats,maxRows,offset)
    local original=attrs(node).id
    local row=original~=nil and tonumber(original:match("^CombatEnemyRow(%d+)$")) or nil
    if maxRows~=nil and row~=nil and row>maxRows then return nil end
    local result={}
    for key,value in pairs(node) do
        if key~="children" then result[key]=copy(value) end
    end
    local a=result.attributes or {}
    result.attributes=a
    stats.nodes=stats.nodes+1
    -- No real game callbacks may escape through a cloned control or a class.
    for key in pairs(a) do
        if type(key)=="string" and key:match("^on[A-Z]") then a[key]=nil end
    end
    -- Explicit visibility on every cloned element avoids inheriting a live
    -- runtime filter or relying on the client to propagate the root filter.
    a.visibility=visibility
    if original~=nil then
        local id=M.id(seat,original)
        assert(not ids[id],"Duplicate probe XML ID: "..id)
        ids[id]=true
        a.id=id
    end
    if result.tag=="Button" or result.tag=="Toggle" or result.tag=="Slider" or result.tag=="InputField" then
        a.interactable="false"
        a.onClick="resourceTrackerExperimentNoop"
        a.onMouseDown="resourceTrackerExperimentNoop"
        a.onMouseUp="resourceTrackerExperimentNoop"
    end
    if original=="ResourceTracker" or original=="CombatEnemyPanel" then
        a.active="true"
        a.offsetXY=(original=="ResourceTracker" and "135 " or "365 ")..offset
        a.height=original=="ResourceTracker" and "140" or "125"
    elseif original=="ResourceTrackerDetail" then
        a.active="true"
        a.height="105"
    elseif original=="MovemAmountPlainRow" or original=="CombatEnemyRow1" then
        a.active="true"
    elseif original=="MoveCosts" or original=="CombatEnemyPageControls" or (row~=nil and row~=1) then
        a.active="false"
    elseif original=="DisplayResourceTrackerDetails" or original=="MovemAmountPlainAdjust" then
        a.interactable="true"
        a.onClick="resourceTrackerExperimentClick"
    elseif original=="resourceTrackerText" then
        setText(result,"Seat "..seat.." probe")
    elseif original=="MovemAmountPlainText" then
        setText(result,"Move : "..seat)
    elseif original=="CombatEnemyRow1Name" then
        setText(result,"Probe seat "..seat)
    elseif original=="CombatEnemyRow1Armour" then
        setText(result,tostring(2+seat))
    end
    if node.children~=nil then
        result.children={}
        for _,child in ipairs(node.children) do
            if type(child)=="table" then
                local item=clone(child,seat,visibility,ids,stats,maxRows,offset)
                if item~=nil then result.children[#result.children+1]=item end
            else
                result.children[#result.children+1]=child
            end
        end
    end
    return result
end
-- Runtime templates can contain inactive ancestors left by the production
-- renderer. Force the paths to our known test controls visible on build.
local function revealPath(node,targets)
    local visible=targets[attrs(node).id]==true
    for _,child in ipairs(node.children or {}) do
        if type(child)=="table" and revealPath(child,targets) then visible=true end
    end
    if visible then node.attributes.active="true" end
    return visible
end
local function count(nodes)
    local total=0
    for _,node in ipairs(nodes or {}) do
        if type(node)=="table" then total=total+1+count(node.children) end
    end
    return total
end
function M.build(xml,seatColors,maxRows,showAllOnBlack,withChoices,withCombat)
    assert(type(xml)=="table" and type(seatColors)=="table","Missing XML or seats")
    if maxRows~=nil then
        assert(type(maxRows)=="number" and maxRows>=1 and maxRows==math.floor(maxRows),"Invalid enemy row limit")
    end
    local resource=assert(find(xml,"ResourceTracker"),"Resource Tracker template missing")
    local combat=assert(find(xml,"CombatEnemyPanel"),"Combat template missing")
    local contexts,seenColors,ids,stats={},{},{},{nodes=0,baseNodes=count(xml),seats=0}
    local combined={}
    -- Preserve the original UI nodes without touching their attributes.
    for _,node in ipairs(xml) do combined[#combined+1]=node end
    for seat=1,4 do
        local color=seatColors[seat]
        if color~=nil then
            assert(type(color)=="string" and color~="" and color~="Grey"
                and (color~="Black" or showAllOnBlack==true),"Invalid hero colour")
            if color~="Black" then
                assert(not seenColors[color],"Duplicate hero colour")
                seenColors[color]=true
            end
            local visibility=showAllOnBlack==true and color~="Black" and color.."|Black" or color
            local offset=showAllOnBlack==true and tostring(-210-stats.seats*145) or "-355"
            contexts[seat]={seat=seat,color=color,visibility=visibility,allowBlack=showAllOnBlack==true,expanded=true,move=seat}
            local tracker=clone(resource,seat,visibility,ids,stats,maxRows,offset)
            local enemies
            if withCombat then
                -- A minimal read-only enemy summary uses far fewer XML nodes
                -- than a cloned interactive calculator. Never rebuild on scan.
                enemies={tag="Panel",attributes={id=M.id(seat,"CombatEnemyPanel"),active="false",visibility=visibility,
                    rectAlignment="UpperLeft",offsetXY="365 "..offset,width="360",height="130",color="rgb(0.24,0.2,0.15)"},
                    children={{tag="Text",attributes={id=M.id(seat,"ProbeCombatText"),visibility=visibility,
                        color="White",fontSize="14",alignment="MiddleLeft",width="340",height="120",raycastTarget="false"}},
                        {tag="Button",attributes={id=M.id(seat,"ProbeTarget"),visibility=visibility,active="false",
                            rectAlignment="LowerCenter",offsetXY="0 3",width="340",height="23",fontSize="12",
                            text="Target",onClick="resourceTrackerExperimentClick",
                            tooltip="Left: cycle destination / Right: next resource"}},
                        {tag="Button",attributes={id=M.id(seat,"ProbeEnemy"),visibility=visibility,active="false",
                            rectAlignment="LowerCenter",offsetXY="-114 29",width="110",height="22",fontSize="12",
                            text="Next enemy",onClick="resourceTrackerExperimentClick",
                            tooltip="Left: next enemy / Right: previous enemy"}},
                        {tag="Button",attributes={id=M.id(seat,"ProbeGroup"),visibility=visibility,active="false",
                            rectAlignment="LowerCenter",offsetXY="0 29",width="110",height="22",fontSize="12",
                            text="+ Group",onClick="resourceTrackerExperimentClick",
                            tooltip="Left: toggle focused enemy in group / Right: clear group"}},
                        {tag="Button",attributes={id=M.id(seat,"ProbeDamage"),visibility=visibility,active="false",
                            rectAlignment="LowerCenter",offsetXY="114 29",width="110",height="22",fontSize="12",
                            text="Damage",onClick="resourceTrackerExperimentClick"}}}}
                stats.nodes=stats.nodes+6
            else enemies=clone(combat,seat,visibility,ids,stats,maxRows,offset) end
            revealPath(tracker,{[M.id(seat,"DisplayResourceTrackerDetails")]=true,[M.id(seat,"resourceTrackerText")]=true,
                [M.id(seat,"MovemAmountPlainAdjust")]=true,[M.id(seat,"MovemAmountPlainText")]=true})
            revealPath(enemies,{[M.id(seat,"CombatEnemyRow1Name")]=true,[M.id(seat,"CombatEnemyRow1Armour")]=true})
            -- A minimal independent label distinguishes a broken cloned layout
            -- from a broader UI rebuild/render problem. No custom image/font.
            tracker.children=tracker.children or {}
            tracker.children[#tracker.children+1]={tag="Text",attributes={id=M.id(seat,"Canary"),active="true",visibility=visibility,
                text=(withCombat and "Planning only - " or "Probe ")..seat.." / "..color,color="White",fontSize="13",rectAlignment="LowerCenter",height="20",width="220",raycastTarget="false"}}
            stats.nodes=stats.nodes+1
            if withChoices then
                tracker.children[#tracker.children+1]={tag="Button",attributes={id=M.id(seat,"ProbeChoice"),
                    active="false",visibility=visibility,text="No resource choices",fontSize="12",
                    rectAlignment="MiddleCenter",offsetXY="0 -8",width="210",height="23",
                    onClick="resourceTrackerExperimentClick",onMouseDown="resourceTrackerExperimentNoop",
                    onMouseUp="resourceTrackerExperimentNoop",tooltip="Left: change effect / Right: next card"}}
                stats.nodes=stats.nodes+1
            end
            combined[#combined+1]=tracker
            combined[#combined+1]=enemies
            stats.seats=stats.seats+1
        end
    end
    assert(stats.seats>0,"No hero seats selected")
    stats.totalNodes=stats.baseNodes+stats.nodes
    return combined,contexts,stats
end
function M.click(contexts,color,button,id)
    if type(id)~="string" then return nil end
    local seat,control=id:match("^"..prefix.."(%d+)_(.+)$")
    local live=false
    if seat==nil then
        seat,control=id:match("^"..livePrefix.."(%d+)_(.+)$")
        live=true
    end
    if seat==nil then return nil end
    local context=contexts[tonumber(seat)]
    if context==nil or (context.live==true)~=live
        or (live and (not context.ready or not context.visible))
        or (context.color~=color and not (color=="Black" and context.allowBlack)) then return nil end
    if control=="DisplayResourceTrackerDetails" and button=="-1" then
        context.expanded=not context.expanded
    elseif control=="MovemAmountPlainAdjust" and context.expanded and (button=="-1" or button=="-2") then
        if not context.basicRead then
            context.move=math.max(0,context.move+(button=="-1" and 1 or -1))
        end
    elseif not context.live and control=="ProbeChoice" and context.expanded and context.choiceControls
        and (button=="-1" or button=="-2") then
        return context,"choice"
    elseif context.expanded and context.combatRead and (button=="-1" or button=="-2") then
        if control=="ProbeDamage" then return context,"damageMode" end
        local mode=context.combatPreview and context.combatPreview.damageMode
        if control=="ProbeTarget" then return context,mode and "damageUnit" or "target" end
        if control=="ProbeEnemy" then return context,mode and "damageAttack" or "enemy" end
        if control=="ProbeGroup" then
            if mode or (context.combatPreview and context.combatPreview.locked) then return context,"phaseLock" end
            return context,"group"
        end
        return nil
    else return nil end
    return context
end
local liveFamilies={{"Movem","move","Move"},{"Siege","siege","Siege"},{"Range","ranged","Ranged"},{"Block","block","Block"},{"Attac","attack","Attack"},{"Influ","influence","Influence"},{"Heali","healing","Healing"}}
local liveElements={{"Physi","","Physical"},{"Firex","Fire","Fire"},{"Icexx","Ice","Ice"},{"ColdF","ColdFire","Cold Fire"},{"Psych","Psychic","Psychic"}}
local liveColumns={"Name","Armour","Range","EnemyAttack","Block","Attack","Result"}
function M.switchPosition(ui,context,activeHeight)
    if not context or not context.live then return end
    local height=context.view=="current" and (tonumber(activeHeight) or tonumber(ui.getAttribute("ResourceTracker","height")) or 35)
        or (context.panelHeight or 35)
    ui.setAttribute(M.id(context.seat,"ViewSwitch",true),"offsetXY","135 "..tostring(-80-height-6))
end
local function renderLive(ui,context)
    local function set(id,field,value) ui.setAttribute(M.id(context.seat,id,true),field,tostring(value)) end
    local function active(id,value) set(id,"active",value and "true" or "false") end
    local totals=context.lastRead and context.lastRead.totals or {}
    local height=0
    for _,family in ipairs(liveFamilies) do
        local prefix,key,label=family[1],family[2],family[3]
        local typed=prefix=="Siege" or prefix=="Range" or prefix=="Block" or prefix=="Attac"
        local sum,types,single=tonumber(totals[key]) or 0,0,nil
        if typed then
            sum=0
            for _,element in ipairs(liveElements) do
                local value=tonumber(totals[key..element[2]]) or 0
                sum=sum+value
                if value>0 then types=types+1 single=element[3] end
            end
        end
        local row=prefix.."AmountPlain"
        local extra=key=="move" and (tonumber(totals.combatMove) or 0)
            or key=="influence" and (tonumber(totals.combatInfluence) or 0) or 0
        active(row.."Row",sum>0 or extra>0)
        local display=label.." : "..sum
        if extra>0 then display=sum>0 and (label.." "..sum.." / Combat "..extra) or ("Combat "..label.." : "..extra) end
        set(row.."Text","text",display)
        if sum>0 or extra>0 then height=height+35 end
        if typed then
            set(prefix.."SingleElement","text",types==1 and single~="Physical" and single or "")
            for _,element in ipairs(liveElements) do
                local value=tonumber(totals[key..element[2]]) or 0
                local sub=prefix.."Amount"..element[1]
                local visible=types>1 and value>0
                active(sub.."Row",visible)
                set(sub.."Text","text",element[3].." : "..value)
                if visible then height=height+23 end
            end
        end
    end
    local read=context.lastRead
    local warning=read and (read.error and "Planning: read failed" or
        ((read.skipped or 0)>0 or read.manaDeferred or read.unitManaDeferred or read.unsettled or read.partial)
        and "Planning: incomplete resources")
    local scopeText=context.coopCommitStatus=="complete" and "Co-op: wounds committed"
        or context.coopCommitStatus=="rewind" and "Co-op: use Rewind Time"
        or context.coopCommitPending and "Co-op: committing wounds"
        or context.phaseLock and context.phaseLock.coopScope and "Co-op: defence draft locked"
        or context.coopScope and "Co-op assault: planning" or context.coopIndex and "Co-op: checking defenders" or "Planning only"
    set("Canary","text",warning or scopeText)
    set("Canary","color",warning and "#E2B46B" or "#D8CBB5")
    height=height+23
    context.panelHeight=context.expanded and height+35 or 35
    set("ResourceTracker","height",context.panelHeight)
    set("ResourceTrackerDetail","height",height)
    active("ResourceTrackerDetail",context.expanded)
    M.switchPosition(ui,context)
    local preview=context.combatPreview
    active("CombatEnemyPanel",context.expanded and preview~=nil)
    if not preview then return end
    local damage=preview.damagePreview
    local mode=damage and preview.damageMode
    local locked=preview.locked==true
    local invalid=preview.lockInvalid==true
    local multi=preview.multi==true
    local targetActive=(mode and not locked) or (multi and not mode and not invalid)
    if context.coopCommitStatus then targetActive=#(preview.attackRows or {})>0 end
    local controls=damage~=nil or multi or locked
    local enemies=not mode and not invalid and not preview.deferred and (preview.enemies or (preview.guid and {preview})) or {}
    local start=math.floor(((preview.focus or 1)-1)/6)*6
    local shown=0
    for n=1,6 do
        local e=enemies[start+n]
        local row="EnemyRow"..n
        active(row,e~=nil)
        if e then
            shown=shown+1
            local values={Name=(multi and start+n==(preview.focus or 1) and "> " or "")..tostring(e.name),
                Armour=e.armour,Range=e.range,EnemyAttack=e.rangeDefeat and "-" or e.printedAttacks,
                Block=e.rangeDefeat and "-" or e.blockAmounts,Attack=e.rangeDefeat and "-" or e.attack,
                Result=e.rangeDefeat and "R/S defeat" or e.summonPending and "Summon pending" or (e.attackSufficient and "Attack sufficient" or "Attack short")..(e.damage>0 and " / Dmg "..e.damage or "")}
            if e.committedResult then values.Result=e.committedResult end
            if e.attackOnly then
                values.Armour,values.Range,values.Attack="-","-","-"
                values.Result=e.summonPending and "Summon pending" or e.damage>0 and ("Damage "..e.damage) or "Blocked"
            elseif e.bossLevel and not e.summonPending then
                values.Result="Levels "..(e.bossRangeLevels+e.bossAttackLevels).."/"..e.bossLevel
                    ..(e.damage>0 and " / Dmg "..e.damage or "")
                if e.rangeDefeat then values.Result="R/S defeat "..e.bossLevel.."/"..e.bossLevel end
            end
            for _,key in ipairs(liveColumns) do set(row..key,"text",values[key] or "") end
        end
    end
    local summary
    if preview.committedSubtotal then summary=preview.text
    elseif mode then summary=damage.text
    elseif invalid or preview.deferred then summary=preview.text
    else
        summary=context.coopScope and "Co-op assault: planning" or "Planning only"
        if multi then summary=summary.." | Damage "..preview.damage.." | "..preview.unassigned.." unassigned" end
        if preview.group then
            local group=preview.group
            summary=summary.." | Group R/S "..(group.rangeConflict and "conflict" or group.range.."/"..group.rangeArmour)
                .." | Attack "..(group.attackConflict and "conflict" or group.attack.."/"..group.armour)
        end
        if preview.incomplete or (enemies[start+1] and enemies[start+1].incomplete) then summary=summary.." | Partial resources" end
    end
    if locked and not context.coopCommitStatus then summary=(invalid and "LOCKED / DEFENCE CHANGED - " or preview.coopLocked
        and "CO-OP DEFENCE LOCKED / Attack only - " or "LOCKED / Attack only - ")..(summary or "") end
    local summaryHeight=mode and 105 or 38
    set("ProbeCombatText","text",summary or "")
    set("ProbeCombatText","preferredHeight",summaryHeight)
    active("DraftControls",controls)
    active("ProbeTarget",targetActive)
    set("ProbeTarget","interactable",targetActive and ((mode and #damage.candidates>0) or (not mode and #(locked and preview.attackRows or preview.rows)>0)))
    set("ProbeTarget","text",mode and damage.unitLabel or multi and preview.targetLabel or "")
    set("ProbeTarget","tooltip",mode and "Left: add/remove Unit / Right: next Unit" or "Left: cycle destination / Right: next resource")
    active("ProbeEnemy",targetActive and not context.coopCommitStatus)
    set("ProbeEnemy","text",mode and "Next attack" or multi and preview.enemyLabel or "")
    active("ProbeGroup",locked or mode or multi)
    local committing=context.coopCommitPending or context.coopCommitStatus~=nil
    set("ProbeGroup","interactable",not committing and (locked or (mode and preview.canLock) or (multi and not mode)))
    set("ProbeGroup","text",context.coopCommitStatus=="complete" and "Wounds given"
        or context.coopCommitStatus=="rewind" and "Rewind required"
        or context.coopCommitPending and "Applying..."
        or locked and context.coopCommitReady and "Give Wounds"
        or locked and "Reset (R)" or mode and (context.coopScope and "Lock defence" or "Lock draft") or multi and preview.groupLabel or "")
    set("ProbeGroup","tooltip",committing and "" or locked and context.coopCommitReady
        and "Left: commit verified wounds (rewind point) / Right: reset draft"
        or locked and "Right click: reset lock (no wounds applied)" or mode and
        (preview.lockReason or "Freeze defence draft; no wounds applied") or "")
    active("ProbeDamage",damage~=nil)
    set("ProbeDamage","text",mode and "Combat" or "Damage")
    set("CombatEnemyPanel","height",32+shown*32+summaryHeight+(controls and 27 or 0)+(targetActive and 27 or 0))
end
function M.render(ui,context)
    if context.live then return renderLive(ui,context) end
    local function set(id,field,value)
        ui.setAttribute(M.id(context.seat,id,context.live),field,value)
    end
    set("ResourceTracker","height",context.expanded and "140" or "35")
    set("ResourceTrackerDetail","active",context.expanded and "true" or "false")
    set("CombatEnemyPanel","active",context.expanded and (not context.basicRead or (context.combatRead and context.combatPreview~=nil)) and "true" or "false")
    if context.combatRead then
        local preview=context.combatPreview
        local multi=preview and preview.multi==true
        local damage=preview and preview.damagePreview
        local mode=damage and preview.damageMode
        local locked=preview and preview.locked==true
        local invalid=preview and preview.lockInvalid==true
        local targetActive=(mode and not locked) or (multi and not mode and not invalid)
        local controls=damage~=nil or multi
        local display=mode and damage.text or preview and preview.text or ""
        if locked then display=(invalid and "LOCKED / DEFENSE CHANGED\n" or "LOCKED / Attack only\n")..display end
        set("ProbeCombatText","text",display)
        set("ProbeCombatText","height",controls and "73" or "120")
        set("ProbeCombatText","rectAlignment",controls and "UpperCenter" or "MiddleCenter")
        set("ProbeTarget","active",targetActive and "true" or "false")
        set("ProbeTarget","interactable",((mode and not locked and #damage.candidates>0) or (not mode and multi and #(locked and preview.attackRows or preview.rows)>0)) and "true" or "false")
        set("ProbeTarget","text",mode and damage.unitLabel or multi and preview.targetLabel or "")
        set("ProbeTarget","tooltip",mode and "Left: add/remove Unit / Right: next Unit" or "Left: cycle destination / Right: next resource")
        set("ProbeEnemy","active",targetActive and "true" or "false")
        set("ProbeEnemy","text",mode and "Next attack" or multi and preview.enemyLabel or "")
        set("ProbeEnemy","tooltip",mode and "Left: next attack / Right: previous attack" or "Left: next enemy / Right: previous enemy")
        set("ProbeGroup","active",(locked or mode or multi) and "true" or "false")
        set("ProbeGroup","interactable",(locked or (mode and preview.canLock) or (multi and not mode)) and "true" or "false")
        set("ProbeDamage","active",damage and "true" or "false")
        set("ProbeDamage","text",mode and "Combat" or "Damage")
        set("ProbeGroup","text",locked and "Reset (R)" or mode and "Lock draft" or multi and preview.groupLabel or "")
        set("ProbeGroup","tooltip",locked and "Right click: reset experimental lock (no actual wounds)" or mode and (preview.lockReason or "Freeze current defense draft; no wounds delivered") or "Left: toggle focused enemy in group / Right: clear group")
        set("ProbeCombatText","fontSize",(locked or mode or multi and preview.group) and "12" or "14")
    end
    set("Canary","active",context.expanded and "true" or "false")
    if context.basicRead then
        set("resourceTrackerText","text",(context.live and "My Board - Planning" or "Seat "..context.seat.." / "..tostring(context.hero or "Unused")))
        if not context.live then
            set("MoveCostHeader","active","false")
            set("MoveCosts","active","false")
            set("ResourceTrackerAddRow","active","false")
        end
        set("Canary","height","48")
        set("Canary","text",context.readingText or "Click Move to read mat")
        set("MovemAmountPlainText","text","Move : "..context.move..(context.live and "" or "  (read "..tostring(context.readCount or 0)..")"))
        if context.choiceControls then
            set("ProbeChoice","active",context.expanded and "true" or "false")
            set("ProbeChoice","interactable",context.choiceGUID and "true" or "false")
            set("ProbeChoice","text",context.choiceLabel or "No resource choices")
        end
    else
        set("MovemAmountPlainText","text","Move : "..context.move)
    end
end
-- Reapply known values and active states once the rebuilt UI is ready.
function M.initialize(ui,context)
    if context.live then return renderLive(ui,context) end
    local function set(id,field,value) ui.setAttribute(M.id(context.seat,id,context.live),field,value) end
    for _,id in ipairs({"ResourceTracker","DisplayResourceTrackerDetails","resourceTrackerText",
        "MovemAmountPlainRow","MovemAmountPlainAdjust","MovemAmountPlainText"}) do
        set(id,"active","true")
    end
    set("resourceTrackerText","text","Seat "..context.seat.." probe")
    if not context.combatRead then
        for _,id in ipairs({"CombatEnemyRow1","CombatEnemyRow1Name","CombatEnemyRow1Armour"}) do set(id,"active","true") end
        set("CombatEnemyRow1Name","text","Probe seat "..context.seat)
        set("CombatEnemyRow1Armour","text",tostring(context.seat+2))
    end
    M.render(ui,context)
end
-- These IDs are preallocated in UI/MultiplayerCalculator.xml.
local liveIds={"ViewSwitch","ViewSwitchText","ResourceTracker","ResourceTrackerDetail","DisplayResourceTrackerDetails",
    "DisplayResourceTrackerDetailsImage","resourceTrackerText","Canary",
    "CombatEnemyPanel","ProbeCombatText","DraftControls","ProbeTarget","ProbeEnemy","ProbeGroup","ProbeDamage"}
for _,family in ipairs(liveFamilies) do
    local prefix=family[1]
    liveIds[#liveIds+1]=prefix.."AmountPlainRow"
    liveIds[#liveIds+1]=prefix.."AmountPlainText"
    if prefix=="Siege" or prefix=="Range" or prefix=="Block" or prefix=="Attac" then
        liveIds[#liveIds+1]=prefix.."SingleElement"
        for _,element in ipairs(liveElements) do
            liveIds[#liveIds+1]=prefix.."Amount"..element[1].."Row"
            liveIds[#liveIds+1]=prefix.."Amount"..element[1].."Text"
        end
    end
end
for _,key in ipairs(liveColumns) do liveIds[#liveIds+1]="Header"..key end
for n=1,6 do
    liveIds[#liveIds+1]="EnemyRow"..n
    for _,key in ipairs(liveColumns) do liveIds[#liveIds+1]="EnemyRow"..n..key end
end
function M.liveVisibility(ui,seat,context)
    local function set(id,field,value) ui.setAttribute(M.id(seat,id,true),field,value) end
    local color=context and context.color or "Black"
    for _,id in ipairs(liveIds) do set(id,"visibility",color) end
    set("ViewSwitch","active",context and context.canSwitch and "true" or "false")
    set("ViewSwitchText","text",context and context.view=="current" and "View My Board" or "View Current Turn")
    if context then M.switchPosition(ui,context) end
    set("ResourceTracker","active",context and context.visible and "true" or "false")
    if not context or not context.visible then set("CombatEnemyPanel","active","false") end
end
return M
