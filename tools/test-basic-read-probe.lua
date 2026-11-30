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
assert(#a.observed==2 and a.observed[2].resources.attack==2)
assert(M.summary(a):find("A 2",1,true),"Displayed summary agrees with card totals")
assert(b.recognized==2 and b.totals.move==1 and b.totals.block==2 and b.totals.attack==nil)
assert(a.totals.block==nil and rules.rage.normalChoices[1].attack==2)
local c=M.scan({card("complex"),card("spell"),card("rage","discard"),card("block",nil,true),
    {guid="mana",type="Dice"},{guid="skill",type="Skill"}},catalog,rules,physical)
assert(c.recognized==0 and c.unsupported==3 and c.hasMana and next(c.totals)==nil)
assert(M.summary(c):find("mana ignored",1,true))
assert(M.scan({},catalog,rules,physical).recognized==0)
local moving=card("march") moving.moving=true
assert(M.scan({moving},catalog,rules,physical).unsettled)
local heroes,dummySeats=M.heroSeats({{seatPos=2,mage="Tovak"},{seatPos=4,mage="Goldyx"},
    {seatPos=3,mage="Krang"}}, "Goldyx", function(i) return ({"White","Black","Orange"})[i] end)
assert(heroes[2].mage=="Tovak" and heroes[3].mage=="Krang")
assert(heroes[4]==nil and dummySeats[4],"A dummy occupying physical seat 4 must be excluded")
assert(heroes[1]==nil)
local accumulated=M.scan({card("march"),card("march2"),card("rage"),card("rage2")},
    {march=catalog.march,march2=catalog.march,rage=catalog.rage,rage2=catalog.rage},rules,physical)
assert(accumulated.totals.move==4 and accumulated.totals.attack==4)
assert(#accumulated.observed==4 and M.summary(accumulated):find("A 4",1,true))
assert(accumulated.observed[3].resources.attack==2 and accumulated.observed[4].resources.attack==2)
assert(M.familyTotal(accumulated,"attack")==4 and M.familyTotal(accumulated,"healing")==0)
local invalid=M.scan({card("rage")},catalog,{rage={normal={attack=io.stdout}}},physical)
assert(invalid.recognized==0 and invalid.unsupported==1,"Non-numeric printed amounts must not enter totals")
print("Basic read-only card recognition probe passed")
