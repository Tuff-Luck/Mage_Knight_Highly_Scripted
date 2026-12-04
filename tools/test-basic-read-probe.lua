package.path="src/?.lua;"..package.path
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
    rage={normalChoices={{attack=2},{block=2}},powered={attack=4},normalPartial=true},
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
-- Execute the actual catalog definitions, rather than approximating them
-- in a fixture. Load just the static resource table, without global setup.
local f=assert(io.open("src/Data.lua","r"))
local source=f:read("*a")
f:close()
local first=assert(source:find("cardResourceDefinitions={",1,true))
-- Capture the table up to its closing top-level brace.
local tail=source:sub(first)
local finish=assert(tail:find("\n}",1,true))
local env={}
assert(load(tail:sub(1,finish+1),"Real card resource catalog","t",env))()
local actual=M.scan({card("rage"),card("determination")},
    {rage=catalog.rage,determination={cardType="Starting",resourceKey="determination"}},
    env.cardResourceDefinitions,physical)
assert(actual.recognized==2 and actual.unsupported==0 and actual.totals.attack==4)
assert(M.summary(actual):find("A 4",1,true))
local mixed=M.scan({card("rage"),card("complex"),card("determination"),card("spell")},
    {rage=catalog.rage,determination={cardType="Starting",resourceKey="determination"},
        complex={cardType="Advanced Action",resourceKey="improvisation"},spell=catalog.spell},
    env.cardResourceDefinitions,physical)
assert(mixed.recognized==2 and mixed.unsupported==2 and mixed.totals.attack==4,
    "Skipped cards cannot inherit a previous card's amount or enter arithmetic")
-- A legal sideways Deed never needs a supported upright rule.
local sideCatalog={
    manaDraw={cardType="Starting",resourceTracked=false,name={"Mana Draw"}},
    crystallize={cardType="Starting",resourceTracked=false,name={"Crystallize"}},
    manaPull={cardType="Starting",resourceTracked=false,resourceAlwaysNeutral=true},
    artifact={cardType="Artifact",resourceKey="unknownArtifact"},
    spell={cardType="Spell",resourceKey="unknownSpell"},
    complex={cardType="Advanced Action",resourceKey="complex"},
    unit={cardType="Regular Unit"},quest={cardType="Quest"}}
local sideObjects={}
for _,guid in ipairs({"manaDraw","crystallize","manaPull","artifact","spell","complex"}) do
    sideObjects[#sideObjects+1]=card(guid,"sideways")
end
local sides=M.scan(sideObjects,sideCatalog,rules,physical)
assert(sides.recognized==6 and sides.totals.move==6 and sides.unsupported==0)
local rejected=M.scan({card("unit","sideways"),card("quest","sideways"),card("wound","sideways"),
    card("manaDraw","sideways",true)},sideCatalog,rules,physical)
assert(rejected.recognized==0 and next(rejected.totals)==nil)
assert(M.scan({card("manaDraw"),card("artifact"),card("spell")},sideCatalog,rules,physical).recognized==0)
package.path="src/?.lua;"..package.path
local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPolicies")
local selections={manaDraw={sideways="block"},artifact={sideways="attack"}}
local planning={day=true,choices=policy.newChoices(selections,physical.cardPosture),choiceControls=true,
    powered=function() return {},{},false,{} end}
sides=M.scan(sideObjects,sideCatalog,rules,physical,planning)
assert(sides.totals.move==4 and sides.totals.block==1 and sides.totals.attack==1 and #sides.choiceRows==6)
for _,row in ipairs(sides.choiceRows) do assert(row.sideways and #row.options==4) end
print("Basic read-only card recognition probe passed")
