-- Physical planning controls. Distinct IDs, per-seat draft data and no
-- production assignment/choice callbacks. Preserve all unrelated object UI.
local M={}
local prefix="MKPlanning_"
local enemyCallback="resourceTrackerExperimentEnemyClicked"
local function seatPrefix(seat) return prefix..seat.."_" end
function M.id(seat,guid,action)
    return seatPrefix(seat)..guid.."_"..action
end
function M.parse(id)
    if type(id)~="string" then return nil end
    local seat,guid,action=id:match("^"..prefix.."(%d+)_([%da-fA-F]+)_(.+)$")
    return tonumber(seat),guid,action
end
local function enabled(context)
    return context.live and context.visible and context.expanded and context.ready
end
local function defenceLocked(context)
    return context.phaseLock~=nil or context.coopCommitStatus~=nil or context.coopCommitPending
end
function M.choice(context,guid)
    if context.coopCommitPending or context.coopCommitStatus=="rewind" then return nil end
    for _,row in ipairs(context.choiceRows or {}) do
        if row.guid==guid and (not defenceLocked(context) or
            (context.coopCommitStatus=="complete" and (row.lateUnit or row.lateCard))) then return row end
    end
end
function M.targetRows(context)
    local preview=context.combatPreview
    if not preview or (preview.deferred and not preview.targetOnly) or preview.lockInvalid or preview.damageMode then return {} end
    if context.coopCommitPending or context.coopCommitStatus=="rewind" then return {} end
    if context.coopCommitStatus=="complete" then return preview.attackRows or {} end
    return (preview.locked and preview.attackRows or preview.rows) or {}
end
function M.target(context,guid,family)
    for _,row in ipairs(M.targetRows(context)) do
        if row.guid==guid and row.family==family then return row end
    end
end
function M.cycleAttackSlot(context,guid,family,button)
    if defenceLocked(context) or (button~="-1" and button~="-2") then return false end
    local row=M.target(context,guid,family)
    if not row or not row.target or not row.slotSignature or #(row.attackSlots or {})<2 then return false end
    local current=1
    for i,option in ipairs(row.attackSlots) do if option.index==row.attackSlot then current=i break end end
    local nextIndex=(current-1+(button=="-1" and 1 or -1))%#row.attackSlots+1
    local draft=context.combatDraft
    draft.attackSlots=draft.attackSlots or {}
    draft.attackSlots[row.key]={enemy=row.target.enemy,signature=row.slotSignature,index=row.attackSlots[nextIndex].index}
    context.pendingTarget=nil
    return true
end
function M.select(context,guid,key)
    local row=M.choice(context,guid)
    if not row or row.lateUnit or row.lateCard then return false end
    for _,option in ipairs(row.options) do
        if option.key==key then
            local selected=context.selections[guid] or {}
            if row.sideways then selected.sideways=key else selected.effect=key end
            context.selections[guid]=selected
            for key in pairs(context.combatDraft and context.combatDraft.attackSlots or {}) do
                if key:sub(1,#guid+1)==guid.."#" then context.combatDraft.attackSlots[key]=nil end
            end
            context.openChoice=nil
            context.pendingTarget=nil
            return true
        end
    end
    return false
end
function M.beginTarget(context,guid,family,button)
    local row=M.target(context,guid,family)
    if not row or (button~="-1" and button~="-2") then return false end
    local ranged=family=="ranged" or family=="siege"
    if context.coopCommitStatus=="complete" then
        if family~="attack" and not ranged then return false end
        -- A committed source always has a verified destination. Right click
        -- cancels target selection, rather than clearing saved attack intent.
        if button=="-2" then context.pendingTarget=nil return true end
        local possible=false
        for _,option in ipairs(row.options) do
            if option.enemy and option.phase=="attack" then possible=true break end
        end
        if not possible then return false end
        local pending=context.pendingTarget
        if pending and pending.guid==guid and pending.family==family then context.pendingTarget=nil
        else context.pendingTarget={guid=guid,family=family,phase="attack"} end
        context.openChoice=nil
        return true
    end
    if button=="-2" and not ranged then
        context.combatDraft.assignments[row.key]=nil
        if context.combatDraft.attackSlots then context.combatDraft.attackSlots[row.key]=nil end
        context.pendingTarget=nil
        return true
    end
    local phase=ranged and ((button=="-2" or context.phaseLock) and "attack" or "range") or family
    local possible=false
    for _,option in ipairs(row.options) do
        if option.enemy and option.phase==phase then possible=true break end
    end
    if not possible then return false end
    local pending=context.pendingTarget
    if pending and pending.guid==guid and pending.family==family and pending.phase==phase then
        context.pendingTarget=nil
    else
        context.pendingTarget={guid=guid,family=family,phase=phase}
    end
    context.openChoice=nil
    return true
end
function M.pendingRow(context)
    local pending=context.pendingTarget
    local row=pending and M.target(context,pending.guid,pending.family)
    if row then
        for _,option in ipairs(row.options) do
            if option.enemy and option.phase==pending.phase then return row,pending end
        end
    end
    context.pendingTarget=nil
end
function M.finishTarget(context,guid,alt)
    local row,pending=M.pendingRow(context)
    if not row then return false end
    for _,option in ipairs(row.options) do
        if option.enemy==guid and option.phase==pending.phase then
            local draft=context.combatDraft
            if draft.attackSlots then draft.attackSlots[row.key]=nil end
            draft.manualMelee=draft.manualMelee or {}
            if context.coopCommitStatus=="complete" then
                -- Same target is idempotent; alternate click cancels.
                if not alt then
                    draft.assignments[row.key]=option.key
                    draft.manualMelee[row.key]=row.family=="ranged" or row.family=="siege" or nil
                end
            elseif alt or draft.assignments[row.key]==option.key then
                draft.assignments[row.key]=nil
                draft.manualMelee[row.key]=nil
            else
                draft.assignments[row.key]=option.key
                draft.manualMelee[row.key]=((row.family=="ranged" or row.family=="siege") and option.phase=="attack") or nil
            end
            context.pendingTarget=nil
            return true
        end
    end
    return false
end
local function optionIcon(option)
    local key=option.key:lower()
    local label=(option.label or ""):lower()
    for _,family in ipairs({"siege","ranged","block","attack","influence","healing","move"}) do
        if key:find(family,1,true) or label:find(family,1,true) then
            local elemental=key.." "..label
            local fire=elemental:find("fire",1,true)~=nil
            local ice=elemental:find("ice",1,true)~=nil
            local cold=elemental:find("cold",1,true)~=nil
            return family, (fire and (ice or cold)) and "IF" or fire and "F" or ice and "I" or nil
        end
    end
    return nil
end
local function removeNative(obj)
    local indexes={}
    for _,button in ipairs(obj.getButtons() or {}) do
        if button.click_function==enemyCallback then indexes[#indexes+1]=button.index end
    end
    table.sort(indexes,function(a,b) return a>b end)
    for _,index in ipairs(indexes) do obj.removeButton(index) end
end
local function removeObject(guid,seat,deps)
    local obj=deps.getObject(guid)
    if obj and obj.UI then deps.removePrefixes(obj,{seatPrefix(seat)}) end
end
function M.clear(context,deps)
    for guid in pairs(context.planningControlObjects or {}) do removeObject(guid,context.seat,deps) end
    for guid in pairs(context.planningEnemyObjects or {}) do
        local obj=deps.getObject(guid)
        if obj then removeNative(obj) end
    end
    context.planningControlObjects={}
    context.planningEnemyObjects={}
    context.pendingTarget=nil
    context.openChoice=nil
end
-- Clear serialized draft-only controls on multiplayer reload, without touching
-- ordinary object controls. One load-time pass, not part of the scan loop.
function M.cleanupSaved(objects,deps)
    for _,obj in ipairs(objects or {}) do
        if obj.UI then deps.removePrefixes(obj,{prefix}) end
        if obj.getButtons then removeNative(obj) end
    end
end
local function addButton(nodes,context,obj,spec,x,y,rotation,depth,scale,deps,blocked)
    local icon=spec.icon and deps.icon(spec.icon)
    if icon and blocked[icon.name] then icon=nil end
    local a={id=M.id(context.seat,obj.guid,spec.action),
        onClick="global/resourceTrackerExperimentObjectClicked",
        position=x.." "..y.." "..depth,rotation=rotation,width="90",height="90",scale=scale,
        colors=spec.active and "#387D30|#4CA940|#387D30|#387D30" or "#454D5D|#69798E|#444C63|#454D5D",
        fontSize=spec.fallback and #spec.fallback>3 and "30" or "55",textColor="#FFFFFF",textAlignment="MiddleCenter"}
    local node={tag="Button",attributes=a,value=icon and "" or (spec.fallback or "?")}
    if icon then
        node.children={{tag="Image",attributes={image=icon.name,width=82,height=82,
            preserveAspect="true",raycastTarget="false",color="#FFFFFF"}}}
        if spec.mark then
            node.children[#node.children+1]={tag="Text",attributes={text=spec.mark,width=82,height=82,
                alignment="MiddleCenter",fontSize=#spec.mark>2 and 32 or 62,fontStyle="Bold",color=spec.mark=="I" and "#68BEFF" or "#FF564A",
                outline="#1C1514",outlineSize="2 -2",raycastTarget="false"}}
        end
    end
    nodes[#nodes+1]=node
end
local function renderObject(context,obj,specs,deps)
    local old=deps.xml(obj.UI)
    local nodes={}
    local p=seatPrefix(context.seat)
    for _,node in ipairs(old) do
        local id=node.attributes and node.attributes.id
        if type(id)~="string" or id:sub(1,#p)~=p then nodes[#nodes+1]=node end
    end
    local categories={}
    for _,spec in ipairs(specs) do if spec.icon then categories[#categories+1]=spec.icon end end
    local assets,blocked=deps.assets(obj.UI,categories)
    blocked=blocked or {}
    local posture=deps.posture(obj)
    local rotation=posture=="sideways" and ((obj.getRotation()[2]%360<180) and "0 0 90" or "0 0 270") or "0 0 180"
    local skill=deps.kind(obj)=="skill"
    if obj.is_face_down then rotation="0 180 180" end
    local depth=skill and (obj.is_face_down and "12" or "-12") or "-35"
    local scale=skill and "0.58 0.58" or "0.25 0.25"
    local spacing=skill and 65 or 44
    for i,spec in ipairs(specs) do
        local x=((#specs+1)/2-i)*spacing
        addButton(nodes,context,obj,spec,x,skill and 0 or -12,rotation,depth,scale,deps,blocked)
    end
    if assets or not deps.same(old,nodes) then deps.setXml(obj.UI,nodes,assets) end
end
function M.sync(context,deps)
    if not enabled(context) then M.clear(context,deps) return end
    if context.openChoice and not M.choice(context,context.openChoice) then context.openChoice=nil end
    local desired={}
    local function add(guid,spec)
        desired[guid]=desired[guid] or {}
        desired[guid][#desired[guid]+1]=spec
    end
    if not defenceLocked(context) or context.coopCommitStatus=="complete" then
        for _,row in ipairs(context.choiceRows or {}) do
            if M.choice(context,row.guid) then
            local expanded=context.openChoice==row.guid
            local hasSelected=false
            for _,option in ipairs(row.options) do if option.key==row.selected then hasSelected=true break end end
            for i,option in ipairs(row.options) do
                local selected=option.key==row.selected
                if expanded or selected or (not hasSelected and i==1) then
                    local icon,mark=optionIcon(option)
                    local choiceMark=option.mark or (option.all and "All") or mark
                    add(row.guid,{action=expanded and "choose_"..option.key or "options",icon=icon,mark=choiceMark,
                        active=selected,fallback=choiceMark or (option.label or "?"):sub(1,2)})
                end
            end
            end
        end
    end
    if not defenceLocked(context) then
        for guid in pairs(context.moveRoleControls or {}) do
            if context.openChoice~=guid then
                local combat=context.moveRoles[guid]=="combat"
                add(guid,{action="moveRole",fallback=combat and "CM" or "M",active=combat})
            end
        end
    end
    if not defenceLocked(context) then
        for guid in pairs(context.influenceRoleControls or {}) do
            if context.openChoice~=guid then
                local combat=context.influenceRoles[guid]=="combat"
                add(guid,{action="influenceRole",fallback=combat and "CI" or "I",active=combat})
            end
        end
    end
    local row,pending=M.pendingRow(context)
    for _,target in ipairs(M.targetRows(context)) do
        if not target.hideControl and context.openChoice~=target.guid and #(target.options or {})>1 then
            local split=target.family:match("^effect(%d+)$")
            local effectMark=split and ("E"..split) or target.family=="effect" and "E" or nil
            add(target.guid,{action="target_"..target.family,icon="target",
                mark=effectMark,fallback=effectMark or "+",
                active=pending and pending.guid==target.guid and pending.family==target.family})
            if not defenceLocked(context) and #(target.attackSlots or {})>1 then
                local label="A"..tostring(target.attackSlot or "?")
                add(target.guid,{action="slot_"..target.family,fallback=label})
            end
        end
    end
    local prior=context.planningControlObjects or {}
    local now={}
    for guid,specs in pairs(desired) do
        local obj=deps.getObject(guid)
        if obj and obj.UI and deps.ready(obj) then
            renderObject(context,obj,specs,deps)
            now[guid]=true
        end
    end
    for guid in pairs(prior) do if not now[guid] then removeObject(guid,context.seat,deps) end end
    context.planningControlObjects=now
    local enemies={}
    if row then
        for _,option in ipairs(row.options) do
            local guid=option.enemy
            if guid and option.phase==pending.phase and not guid:find("^group:") then
                local obj=deps.getObject(guid)
                if obj and deps.ready(obj) then
                    enemies[guid]=true
                    local present=false
                    for _,button in ipairs(obj.getButtons() or {}) do
                        if button.click_function==enemyCallback then present=true break end
                    end
                    if not present then
                        local bounds=obj.getBounds()
                        local scale=obj.getScale()
                        local size=(bounds and bounds.size and bounds.size[1] or 1.5)/((scale and scale.x) or 1)*500
                        obj.createButton({click_function=enemyCallback,function_owner=deps.owner,
                            label="",position={0,0.25,0},rotation={0,0,0},width=size,height=size,color={0,0,0,0}})
                    end
                end
            end
        end
    end
    for guid in pairs(context.planningEnemyObjects or {}) do
        if not enemies[guid] then
            local obj=deps.getObject(guid)
            if obj then removeNative(obj) end
        end
    end
    context.planningEnemyObjects=enemies
end
return M
