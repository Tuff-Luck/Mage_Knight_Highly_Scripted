-- Run from repo root: lua5.2 tools/test-basic-read-probe.lua
local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/BasicRead.lua"))()
local physical={readyForXZ=function(o) return not o.moving end,
    cardPosture=function(o) return o.posture or "upright" end,
    isMana=function(o) return o.type=="Dice" end,
    isOtherEffect=function(o) return o.type=="Skill" end}
local function card(guid,posture,faceDown)
    return {guid=guid,type="Card",posture=posture,is_face_down=faceDown}
end
local catalog={march={cardType="Starting",resourceKey="march"},
    rage={cardType="Starting",resourceKey="rage"},
    block={cardType="Starting",resourceKey="block"},
    complex={cardType="Advanced Action",resourceKey="complex"},
    spell={cardType="Spell",resourceKey="spell"}}
local rules={march={normal={move=2},powered={move=4}},
    rage={normalChoices={{attack=2},{block=2}},powered={attack=4}},
    block={normal={block=2}},
    complex={normal={attack=2},requiredLink={mode="discard"}},
    spell={normal={attack=5}}}
local a=M.scan({card("march"),card("rage"),card("rage")},catalog,rules,physical)
local b=M.scan({card("block"),card("march","sideways")},catalog,rules,physical)
assert(a.recognized==2 and a.totals.move==2 and a.totals.attack==2)
assert(b.recognized==2 and b.totals.move==1 and b.totals.block==2 and b.totals.attack==nil)
assert(a.totals.block==nil and rules.rage.normalChoices[1].attack==2)
local c=M.scan({card("complex"),card("spell"),card("rage","discard"),card("block",nil,true),
    {guid="mana",type="Dice"},{guid="skill",type="Skill"}},catalog,rules,physical)
assert(c.recognized==0 and c.unsupported==3 and c.hasMana and next(c.totals)==nil)
assert(M.summary(c):find("mana ignored",1,true))
assert(M.scan({},catalog,rules,physical).recognized==0)
local moving=card("march") moving.moving=true
assert(M.scan({moving},catalog,rules,physical).unsettled)
print("Basic read-only card recognition probe passed")
