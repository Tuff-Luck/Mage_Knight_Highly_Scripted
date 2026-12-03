-- One indivisible resource family of one physical source can have at most
-- one destination. All state belongs to the calling planning seat.
local movement=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningMove")
local influence=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningInfluence")
local enemyEffects=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningEnemyEffects")
local M={}
local families={"ranged","siege","block","attack","move","influence"}
local function amountFor(resources,family)
    local out,sum={},0
    for _,suffix in ipairs({"","Fire","Ice","ColdFire","Psychic"}) do
        local field=family..suffix
        local value=resources[field]
        if type(value)=="number" and value>0 then out[field]=value sum=sum+value end
    end
    return out,sum
end
function M.eligible(entry,family)
    return not entry.attackOnly or (family=="block" or family=="move" or family=="influence")
end
function M.group(entries,draft)
    local members,ids,live={},{},{}
    local first,last
    for i,entry in ipairs(entries) do
        if not entry.attackOnly then live[entry.guid]=true end
        if live[entry.guid] and draft.group and draft.group[entry.guid] then
            first=first or i last=i
            members[#members+1]=entry
            ids[#ids+1]=entry.guid
        end
    end
    for guid in pairs(draft.group or {}) do if not live[guid] then draft.group[guid]=nil end end
    if first and last>first then
        for i=first,last do
            if entries[i].attackOnly then return members,nil,"Cannot join across a defence-only token" end
        end
    end
    table.sort(ids)
    return members,#ids>=2 and ("group:"..table.concat(ids,",")) or nil
end
function M.rows(entries,records,draft,groupKey,defaultTarget)
    local rows,seen={},{}
    for _,record in ipairs(records or {}) do
        if type(record.resources)=="table" and not record.skipped then
            if record.enemyEffect and not record.effectFamily then
                for index=1,record.dodgeCount or 1 do
                local family=record.dodgeCount and ("effect"..index) or "effect"
                local key=record.guid.."#"..family
                seen[key]=true
                local spec=record.dodgeCount and {attackReduce=2} or record.enemyEffect
                local row={key=key,guid=record.guid,family=family,effect=spec,resources={},
                    label=(record.label or record.rule or record.guid)..(record.dodgeCount and (" -2 Attack ("..index..")") or " enemy effect"),
                    options={{key="none",label="Unassigned"}}}
                if row.effect.all==true then
                    row.automatic=true
                    row.options={}
                    draft.assignments[key]=nil
                else
                local eligible={}
                for _,entry in ipairs(entries) do
                    if enemyEffects.eligible(entry) then
                        eligible[#eligible+1]=entry
                        local option={key=entry.guid.."#"..family,enemy=entry.guid,phase=family,label=entry.data.name}
                        row.options[#row.options+1]=option
                        if draft.assignments[key]==option.key then row.target=option end
                    end
                end
                if not row.target then
                    draft.assignments[key]=nil
                    local wanted=defaultTarget and defaultTarget(row,eligible)
                    for _,option in ipairs(row.options) do
                        if option.enemy and option.key==wanted then row.target=option draft.assignments[key]=wanted break end
                    end
                end
                end -- direct target only
                rows[#rows+1]=row
                end
            end
            for _,family in ipairs(families) do
                local resources,sum=amountFor(record.resources,family)
                local key=record.guid.."#"..family
                if sum>0 and not seen[key] and (family~="move" or record.moveRole=="combat")
                    and (family~="influence" or record.influenceRole=="combat") then
                    seen[key]=true
                    local row={key=key,guid=record.guid,family=family,resources=resources,
                        label=(record.label or record.rule or record.guid).." "..family.." "..sum,options={{key="none",label="Unassigned"}}}
                    if record.effectFamily==family then row.effect=record.enemyEffect end
                    if record.dodgeCount and family=="attack" then row.hideControl=true end
                    local eligible={}
                    for index,e in ipairs(entries) do
                        local name=index..". "..e.data.name
                        if not M.eligible(e,family) or (row.effect and not enemyEffects.eligible(e)) then
                            -- No offensive target on a defensive-only entry.
                        elseif family=="ranged" or family=="siege" then
                            row.options[#row.options+1]={key=e.guid.."#range",enemy=e.guid,phase="range",label=name.." R/S"}
                            row.options[#row.options+1]={key=e.guid.."#attack",enemy=e.guid,phase="attack",label=name.." Attack"}
                        elseif (family~="move" or movement.cumbersome(e))
                            and (family~="influence" or influence.psychic(e)) then
                            eligible[#eligible+1]=e
                            row.options[#row.options+1]={key=e.guid.."#"..family,enemy=e.guid,phase=family,label=name}
                        end
                    end
                    if groupKey and family~="block" and family~="move" and family~="influence" then
                        if family=="ranged" or family=="siege" then
                            row.options[#row.options+1]={key=groupKey.."#range",enemy=groupKey,phase="range",label="Group R/S"}
                        end
                        row.options[#row.options+1]={key=groupKey.."#attack",enemy=groupKey,phase="attack",label="Group Attack"}
                    end
                    local selected=draft.assignments[key]
                    for _,option in ipairs(row.options) do
                        if option.key==selected and option.enemy then row.target=option break end
                    end
                    if not row.target then
                        draft.assignments[key]=nil
                        if draft.manualMelee then draft.manualMelee[key]=nil end
                        if defaultTarget then
                            local wanted=defaultTarget(row,row.effect and eligible or entries)
                            for _,option in ipairs(row.options) do
                                if option.enemy and option.key==wanted then
                                    row.target=option
                                    draft.assignments[key]=option.key
                                    break
                                end
                            end
                        end
                    end
                    if (family~="move" and family~="influence") or #row.options>1 then rows[#rows+1]=row end
                end
            end
        end
    end
    for key in pairs(draft.assignments) do
        if not seen[key] then
            draft.assignments[key]=nil
            if draft.manualMelee then draft.manualMelee[key]=nil end
        end
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    return rows
end
function M.current(rows,draft)
    for i,row in ipairs(rows or {}) do if row.key==draft.cursor then return row,i end end
    return (rows or {})[1],1
end
function M.label(rows,draft)
    local row,index=M.current(rows,draft)
    if not row then return "No combat resources" end
    return index.."/"..#rows.." "..row.label.." > "..(row.automatic and "All enemies" or row.target and row.target.label or "Unassigned")
end
function M.click(rows,draft,button)
    local row,index=M.current(rows,draft)
    if not row then return false end
    if button=="-2" then
        draft.cursor=rows[index%#rows+1].key
        return "navigate"
    end
    if button~="-1" or row.automatic or #row.options==0 then return false end
    local current=1
    for i,option in ipairs(row.options) do
        if row.target and option.key==row.target.key then current=i break end
    end
    local option=row.options[current%#row.options+1]
    if draft.attackSlots then draft.attackSlots[row.key]=nil end
    draft.assignments[row.key]=option.enemy and option.key or nil
    draft.manualMelee=draft.manualMelee or {}
    draft.manualMelee[row.key]=((row.family=="ranged" or row.family=="siege") and option.phase=="attack") or nil
    draft.cursor=row.key
    return "changed"
end
return M
