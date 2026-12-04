package.path="src/?.lua;"..package.path
local links=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopLinkCommitment")
local result={powered={support=true},manaAssigned={mana="support"},
    observed={{guid="support",posture="upright",powered=true,resources={}},
        {guid="action",posture="upright",powered=true,resources={block=7},linkedBy="support"},
        {guid="cost",posture="discard",resources={},consumedBy="action"}},
    linkState={boostSource={action="support"},boostBy={action={mode="stronger",bonus=2,bonusFor={block=true}}},
        discarded={cost="action"},hasDiscard={action=true},
        links={support={"action"},action={"support","cost"},cost={"action"}}}}
local rules={support={normalTrackerNeutral=true,poweredLink={mode="stronger",bonus=2,bonusFor={block=true}}},
    action={normalChoices={{block=3}},poweredChoices={{block=5}},requiredLink={mode="discard"}}}
local function data(guid) return {resourceKey=guid,cardType="Starting"} end
local function rule(key) return rules[key] end
local graph=assert(links.describe(result))
local verified=assert(links.validate(graph,result,data,rule))
assert(verified.costs.support and verified.costs.cost and verified.recipients.action)
assert(graph.payments.mana=="support")
assert(links.allows(graph,"support","action","stronger"))
assert(links.allows(graph,"action","cost","discard"))
assert(not links.allows(graph,"support","other","stronger"))
assert(not links.allows(graph,"other","cost","discard"))
assert(not links.allows(graph,"other","action","stronger"))
assert(links.allows(graph,"other","new","discard"))
local phase={coopLinks=graph,objectKeys={plain=true,unit=true}}
assert(links.allowsPhase(phase,"support","action","stronger"))
assert(links.allowsPhase(phase,"action","cost","discard"))
assert(not links.allowsPhase(phase,"skill","action","skillBonus"))
assert(not links.allowsPhase(phase,"skill","plain","skillSideways"))
assert(not links.allowsPhase(phase,"skill","unit","skillBonus"))
assert(not links.allowsPhase(phase,"max","plain","repeat"))
assert(links.allowsPhase(phase,"skill","new","skillBonus"))
assert(links.allowsPhase({objectKeys={plain=true}},"skill","plain","skillBonus"))
result.observed[2].resources.block=8
assert(not links.validate(graph,result,data,rule))
assert(graph.records.action.resources.block==7)
result.observed[2].resources.block=7
result.manaAssigned={}
assert(not links.describe(result))
result.manaAssigned={mana="support"}
result.linkState.links.cost={}
assert(not links.describe(result))
print("Cooperative ordinary link commitments passed")
