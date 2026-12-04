-- Conservative, reversible test lock. Never invokes the authoritative wound
-- ledger or commits physical wounds. Only plain Lua snapshots are retained.
local damage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.DamageCalculation").preparation(function() return nil end)
local targeting=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningTargets")
local linkCommitment=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopLinkCommitment")
local M={}
function M.copy(value)
    if type(value)~="table" then return value end
    local out={}
    for key,item in pairs(value) do out[key]=M.copy(item) end
    return out
end
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for key,value in pairs(a) do if not equal(value,b[key]) then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
local function earlyFields(resources)
    local out={}
    for key,value in pairs(resources or {}) do
        if type(key)=="string" and type(value)=="number" and value~=0
            and (key:match("^block") or key:match("^ranged") or key:match("^siege")) then
            out[key]=value
        end
    end
    return out
end
function M.candidate(preview,result,combatDraft,damageDraft,units,heroArmour,epoch,scope,entries)
    if not preview or preview.deferred or not preview.damagePreview then return nil,"No supported fight" end
    if (result.unsupported or 0)>0 or result.partial~=nil or result.manaDeferred or result.unsettled
        or result.unitManaDeferred or preview.damagePreview.partial then return nil,"Partial or moving inputs" end
    if preview.group and (preview.group.rangeConflict or preview.group.attackConflict) then return nil,"Group conflict" end
    local effects,earlyOwners={},{}
    for _,row in ipairs(preview.rows or {}) do
        if row.effect then
            if not scope then return nil,"Enemy effect draft only" end
            if not row.automatic and not row.target then return nil,"Unassigned enemy effect" end
            effects[row.key]={source=row.guid,spec=M.copy(row.effect),
                target=row.target and row.target.enemy,automatic=row.automatic==true,
                slot=row.attackSlot,signature=row.slotSignature}
            earlyOwners[row.guid]=true
        end
    end
    local early,targets,enemies={},{},{}
    for _,record in ipairs(result.observed or {}) do
        local fields=earlyFields(record.resources)
        if record.moveRole=="combat" and record.resources then fields.move=record.resources.move end
        if record.influenceRole=="combat" and record.resources then fields.influence=record.resources.influence end
        if next(fields)~=nil then early[record.guid]=fields earlyOwners[record.guid]=true end
    end
    for _,row in ipairs(preview.rows or {}) do
        if row.target and (row.target.phase=="range" or row.target.phase=="block" or row.target.phase=="move" or row.target.phase=="influence") then
            targets[row.key]=row.target.key
        elseif scope and (row.family=="block" or row.family=="move" or row.family=="influence"
            or row.family=="ranged" or row.family=="siege") and not row.target then
            return nil,"Unassigned early resource"
        end
    end
    for i,enemy in ipairs(preview.enemies or {preview}) do
        if enemy.incomplete then return nil,"Partial enemy result" end
        if enemy.preview then return nil,"Leader preview only" end
        enemies[i]={guid=enemy.guid,armour=enemy.armour,range=enemy.range,
            bossLevel=enemy.bossLevel,bossRangeLevels=enemy.bossLevel and enemy.bossRangeLevels or nil,
            rangeDefeat=enemy.rangeDefeat==true,blocked=enemy.blocked==true,damage=enemy.damage}
    end
    local group={}
    for guid,chosen in pairs(combatDraft.group or {}) do if chosen then group[guid]=true end end
    local candidate={epoch=epoch,early=early,earlyTargets=targets,enemies=enemies,group=group,
        units=M.copy(units),heroArmour=heroArmour,damageTargets=M.copy(damageDraft.targets or {}),
        outcome=damage.defenseOutcome(preview.damagePreview.items),
        damage=M.copy(preview.damagePreview)}
    if scope then
        local observedEnemies,resources,payments,choices,earlyResults={},{},{},{},{}
        local graph,reason=linkCommitment.describe(result)
        if not graph then return nil,reason end
        local unitProof,unitReason=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment").describe(result,units)
        if not unitProof then return nil,unitReason end
        for guid in pairs(unitProof.resources or {}) do earlyOwners[guid]=true end
        -- Freeze the whole ordinary link component, including the otherwise
        -- neutral support card and tilted discard. Late targeting stays editable.
        for guid in pairs(graph.objects) do earlyOwners[guid]=true end
        local actual={}
        for _,entry in ipairs(entries or {}) do
            actual[entry.guid]=true
            observedEnemies[entry.guid]={data=M.copy(entry.data),perks=M.copy(entry.perks)}
        end
        local expected={}
        for _,guid in ipairs(scope.enemies or {}) do expected[guid]=true end
        if not next(expected) or not equal(actual,expected) then return nil,"Unverified defender set" end
        local calculated={}
        for _,enemy in ipairs(preview.enemies or {preview}) do
            calculated[enemy.guid]=true
            earlyResults[enemy.guid]={printedAttacks=enemy.printedAttacks,blockAmounts=enemy.blockAmounts,
                rangeArmour=enemy.rangeArmour,rangeFortification=enemy.rangeFortification,
                moveSpent=enemy.moveSpent,influenceSpent=enemy.influenceSpent}
        end
        if not equal(actual,calculated) then return nil,"Unverified calculation scope" end
        for _,record in ipairs(result.observed or {}) do
            if earlyOwners[record.guid] then
                resources[record.guid]={rule=record.rule,posture=record.posture,powered=record.powered,
                    linkedBy=record.linkedBy,linkedTarget=record.linkedTarget,consumedBy=record.consumedBy,
                    dodgeCount=record.dodgeCount,splitTargets=record.splitTargets}
            end
        end
        for guid,owner in pairs(result.manaAssigned or {}) do
            if earlyOwners[owner] then payments[guid]=owner end
        end
        for guid,owner in pairs(result.unitManaOwners or {}) do
            if earlyOwners[owner] then payments[guid]=owner end
        end
        for _,row in ipairs(result.choiceRows or {}) do
            if earlyOwners[row.guid] then choices[row.guid]={selected=row.selected,powered=row.powered,sideways=row.sideways} end
        end
        candidate.coopScope=M.copy(scope)
        candidate.coopDefence={effects=effects,observedEnemies=observedEnemies,resources=resources,
            links=graph,unitProof=unitProof,
            manaObservation=(function()
                local observed={}
                for guid in pairs(payments) do observed[guid]=M.copy((result.coopManaObservation or {})[guid]) end
                return observed
            end)(),manaDay=result.coopManaDay,
            payments=payments,choices=choices,earlyResults=earlyResults,
            rangeGroup=preview.group and {range=preview.group.range,armour=preview.group.rangeArmour,
                defeat=preview.group.rangeDefeat==true} or nil,
            damageResults=M.copy(preview.damagePreview.results),
            heroWounds=preview.damagePreview.heroWounds,unitWounds=preview.damagePreview.unitWounds,
            discard=preview.damagePreview.discard,paralyse=preview.damagePreview.paralyse}
    end
    return candidate
end
function M.check(lock,candidate)
    if not lock or not candidate then return false end
    for _,key in ipairs({"epoch","early","earlyTargets","enemies","group","units","heroArmour","damageTargets","coopScope","coopDefence","coopOtherWounds"}) do
        if not equal(lock[key],candidate[key]) then return false end
    end
    return damage.defenseOutcomeMatches(lock.outcome,candidate.damage.items)
end
function M.begin(candidate)
    if not candidate then return nil end
    return M.copy(candidate)
end
-- The regular Attack selector must never offer early-phase destinations.
-- Keep the original full rows available to the arrow projection.
function M.attackRows(preview)
    local rows={}
    for _,row in ipairs(preview and preview.rows or {}) do
        if not row.effect and not row.automatic and not row.family:match("^effect")
            and row.family~="block" and row.family~="move" and row.family~="influence"
            and (not row.target or row.target.phase~="range") then
            local copy=M.copy(row)
            copy.options={}
            for _,option in ipairs(row.options) do
                if not option.enemy or option.phase=="attack" then copy.options[#copy.options+1]=option end
            end
            if #copy.options>1 then rows[#rows+1]=copy end
        end
    end
    return rows
end
-- The authoritative destination is the first member of the frozen group.
-- No individual member of a joined group can receive a second allocation.
M.committedDestinations=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CommittedDestinations").resolve
-- New late cards must be absent from the original observation and
-- independent. A fixed printed effect is read from the real catalogue,
-- not inferred from a stale target preference.
local function offensiveVector(effect)
    if type(effect)~="table" then return nil end
    local family,amount,resources=nil,0,{}
    for key,value in pairs(effect) do
        if key~="key" then
            if type(key)~="string" or type(value)~="number" or value<0 or value%1~=0 then return nil end
            local f=key:match("^(attack)") or key:match("^(ranged)") or key:match("^(siege)")
            local suffix=f and key:sub(#f+1)
            if not f or not ({[""]=true,Fire=true,Ice=true,ColdFire=true,Psychic=true})[suffix] then return nil end
            if value>0 then
                if family and family~=f then return nil end
                family=f amount=amount+value resources[key]=value
            end
        end
    end
    if not family or amount<=0 then return nil end
    return {family=family,resources=resources,amount=amount}
end

-- Only explicit keys or single-field choices have a stable production ID.
local function offensiveChoices(choices)
    local options,seen={},{}
    for _,effect in ipairs(choices or {}) do
        if type(effect)~="table" then return nil end
        local key=effect.key
        if key==nil then
            for field in pairs(effect) do
                if key~=nil then return nil end
                key=field
            end
        end
        if type(key)~="string" or not key:match("^[%w_]+$") or seen[key] then return nil end
        seen[key]=true
        local vector=offensiveVector(effect)
        if vector then
            local labels={}
            for field in pairs(vector.resources) do labels[#labels+1]=field end
            table.sort(labels)
            vector.key=key
            vector.label=table.concat(labels,"/").." "..vector.amount
            options[#options+1]=vector
        end
    end
    return options
end

function M.newLateCard(lock,receipt,guid,data,rule,posture,mana,day,blackMana,effectMana,discardGUID)
    if not lock or not receipt or receipt.status~="complete"
        or lock.coopLateNewAllowed~=true or type(lock.coopPreDamageObjects)~="table"
        or lock.coopPreDamageObjects[guid] or (lock.objectKeys or {})[guid]
        or (lock.coopUnavailableAttack or {})[guid] or (receipt.delivered or {})[guid]
        or not data then return nil end
    local name=type(data.name)=="table" and data.name[1] or data.name or guid
    if posture=="sideways" then
        if mana or blackMana or effectMana or discardGUID or not ({Starting=true,["Advanced Action"]=true,Spell=true,Artifact=true})[data.cardType] then return nil end
        return {family="attack",posture="sideways",name=name,resources={attack=1},amount=1}
    end
    local spell=data.cardType=="Spell"
    if (posture and posture~="upright") or data.resourceTracked==false or data.resourceAlwaysNeutral
        or (not spell and data.cardType~="Starting" and data.cardType~="Advanced Action")
        or type(rule)~="table" then return nil end
    local special=spell and data.resourceKey=="spellManaBolt" and rule.effectManaChoice
    local discardRule=not spell and data.resourceKey=="improvisation"
        and rule.requiredLink and rule.requiredLink.mode=="discard"
    if discardRule then
        if type(discardGUID)~="string" or discardGUID==guid or lock.coopPreDamageObjects[discardGUID]
            or (lock.objectKeys or {})[discardGUID] or (lock.sourceKeys or {})[discardGUID]
            or (lock.coopUnavailableAttack or {})[discardGUID] or (receipt.delivered or {})[discardGUID]
            or (lock.rangeObjectKeys or {})[discardGUID] or (lock.coopLinks and (lock.coopLinks.objects or {})[discardGUID]) then return nil end
    elseif discardGUID then return nil end
    for key in pairs(rule) do
        -- Only fixed, independent Spell effects are admitted here; choices
        -- and conditional effects require their own payment/effect policy.
        if key~="normal" and key~="powered" and key~="normalChoices"
            and not (key=="poweredChoices")
            and not (special and key=="effectManaChoice")
            and not (discardRule and key=="requiredLink")
            and not (not spell and key=="normalPartial")
            and not (not spell and key=="normalTrackerNeutral")
            and not (not spell and key=="blockedEnemyAttackBonus") then return nil end
    end
    local effect=rule.normal
    if spell and (not mana or (not special and (rule.normalChoices or (blackMana and rule.poweredChoices)))) then return nil end
    if effectMana and not special then return nil end
    if special and not effectMana then return nil end
    if blackMana and (not spell or day~=false or blackMana.color~="Black"
        or not blackMana.guid or blackMana.guid==mana.guid
        or (blackMana.kind~="Dice" and blackMana.kind~="Figurine")) then return nil end
    if not spell and not mana and rule.normalTrackerNeutral then return nil end
    local allowed,anyColor
    if special then
        -- Mana Bolt: two basic tokens, plus a distinct Black token for
        -- Thunderbolt. Let production enumerate the legal role assignments.
        local payments={mana,effectMana}
        if blackMana then payments[3]=blackMana end
        local seen={}
        for _,token in ipairs(payments) do
            if not token.guid or seen[token.guid] or (token.kind~="Dice" and token.kind~="Figurine")
                or not ({Red=true,Blue=true,White=true,Green=true,Gold=day==true,Black=day==false})[token.color] then return nil end
            seen[token.guid]=true
        end
        if mana.color=="Black" or effectMana.color=="Black" then return nil end
        local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
        allowed,anyColor=payment.effectManaPossibilities(special,payments,blackMana~=nil,day==true,day==false)
    elseif mana then
        if not ({Red=true,Blue=true,White=true,Green=true,Gold=true})[mana.color] then return nil end
        local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
        local matched=false
        for _,color in ipairs(type(data.color)=="string" and {data.color} or data.color or {}) do
            if payment.basicPayment(mana.color,color,day==true) then matched=true end
        end
        if not matched or not mana.guid or (mana.kind~="Dice" and mana.kind~="Figurine") then return nil end
        if spell then
            -- A stronger ordinary Spell requires a distinct physical Black
            -- token, not a virtual wildcard or a second casting token.
            local payments={mana}
            if blackMana then payments[2]=blackMana end
            local cast,strong=payment.ordinarySpellRoles(payments,day==false)
            if not cast or strong~=(blackMana~=nil) then return nil end
            if strong then effect=rule.powered end
        else
            effect=rule.powered
        end
    end
    local choices
    if special then
        if blackMana then choices=rule.poweredChoices else choices=rule.normalChoices end
        if type(choices)~="table" then return nil end
    elseif not spell then
        if mana then choices=rule.poweredChoices else choices=rule.normalChoices end
    end
    if choices and rule.blockedEnemyAttackBonus then return nil end
    local options,selected
    if choices then
        options=offensiveChoices(choices)
        if not options then return nil end
        if special and not anyColor then
            local legal={}
            for _,option in ipairs(options) do if allowed[option.key] then legal[#legal+1]=option end end
            options=legal
        end
        if #options==0 then return nil end
        local wanted=(receipt.lateCardChoices or {})[guid]
        selected=options[1]
        for _,option in ipairs(options) do if option.key==wanted then selected=option break end end
        effect=selected.resources
    end
    if type(effect)~="table" then return nil end
    if rule.blockedEnemyAttackBonus then
        -- Older receipts have no independently verified blocked count.
        if type(lock.coopBlockedEnemies)~="number" or lock.coopBlockedEnemies<0
            or lock.coopBlockedEnemies%1~=0 then return nil end
        effect=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.BlockedEnemyAttackBonus").apply(
            effect,rule.blockedEnemyAttackBonus,mana~=nil,lock.coopBlockedEnemies)
    end
    local vector=offensiveVector(effect)
    if not vector then return nil end
    vector.posture="upright"
    vector.name=name
    vector.mana=mana and M.copy(mana) or nil
    vector.discardGUID=discardGUID
    if spell then
        vector.spell=true
        vector.blackMana=blackMana and M.copy(blackMana) or nil
        vector.effectMana=effectMana and M.copy(effectMana) or nil
    end
    if selected then
        vector.choice=selected.key
        vector.options=options
    end
    return vector
end

-- Match the exact single direct payment that production actually assigned.
-- A powered flag alone could be supplied by a Skill, link or virtual mana.
function M.matchesLateChoicePayment(proof,guid,powered,usedMana,powerColors)
    if not proof or not proof.choice or proof.spell then return false end
    local mana=proof.mana
    if (powered==true)~=(mana~=nil) then return false end
    local count=0
    for token,owner in pairs(usedMana or {}) do
        if owner==guid then
            if not mana or token~=mana.guid then return false end
            count=count+1
        end
    end
    if not mana then return count==0 end
    if count~=1 or not powerColors or powerColors[mana.color]~=true then return false end
    for color in pairs(powerColors) do if color~=mana.color then return false end end
    return true
end

-- A normal/strong Spell proof must match the actual production cast,
-- side and complete set of assigned physical mana GUIDs.
function M.matchesLateSpellPayment(proof,guid,record,usedMana)
    if not proof or not proof.spell or not proof.mana or not record
        or record.spellCastPaid~=true or (record.powered==true)~=(proof.blackMana~=nil) then return false end
    local expected={[proof.mana.guid]=true}
    if proof.blackMana then
        if expected[proof.blackMana.guid] then return false end
        expected[proof.blackMana.guid]=true
    end
    if proof.effectMana then
        if expected[proof.effectMana.guid] then return false end
        expected[proof.effectMana.guid]=true
    end
    for token,owner in pairs(usedMana or {}) do
        if owner==guid then
            if not expected[token] then return false end
            expected[token]=nil
        end
    end
    return next(expected)==nil
end

function M.lateCardChoiceRows(proofs)
    local rows={}
    for guid,proof in pairs(proofs or {}) do
        if proof.choice and #(proof.options or {})>1 then
            rows[#rows+1]={guid=guid,kind="card",lateCard=true,selected=proof.choice,
                options=M.copy(proof.options)}
        end
    end
    table.sort(rows,function(a,b) return a.guid<b.guid end)
    return rows
end

function M.selectLateCardChoice(receipt,row,key)
    if not receipt or receipt.status~="complete" or not row or not row.lateCard then return false end
    local proof=(receipt.lateAddedCards or {})[row.guid]
    if not proof or not proof.choice then return false end
    for _,option in ipairs(proof.options or {}) do
        if option.key==key then
            receipt.lateCardChoices=receipt.lateCardChoices or {}
            receipt.lateCardChoices[row.guid]=key
            return true
        end
    end
    return false
end
-- A late payment is only a reversible observation, never a reservation.
-- Reject dice still in Source transition and all committed/queued tokens.
function M.lateManaAvailable(state,seat,guid,kind)
    local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment")
    if policy.heldForReturn(state,guid) or policy.reserved(state,guid) then return false end
    local claim=state and state.manaClaimHeldDice and state.manaClaimHeldDice[guid]
    if claim and claim.round==state.currentRound then return false end
    return kind~="Dice" or policy.sourcePaymentReady(state,seat,guid)
end
-- Shared settled-card payment observation for private preview and handover.
-- A Spell may have one casting token and one Black token, in either order.
-- Everything else retains the original one-token independent-card limit.
function M.observeLateCardPayment(state,seat,obj,zone,objects,posture,spell,physical,skills,special,discardData)
    if not obj or not zone or obj.type~="Card" or obj.is_face_down
        or not physical.readyForXZ(obj) or physical.cardPosture(obj)~=posture
        or not physical.zoneFootprintContainsXZ(obj,zone) then return false end
    local footprint=physical.footprint(obj)
    local mana,black,extra,discard=nil,nil,nil,nil
    for _,other in ipairs(objects or {}) do
        if other.guid~=obj.guid and (other.type=="Card" or other.type=="Dice"
            or physical.manaColor(other)~=nil or (skills or {})[other.guid])
            and physical.overlaps(footprint,physical.footprint(other)) then
            if discardData and posture=="upright" and other.type=="Card" then
                local data=discardData(other.guid)
                if discard or not data or data.full~=nil or not ({Starting=true,["Advanced Action"]=true,Spell=true})[data.cardType]
                    or other.is_face_down or not physical.readyForXZ(other) or physical.cardPosture(other)~="discard"
                    or not physical.zoneFootprintContainsXZ(other,zone)
                    or (other.getGMNotes and (other.getGMNotes()=="Quest" or other.getGMNotes()=="Wound")) then return false end
                local area=physical.footprint(other)
                for _,candidate in ipairs(objects or {}) do
                    if candidate.guid~=obj.guid and candidate.guid~=other.guid
                        and (candidate.type=="Card" or candidate.type=="Dice" or physical.manaColor(candidate)~=nil
                            or (skills or {})[candidate.guid])
                        and physical.overlaps(area,physical.footprint(candidate)) then return false end
                end
                discard=other.guid
            else
            local color=physical.readyForXZ(other) and physical.manaColor(other)
            if posture~="upright" or not color or (other.type~="Dice" and other.type~="Figurine")
                or not physical.zoneFootprintContainsXZ(other,zone)
                or not M.lateManaAvailable(state,seat,other.guid,other.type) then return false end
            for _,card in ipairs(objects or {}) do
                if card.guid~=obj.guid and card.type=="Card"
                    and physical.overlaps(physical.footprint(card),physical.footprint(other)) then return false end
            end
            local token={guid=other.guid,color=color,kind=other.type}
            if spell and color=="Black" then
                if black then return false end
                black=token
            else
                if mana then
                    if not special or extra then return false end
                    extra=token
                else mana=token end
            end
            end
        end
    end
    if black and not mana then return false end
    -- Canonical ordering is only identity storage; roles are enumerated.
    if extra and extra.guid<mana.guid then mana,extra=extra,mana end
    if discardData and not discard then return false end
    return true,mana,black,extra,discard
end

-- Verify production actually consumed the precise discard, not merely a
-- geometrically nearby card. No repeated or boosted link is permitted.
function M.matchesLateDiscard(proof,guid,linked,discarded,hasDiscard)
    return proof and proof.discardGUID~=nil and hasDiscard==true
        and linked==proof.discardGUID and discarded==guid
end

function M.matchesLateDiscardRecords(proof,guid,record,cost,usedMana)
    if not proof or not proof.discardGUID or not record or not cost or record.complete~=true
        or record.compositeAction or record.repeatLink or record.linkedSkill
        or not M.matchesLateChoicePayment(proof,guid,record.powered,usedMana,
            proof.mana and {[proof.mana.color]=true} or nil) then return false end
    local found=false
    for _,link in ipairs(record.links or {}) do
        if link==proof.discardGUID and not found then found=true
        elseif not proof.mana or link~=proof.mana.guid then return false end
    end
    if not found or #(cost.links or {})~=1 or cost.links[1]~=guid then return false end
    for _,value in pairs(cost.resources or {}) do
        if type(value)=="number" and value~=0 then return false end
    end
    for _,owner in pairs(usedMana or {}) do if owner==proof.discardGUID then return false end end
    return true
end

-- A late stronger-side pair is deliberately limited to fixed offensive
-- recipients. Neither physical card may have participated before Damage.
local function freshLinkObject(lock,receipt,guid)
    return type(guid)=="string" and lock and receipt and receipt.status=="complete"
        and lock.coopLateNewAllowed==true and type(lock.coopPreDamageObjects)=="table"
        and not lock.coopPreDamageObjects[guid] and not (lock.objectKeys or {})[guid]
        and not (lock.sourceKeys or {})[guid] and not (lock.rangeObjectKeys or {})[guid]
        and not (lock.coopUnavailableAttack or {})[guid] and not (receipt.delivered or {})[guid]
        and not (lock.coopLinks and (lock.coopLinks.objects or {})[guid])
end

function M.newLateBoost(lock,receipt,guid,data,rule,sourceGUID,sourceData,sourceRule,mana,day)
    if guid==sourceGUID or not freshLinkObject(lock,receipt,guid)
        or not freshLinkObject(lock,receipt,sourceGUID) or not data or not sourceData
        or not ({Starting=true,["Advanced Action"]=true})[data.cardType]
        or not ({Starting=true,["Advanced Action"]=true})[sourceData.cardType]
        or data.resourceTracked==false or data.resourceAlwaysNeutral
        or (sourceData.resourceKey~="concentration" and sourceData.resourceKey~="willFocus")
        or type(rule)~="table" or type(sourceRule)~="table" or not sourceRule.poweredLink
        or sourceRule.poweredLink.mode~="stronger" or rule.poweredChoices
        or not mana or not mana.guid or (mana.kind~="Dice" and mana.kind~="Figurine")
        or not ({Red=true,Blue=true,Green=true,White=true,Gold=true})[mana.color] then return nil end
    for key in pairs(sourceRule) do
        if key~="normalTrackerNeutral" and key~="poweredLink" then return nil end
    end
    for key in pairs(rule) do
        if not ({normal=true,powered=true,normalChoices=true,normalPartial=true,normalTrackerNeutral=true})[key] then return nil end
    end
    local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
    local matched=false
    for _,color in ipairs(type(sourceData.color)=="string" and {sourceData.color} or sourceData.color or {}) do
        if payment.basicPayment(mana.color,color,day==true) then matched=true end
    end
    if not matched then return nil end
    local base=offensiveVector(rule.powered)
    if not base then return nil end
    local bonus=require("PlayingGame.PlayerBoard.ResourceTracker.Cards.LinkedBonus")
    local vector=offensiveVector(bonus(base.resources,sourceRule.poweredLink))
    if not vector then return nil end
    vector.posture="upright"
    vector.name=type(data.name)=="table" and data.name[1] or data.name or guid
    vector.boostGUID=sourceGUID
    vector.boostMana=M.copy(mana)
    return vector
end

-- Observe exactly one upright support card overlapping the recipient, and
-- exactly one settled token overlapping only that support card.
function M.observeLateBoost(state,seat,obj,zone,objects,physical,skills,cardData)
    local function ready(card)
        return card and card.type=="Card" and not card.is_face_down
            and physical.readyForXZ(card) and physical.cardPosture(card)=="upright"
            and physical.zoneFootprintContainsXZ(card,zone)
    end
    if not zone or not ready(obj) then return nil end
    local area=physical.footprint(obj)
    local source
    local function relevant(other)
        return other.type=="Card" or other.type=="Dice" or physical.manaColor(other)~=nil or (skills or {})[other.guid]
    end
    for _,other in ipairs(objects or {}) do
        if other.guid~=obj.guid and relevant(other) and physical.overlaps(area,physical.footprint(other)) then
            local data=cardData(other.guid)
            if source or not ready(other) or not data
                or (data.resourceKey~="concentration" and data.resourceKey~="willFocus") then return nil end
            source=other
        end
    end
    if not source then return nil end
    local mana
    local supportArea=physical.footprint(source)
    for _,other in ipairs(objects or {}) do
        if other.guid~=obj.guid and other.guid~=source.guid and relevant(other)
            and physical.overlaps(supportArea,physical.footprint(other)) then
            local color=physical.readyForXZ(other) and physical.manaColor(other)
            if mana or not color or (other.type~="Dice" and other.type~="Figurine")
                or not physical.zoneFootprintContainsXZ(other,zone)
                or not M.lateManaAvailable(state,seat,other.guid,other.type) then return nil end
            for _,card in ipairs(objects or {}) do
                if card.guid~=source.guid and card.type=="Card"
                    and physical.overlaps(physical.footprint(card),physical.footprint(other)) then return nil end
            end
            mana={guid=other.guid,color=color,kind=other.type}
        end
    end
    if not mana then return nil end
    return source.guid,mana
end

function M.matchesLateBoostRecords(proof,guid,record,support,usedMana)
    if not proof or not proof.boostGUID or not proof.boostMana or not record or not support
        or record.complete~=true or record.powered~=true or record.compositeAction~=true
        or record.repeatLink or record.linkedSkill or support.powered~=true
        or support.compositeAction or support.repeatLink or support.linkedSkill
        or #(record.links or {})~=1 or record.links[1]~=proof.boostGUID then return false end
    local found=false
    for _,link in ipairs(support.links or {}) do
        if link==guid and not found then found=true
        elseif link~=proof.boostMana.guid then return false end
    end
    if not found then return false end
    for _,value in pairs(support.resources or {}) do
        if type(value)=="number" and value~=0 then return false end
    end
    local paid=false
    for token,owner in pairs(usedMana or {}) do
        if owner==guid then return false end
        if owner==proof.boostGUID then
            if paid or token~=proof.boostMana.guid then return false end
            paid=true
        end
    end
    return paid
end

function M.sameLatePayment(a,b)
    if a==nil or b==nil then return a==b end
    return a.guid==b.guid and a.color==b.color and a.kind==b.kind
end

function M.committedLateProofs(lock,receipt)
    local proofs={}
    for guid,proof in pairs(lock.coopLateCards or {}) do proofs[guid]=proof end
    if lock.coopLateNewAllowed==true and type(lock.coopPreDamageObjects)=="table" then
        for guid,proof in pairs(receipt.lateAddedCards or {}) do
            if not proofs[guid] and not lock.coopPreDamageObjects[guid] then proofs[guid]=proof end
        end
    end
    return proofs
end
-- Only target intent; the production reader revalidates current sources.
function M.committedAttackRows(lock,receipt,scope,available,includeSingle)
    local rows={}
    if not lock or not receipt or receipt.status~="complete" or not scope
        or not equal(scope,receipt.scope) then return rows end
    local survivors=M.committedDestinations(lock)
    for guid,proof in pairs(M.committedLateProofs(lock,receipt)) do
        if not (lock.objectKeys or {})[guid] and not (lock.sourceKeys or {})[guid]
            and not (lock.spentRange or {})[guid] and not (lock.coopUnavailableAttack or {})[guid]
            and available(guid,proof) then
            local row={guid=guid,key=guid.."#"..proof.family,family=proof.family,
                label=proof.name or guid,options={}}
            for _,enemy in ipairs(scope.enemies or {}) do
                if survivors[enemy] then
                    local option={enemy=enemy,phase="attack",key=enemy.."#attack",label=survivors[enemy]}
                    row.options[#row.options+1]=option
                    local wanted=(receipt.lateTargets or {})[row.key] or (lock.targets or {})[guid]
                    if wanted==enemy then row.target=option end
                end
            end
            -- New independent resources default to the first legal frozen
            -- destination until the player explicitly chooses another.
            if not row.target and (receipt.lateAddedCards or {})[guid] then row.target=row.options[1] end
            if (#row.options>1 or (includeSingle and #row.options==1)) and row.target then rows[#rows+1]=row end
        end
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    return rows
end
function M.saveCommittedAttackTarget(receipt,rows,draft)
    if not receipt or receipt.status~="complete" then return false end
    for _,row in ipairs(rows or {}) do
        local wanted=draft.assignments[row.key]
        for _,option in ipairs(row.options) do
            if wanted==option.key then
                receipt.lateTargets=receipt.lateTargets or {}
                receipt.lateTargets[row.key]=option.enemy
            end
        end
    end
    return true
end
function M.targetLabel(rows,draft) return targeting.label(rows,draft) end
function M.clickTarget(rows,draft,button) return targeting.click(rows,draft,button) end
return M
