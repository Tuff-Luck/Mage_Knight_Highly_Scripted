-- Shared card-edge controls and actual payment gating for Meditation / Trance.
local function read(path)
    local f=assert(io.open(path,"r"))
    local s=f:read("*a")
    f:close()
    return s
end
local function section(s,a,b)
    local first=assert(s:find(a,1,true),a)
    return s:sub(first,assert(s:find(b,first+#a,true),b)-1)
end
dofile("src/PlayingGame/Interface/UIAssets.lua")
local ui=read("src/PlayingGame/Interface/UI.lua")
local flow=read("src/PlayingGame/PlayerBoard/CardFlow.lua")
local xml={}
local card={guid="2eb8d0",type="Card",is_face_down=false,UI={}}
card.getRotation=function() return {0,180,0} end
local paid,strong=false,false
local env=setmetatable({
    gStates={},turnOrder={{seatPos=1}},playerPlayAreas={"play"},deedDeckDiscardZones={"discard"},
    meditationTranceCardGUID=card.guid,
    getObjectFromGUID=function(id)
        if id==card.guid then return card end
        if id=="play" then return {getObjects=function() return {card} end} end
        if id=="discard" then return {getObjects=function() return {{guid="cost",type="Card"}} end} end
    end,
    cardEffectIsVertical=function(obj) return obj~=nil and not obj.is_face_down end,
    resourceCardsBrowserSpellValid=function(_seat,_guid) return paid,strong end,
    objectUIRemoveSuffixes=function(_card,_suffixes) xml={} end,
    objectUIWithoutSuffixes=function(_card,_suffixes) return {} end,
    resourceObjectUiSameXML=function(_old,_new) return false end,
    resourceObjectUiXmlTable=function(_ui) return xml end,
    resourceObjectUiSetTable=function(_ui,new) xml=new end
},{__index=_G})
assert(load(section(ui,"function createClaimButton(","-- Player colour and board presentation controls"),"claim buttons","t",env))()
-- Use the actual dynamically loaded builder, not the global mock signature.
---@type fun(objGUID: string, source: string, controlID?: string): table
local claimButton=assert(rawget(env,"createClaimButton"))
local top=claimButton(card.guid,"meditationTop")
local draw=claimButton("cure","cureDraw")
assert(draw.attributes.id=="ResourceCardChoice_CureDraw","Cure must retain its tracker control ID")
assert(claimButton("cure","cureDraw","customDraw").attributes.id=="customDraw",
    "Explicit control ID overrides remain supported")
assert(draw.attributes.width==top.attributes.width and draw.attributes.height==top.attributes.height
    and draw.attributes.scale==top.attributes.scale,"Draw 1 must not change shared dimensions")
assert(draw.children[1].attributes.id==draw.attributes.id.."Image","Pressed artwork ID must match callback ID")
-- Real mouse-down/up handlers must resolve both old GUID-first IDs and
-- resource tracker IDs without changing the IDs used by gameplay callbacks.
do
    local active="Sliced Button/Button Object Active"
    local pressed="Sliced Button/Button Object Deactive"
    local objects={}
    local animationEnv=setmetatable({
        getObjectFromGUID=function(guid) return objects[guid] end,
        playerBoard={"abcdef"}
    },{__index=_G})
    assert(load(section(ui,"buttonImageResetGeneration={}","function uiValueAdjustBase("),
        "Object button animation","t",animationEnv))()
    for _,entry in ipairs({
        {"2eb8d0",top},
        {"47e71c",draw},
        {"111aaa",claimButton("111aaa","offer")},
        {"222bbb",claimButton("222bbb","tactic1")},
        {"333ccc",claimButton("333ccc","artifactReward")},
        {"444ddd",claimButton("444ddd","removeTactic1")},
        {"555eee",claimButton("555eee","1")},
        {"abcdef",createOutsideCardButton("PlayAreaScale1Scope",
            "global/playAreaScaleScope","Cards",sideActionButtonPosition(1))},
        {"abc123",createOutsideCardButton("abc1231,2",
            "global/exploreMap","EXPLORE",sideActionButtonPosition(1))},
        {"d7a165",createOutsideCardButton("d7a165replenishMonsterPiles",
            "global/refillMonsterTokenPiles","Restock Empty Piles",sideActionButtonPosition(1))},
        {"085e59",createOutsideCardButton("ResourceCardChoice_085e59_artifactBreak",
            "global/resourceCardsArtifactBreakClicked","THROW",artifactActionButtonPosition(false,"-35"))},
        {"085e59",createOutsideCardButton("ResourceCardChoice_085e59_grailFame",
            "global/resourceCardsArtifactGrailFameClicked","F 0/2",sideActionButtonPosition(1,"-35"))},
        {"123abc",createOutsideCardButton("AttackAssignmentSource_123abc_0_unitReady",
            "global/attackAssignmentReadySourceClicked","RDY",sideActionButtonPosition(1,"-35"))}
    }) do
        local guid,button=entry[1],entry[2]
        local id=button.attributes.id
        assert(button.attributes.onMouseDown=="global/ButtonClickDown"
            and button.attributes.onMouseUp=="global/ButtonClickUp","Use explicit down/up callbacks")
        local image=active
        local writes=0
        objects[guid]={UI={
            getAttribute=function(key,attr)
                if key==id and attr=="interactable" then return "true" end
                assert(key==id.."Image" and attr=="image")
                return image
            end,
            setAttribute=function(key,attr,value)
                assert(key==id.."Image" and attr=="image")
                image=value
                writes=writes+1
            end
        }}
        animationEnv.ButtonClickDown(nil,"-1",id)
        assert(image==pressed,"Mouse-down presses "..id)
        animationEnv.ButtonClickDown(nil,"-1",id)
        assert(image==pressed,"Repeated down must not toggle to active")
        animationEnv.ButtonClickUp(nil,"-1",id)
        assert(image==active,"Mouse-up releases "..id)
        animationEnv.ButtonClickUp(nil,"-1",id)
        assert(image==active,"Repeated up must not toggle to pressed")
        -- Right-click inputs (e.g. subtracting Grail Fame) use the same artwork.
        animationEnv.ButtonClickDown(nil,"-2",id)
        assert(image==pressed,"Right mouse-down presses "..id)
        animationEnv.ButtonClickDown(nil,"-2",id)
        assert(image==pressed,"Repeated right down stays pressed")
        animationEnv.ButtonClickUp(nil,"-2",id)
        assert(image==active,"Right mouse-up releases "..id)
        animationEnv.ButtonClickUp(nil,"-2",id)
        assert(image==active,"Repeated right up stays released")
        local beforeIgnored=writes
        animationEnv.ButtonClickDown(nil,"-3",id)
        animationEnv.ButtonClickUp(nil,"-3",id)
        assert(writes==beforeIgnored,"Other mouse buttons must not animate")
        image=nil
        local previous=writes
        animationEnv.ButtonClickUp(nil,"-1",id)
        animationEnv.ButtonClickUp(nil,"-2",id)
        assert(writes==previous,"Removed control must not receive a stale image write")
    end
    -- Scale arrows have seat-prefixed IDs and their own artwork pair.
    for _,direction in ipairs({"Down","Up"}) do
        local id="PlayAreaScale1Overkill"..direction
        local raised="Overkill "..direction
        local image=raised
        objects.abcdef={UI={
            getAttribute=function(key,attr)
                if key==id and attr=="interactable" then return "true" end
                assert(key==id.."Image" and attr=="image")
                return image
            end,
            setAttribute=function(key,attr,value)
                assert(key==id.."Image" and attr=="image")
                image=value
            end
        }}
        animationEnv.ButtonClickDownOverkill(nil,"-1",id)
        assert(image==raised.." Deactive","Scale arrow presses")
        animationEnv.ButtonClickUpOverkill(nil,"-1",id)
        assert(image==raised,"Scale arrow releases")
    end
end
local mapSource=read("src/PlayingGame/World/Map.lua")
assert(mapSource:find('onClick="global/exploreMap", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp"',1,true),
    "Explore must use explicit mouse-up without timed reset")
assert(ui:find('onClick="global/refillMonsterTokenPiles" onMouseDown="global/ButtonClickDown" onMouseUp="global/ButtonClickUp"',1,true),
    "Restock must use explicit press/release")
-- Older saved claims may still point to buttonClicked. Verify that handler
-- resolves the card UI and never touches global UI for a card claim.
do
    local id="111aaaoffer"
    local active="Sliced Button/Button Object Active"
    local pressed="Sliced Button/Button Object Deactive"
    local image=active
    local deferred={}
    local oldEnv=setmetatable({
        getObjectFromGUID=function(guid)
            if guid~="111aaa" then return nil end
            return {guid=guid,UI={
                getAttribute=function(key,attr)
                    if key==id.."Image" and attr=="image" then return image end
                    return "true"
                end,
                setAttribute=function(key,attr,value)
                    assert(key==id.."Image" and attr=="image")
                    image=value
                end
            }}
        end,
        UI={getAttribute=function() error("Claim must not read global UI") end},
        safeWaitTime=function(_scope,callback,_delay) deferred[#deferred+1]=callback end
    },{__index=_G})
    assert(load(section(ui,"buttonImageResetGeneration={}","function uiValueAdjustBase("),
        "Saved claim animation","t",oldEnv))()
    oldEnv.buttonClicked(nil,"-1",id)
    assert(image==pressed,"Saved claim presses on its own object UI")
    oldEnv.buttonClicked(nil,"-1",id)
    assert(image==active,"Saved claim releases on its own object UI")
    for _,callback in ipairs(deferred) do callback() end
    assert(image==active,"Deferred reset leaves saved claim raised")
end

-- Held press, completed click recovery, rapid re-press, disabled/recessed
-- state, and no click when the pointer is dragged off.
do
    local id="123abcTest"
    local active="Sliced Button/Button Object Active"
    local pressed="Sliced Button/Button Object Deactive"
    local image=active
    local enabled="true"
    local pending={}
    local writes=0
    local testUI={
        getAttribute=function(key,attr)
            if attr=="interactable" then return enabled end
            if attr=="image" and key==id.."Image" then return image end
        end,
        setAttribute=function(key,attr,value)
            assert(key==id.."Image" and attr=="image")
            image=value
            writes=writes+1
        end
    }
    local animationEnv=setmetatable({
        getObjectFromGUID=function(guid) if guid=="123abc" then return {UI=testUI} end end,
        safeWaitTime=function(_scope,callback,_delay) pending[#pending+1]=callback end,
        UI=testUI
    },{__index=_G})
    assert(load(section(ui,"buttonImageResetGeneration={}","function uiValueAdjustBase("),
        "Momentary recovery","t",animationEnv))()
    animationEnv.ButtonClickDown(nil,"-1",id)
    assert(image==pressed and #pending==0,"Hold cannot start a reset")
    animationEnv.ButtonClickUp(nil,"-1",id)
    assert(image==active and #pending==0,"Drag-off release restores without a click")
    animationEnv.ButtonClickDown(nil,"-1",id)
    animationEnv.buttonAnimationCompleted("ButtonClickDown","-1",id)
    assert(#pending==0,"Mouse callback cannot schedule recovery")
    -- Exercise the actual protected public callback boundary, rather than
    -- assuming an action calls the recovery helper by hand.
    animationEnv.automaticLuaProtectedCallbackDepth=0
    animationEnv.safeCallback=function(_label,callback,_context) return callback() end
    local reporting=read("src/ErrorReporting.lua")
    assert(load(section(reporting,"local function automaticLuaUnpackArgs(","--Publish UI callbacks"),
        "Protected action recovery","t",animationEnv))()
    local clicks=0
    local action=animationEnv.safePublicCallback("testAction",function(_player,_mouse,_id)
        clicks=clicks+1
        return "resolved"
    end)
    assert(action(nil,"-1",id)=="resolved" and clicks==1,"Action return and execution preserved")
    assert(#pending==1 and image==pressed,"Completed click schedules delayed recovery")
    pending[1]()
    assert(image==active,"Missing mouse-up recovers")
    animationEnv.ButtonClickDown(nil,"-1",id)
    animationEnv.buttonAnimationCompleted("testAction","-1",id)
    local old=pending[#pending]
    animationEnv.ButtonClickDown(nil,"-1",id)
    old()
    assert(image==pressed,"Old recovery cannot raise new held press")
    animationEnv.ButtonClickUp(nil,"-1",id)
    assert(image==active,"New press releases normally")
    animationEnv.ButtonClickDown(nil,"-2",id)
    animationEnv.buttonAnimationCompleted("testAction","-2",id)
    pending[#pending]()
    assert(image==active,"Right-click recovery")
    animationEnv.ButtonClickDown(nil,"-1",id)
    animationEnv.buttonAnimationCompleted("testAction","-1",id)
    enabled="false"
    pending[#pending]()
    assert(image==pressed,"Disabled image must remain recessed")
    enabled="true"
    local oldWrites=writes
    animationEnv.ButtonClickDown(nil,"-1",id)
    animationEnv.ButtonClickUp(nil,"-1",id)
    assert(writes==oldWrites and image==pressed,"Unowned recessed image is state, not a press")
    id="Mage1AssaultJoin"
    image=active
    animationEnv.ButtonClickDown(nil,"-1",id)
    animationEnv.buttonAnimationCompleted("coopAssaultJoin","-1",id)
    animationEnv.ButtonClickUp(nil,"-1",id)
    assert(image==active and writes==oldWrites,"Persistent toggle must be untouched")
end
assert(draw.children[2].children[1].attributes.resizeTextForBestFit=="true","Fit long labels")
assert(draw.attributes.position==sideActionButtonPosition(1)
    and top.attributes.position==sideActionButtonPosition(1),
    "Single and upper spell actions share the same slot")
for _,entry in ipairs({
    {"meditationBot",2},{"tranceTop",4},{"tranceBot",5},
    {"steadyTempoDiscard",1},{"steadyTempoBot",3},{"steadyTempoTop",5}
}) do
    assert(claimButton(card.guid,entry[1]).attributes.position==sideActionButtonPosition(entry[2]),
        "Spell action must use its shared slot: "..entry[1])
end
local x,y=sideActionButtonPosition(1):match("^(%S+) (%S+)")
local x2,y2=sideActionButtonPosition(2,"-35"):match("^(%S+) (%S+)")
local x3,y3=sideActionButtonPosition(3):match("^(%S+) (%S+)")
assert(x==x2 and x==x3 and tonumber(y2)-tonumber(y)==tonumber(y3)-tonumber(y2),
    "All side slots share horizontal alignment and uniform vertical spacing")
local cardControls=read("src/PlayingGame/PlayerBoard/ResourceTracker/Interface/CardControls.lua")
local lift=assert(cardControls:find("trackerPrivate.raiseArtifactChoiceControls(xml,otherControlCount+1,card.guid)",1,true))
local side=assert(cardControls:find('sideActionButtonPosition(3,buttonDepth)',lift,true))
assert(lift<side,"Artifact artwork lift must precede fixed side action placement")
assert(load(section(flow,"local function meditationPlayerIndex(","--Card-effect controls")
    ..section(flow,"local MEDITATION_BUTTON_SUFFIXES","local function meditationContainerIsDeedDeck"),
    "Meditation payment gating","t",env))()
env.refreshMeditationTrance()
assert(#xml==0 and env.gStates.meditationTranceState==nil,"Unpaid Meditation is inert")
paid=true
env.refreshMeditationTrance()
assert(#xml==2 and xml[1].attributes.id==card.guid.."meditationTop","Paid basic cast shows buttons")
paid=false
env.refreshMeditationTrance()
assert(#xml==0,"Removing casting mana hides buttons")
paid,strong=true,true
env.refreshMeditationTrance()
assert(#xml==0 and env.gStates.meditationTranceState.mode=="trance","Strong cast waits for chosen cards")
env.gStates.meditationTranceState.accepted={"cost"}
env.refreshMeditationTrance()
assert(#xml==2 and xml[1].attributes.id==card.guid.."tranceTop","Completed paid Trance shows buttons")
strong=false
env.refreshMeditationTrance()
assert(#xml==0,"Trance selection cannot resolve after losing strong payment")
print("Outside card buttons and Meditation payment tests passed")

-- Tranquility uses the same card-edge builder and exact draw flow, and a
-- saved per-turn allowance prevents duplicate draws on repeated scans/clicks.
do
    local recognition=read("src/PlayingGame/PlayerBoard/CardRecognition.lua")
    local controls=read("src/PlayingGame/PlayerBoard/ResourceTracker/Interface/CardControls.lua")
    assert(controls:find('global/resourceCardsTranquilityDrawClicked',1,true))
    assert(controls:find('"Draw "..tostring(tranquilityDraw)',1,true))
    assert(read("src/PlayingGame/GameFlow/Turn.lua"):find("gStates.tranquilityDrawn={}",1,true))
    local guid="450551"
    local card={is_face_down=false}
    local record={complete=true,powered=false,resources={draw=1}}
    local draws,selected={}, "draw"
    local e=setmetatable({
        gStates={turnNumber=1},turnOrder={{seatPos=1}},
        resourceCardsDetailsOpen=function() return true end,
        resourceCardsPlayerCanEdit=function(color) return color=="Red" end,
        cardInSeatPlayArea=function() return true end,
        combatConfig={phaseObjectLocked=function() return false end},
        cardPosture=function() return "upright" end,
        getObjectFromGUID=function() return card end,
        gameCards={[guid]={resourceKey="tranquility"}},
        cardResourceDefinitions={tranquility={}},
        resourceCardScanBySeat={{cards={[guid]=record}}},
        sideChoices=function() return {} end,
        currentChoice=function() return {},selected end,
        deedTransferBusy=function() return false end,
        coralExternalDrawPending=function() return false end,
        drawExactDeedCards=function(index,count,source)
            assert(index==1 and source=="TranquilityDraw")
            draws[#draws+1]=count
        end,
        resourceCardsSourceChanged=function() end
    },{__index=_G})
    assert(load(section(recognition,"function resourceCardsTranquilityDrawClicked(",
        "function resourceCardsArtifactHealUnitsClicked("),"Tranquility draw","t",e))()
    local function click(color,button)
        e.resourceCardsTranquilityDrawClicked({color=color or "Red"},button or "-1",
            "ResourceCardChoice_"..guid.."_tranquilityDraw")
    end
    click("Blue")
    click("Red","-2")
    selected="healing"
    click()
    assert(#draws==0,"No draw for wrong player, button or selection")
    selected="draw"
    click()
    click()
    assert(#draws==1 and draws[1]==1,"Basic draw is granted only once")
    record.powered=true
    record.resources.draw=2
    click()
    click()
    assert(#draws==2 and draws[2]==1,"Powering grants only the remaining draw")
    e.gStates.tranquilityDrawn={}
    click()
    assert(#draws==3 and draws[3]==2,"New turn powered draw requests two cards")
end
