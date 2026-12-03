-- Automatic resource conversions are permissions to target, not fixed counters.
-- A fresh plan consumes the underlying physical pools exactly once. The caller
-- supplies the ordinary allocation and the real combat solvers as probes.
local M={}

local function copy(source)
    local result={}
    for key,value in pairs(source) do result[key]=value end
    return result
end

function M.portion(source,amount,psychic)
    local result=psychic and {guid=source.guid,key=source.key,name=source.name,
        kind=source.kind,phaseLocked=source.phaseLocked,noAttackPhase=source.noAttackPhase}
        or copy(source)
    result.autoMovePool,result.autoInfluencePool=nil,nil
    result.ranged,result.siege,result.block,result.attack,result.move,result.psychicInfluence=0,0,0,0,0,0
    result.autoAllocations,result.autoPsychicAllocations=nil,nil
    result.autoConversion,result.autoPsychic=nil,nil
    result.resources,result.details={},{}
    if psychic then
        result.convertedResource,result.convertedFamily,result.convertedAmount=nil,nil,nil
        result.psychicInfluence,result.psychicInfluenceCounts=amount,true
        result.details[1]={text="Influence "..amount.." → Psychic Block",amount=amount,
            key="influence",family="influence",icon="MKChoiceBlock",typeKey="M"}
    else
        local key,family=source.convertedResource,source.convertedFamily
        result[family]=amount
        result.convertedAmount=amount
        result.resources[key]=amount
        local detail=copy(source.details[1])
        detail.amount=amount
        detail.text=key.." "..amount
        result.details[1]=detail
        result.psychicInfluenceCounts=false
    end
    return result
end

function M.append(allocated,index,source)
    local row=allocated[index]
    if row==nil then
        row={range={},block={},attack={},sources={},details={}}
        allocated[index]=row
    end
    row.sources[#row.sources+1]=source
    for _,detail in ipairs(source.details) do
        row.details[#row.details+1]={source=source,detail=detail}
    end
    return row
end

local function positive(value)
    return math.max(0,math.floor(tonumber(value) or 0))
end

-- A zero deficit spends nothing. If the available pool cannot close the
-- deficit, show the maximum provisional allocation. Otherwise find the
-- smallest successful allocation using the real solver, not printed values.
function M.minimum(maximum,probe)
    maximum=positive(maximum)
    local done,legal,baseline=probe(0)
    if done or legal==false or maximum==0 then return 0 end
    local complete,possible,best=probe(maximum)
    if possible==false then return 0 end
    -- Level-based enemies supply a monotonic progress score from the real
    -- boss solver. When full defeat is impossible, buy the best reachable
    -- result, not the entire remaining pool. Ordinary enemies retain the
    -- provisional allocation for an incomplete attack/block.
    local partial=not complete and type(baseline)=="number" and type(best)=="number"
    if partial then
        if best<=baseline then return 0 end
    elseif not complete then
        return maximum
    end
    local lo,hi=1,maximum
    while lo<hi do
        local mid=math.floor((lo+hi)/2)
        local success,allowed,progress=probe(mid)
        if allowed~=false and (success or (partial and type(progress)=="number" and progress>=best)) then
            hi=mid
        else
            lo=mid+1
        end
    end
    return lo
end

function M.plan(ctx)
    local sources,rows=ctx.sources,ctx.allocated
    local byKey,ordered,move,influence,moveUsed,moveCapacity={},{},{},{},{},{}
    local summary={diplomacy=0,psychic=0,attack=0,ranged=0,moveSpent=0,influenceSpent=0}
    local locked=ctx.locked or function(_) return false end
    for _,source in ipairs(sources) do
        byKey[source.key]=source
        ordered[#ordered+1]=source
        local moveBudget=ctx.poolBudget~=nil and ctx.poolBudget(source,"move") or nil
        local influenceBudget=ctx.poolBudget~=nil and ctx.poolBudget(source,"influence") or nil
        if moveBudget~=nil then move[source.key]=positive(moveBudget)
        elseif not locked(source.key) then
            local raw=positive(source.autoMovePool or source.move)
            moveCapacity[source.key]=raw
            local reserved=positive((ctx.moveReserved or {})[source.key])
            move[source.key]=math.max(0,raw-reserved)
        end
        if influenceBudget~=nil then influence[source.key]=positive(influenceBudget)
        elseif not locked(source.key) then influence[source.key]=positive(source.autoInfluencePool) end
        if source.autoConversion then
            source.autoAllocations={}
            source.autoPaymentKeys={}
            source.autoPaymentAmounts={}
        end
        if source.autoPsychic then source.autoPsychicAllocations={} end
    end
    table.sort(ordered,function(a,b) return a.key<b.key end)
    local function available(pool,early)
        local total=0
        for _,source in ipairs(ordered) do
            if not early or not source.damagePhaseWound then total=total+(pool[source.key] or 0) end
        end
        return total
    end
    local psychicTargeted={}
    for _,event in ipairs(ctx.targets or {}) do
        local source=byKey[event.sourceKey]
        if source~=nil and source.autoPsychic and ctx.rowByGUID[event.targetGUID]~=nil then
            psychicTargeted[source.key]=true
        end
    end
    local function pay(source,pool,amount,early)
        -- Prefer cards without a Psychic target, preserving the physical
        -- source of an independently targeted Psychic Block when possible.
        local payers=ordered
        if pool==influence then
            payers={}
            for _,payer in ipairs(ordered) do
                if not psychicTargeted[payer.key] then payers[#payers+1]=payer end
            end
            for _,payer in ipairs(ordered) do
                if psychicTargeted[payer.key] then payers[#payers+1]=payer end
            end
        end
        for _,payer in ipairs(payers) do
            if amount<=0 then break end
            if not early or not payer.damagePhaseWound then
                local spent=math.min(pool[payer.key] or 0,amount)
                if spent>0 then
                    pool[payer.key]=pool[payer.key]-spent
                    source.autoPaymentKeys[payer.key]=true
                    source.autoPaymentAmounts[payer.key]=(source.autoPaymentAmounts[payer.key] or 0)+spent
                    if pool==move then moveUsed[payer.key]=(moveUsed[payer.key] or 0)+spent end
                    amount=amount-spent
                end
            end
        end
        assert(amount==0,"Automatic conversion exceeded its physical resource pool")
    end
    local requests={range={},block={},attack={}}
    local seen={}
    for _,event in ipairs(ctx.targets or {}) do
        local source=byKey[event.sourceKey]
        local index=ctx.rowByGUID[event.targetGUID]
        if source~=nil and index~=nil and not locked(source.key) then
            local family=source.convertedFamily
            local kind=source.autoConversion and ((family=="ranged" or family=="siege") and "range"
                or family=="block" and "block" or "attack")
                or source.autoPsychic and "block" or nil
            if kind~=nil and not (ctx.committed and kind~="attack") then
                local id=source.key..":"..event.targetGUID
                if not seen[id] then
                    seen[id]=true
                    requests[kind][#requests[kind]+1]={source=source,index=index,guid=event.targetGUID}
                end
            end
        end
    end
    local function allocate(request,kind)
        local source,index,guid=request.source,request.index,request.guid
        local psychic=not source.autoConversion
        if ctx.rangedDead~=nil and kind~="range" and ctx.rangedDead(index) then return end
        local isMove=kind~="block"
        local pool=isMove and move or influence
        local cost=kind=="range" and 2 or 1
        local early=kind=="range"
        local capacity=psychic and (pool[source.key] or 0) or available(pool,early)
        local max=math.floor(capacity/cost)
        local limit=ctx.limit~=nil and ctx.limit(index,kind,psychic) or nil
        if limit~=nil then max=math.min(max,positive(limit)) end
        local row=rows[index]
        if row==nil then
            row={range={},block={},attack={},sources={},details={}}
            rows[index]=row
        end
        local function probe(amount)
            if amount>0 then M.append(rows,index,M.portion(source,amount,psychic)) end
            local done,legal,progress=ctx[kind](index,psychic,source)
            if amount>0 then table.remove(row.sources) table.remove(row.details) end
            return done,legal,progress
        end
        local amount=M.minimum(max,probe)
        if amount==0 then return end
        if psychic then
            pool[source.key]=pool[source.key]-amount
            source.autoPsychicAllocations[guid]=amount
            summary.psychic=summary.psychic+amount
        else
            pay(source,pool,amount*cost,early)
            source.autoAllocations[guid]=amount
            local field=kind=="block" and "diplomacy" or kind=="range" and "ranged" or "attack"
            summary[field]=summary[field]+amount
        end
        if isMove then summary.moveSpent=summary.moveSpent+amount*cost
        else summary.influenceSpent=summary.influenceSpent+amount end
        M.append(rows,index,M.portion(source,amount,psychic))
    end
    -- Respect phase order for Agility, and targeting order within each phase.
    -- Psychic Block and Diplomacy draw from the same Influence budget.
    for _,request in ipairs(requests.range) do allocate(request,"range") end
    if ctx.beforeBlock~=nil then ctx.beforeBlock(moveUsed) end
    for _,request in ipairs(requests.block) do allocate(request,"block") end
    local finalReservations=ctx.beforeAttack~=nil and ctx.beforeAttack() or nil
    -- Ranged conversion has already paid its cost. The actual Block result
    -- may reserve a different amount (e.g. a Cumbersome enemy died in Ranged).
    -- Re-open only the unspent physical capacity, never the committed pool.
    if not ctx.committed and finalReservations~=nil then
        for key,raw in pairs(moveCapacity) do
            move[key]=math.max(0,raw-(moveUsed[key] or 0)-positive(finalReservations[key]))
        end
    end
    for _,request in ipairs(requests.attack) do allocate(request,"attack") end
    for _,source in ipairs(sources) do
        if source.autoConversion then
            local total=0
            for _,amount in pairs(source.autoAllocations) do total=total+amount end
            source.convertedAmount=total
            source[source.convertedFamily]=total
            source.resources[source.convertedResource]=total
            source.details[1].amount=total
            source.details[1].text=source.convertedResource.." "..total
        end
        if source.autoPsychic then
            local total=0
            for _,amount in pairs(source.autoPsychicAllocations) do total=total+amount end
            source.psychicInfluence=total
            source.psychicInfluenceCounts=false
        end
        local spent=moveUsed[source.key] or 0
        if spent>0 then
            source.move=math.max(0,(source.move or 0)-spent)
            source.resources.move=source.move
            for i=#source.details,1,-1 do
                local detail=source.details[i]
                if detail.key=="move" then
                    if source.move==0 then table.remove(source.details,i)
                    else detail.amount=source.move detail.text="Move "..source.move end
                end
            end
        end
    end
    return summary
end

return M
