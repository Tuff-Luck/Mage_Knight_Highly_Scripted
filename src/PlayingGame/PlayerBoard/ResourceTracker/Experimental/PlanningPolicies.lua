-- Opt-in read-only policy adapter. Reuse production choice and payment
-- helpers; never call ScanPayments.resolve (which writes play history).
local payments=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
local choicesFactory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.ResourceChoices")
local M={}
local sideways={{move=1},{block=1},{attack=1},{influence=1}}
function M.newChoices(selections,posture)
    local choices=choicesFactory({},function() return selections end,{},posture)
    return {
        options=function(rule,powered,side)
            if side then return sideways end
            return choices.sideChoices(rule,powered)
        end,
        category=choices.choiceCategory,
        choose=choices.currentChoice,
        effect=function(guid,rule,powered,side)
            local options=side and sideways or choices.sideChoices(rule,powered)
            if options~=nil and #options>0 then return choices.currentChoice(guid,powered,options,side) end
            if side then return nil end
            if powered then return rule.powered end
            return rule.normal
        end
    }
end
-- Supported ordinary payments remain available even when another effect on
-- the mat is unsupported. Reserve only overlapping uncertain payments.
function M.powered(objects,catalog,rules,physical,day,simpleRule,allowSpells,passiveSkill,linkedSkill)
    local cards,footprints,mana,powered,assigned={},{},{},{},{}
    local unresolved={}
    local deferred=false
    local spellMana,cast={},{}
    local function add(obj,blocked)
        cards[#cards+1]=obj
        footprints[obj.guid]=physical.footprint(obj)
        if blocked then unresolved[obj.guid]=true end
    end
    for _,obj in ipairs(objects or {}) do
        if obj.type=="Card" and obj.is_face_down~=true then
            local kind=physical.resourceObjectKind and physical.resourceObjectKind(obj)
            local data=catalog[obj.guid]
            if kind~="wound" and not (data and (data.resourceAlwaysNeutral or data.resourceTracked==false)) then
                if not physical.readyForXZ(obj) then add(obj,true)
                elseif physical.cardPosture(obj)=="upright" then
                    local rule=data~=nil and rules[data.resourceKey] or nil
                    local ordinary=data~=nil and (data.cardType=="Starting" or data.cardType=="Advanced Action"
                        or (allowSpells and data.cardType=="Spell"))
                    add(obj,not (ordinary and simpleRule(rule)))
                end
            end
        elseif physical.isOtherEffect(obj) then
            if not ((passiveSkill and passiveSkill(obj)) or (linkedSkill and linkedSkill(obj)))
                or not physical.readyForXZ(obj) then add(obj,true) end
        elseif physical.readyForXZ(obj) then
            local color=physical.manaColor(obj)
            if color~=nil then mana[#mana+1]={object=obj,color=color} end
        end
    end
    table.sort(mana,function(a,b) return a.object.guid<b.object.guid end)
    local seen={}
    for _,entry in ipairs(mana) do
        local obj,color=entry.object,entry.color
        if not seen[obj.guid] then
            seen[obj.guid]=true
            local best=payments.bestManaCard(obj,cards,footprints,function(card)
                if unresolved[card.guid] then return true end
                if color=="Black" then return allowSpells and not day and catalog[card.guid].cardType=="Spell" end
                if color~="Red" and color~="Blue" and color~="Green" and color~="White" and color~="Gold" then return false end
                local colors=catalog[card.guid].color
                if type(colors)=="string" then return payments.basicPayment(color,colors,day) end
                for _,required in ipairs(type(colors)=="table" and colors or {}) do
                    if payments.basicPayment(color,required,day) then return true end
                end
                return false
            end)
            if best~=nil and unresolved[best.guid] then
                deferred=true
            elseif best~=nil then
                if catalog[best.guid].cardType=="Spell" then
                    local candidates=spellMana[best.guid] or {}
                    candidates[#candidates+1]={guid=obj.guid,color=color}
                    spellMana[best.guid]=candidates
                else powered[best.guid]=true end
                assigned[obj.guid]=best.guid
            end
        end
    end
    for guid,candidates in pairs(spellMana) do
        local paid,strong=payments.ordinarySpellRoles(candidates,not day)
        cast[guid]=paid==true
        powered[guid]=strong==true
    end
    return powered,assigned,deferred,cast
end
return M
