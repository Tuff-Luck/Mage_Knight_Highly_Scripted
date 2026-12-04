-- Read-only adapter for the production Skill evaluator. Admit only rules
-- whose result does not require a target, unit activation or paid action.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.SkillEffects")
local M={}
local allowed={normal=true,day=true,night=true,flipped=true,choices=true,inventoryDistinctColors=true}
local keys={move=true,attack=true,block=true,influence=true,healing=true,ranged=true,siege=true}
for _,family in ipairs({"attack","block","ranged","siege"}) do
    for _,suffix in ipairs({"Fire","Ice","ColdFire","Psychic"}) do keys[family..suffix]=true end
end
local presentation={key=true,icon=true,iconOverlay=true,iconOverlayColor=true}
local function amounts(effect)
    if type(effect)~="table" then return false,{} end
    local out,found={},false
    for key,value in pairs(effect) do
        if keys[key] and type(value)=="number" and value>=0 then out[key]=value found=true
        elseif not presentation[key] then return false,{} end
    end
    return found,out
end
function M.allowed(rule,allowUnits)
    if type(rule)~="table" then return false end
    for key in pairs(rule) do
        if not allowed[key] and not (allowUnits and key=="unitCondition") then return false end
    end
    -- Exclude entire choices with unresolved non-resource effects.
    for _,effect in ipairs(rule.choices or {}) do
        if not amounts(effect) then return false end
        -- Explicit non-resource choice IDs such as boost can declare
        -- unobserved conditions (e.g. On Her Own's no-recruitment bonus).
        -- Admit only ordinary resource and elemental selection keys.
        local key=effect.key
        if key~=nil and not keys[key] and key~="fire" and key~="ice"
            and key~="coldFire" and key~="fireAttack" and key~="iceAttack"
            and key~="fireBlock" and key~="iceBlock" and key~="fireSiege" and key~="iceSiege" then
            return false
        end
    end
    return true
end
function M.inventory(objects,playMembers,isCrystal,colorOf)
    local counts,seen={},{}
    for _,obj in ipairs(objects or {}) do
        if not playMembers[obj.guid] and not seen[obj.guid] and isCrystal(obj) then
            seen[obj.guid]=true
            local color=colorOf(obj)
            if color~=nil then counts[color]=(counts[color] or 0)+1 end
        end
    end
    return counts
end
function M.new(choices,day,inventory,unitState)
    local engine=factory({
        skillChoicesForCurrentTurn=function(rule) return rule.choices end,
        chosenEffect=choices.choose,
        skillUsesDayStrength=function() return day end,
        effectHasTrackedResource=function(effect) return amounts(effect) end
    })
    return function(obj,rule)
        if not M.allowed(rule,unitState~=nil) then return false,{},nil end
        local record=engine(obj,nil,unitState,inventory)
        local accepted,resources=amounts(record.resources)
        -- A known empty flipped side is a valid zero-resource result.
        if type(record.resources)=="table" and next(record.resources)==nil then accepted=true end
        local row=nil
        if rule.choices and #rule.choices>1 then
            local _,selected=choices.choose(obj.guid,false,rule.choices)
            row={guid=obj.guid,name=obj.getName(),kind="skill",selected=selected,
                faceDown=obj.is_face_down==true,options={}}
            for _,effect in ipairs(rule.choices) do
                local ok,values=amounts(effect)
                local category=choices.category(effect)
                if ok and type(category)=="string" then
                    local labels={}
                    for key,value in pairs(values) do
                        labels[#labels+1]=key:sub(1,1):upper()..key:sub(2).." "..value
                    end
                    table.sort(labels)
                    row.options[#row.options+1]={key=category,label=table.concat(labels,"+")}
                end
            end
        end
        return accepted,resources,row
    end
end
-- Independent new offensive Turn Skills, without any linked, flipped,
-- interactive or target-dependent effects. The live owner and footprint
-- checks are supplied by the coordinator, not inferred from Skill art.
function M.lateSources(lock,objects,rules,day,available)
    local out={}
    if not lock or type(lock.coopPreDamageObjects)~="table" then return out end
    local targets={}
    for guid in pairs(require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CommittedDestinations").resolve(lock)) do
        targets[#targets+1]=guid
    end
    table.sort(targets)
    if not targets[1] then return out end
    for _,obj in ipairs(objects or {}) do
        local guid=obj.guid
        local rule=rules[guid]
        if not lock.coopPreDamageObjects[guid] and not (lock.objectKeys or {})[guid]
            and not (lock.sourceKeys or {})[guid] and not (lock.spentRange or {})[guid]
            and not obj.is_face_down and type(rule)=="table" and available(obj) then
            local valid=true
            for key in pairs(rule) do
                if key~="normal" and key~="day" and key~="night" then valid=false break end
            end
            local effect=(day and rule.day or rule.night) or rule.normal
            local family,total,resources=nil,0,{}
            for key,value in pairs(type(effect)=="table" and effect or {}) do
                local f=type(key)=="string" and (key:match("^(attack)") or key:match("^(ranged)") or key:match("^(siege)"))
                if not f or not keys[key] or type(value)~="number" or value<0
                    or (family and family~=f) then valid=false break end
                if value>0 then family=f total=total+value resources[key]=value end
            end
            if valid and family and total>0 then
                out[guid]={source={guid=guid,key=guid,kind="skill",name=obj.getName(),
                    resources=resources,[family]=total},family=family,target=targets[1]}
            end
        end
    end
    return out
end
function M.liveLateSources(lock,state,index,zone,physical)
    if not zone or not state or not index then return {} end
    local objects=zone.getObjects()
    return M.lateSources(lock,objects,skillResourceDefinitions or {},state.dayRound==true,function(obj)
        local details=(skillTokens or {})[obj.guid]
        if not details or details.skillType~="Turn" or not physical.readyForXZ(obj)
            or not physical.zoneFootprintContainsXZ(obj,zone)
            or not coopCompSkillOwnedAreaPlayer
            or coopCompSkillOwnedAreaPlayer((state.mageSkills or {})[obj.guid])~=index
            or (state.doingTheRounds or {})[obj.guid] then return false end
        local footprint=physical.footprint(obj)
        for _,other in ipairs(objects) do
            if other.guid~=obj.guid and (other.type=="Card" or other.type=="Dice"
                or physical.manaColor(other)~=nil or (skillTokens or {})[other.guid])
                and physical.overlaps(footprint,physical.footprint(other)) then return false end
        end
        return true
    end)
end
return M
