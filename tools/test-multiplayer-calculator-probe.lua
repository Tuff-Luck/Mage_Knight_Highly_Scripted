-- Run from repo root: lua5.2 tools/test-multiplayer-calculator-probe.lua
local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/SeatPanels.lua"))()
local function node(id,tag,children)
    return {tag=tag or "Panel",attributes={id=id,active="false",onClick="resourceTracker"},children=children}
end
local resource=node("ResourceTracker","Panel",{
    node("ResourceTrackerDetail","Panel",{
        node("MovemAmountPlainRow","Panel",{
            node("MovemAmountPlainAdjust","Button"),node("MovemAmountPlainText","Text")
        })
    }),
    node("DisplayResourceTrackerDetails","Button"),node("resourceTrackerText","Text")
})
local combat=node("CombatEnemyPanel","Panel",{
    node("CombatEnemyRow1","Panel",{node("CombatEnemyJoin1","Button"),node("CombatEnemyRow1Name","Text")}),
    node("CombatEnemyRow2","Panel")
})
local xml={resource,combat}
local combined,contexts,stats=M.build(xml,{[1]="Blue",[2]="Red"},1)
assert(#combined==6 and stats.seats==2 and stats.totalNodes==stats.baseNodes+stats.nodes)
assert(resource.attributes.id=="ResourceTracker" and resource.attributes.active=="false")
assert(combined[3].attributes.visibility=="Blue" and combined[5].attributes.visibility=="Red")
assert(combined[3].attributes.id==M.id(1,"ResourceTracker"))
assert(combined[5].attributes.id==M.id(2,"ResourceTracker"))
assert(#combined[4].children==1,"Compact mode trims excess enemy rows")
assert(combined[4].children[1].children[1].attributes.interactable=="false","Real combat callbacks disabled")
assert(combined[4].children[1].children[1].attributes.onClick=="resourceTrackerExperimentNoop")
assert(M.click(contexts,"Red","-1",M.id(1,"MovemAmountPlainAdjust"))==nil,"Cross-seat click rejected")
assert(M.click(contexts,"Blue","-1",M.id(1,"MovemAmountPlainAdjust"))==contexts[1])
assert(contexts[1].move==2 and contexts[2].move==2)
assert(M.click(contexts,"Blue","-1",M.id(1,"DisplayResourceTrackerDetails"))==contexts[1])
assert(not contexts[1].expanded and contexts[2].expanded)
assert(M.click(contexts,"Blue","-1",M.id(1,"MovemAmountPlainAdjust"))==nil)
local writes={}
M.render({setAttribute=function(id,field,value) writes[id..":"..field]=value end},contexts[1])
assert(writes[M.id(1,"CombatEnemyPanel")..":active"]=="false")
assert(writes[M.id(2,"CombatEnemyPanel")..":active"]==nil)
assert(not pcall(M.build,xml,{[1]="Blue",[2]="Blue"}),"Duplicate viewers must be rejected")
print("Multiplayer calculator UI probe tests passed")
