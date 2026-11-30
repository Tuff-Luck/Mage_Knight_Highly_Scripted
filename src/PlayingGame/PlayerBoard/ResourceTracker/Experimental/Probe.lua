-- Manual opt-in feasibility probe. NEVER run while playing a real game:
-- Global UI.setXmlTable rebuilds the entire UI. Reload a disposable save after.
local panels=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.SeatPanels")
local originalXml,contexts=nil,nil

function resourceTrackerExperimentNoop() end

function resourceTrackerExperimentStart(options)
    if originalXml~=nil then return false,"Probe already running" end
    options=type(options)=="table" and options or {}
    local seats=options.seatColors
    if seats==nil then
        seats={}
        for index,entry in ipairs(turnOrder or {}) do
            local seat=entry.seatPos
            local color=positionToColor(index)
            if seat~=nil and seat>=1 and seat<=4 and color~="Black" and color~="Grey" then seats[seat]=color end
        end
    end
    local xml=UI.getXmlTable()
    local ok,combined,newContexts,stats=pcall(panels.build,xml,seats,options.maxEnemyRows,options.showAllOnBlack)
    if not ok then print("Multiplayer probe: "..tostring(combined)) return false end
    originalXml,contexts=xml,newContexts
    local applied,err=pcall(UI.setXmlTable,combined)
    if not applied or err==false then
        print("Multiplayer probe UI failed: "..tostring(err))
        resourceTrackerExperimentStop()
        return false
    end
    print("Multiplayer probe: "..stats.seats.." seats, "..stats.baseNodes.." original nodes + "..stats.nodes.." probe nodes = "..stats.totalNodes)
    -- TTS explicitly warns that attributes are stale while UI.loading is true.
    -- Wait for the rebuild, not a fixed number of frames.
    safeWaitCondition("MultiplayerCalculatorProbe",function()
        if contexts~=newContexts then return end
        for seat,context in pairs(newContexts) do
            local root=UI.getAttribute(panels.id(seat,"ResourceTracker"),"visibility")
            local combat=UI.getAttribute(panels.id(seat,"CombatEnemyPanel"),"visibility")
            if root~=context.visibility or combat~=context.visibility then
                print("Multiplayer probe: seat "..seat.." UI missing or visibility mismatch; reload the test save")
            else
                panels.initialize(UI,context)
                print("Multiplayer probe: seat "..seat.." ("..context.visibility..") roots found")
                for _,id in ipairs({"ResourceTrackerDetail","resourceTrackerText","MovemAmountPlainText","CombatEnemyRow1Name","Canary"}) do
                    local qualified=panels.id(seat,id)
                    print("  "..id.." active="..tostring(UI.getAttribute(qualified,"active"))
                        .." text="..tostring(UI.getAttribute(qualified,"text")))
                end
            end
        end
    end,function() return contexts~=newContexts or UI.loading~=true end,15,function()
        if contexts==newContexts then print("Multiplayer probe: UI rebuild still loading; reload the disposable save") end
    end)
    return stats
end

function resourceTrackerExperimentClick(player,button,id)
    if contexts==nil or player==nil then return end
    local context=panels.click(contexts,player.color,button,id)
    if context~=nil then panels.render(UI,context) end
end

function resourceTrackerExperimentStop()
    if originalXml==nil then return false end
    local xml=originalXml
    originalXml,contexts=nil,nil
    local ok,err=pcall(UI.setXmlTable,xml)
    if not ok then print("Multiplayer probe restore failed: "..tostring(err)) end
    return ok
end
