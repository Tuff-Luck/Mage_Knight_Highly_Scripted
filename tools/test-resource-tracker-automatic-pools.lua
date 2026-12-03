local M=dofile("src/PlayingGame/PlayerBoard/ResourceTracker/Combat/AutomaticPools.lua")
local function eq(a,b,label) assert(a==b,label..": "..tostring(a).." ~= "..tostring(b)) end
local function ordinary(key,field,amount)
    return {key=key,guid=key,move=0,psychicInfluence=0,block=0,attack=0,ranged=0,siege=0,
        resources={},details={},[field]=amount}
end
local function conversion(key,family)
    local s=ordinary(key,family,0)
    s.autoConversion=true
    s.convertedResource,s.convertedFamily,s.convertedAmount=family,family,0
    s.details={{key=family,family=family,amount=0}}
    return s
end
local function test(extraBlock,committed)
    local diploma=conversion("diplomacy","block")
    local psychic=ordinary("psychic","autoInfluencePool",3)
    psychic.autoPsychic=true
    local pool=ordinary("threaten","autoInfluencePool",4)
    local agility=conversion("agility","attack")
    local ranged=conversion("agilityR","ranged")
    local march=ordinary("march","move",6)
    local sources={diploma,psychic,pool,agility,ranged,march}
    local rows={[1]={sources={ordinary("normal","block",extraBlock)},details={}}}
    local function totals(index,family)
        local n=0
        for _,s in ipairs((rows[index] or {sources={}}).sources) do n=n+(s[family] or 0) end
        return n
    end
    local result=M.plan({sources=sources,allocated=rows,rowByGUID={a=1,b=2,c=3,d=4},
        targets={{sourceKey="diplomacy",targetGUID="a"},{sourceKey="diplomacy",targetGUID="b"},
            {sourceKey="psychic",targetGUID="c"},{sourceKey="agilityR",targetGUID="d"},
            {sourceKey="agility",targetGUID="a"}},
        moveReserved={march=2},committed=committed,
        range=function(i) return totals(i,"ranged")>=1,true end,
        block=function(i,isPsychic)
            if isPsychic then return totals(i,"psychicInfluence")>=2,true end
            return totals(i,"block")>=(i==1 and 4 or 3),true
        end,
        attack=function(i) return totals(i,"attack")>=2,true end})
    return result,diploma,psychic,march,agility,ranged
end
local result,d,p,m,a,r=test(0)
eq(d.autoAllocations.a,4,"Primary receives its deficit")
eq(d.autoAllocations.b,3,"Secondary receives enough in one assignment")
eq(result.psychic,0,"Influence cannot be spent twice")
eq(r.convertedAmount,1,"Ranged costs two Move")
eq(a.convertedAmount,2,"Remaining Move becomes Attack")
eq(m.move,2,"Cumbersome reservation preserved")
result,d,p,m,a,r=test(2)
eq(d.autoAllocations.a,2,"Ordinary Block returns unused Influence")
eq(d.autoAllocations.b,3,"Other target keeps its allocation")
eq(p.autoPsychicAllocations.c,2,"Returned Influence can fund Psychic Block")
eq(result.influenceSpent,7,"Shared pool conserved")
result,d,p,m,a,r=test(2,true)
eq(d.convertedAmount,0,"No new Block conversion after Damage")
eq(r.convertedAmount,0,"No new Ranged conversion after Damage")
eq(a.convertedAmount,2,"Attack conversion remains available")
eq(M.minimum(7,function(n) return n>=3,true end),3,"Minimum successful spend")
eq(M.minimum(2,function(n) return n>=3,true end),2,"Provisional maximum")
eq(M.minimum(7,function() return false,false end),0,"Illegal target never spends")
-- Partial level reductions have a different stopping condition from
-- incomplete ordinary attacks. Use the production boss-level threshold.
local boss=dofile("src/PlayingGame/PlayerBoard/ResourceTracker/Combat/BossAllocation.lua")(function() return false end)
local function levelProbe(armour,levels,existing,legal)
    return function(n)
        local removed=boss.levelCount(existing+n,armour,levels)
        return removed>=levels,legal,removed
    end
end
eq(M.minimum(8,levelProbe(3,5,0,true)),6,"Buy two levels, not eight provisional points")
eq(M.minimum(8,levelProbe(3,5,1,true)),8,"Existing Attack can reach the third level")
eq(M.minimum(8,levelProbe(3,5,2,true)),7,"Refund one point after ordinary Attack increases")
eq(M.minimum(2,levelProbe(3,5,0,true)),0,"No spend when no additional level is reachable")
eq(M.minimum(2,levelProbe(3,5,3,true)),0,"Do not spend if existing Attack already reaches the same level")
eq(M.minimum(17,levelProbe(3,5,0,true)),15,"Full defeat still uses the smallest successful spend")
eq(M.minimum(8,levelProbe(3,5,0,false)),0,"Illegal Ranged phase stays illegal")
local function bossPlan(kind,extra,reserved,second)
    local pool=ordinary("move","move",kind=="ranged" and 17 or 8)
    local ability=conversion("bossConversion",kind)
    local rows={}
    local targets={{sourceKey=ability.key,targetGUID="leader"}}
    if second then targets[#targets+1]={sourceKey=ability.key,targetGUID="other"} end
    local function probe(index)
        local n=index==1 and extra or 0
        for _,s in ipairs(rows[index].sources) do n=n+(s[kind] or 0) end
        if index==2 then return n>=1,true end
        local levels=boss.levelCount(n,3,5)
        return levels>=5,true,levels
    end
    local result=M.plan({sources={pool,ability},allocated=rows,
        rowByGUID={leader=1,other=2},targets=targets,moveReserved={move=reserved or 0},
        range=probe,attack=probe})
    return result,pool,ability
end
local summary,payer,permission=bossPlan("attack",0,0,true)
eq(permission.autoAllocations.leader,6,"Leader receives two levels")
eq(permission.autoAllocations.other,1,"Unused Move funds a second enemy")
eq(payer.move,1,"Only actual allocations reduce the pool")
summary,payer,permission=bossPlan("attack",2,0,false)
eq(permission.convertedAmount,7,"Ordinary Attack contributes to level threshold")
eq(payer.move,1,"Surplus Move refunded")
summary,payer,permission=bossPlan("ranged",0,0,true)
eq(permission.autoAllocations.leader,6,"Ranged conversion buys complete levels")
eq(permission.autoAllocations.other,1,"Ranged remainder can target another enemy")
eq(summary.moveSpent,14,"Ranged costs exactly two Move per point")
eq(payer.move,3,"Odd and insufficient-for-level Move remains")
summary,payer,permission=bossPlan("attack",0,3,false)
eq(permission.convertedAmount,3,"Cumbersome reservation still limits the pool")
eq(payer.move,5,"Reserved Move and surplus remain unconverted")
-- Once Ranged and Block settle, release unused primary Cumbersome
-- capacity but retain the already paid two-Move-per-Ranged cost.
local pool=ordinary("march","move",6)
local ranged=conversion("range","ranged")
local melee=conversion("melee","attack")
local rows={}
local result=M.plan({sources={pool,ranged,melee},allocated=rows,
    rowByGUID={a=1,b=2},targets={{sourceKey="range",targetGUID="a"},{sourceKey="melee",targetGUID="b"}},
    moveReserved={march=2},
    range=function(i)
        local total=0
        for _,s in ipairs(rows[i].sources) do total=total+s.ranged end
        return total>=1,true
    end,
    beforeBlock=function(used) eq(used.march,2,"Ranged cost is visible before Block") end,
    beforeAttack=function() return {march=0} end,
    attack=function(i)
        local total=0
        for _,s in ipairs(rows[i].sources) do total=total+s.attack end
        return total>=4,true
    end})
eq(result.moveSpent,6,"Refunded reservation can fund Attack without refunding Ranged cost")
eq(melee.convertedAmount,4,"Entire remaining unreserved pool is usable")
eq(pool.move,0,"Physical pool conserved")
print("Automatic combat pools: target order, deficit, refunds, phase order, boss levels and conservation passed")
