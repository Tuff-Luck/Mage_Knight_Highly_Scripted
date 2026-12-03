local views=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/LiveViews.lua"))()
local panels=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/SeatPanels.lua"))()
local state={firstStarted=true,playerCount=3,turnNumber=1,positionMageKnight={[5]="DummyHero"}}
local order={{seatPos=3,mage="Arythea"},{seatPos=1,mage="Krang"},{seatPos=2,mage="DummyHero"}}
local colors={"Blue","Red","Green"}
local seated={Blue=true,Red=true,Green=true}
local function eligible() return views.eligible(state,order,function(i) return colors[i] end,function(c) return seated[c] end) end
local e=eligible()
assert(e[3] and not e[3].offturn and e[1].offturn and not e[2])
local red={seat=1,hero="Krang",live=true,ready=true,expanded=true,selections={test="attack"}}
local blue={seat=3,hero="Arythea",live=true,ready=true,expanded=true}
views.update(red,e[1]) views.update(blue,e[3])
assert(red.visible and not blue.visible and red.view=="own")
assert(not views.toggle(red,e[1],"Blue","-1"))
assert(not views.toggle(red,e[1],"Red","-2"))
assert(views.toggle(red,e[1],"Red","-1"))
views.update(red,e[1])
assert(not red.visible and red.view=="current" and red.selections.test=="attack")
assert(not panels.click({[1]=red},"Red","-1",panels.id(1,"DisplayResourceTrackerDetails",true)))
assert(views.toggle(red,e[1],"Red","-1"))
views.update(red,e[1])
assert(red.visible and red.selections.test=="attack")
assert(not panels.click({[1]=red},"Blue","-1",panels.id(1,"DisplayResourceTrackerDetails",true)))
assert(not panels.click({[1]=red},"Red","-1",panels.id(1,"DisplayResourceTrackerDetails")))
assert(panels.click({[1]=red},"Red","-1",panels.id(1,"DisplayResourceTrackerDetails",true))==red)
local attrs={}
local ui={getAttribute=function(id,k) return attrs[id] and attrs[id][k] or "100" end,
    setAttribute=function(id,k,v) attrs[id]=attrs[id] or {} attrs[id][k]=v end}
panels.liveVisibility(ui,1,red)
assert(attrs[panels.id(1,"ViewSwitch",true)].visibility=="Red")
assert(attrs[panels.id(1,"ResourceTracker",true)].active=="true")
red.expanded=true
red.lastRead={totals={move=6,block=2,blockFire=3,healing=1},skipped=0}
panels.render(ui,red)
assert(attrs[panels.id(1,"MovemAmountPlainText",true)].text=="Move : 6")
assert(attrs[panels.id(1,"BlockAmountPlainText",true)].text=="Block : 5")
assert(attrs[panels.id(1,"BlockAmountFirexRow",true)].active=="true")
assert(attrs[panels.id(1,"SiegeAmountPlainRow",true)].active=="false")
assert(attrs[panels.id(1,"ViewSwitch",true)].offsetXY=="135 "..tostring(-80-red.panelHeight-6))
red.view="current"
panels.switchPosition(ui,red,200)
assert(attrs[panels.id(1,"ViewSwitch",true)].offsetXY=="135 -286")
red.view="own"
panels.liveVisibility(ui,1,nil)
assert(attrs[panels.id(1,"ResourceTracker",true)].active=="false")
assert(attrs[panels.id(1,"CombatEnemyPanel",true)].active=="false")
state.turnNumber=2 e=eligible()
views.update(red,e[1]) views.update(blue,e[3])
assert(not red.visible and not red.canSwitch and blue.visible)
assert(not views.toggle(red,e[1],"Red","-1"))
state.turnNumber=3 e=eligible() views.update(blue,e[3])
assert(blue.visible and not blue.canSwitch)
state.turnNumber=1 colors[2]="Green" e=eligible() views.update(red,e[1])
assert(red.color=="Green" and red.view=="own" and red.visible)
seated.Green=false assert(next(eligible())==nil)
seated.Green=true colors[1]="Black" assert(next(eligible())==nil)
colors[1]="Blue" state.playerCount=1 assert(next(eligible())==nil)
local file=assert(io.open("src/UI/MultiplayerCalculator.xml","r"))
local xml=file:read("*a") file:close()
local ids={}
for id in xml:gmatch('id="([^"]+)"') do assert(not ids[id],id) ids[id]=true end
for seat=1,4 do
    panels.liveVisibility(ui,seat,nil)
end
for id in pairs(attrs) do assert(ids[id],"Missing static XML ID "..id) end
assert(not xml:find('onClick="resourceTracker"',1,true),"Production callbacks in static draft UI")
print("Multiplayer live routing and static panel tests passed")
