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
return M
