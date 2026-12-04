-- Event-driven, seat-local coalescing. No global polling or UI rebuild.
-- Only dirty objects are sampled while a request is pending.
local M={}
function M.cancel(context)
    context.pendingRead=nil
end
function M.queue(context,guid,waitForDie,deps)
    if not deps.valid(context) then return end
    local pending=context.pendingRead
    if pending~=nil then
        if guid~=nil then pending.guids[guid]=pending.guids[guid] or waitForDie==true end
        pending.quiet=0
        if guid~=nil then pending.faces[guid]=nil end
        return
    end
    pending={guids={},faces={},quiet=0,attempts=0}
    if guid~=nil then pending.guids[guid]=waitForDie==true end
    context.pendingRead=pending
    local function sample()
        if context.pendingRead~=pending then return end
        if not deps.valid(context) then
            context.pendingRead=nil
            return
        end
        pending.attempts=pending.attempts+1
        local ready=true
        for id,die in pairs(pending.guids) do
            local obj=deps.getObject(id)
            if obj~=nil then
                if not deps.ready(obj) then
                    ready=false
                    pending.faces[id]=nil
                elseif die and context.live and deps.dieFace then
                    -- Released mana dice can wobble indefinitely. Use the same
                    -- visible-face recognition as production, not resting=true.
                    local face=deps.dieFace(obj)
                    if face==nil or pending.faces[id]~=face then ready=false end
                    pending.faces[id]=face
                elseif die and obj.resting==false then ready=false end
            end
        end
        if ready then pending.quiet=pending.quiet+1 else pending.quiet=0 end
        -- Two quiet samples allow delayed zone/rotation events to coalesce.
        -- Bound the wait for a perpetually wobbling die or held object.
        if pending.quiet<2 and pending.attempts<120 then
            deps.wait(sample,6)
            return
        end
        context.pendingRead=nil
        if deps.valid(context) then deps.refresh(context) end
    end
    deps.wait(sample,6)
end
function M.zone(contexts,ctx,deps)
    if ctx==nil or ctx.zoneInfo==nil or ctx.obj==nil then return end
    local context=contexts[ctx.zoneInfo.seatPos]
    if context==nil or not deps.valid(context) then return end
    if ctx.zoneInfo.kind=="unit" then
        if deps.unitRelevant and deps.unitRelevant(context,ctx.obj) then
            M.queue(context,ctx.objGUID,ctx.obj.type=="Dice",deps)
        end
        return
    end
    if ctx.zoneInfo.kind=="crystal" then
        if deps.inventoryRelevant and deps.inventoryRelevant(context,ctx.obj) then
            M.queue(context,ctx.objGUID,false,deps)
        end
        return
    end
    if ctx.zoneInfo.kind~="play" or not deps.relevant(ctx.obj) then return end
    context.members=context.members or {}
    context.members[ctx.objGUID]=true
    if deps.rememberPlay then deps.rememberPlay(context,ctx.obj) end
    M.queue(context,ctx.objGUID,ctx.obj.type=="Dice",deps)
end
function M.object(contexts,obj,waitForDie,deps)
    if obj==nil or obj.guid==nil or not deps.relevant(obj) then return end
    for _,context in pairs(contexts) do
        if deps.valid(context) and ((context.members~=nil and context.members[obj.guid])
            or deps.inside(context,obj)) then
            if deps.rememberPlay then deps.rememberPlay(context,obj) end
            M.queue(context,obj.guid,waitForDie==true or obj.type=="Dice",deps)
        end
    end
end
return M
