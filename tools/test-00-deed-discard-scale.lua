-- End-turn Deed discards must not inherit the Play Area's temporary size.
-- Run from repository root: lua5.2 tools/test-00-deed-discard-scale.lua
local function read(path)
    local file=assert(io.open(path,"r"))
    local contents=file:read("*a")
    file:close()
    return contents
end

local source=read("src/PlayingGame/PlayerBoard/CardFlow.lua")
local first=assert(source:find("function deedInventoryForgetCard(",1,true))
local last=assert(source:find("\nlocal MEDITATION_BUTTON_SUFFIXES=",first,true))
local env={
    turnOrder={{seatPos=1,deadDeckInventory={"first","second","third"}}},
    gStates={bannercard={},turnForfeited=false},
    gameCards={},
    trashCan="trash",
    isQuestCardObject=function() return false end,
    isSteadyTempoGUID=function() return false end,
    resourceCardsThrowAwayReason=function(card) return nil end
}
setmetatable(env,{__index=_G})
env.getObjectFromGUID=function() return nil end
local scaledRecords={first=true,second=true,third=true}
env.playAreaScaleForgetObject=function(obj) scaledRecords[obj.guid]=nil end
local shared=read("src/Shared.lua")
local cleanupStart=assert(shared:find("playAreaCleanup={}",1,true))
local cleanupEnd=assert(shared:find("--Shared physical dice roller",cleanupStart,true))
assert(load(shared:sub(cleanupStart,cleanupEnd-1),"shared cleanup","t",env))()
assert(load(source:sub(first,last-1),"cleanup discard","t",env))()

local function scaleObject(obj)
    obj.setScale=function(s) obj.scale={s[1],s[2],s[3]} end
    obj.getScale=function() return {obj.scale[1],obj.scale[2],obj.scale[3]} end
    return obj
end
local function deck(scale)
    local obj=scaleObject({type="Deck",scale={scale,1,scale}})
    obj.putObject=function(card)
        assert(card.scale[1]==1.5 and card.scale[3]==1.5,"Added card must be full size")
        obj.count=(obj.count or 1)+1
        return obj
    end
    return obj
end
local function card(guid,scale)
    local obj=scaleObject({guid=guid,type="Card",is_face_down=false,scale={scale,1,scale}})
    obj.getPosition=function() return {0,1,0} end
    obj.setPosition=function(p) obj.position=p end
    obj.setRotation=function(r) obj.rotation=r end
    obj.putObject=function(nextCard)
        local newDeck=deck(obj.scale[1])
        newDeck.putObject(nextCard)
        return newDeck
    end
    return obj
end

local firstCard=card("first",0.75)
local pile=env.cleanupPlayedCardAtEndTurn(firstCard,1,nil)
assert(pile==firstCard,"First loose discard should seed the pile")
assert(firstCard.scale[1]==1.5 and firstCard.scale[3]==1.5,"First discard restored to normal size")
assert(scaledRecords.first==nil,"First discard loses the play-area scale record")

local secondCard=card("second",0.9)
pile=env.cleanupPlayedCardAtEndTurn(secondCard,1,pile)
assert(pile.type=="Deck" and pile.scale[1]==1.5,"Discard deck must form at normal size")
assert(scaledRecords.second==nil,"Stacked discard loses the play-area scale record")

-- An already-corrupted discard deck must be repaired before a new card is merged.
pile.setScale({0.6,1,0.6})
local thirdCard=card("third",0.6)
pile=env.cleanupPlayedCardAtEndTurn(thirdCard,1,pile)
assert(pile.scale[1]==1.5 and pile.scale[3]==1.5,"Existing undersized pile restored")
assert(scaledRecords.third==nil,"New card loses the play-area scale record")

local unowned=card("unowned",0.75)
local before=pile
local disposition,reason
pile,disposition,reason=env.cleanupPlayedCardAtEndTurn(unowned,1,pile,true)
assert(pile==before and disposition=="retained" and reason=="notInDeedInventory",
    "Intermediate cleanup must distinguish an unowned card from a deferred effect")
assert(unowned.position==nil,"Ownership failure must not silently move the card")
-- Exercise the actual container callback, with the source still in a Play
-- Area. This models the suspected reason the fast site discard was rejected.
local events=read("src/PlayingGame/GameFlow/Events.lua")
local a=assert(events:find("function __tryObjectEnterContainer_raw(",1,true))
local b=assert(events:find("--TTS can serialize runtime",a,true))
local protected=false
env.protectedObjectCanEnterContainer=function() return not protected end
env.gStates.preEndTurn=false
local scope=env.playAreaCleanup.begin(1,"intermediate")
local firstSite,secondSite,thirdSite=card("first",0.75),card("second",0.75),card("third",0.75)
local play={getObjects=function() return {secondSite,thirdSite} end}
local units={getObjects=function() return {} end}
env.playerPlayAreas={[1]="play"}
env.playerUnitAreas={[1]="units"}
env.getObjectFromGUID=function(guid)
    if guid=="play" then return play elseif guid=="units" then return units end
end
assert(load(events:sub(a,b-1),"container callback","t",env))()
local allow=env.__tryObjectEnterContainer_raw
assert(not allow(firstSite,secondSite),"Without permission the original Card-to-Card discard is blocked")
env.gStates.preEndTurn=true
assert(allow(firstSite,secondSite),"Normal End Turn already permits the same merge")
env.gStates.preEndTurn=false
local destination,disposition,reason=env.cleanupPlayedCardAtEndTurn(firstSite,1,nil,true)
assert(destination==firstSite and disposition=="removed" and reason=="discard","First discard seeds empty pile")
assert(firstSite.position[1]==-70.54 and firstSite.position[3]==-43.20,"Original empty-pile coordinates")
local merge=firstSite.putObject
firstSite.putObject=function(other)
    assert(allow(firstSite,other),"Authorized site transfer must pass the real callback")
    assert(not allow(firstSite,thirdSite),"Unrelated cards remain protected")
    assert(not allow(secondSite,thirdSite),"Play-area stacking remains blocked during cleanup")
    protected=true
    assert(not allow(firstSite,other),"Protected-object gate still takes precedence")
    protected=false
    return merge(other)
end
destination,disposition,reason=env.cleanupPlayedCardAtEndTurn(secondSite,1,destination,true)
assert(destination.type=="Deck" and reason=="discard","Second card forms discard deck using original fast transfer")
assert(env.playAreaCleanup.mergePermit==nil,"Merge authorization cleared immediately")
assert(env.gStates.preEndTurn==false,"Intermediate cleanup must not enter End Turn")
assert(not allow(firstSite,secondSite),"No authorization leaks after merge")
local result=env.cleanupPlayedCardAtEndTurn(thirdSite,1,destination,true)
assert(result==destination and result.count==3,"Third card joins the existing discard deck")
-- Errors must also clear the temporary authorization.
firstSite.putObject=function() error("Simulated TTS error") end
assert(not pcall(env.cleanupPlayedCardAtEndTurn,secondSite,1,firstSite,true),"Transfer error propagates")
assert(env.playAreaCleanup.mergePermit==nil,"Merge authorization cleared on error")
env.playAreaCleanup.finish(scope)
assert(not env.playAreaCleanup.active(),"Standalone scope releases automation")
assert(env.gStates.playAreaCleanup==nil,"No saved scope leak")
assert(source:find("drawn.setScale({1.5,1,1.5})",1,true),"Scripted draw must normalize taken cards")
assert(source:find("deedDeck.setScale({1.5,1,1.5})",1,true),"Scripted draw must normalize the source deck")
assert(read("src/PlayingGame/GameFlow/Turn.lua"):find(
    "if newDeck~=nil then newDeck.setScale({1.5,1,1.5}) end",1,true),
    "Round reset must restore the discard deck before reusing it")
print("Deed discard scale regression checks passed")
