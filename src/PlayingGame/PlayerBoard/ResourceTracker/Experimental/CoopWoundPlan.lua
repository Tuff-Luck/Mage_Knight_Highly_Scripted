-- Read-only preparation for a future cooperative Give Wounds transaction.
-- No saved ledger, Unit marker, card transfer or active calculator is touched.
local root="PlayingGame.PlayerBoard.ResourceTracker."
local phase=require(root.."Experimental.PlanningPhase")
local consequences=require(root.."Combat.WoundConsequences")
local confirmation=require(root.."Combat.WoundConfirmation")
local resolution=require(root.."Combat.DamageCalculation").resolution
local M={}
local function integer(value)
    return type(value)=="number" and value>=0 and value%1==0
end
local function same(a,b)
    return confirmation.decisionFingerprint(a)==confirmation.decisionFingerprint(b)
end

-- Inputs must be gathered for the authorized seat, not the active turn.
-- otherWounds and stagedCards must ultimately come from a verified physical
-- pre-combat baseline and live source policy. Unknown is NOT zero/empty.
function M.prepare(lock,candidate,hero,otherWounds,stagedCards)
    if not lock or not lock.coopScope or not phase.check(lock,candidate) then
        return nil,"Verified defence lock required"
    end
    local scope=lock.coopScope
    if not hero or hero.seatPos~=scope.seat or hero.mage~=scope.hero then
        return nil,"Hero ownership changed"
    end
    local damage=lock.damage
    if not damage or damage.partial or not integer(lock.heroArmour) or lock.heroArmour<1 then
        return nil,"Incomplete damage snapshot"
    end
    local enemies,keys,unitsSeen={},{},{}
    for _,guid in ipairs(scope.enemies or {}) do enemies[guid]=true end
    for _,item in ipairs(damage.items or {}) do
        if type(item.key)~="string" or keys[item.key] or not enemies[item.owner]
            or not integer(item.damage) or not ({P=true,F=true,I=true,IF=true,M=true})[item.type]
            or item.firstDamageUnit then return nil,"Unsupported or unowned damage source" end
        keys[item.key]=true
        for _,guid in ipairs((lock.damageTargets or {})[item.key] or {}) do
            if unitsSeen[guid] or not (lock.units or {})[guid] or item.assassination then
                return nil,"Invalid Unit assignment"
            end
            unitsSeen[guid]=true
        end
    end
    for key in pairs(lock.damageTargets or {}) do
        if not keys[key] then return nil,"Stale damage assignment" end
    end
    -- Resolve afresh with the same production arithmetic. Do not trust
    -- summary counts or import the preview's consequence ledger.
    local resolver=resolution(function() return nil end,function() return false end,function() return {} end)
    local results=resolver.resolve(damage.items or {},lock.units or {},lock.heroArmour,
        function(key) return (lock.damageTargets or {})[key] or {} end,nil,nil,false,nil)
    if not same(results,damage.results or {}) then return nil,"Damage calculation changed" end
    local heroWounds,unitWounds,poisonWounds,paralyse=0,0,0,false
    local unitPlan={}
    for _,item in ipairs(damage.items or {}) do
        local result=results[item.key]
        heroWounds=heroWounds+result.heroWounds
        poisonWounds=poisonWounds+result.discard
        unitWounds=unitWounds+result.unitWounds
        paralyse=paralyse or result.paralyse
        for _,entry in ipairs(result.units or {}) do
            unitPlan[#unitPlan+1]={guid=entry.unit.guid,attackKey=item.key,
                wounds=entry.wounded and entry.wounds or 0,destroyed=entry.destroyed==true,
                absorbed=entry.absorbed}
        end
    end
    if heroWounds~=damage.heroWounds or poisonWounds~=damage.discard or unitWounds~=damage.unitWounds
        or paralyse~=(damage.paralyse==true) then return nil,"Damage summary mismatch" end
    local handLimit=tonumber(hero.baseHand)
    if not integer(handLimit) or handLimit<1 then return nil,"Hero hand limit unavailable" end
    local baselineKnown=integer(otherWounds)
    local knockout
    if heroWounds>=handLimit then knockout=true
    elseif baselineKnown then knockout=heroWounds+otherWounds>=handLimit end
    local needsDiscard=paralyse or knockout==true
    local stagedKnown=type(stagedCards)=="table"
    local staged,seen={},{}
    if stagedKnown then
        for _,guid in ipairs(stagedCards) do
            if type(guid)~="string" or guid=="" or seen[guid] then return nil,"Invalid staged discard list" end
            seen[guid]=true
            staged[#staged+1]=guid
        end
        table.sort(staged)
    end
    if not needsDiscard and #staged>0 then return nil,"Unexpected staged discard" end
    local ledger={seat=scope.seat,applied={},cards={},playDiscardApplied={},handDiscardApplied=false}
    consequences.record(ledger,damage.items,results,knockout==true,baselineKnown and otherWounds or 0,staged)
    local allocations,hand,discard,changed,effects=consequences.pending(ledger)
    if changed then return nil,"Inconsistent wound ledger" end
    local reason
    if not baselineKnown then reason="Pre-combat wound baseline unavailable"
    elseif needsDiscard and not stagedKnown then reason="Attack-only discard list not verified" end
    local plan={scope=phase.copy(scope),handLimit=handLimit,otherWounds=baselineKnown and otherWounds or nil,
        knockout=knockout,paralyse=paralyse,hand=hand,discard=discard,unitWounds=unitWounds,
        units=unitPlan,allocations=allocations,consequences=effects,ledger=ledger,
        complete=reason==nil,reason=reason}
    -- Signature is plain data; physical execution must later revalidate
    -- permissions, current scope and the exact plan after the rewind point.
    plan.signature=confirmation.decisionFingerprint({scope=scope,defence=lock.coopDefence,
        outcome=lock.outcome,early=lock.early,targets=lock.earlyTargets,
        units=lock.units,damageTargets=lock.damageTargets,heroArmour=lock.heroArmour,
        handLimit=handLimit,otherWounds=plan.otherWounds,staged=stagedKnown and staged or nil,
        ledger=ledger,unitPlan=unitPlan})
    return plan
end
function M.matches(plan,lock,candidate,hero,otherWounds,stagedCards)
    if not plan or not plan.complete then return false end
    local current=M.prepare(lock,candidate,hero,otherWounds,stagedCards)
    return current~=nil and current.complete and current.signature==plan.signature
end
return M
