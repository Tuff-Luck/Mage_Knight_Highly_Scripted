-- Bounded read-only sideways Skill links. Reuses production overlap,
-- replacement values and Universal Power payment logic.
local factory=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.SkillLinks")
local M={}
function M.allowed(rule)
    if type(rule)~="table" then return false end
    for key in pairs(rule) do if key~="linkedCard" then return false end end
    local spec=rule.linkedCard
    if type(spec)~="table" or spec.requiresCirculation or spec.posture~="sideways"
        or (spec.targetKind~="card" and spec.targetKind~="wound") then return false end
    local side=spec.sideways
    if type(side)~="table" or type(side.value)~="number" then return false end
    for key in pairs(side) do
        if key~="value" and key~="faceDownValue" and key~="cardTypeValues"
            and key~="manaRequired" and key~="matchingManaValue" then return false end
    end
    return true
end
function M.new(choices,day,physical,rules)
    local function kind(obj) return physical.resourceObjectKind(obj) end
    local function allowedSkill(obj) return kind(obj)=="skill" and M.allowed(rules[obj.guid]) end
    local function inside(obj,area)
        local pos=obj.getPosition()
        return math.abs(pos[1]-area.x)<area.halfX and math.abs(pos[3]-area.z)<area.halfZ
    end
    local engine=factory({
        trackerPrivate={},resourceCardsGoldAllowed=function() return day end,
        resourceCardsBlackAllowed=function() return not day end,
        currentChoice=choices.choose,skillChoicesForCurrentTurn=function(rule) return rule.choices end,
        manaColor=physical.manaColor,resourceObjectKind=kind,cardPosture=physical.cardPosture,
        overlapArea=physical.overlapArea,manaInsideFootprint=inside,
        matchesCardMana=function() return false end -- conversion path not invoked
    })
    return allowedSkill,function(objects,catalog,assigned)
        local skills,targets,mana,footprints,placements,seen={},{},{},{},{},{}
        for _,obj in ipairs(objects or {}) do
            if not seen[obj.guid] and physical.readyForXZ(obj) then
                seen[obj.guid]=true
                local k=kind(obj)
                if allowedSkill(obj) then
                    skills[#skills+1]=obj
                    footprints[obj.guid]=physical.footprint(obj)
                elseif obj.type=="Card" and obj.is_face_down~=true and physical.cardPosture(obj)=="sideways" then
                    local data=catalog[obj.guid]
                    if k=="wound" or (k=="card" and data~=nil and data.resourceTracked~=false
                        and (data.cardType=="Starting" or data.cardType=="Advanced Action" or data.cardType=="Spell")) then
                        targets[#targets+1]=obj
                        footprints[obj.guid]=physical.footprint(obj)
                    end
                elseif physical.manaColor(obj)~=nil then
                    mana[#mana+1]=obj
                    placements[obj.guid]="play"
                end
            end
        end
        table.sort(mana,function(a,b) return a.guid<b.guid end)
        local byTarget,bySkill,byMana=engine.resolveSkillCardLinks(skills,targets,footprints,mana,placements,assigned or {})
        return {byTarget=byTarget,bySkill=bySkill,byMana=byMana}
    end
end
return M
