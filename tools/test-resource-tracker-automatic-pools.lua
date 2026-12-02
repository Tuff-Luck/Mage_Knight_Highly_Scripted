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
print("Automatic combat pools: target order, deficit, refunds, phase order and conservation passed")
