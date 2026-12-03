# Multiplayer calculator experiment

Branch: `WIP-Multiplayer-Calculator`. Do not merge until feasibility and performance have been measured.

## Objective

The first goal is simultaneous **planning of distributed co-op assault enemies**. Later, independent execution may be considered. Ordinary off-turn planning is an enabling step rather than the feature's primary purpose. Shared offer browsers, mana, map actions, reward claiming and End Turn remain owned by the current game turn for now. The independent observer minimisation implementation is shared with Main-WIP.

## Probe 1 — Global UI capacity and routing

No experiment runs automatically, and the production calculator still uses the active seat only.

**Use a disposable two-player test save; do not use a live game.** The probe rebuilds Global XML once with copies of the real tracker and combat roots, namespaced by hero seat, and sets root visibility for the specified TTS player colour. It contains isolated mock values, not recognised cards or real combat results. The production panels remain present for comparison. Probe controls cannot call game actions.

After bundling the branch, call from a test script or Global scripting console:

```lua
Global.call("resourceTrackerExperimentStart", {
    seatColors = {[1]="Blue", [2]="Red"},
    maxEnemyRows = 1
})
```

Substitute the actual available colours. Omit seatColors to derive colours from the current turn order. Omit maxEnemyRows to test the full layout. A one-row copy provides a compact, potentially paginated alternative; the existing production panel is unchanged.

Each selected colour should see only its probe at a lower screen position. For single-machine testing, set `showAllOnBlack = true` and sit at Black. All selected probes are vertically separated and Black may adjust each mock context. This is a temporary test-only capability: the finished Black/multihand interface must follow the current turn and display just that hero's calculator.

The probe waits for UI loading to finish, reapplies key visibility/active/text values, and adds a small diagnostic label (`Probe N / Colour`) to distinguish a blank cloned layout from a missing UI element. Verify the following:

1. Both probe roots actually appear for both clients. The log reports original, added and total XML node counts and checks visibility and key text attributes after UI loading.
2. Left/right click the Move row: only that player's mock Move number changes.
3. Click the probe's header: only that player's probe collapses, including its combat panel. The normal calculator is unaffected.
4. Change seat colours and verify no cross-colour action is accepted. (Probe colours intentionally remain fixed for the session; reload/restart with new assignments.)
5. Compare one-row and full-panel variants, then try three/four selected colours only if the smaller tests succeed.
6. Stop with `Global.call("resourceTrackerExperimentStop")` or reload the disposable save. Stopping restores the pre-probe XML snapshot, not a live game state. Do not play during the probe.

Static source measurement: ResourceTracker.xml currently contains 222 opening UI elements including the observer header, and CombatEnemyPanel.xml contains 1,063. A full extra calculator therefore adds roughly 1,280 elements, excluding help/confirmation. The existing Global UI plus three or four such copies may approach or exceed the historically observed UI capacity. This is why a compact/paginated combat panel is a candidate, rather than assuming full cloning will scale.

## First live result

Two seats, one enemy row: 3,108 existing nodes plus 742 probe nodes (3,850 total). White/Orange seat switching revealed the panel backgrounds but not the contents. Black correctly saw no probes in the original test mode. This confirms root visibility, not complete rendering or capacity. The follow-up probe adds explicit Black testing and diagnostic labels; the cause of the blank contents is not yet confirmed.

## Second live result

Two seats, one enemy row, with `showAllOnBlack = true`: 3,108 existing nodes plus 744 probe nodes (3,852 total). The Black client displayed both tracker and enemy panels with the expected separate Move and enemy armour values. Each probe minimised independently, and left/right clicks on the Move value increased/decreased it. Other buttons (including help) were intentionally inert. This establishes independent rendered panels and callback routing on one client, but not separate-client delivery, full layout capacity, live card recognition, or multiplayer scan performance.

## Third live result

Four one-row copies: 3,108 original + 1,488 probe nodes = 4,596 total. User reports identical behaviour to the two-calculator test. Two full-size copies: 3,108 + 2,564 = 5,672 nodes; screenshot shows both tracker and combat panels with distinct mock values. This exceeds the previously suspected approximate 5,000-element threshold for this workload. Full copies still display only the first enemy row in the probe, so this is an allocation/visible-first-row test, not verification that every enemy row renders correctly.

## Fourth live result — initial capacity gate passed

Four full-size probe copies: 3,108 original + 5,128 probe nodes = 8,236 total. Screenshot shows all four tracker and combat roots populated with the distinct Move and enemy armour values. User reports approximately five seconds to load the probe. All enemy row templates are allocated, but only the first enemy row is displayed in each probe; this is not proof of all-row rendering or real combat performance.

Capacity alone does not require compact pagination. Proceed to seat-state separation. Global XML must be built only at setup/load or a necessary topology change, not on minimisation, turn handover, or resource updates. Preserve the existing single calculator path for solo; Black multihand follows the current turn with one displayed calculator. For multiplayer, investigate reusing the original calculator roots as one seat instance instead of retaining the original plus four additional copies. Avoid allocating unused seat interfaces where practical. Recheck setup/load time and steady-state performance with actual card scans and separate clients. No functional probe changes are required at this point.

## Off-turn presentation requirement

Off-turn planning does not need the Terrain Costs section, its Map recalculation control, or the manual +Move button. Retain recognition of card-generated Move and its combat uses (Cumbersome and Psychic Block); do not remove the underlying resource logic. The current-turn calculator keeps its existing movement tools. Hide/omit off-turn-only unnecessary controls in the eventual seat renderer rather than changing the active calculator. The probe temporarily retains the Move row as its working isolation test.

## Next: ownership audit before enabling off-turn scans

| Owner | Current code | Migration rule |
|---|---|---|
| Seat viewer | Shared.lua, ResourceTracker.xml | Keep visibility independent of scan/commit permissions. |
| Physical observations | CardRecognition.renderSeat, ObjectEvents, ScanObservation, ScanPublication | Existing per-seat maps; current-turn gates must become explicitly seat-aware. |
| Runtime selections and combat caches | CardRecognition.lua, Core/State.lua | Per-seat context for choices, combatConfig mutable fields, pending damage, tracked enemies and result caches; immutable catalogs shared. |
| Resources and manual offsets | gStates.resourceTracker, UI.lua, ResourceOperations | Isolate planning totals and offsets by seat; do not change live terrain rules. |
| Assignment arrows and targets | Combat/AttackAssignments.lua | Partition assignment registry, pending targets, damage specs and refresh/clear calls by seat. |
| Game action and damage commitment | gStates.combatWoundApplication, card/unit callbacks, Combat.lua | Off-turn planning must never draw, give wounds, spend shared resources, change fame/reputation, recruit or expose new information. Require current-turn authority independently of viewer ownership. |
| Handover and rewind | TrackerLifecycle, Turn.lua, Combat.lua, Events.lua | Preserve other players' drafts. Validate against authoritative state when a seat becomes active; reset only the completed seat. |
| Co-op assault progression | Combat.lua, faction leaders, Volkare and other scenario callers | Examine enemy distribution and current reward/combat handoff before allowing any out-of-turn commitment. |

First actual state refactor should keep only the existing active-seat execution path. Do not temporarily modify gStates.turnNumber to make an off-turn scan work; delayed callbacks and shared game actions would target the wrong hero.

## State separation — first implementation slice

The existing active-turn execution path now binds a seat-owned runtime draft from `Core/State.lua`. Migrated fields cover explicit card choices, expanded/visible choice controls, highlight bookkeeping, primary enemy assignments, grouping, row and slot mappings, enemy page/expanded results, reduction choices, tracked enemies and basic combat flags. Existing lexical aliases are retained temporarily for the coordinator's extracted helper factories, with replacement references synchronized to their owner. The outgoing context is retired after the existing turn cleanup, rather than restoring a completed turn's draft. Startup adopts existing initialization state and saved choices are restored into the active context. No off-turn scans or new gameplay callbacks have been enabled.

This is deliberately only the first ownership slice. `combatConfig` mutable caches/transactions, the global arrow and damage registry, the saved resource offsets and other game actions still belong to the active turn. Do not run another seat through the active aliases or change `gStates.turnNumber` for calculations. Later work will move these remaining mutable fields and pass explicit contexts to calculation functions. Existing solo and Black/multihand UI and scan paths remain unchanged; no new XML is constructed.

## Reconciliation and calculation-cache ownership

Merged Main-WIP commit `3045cf09` (wound-count snapshot and Recount) with both experimental and main history as parents. The per-play saved snapshot remains authoritative active-turn state; off-turn planning must eventually model it separately. Both Recount and Tranquility draw callbacks are registered and included in the assembly audit.

The second ownership slice adds seat-local calculation caches and raw active aliases for mana permissions, artifact combat effects, bow modes, combat slot/effect/result caches, blocked counts, the last-simple-scan key, the rescan flag, block-result cache, single-target hint and temporary combat night observation. Explicit key lists restore nil values as well as tables. Capture at scan/cleanup/handover boundaries and bind on turn changes without per-field proxy overhead. Physical UI attribute caches, pending wound transactions, phase previews, Sacrifice conversion snapshots, persistent manual offsets and assignment arrows deliberately remain shared active-turn state. No off-turn scans are enabled. Extend the seat runtime regression to verify cache isolation and removal of stale scan keys.

## Assignment and damage draft ownership — third slice

`AttackAssignments.lua` now maintains an active-only seat-owned logical draft: source assignment registry/counter, pending targeting, block-link and ready-unit selections, damage allocations, pending damage, damage spec and reconciliation signature. The coordinator binds it to the actual turn at the existing seat binding boundary. First bind adopts current aliases; completed outgoing drafts are retired after normal cleanup. Capture on persistence, damage reconciliation, restoration, cleanup and handoff. No caller can request an arbitrary seat through the binding API. Saved assignments/damage still use the existing active-turn schema and committed phase lock.

Physical arrows, preview Wound tokens/decals, target buttons, pointer refresh scheduling and their shared rendering caches remain active-turn only. Pending transactions and `phasePreview` are still shared. This slice is an ownership foundation, not permission to switch contexts during a scan: off-turn execution is still prohibited. Future multi-seat rendering must compose all seat arrow geometry rather than overwrite Global vector lines and must scope preview cleanup to its owner.

## Physical visual ownership — fourth slice

Global vector output now composes the published geometry from all seat drafts with the non-combat vectors. The active-only renderer publishes one seat's latest geometry; other published drafts are retained, and completed outgoing drafts are retired on the existing handoff. The existing signature/repair logic operates on the composed set. The solo path avoids copying the active line list (a bounded four-slot lookup only when bound). Movement overlays also use the composed result. This is a compositor foundation, not simultaneous arrow generation: independent off-turn geometry producers and movement routing are still needed.

Unit wound preview synchronization and ordinary damage cleanup now affect only their own seat. The startup/rewind orphan sweep retains live registered previews and markers, and the nil-seat clear remains available for whole-table cleanup. A different seat cannot overwrite an existing preview GUID during relocation. The existing physical commit and transient-token classification are unchanged. No off-turn scans or physical commitment permissions have been enabled. Target-button ownership and independent UI rendering remain to be separated.

## Resource pool and publication boundary — fifth slice

Manual resource planning pools are now lazily allocated per seat by `Core/State.lua`. The active hero still reads the authoritative `gStates.resourceTracker` table directly (including saved signed spending and existing reset behaviour); other seats never alias it. A draft holds only Move, ordinary Influence and Healing offsets, not terrain costs, travel/Explore history, Reputation or City Shields. Completed outgoing drafts are retired with their runtime. No draft is copied into the real pool on handover yet: promotion/revalidation is a future step.

The existing effective-value snapshot accepts an optional explicit seat for an already available scan and uses that seat's own draft offsets; the default active-player path is unchanged. Initial card/Unit option scoring uses the same seat-aware resource-pool accessor. There is no off-turn adjustment UI or scan producer yet. The actual scan publication function now refuses a non-active seat before touching any state, because it reconciles Unit history, rewards, movement, offers and other authoritative gameplay effects. A separate side-effect-free planning pipeline must precede enabling off-turn scans. Earlier scan stages also need auditing for mutations; this guard alone does not make them safe.

## Read-only basic card probe — sixth slice

Opt in to `basicRead = true` when starting the existing XML probe on a disposable save. Each expanded probe reads only its own live Play Area and displays actual basic printed Action resources (Move in the refresh row; Attack, Block, Ranged, Siege, Influence and Heal in the diagnostic label). Click the Move row to refresh only that seat, or call `Global.call("resourceTrackerExperimentRefresh")` to refresh all expanded probes. Reopening refreshes; minimized probes are skipped. No polling, no game-state writes, no changes to the production scan or UI. Mock combat rows are hidden in this mode. The original mock mode remains available unchanged.

The reader shares the real printed card catalog and physical posture helper. It is intentionally a narrow, provisional estimate: normal effects of plain Starting/Advanced Action rules, first printed option, and Move 1 for ordinary sideways Actions. Complex rules, spells, artifacts, Units, Skills, linked effects, mana payments and conditional bonuses are not evaluated; skipped effects/mana are flagged. No combat verdict is provided. Do not mistake it for the full active calculator. Face-down/discarded cards do not contribute. The next step is to extract safe, reusable payment/choice/effect stages, replacing this narrow probe with the shared calculation pipeline rather than maintaining a second full calculator.

Example with Black testing two occupied mats:

```lua
Global.call("resourceTrackerExperimentStart", {
    seatColors = {[1]="White", [2]="Orange"},
    maxEnemyRows = 1,
    showAllOnBlack = true,
    basicRead = true
})
```

Play basic unpowered Actions separately on each mat, click their Move refresh rows, and verify the other seat's values do not change. Remove cards and refresh again, turn a simple Action sideways, and minimize/reopen one panel. Keep mana, skills and complex cards out of the initial test. This is a read-only recognition and UI-routing checkpoint, not a simultaneous combat test.

## First live basic-reading result

Screenshot: seat 1 reports zero recognised/skipped; seat 2 reports one card and Move 2; the original active tracker reports Block 2. The probe reads `playerPlayAreas[seat]` directly, independent of the primary tracker. Explicit seat numbers may not correspond to occupied mats (colour and turn order are not physical seat indices), or the first probe may not have refreshed. The exact cause is unconfirmed. The follow-up uses turnOrder-derived occupied seats by default, labels each probe with the hero, warns about explicit unused seats, and logs zone GUID/card GUIDs and names on every manual scan. Black-only fallback is permitted for occupied seats without resolved colours. Omit seatColors in the next test and use the console refresh to rule out click routing.

## Second live basic-reading result

User confirms occupied physical mats are 2 and 3. The automatic discovery correctly finds Tovak (seat 2, Move 2) and Krang (seat 3), but erroneously includes dummy Goldyx in physical seat 4. Krang's refresh raises TTS userdata arithmetic in BasicRead.scan (bundled Global line 51993, columns 58–108). Follow-up excludes the dummy by `gStates.positionMageKnight[5]` identity (matching the turn controller), filters explicit basic-read selections to real heroes, and replaces the compact resource accumulation expression with separate numeric operands and known keys. Each basic refresh catches errors independently and reports a failure instead of aborting other seats. The precise userdata origin is not confirmed; retest Rage and multiple basic cards. Explicit mock capacity tests can still request unused mats.

## Third live basic-reading result

Dummy exclusion passes; Arythea seat 2 reads Move 2 and Krang seat 3 reads sideways Move 1. After upright Rage and Determination are played, the primary tracker reports Attack 4 while the Krang probe shows Move 0, A/B/R/S/I/H all zero, 1 read/0 skipped. This is inconsistent with a successful basic scan of both cards. The follow-up iterates the actual copied effect fields using raw numeric accumulation, records per-card posture and resource data, adds a visible refresh counter, and returns a structured per-seat report from the manual console refresh. This distinguishes a stale click, physical zone membership, effect recognition and display errors. The production calculator is not used to supply the experimental totals. Live cause remains unconfirmed.

## Fourth live basic-reading result

Coral seat 2 reads two Move cards, total Move 4; Arythea seat 3 fails on upright Determination (bundled Global line 52051 columns 34–104, consistent with the compact accumulation expression). Refresh counters and manual console refresh work. Inspection of the real `src/Data.lua` catalog reveals Rage and Determination carry `normalPartial=true`, previously rejected by the simple-rule allowlist. This flag is now accepted for first-option preview only. The reader also returns an explicit boolean and fresh table for effect acceptance rather than relying on an unset local/nil sentinel, and checks both operands immediately before addition. The regression uses the actual catalog for Rage/Determination plus a mixed supported/skipped case. The console report flattens each card's details to avoid nested-table truncation. The TTS arithmetic failure still requires live verification.

## Fifth live basic-reading result — basic recognition gate passed

Screenshot following the catalog/accumulation fix: Coral (seat 2) has Stamina and Rage, Move 2 and Attack 2, 2 read/0 skipped; Norowas (seat 3) has Determination and Rage, Attack 4, 2 read/0 skipped. The primary tracker displays Block 2 and Attack 2, consistent with different selected options. Two real hero probes are present, no dummy. Refresh counts are distinct (2 and 7). The earlier userdata error remains in console history from the preceding load; no new failure is visible. This passes the basic printed-resource/physical-seat checkpoint, not the full card engine, automatic event routing, independent combat or separate-client testing. Proceed to reuse the production choice/payment/effect policies rather than expanding the temporary reader into a parallel calculator.

## Shared production choice/payment policy adapter — seventh slice

Opt in with `poweredRead = true` (the previous basic reader remains available). The planning adapter reuses production ResourceChoices.currentChoice/sideChoices and ManaPayments.basicPayment/bestManaCard. It holds choices in the individual probe context and uses the physical mat's actual mana positions, with one owner per payment and the shared topmost eligible-card ranking. Only simple ordinary Actions are evaluated; powered fixed effects do not fall back to normal choices. Gold follows round day/night and that hero's Dungeon/Tomb site; no Black spell casts, Amulets, NightRules enemy overrides or Mana Storm. If an unsupported upright card, Skill or other effect competes for mana, defer all payment evaluation and flag the estimate; never invoke the live payment pipeline. No writes to gStates or card controls. Explicit manual selection via `Global.call("resourceTrackerExperimentSelect",{seat=3,guid="...",effect="block"})` uses a GUID from the refresh report; add sideways=true for a sideways choice. Only a card currently in that seat's zone can be selected. This is a test-only console API, not production permissions. Automatic event-driven scanning and full combat still pending.

## Shared payment live result and event scheduling — eighth slice

User confirms the powered-read test works perfectly, with powering cards on one mat leaving the other unchanged. This passes the tested ordinary Action payment isolation checkpoint.

Optional `autoRead = true` activates an experimental event hook at the existing zone-enter/leave and object-moved boundaries, plus dice randomization. The hook is absent in ordinary games. A seat queues only for its own Play Area or an object previously observed there; moved objects also use the shared X/Z footprint for arrivals. Each seat coalesces dirty GUIDs and samples release/settling on demand, rather than polling every frame. Dice wait for resting where practical (bounded); two quiet samples allow delayed zone events. Minimize cancels pending work, reopening reads immediately, and stopping the probe invalidates all old callbacks. No gameplay mutation, XML rebuild or extra production scan is introduced. Initial scope remains ordinary Actions and mana; native Under without movement events, scripted changes without callbacks, all effects and actual separate-client performance remain unverified.

## Independent option controls — ninth slice

Optional `choiceControls = true` with `poweredRead = true` adds one fixed Global UI selector per probe. Left click cycles the selected card's valid printed resource options; right click selects the next eligible card. The selector uses the same production choice categories and current-choice policy as the reader. Only simple resource choices with two or more supported numeric effects are shown; fixed powered sides and non-resource/paid actions are not offered. Each seat keeps its own preference and cursor. The click validates live zone membership, face and posture before applying a choice; stale selections only trigger a refresh. No object UI, active calculator choices, saved game state, or gameplay actions are changed. This is deliberately a test-only UI, not the eventual production card buttons. No XML rebuild on selection. Automatic refresh remains separately opt-in and its previous live test is not explicitly confirmed yet.

## Shared effect evaluator — tenth slice

User reports automatic refresh and independent choice controls working perfectly. These live checkpoints pass. Opt-in `sharedRead = true` together with `poweredRead = true` now uses the actual production CardEffects evaluator for a bounded subset. It accepts ordinary numeric effects and rules carrying passive reward/terrain/manual metadata, exporting numeric resources only and marking omitted secondary effects partial. No recruitment, terrain change, reward or other gameplay effect is published. Ordinary supported spells require a distinct casting mana and (at night) Black for the strong effect, using the same ManaPayments role helper as production. Unsupported rules, special mana, linked effects and competing sources remain deferred; only straightforward spells such as Snowstorm qualify. The old basic/powered paths remain available. The shared path reads the canonical static catalog; it does not change active turn or use live publication. Sideways ordinary choices corrected to the four actual production families (Move, Block, Attack, Influence). Test Snowstorm uncast, with Blue, and with Blue plus Black at night; Threaten and Frost Bridge numeric effects; other seat unchanged. Full combat and linked effects remain pending.

## Shared Action link resolver — eleventh slice

The shared-card-effect live test has not yet been explicitly confirmed. Optional `linkedRead = true` (with poweredRead and sharedRead) adds bounded linked Action recognition. The adapter calls the production ActionLinks resolver on only settled, face-up deed cards in the owning play zone, admits ordinary stronger-side grants and single discard-cost rules, and uses the original linked numeric bonus algorithm now extracted to Cards/LinkedBonus.lua. The active calculator loads the same function directly; no extra per-card wrapper or changed algorithm. Linked targets use stronger-side choices, paid discards contribute zero, and neutral linked sources contribute zero. Existing overlap ranking and ambiguity handling are reused. No object marks, trashing, saved payments or actual discard moves are performed by the probe. Unsupported effects competing for mana defer the link pass; repeated uses, throw-away costs, special colour payments, Skill links and Unit effects remain out of scope. Test Concentration + Swiftness (Ranged 5 with Green on Concentration), Will Focus + Rage (Attack 7 when granted), Improvisation (no resource until an overlapping tilted discard, 3 basic/5 powered), and Concentration + Improvisation (still requires discard). Both previous shared-effect and new linked-effect modes need live verification.

## Skill recognition — twelfth slice

User confirms linked effects working; screenshot shows Braevalar Attack 6 + Move 5 with linked Concentration/Rage and powered Improvisation, four read/zero skipped; Goldyx Ranged 6 from Will Focus/Swiftness, two read/zero skipped. Linked Action checkpoint passed. Shared spell and secondary effect subtests were not individually reported.

Optional `skillRead = true` with sharedRead adds the production SkillEffects evaluator with read-only dependencies: fixed, day/night, flipped and ordinary numeric choices, plus distinct-colour crystal inventory (Glittering Fortune). Non-resource or conditional/paid choice definitions and link/unit/target-dependent Skills stay excluded, and unsupported competing Skills still defer mana. Supported independent Skills do not block ordinary card mana or Action links. Inventory counts read only the relevant hero's crystal zone, exclude overlapping Play Area members and deduplicate GUIDs; crystal zone events refresh only expanded seats with an inventory Skill present. Skill choices use the existing seat-local selector; validate token membership and face state before changing. No Skill activation, circulation, marks or saved-state mutation. Unit-dependent Skills and combat still pending. Test plain Skill, face/day variant, elemental option, Glittering Fortune with duplicate colours and a powered Action on the same mat.

## Unit observation and unpaid abilities — thirteenth slice

User confirms the Skill checkpoint passes. Optional `unitRead = true` with sharedRead uses unitLayoutResourceState(seat) and UnitEffects.unitAbilityResources for basic numeric Unit abilities. A physical ready/unwounded-to-spent transition during observation creates a private draft activation; a spent Unit at startup is not assumed active. Wounds, readiness and disappearance remove the draft activation; minimizing clears the observation baseline to avoid crediting unseen prior-turn activity. An observed change to the turn/round identity resets it. This is a disposable same-turn planning test, not the authoritative saved Unit history or reactivation machinery. Choices use indices from the printed Unit catalog, not ambiguous resource family names. Only free numeric abilities without additional metadata/conditions are offered; attached Banners, paid abilities, multi-use Units, combat-specific modifiers and actual activation history remain pending. Forward March uses the same production Skill evaluator with the observed Unit state. Unit-zone/Command/Wound events queue only the affected expanded seat. Unit mana is not evaluated in this slice; mana over a Unit in the play zone is excluded from Action payment and flagged. No actual Unit effects, physical token movement or game state writes. Test Peasants, Utem Crossbowmen, Forward March, prior-spent and wounded Units, and separate mats.

## Ordinary paid Unit abilities — fourteenth slice

User confirms previous basic Unit/Forward March checkpoint. Short console command `lua Global.call("resourceTrackerExperimentStartAll")` starts the current read-only feature set, including new `unitManaRead=true`. The new path gathers physical mana from the seat's Unit and Play zones, deduplicates GUIDs, selects one Unit owner via shared topmost-card ranking, reserves that payment away from Actions, and calls production UnitChoices, UnitEffects, and unitAbilityPaid with a private activation decision record. Ordinary paid numeric abilities only; unsupported paid/conditional abilities are not substituted with free resources. Multiple eligible paid choices preserve existing choice or request a selection using production logic. Gold day/night and removal of payment follow the shared policy. Multi-use, banners, special conversions and historical reactivation still out of scope. The old free-only mode remains available. Test Guardian Golems, Northern/Red Cape Monks, Catapults, two separate mats and returning mana to an Action. Same-turn temporary Unit observation and minimization reset still apply.

## Sideways Skill links — fifteenth slice

User reports ordinary paid Units seem good. Mark that live checkpoint passed. StartAll now also enables skillLinkRead. Production SkillLinks.resolveSkillCardLinks supplies the existing overlap ranking, replacement values and Universal Power mana logic for bounded linked Skills (Power of Pain, Desperate Measures, I Don't Give a Damn, Universal Power). Eligible sideways cards/wounds are only from this seat's observed play zone; no free sideways wound without a resolved link. Supported links replace the chosen sideways value, not an additional independent resource. Ordinary Action payments are reserved first in this probe; Unit-owned mana was already removed. This ordering is a temporary planning restriction and ambiguous overlapping payment placements should not be considered a full production-equivalence test. Unsupported Skills still defer mana. Circulation, choice-dependent/cooperative bonuses, Artifact targets, Polarization and other dynamic links remain excluded. No live activation or state publication. Test each linked Skill, moving it to the other mat, switching sideways resource and removing/replacing mana.

## Single-enemy combat preview — sixteenth slice

User reports sideways Skill links seem good. StartAll now enables combatRead. Observe face-up known enemies from the owning play zone and use production EnemyProperties attack/defence and exact BlockCalculation solver with separate observed resource records. One ordinary enemy per seat only. Reports effective Ranged/Siege against fortification and resistance, raw pre-wound damage after optimal Block (no Move), and Attack-phase capacity including unused Ranged/Siege. No wound assignment, hero armor calculation, phase commitment, targeting buttons, enemy mutations or gameplay actions. Bosses, summoned/special enemies, Cumbersome and multiple enemies defer rather than invent a verdict. Partial resource scans are labelled. A minimal namespaced enemy text panel replaces the inert combat clone in this mode, keeping XML small; no rebuild on scan. Production combat constants are mirrored for the isolated adapter and must be consolidated/verified for production integration. Test one simple enemy per mat, physical and elemental Block, resistance and fortification, then adding a second enemy to defer. The earlier skill-link stage remains bounded; full card-effect parity still pending.

## Multi-enemy draft targeting — seventeenth slice

User reports single-enemy combat preview seems good. StartAll now supports multiple ordinary enemies in each seat's compact combat panel. Resource-family records have exactly one explicit destination or remain unassigned. Ranged/Siege sources can target a particular enemy in either R/S or regular Attack (never both). Block and Attack target one enemy each; the production resistance and exact Block solver run on only the assigned resources for that enemy. Unassigned resources are visible, not silently distributed. A separate enemy page selector shows each enemy and total damage. Left-click target cycles destinations including unassigned; right-click cycles resources. Enemy selector left/right pages. Each seat has an independent draft; stale missing sources/targets are pruned, and returning to one enemy clears assignments and restores the previous automatic capacity preview. If any enemy is unsupported the multiple-enemy verdict defers. Still no group attacks, split single-source assignments, Cumbersome, phase commitment, wound assignment or real object targeting lines. This is a temporary test UI, not the final combat interface. Tests added for no double spend, independent drafts, clearing and damage; live test pending.

## Group attack draft — eighteenth slice

User reports multi-enemy targeting seems good. StartAll now supports a single editable enemy group per seat, using production EnemyProperties.groupEntry and rangeGroupEntry to combine armour, resistance and fortification. New Group button toggles the focused enemy (left), clears group (right). Once two or more enemies are selected, R/S and Attack resource destinations include the group. Block remains individual. An adequate group R/S attack prevents all group members' attacks; an adequate group regular attack covers all members, without reducing earlier damage. Conflicting individual and group assignments in the same phase invalidate the group result for that phase; a regular group including an earlier R/S defeated member is also invalid until regrouped. Group target keys encode sorted member GUIDs so changes clear obsolete assignments. Group status shows effective amount/combined armour or conflict. No actual target lines, group splits, multiple separate groups or phase/wound commitment. Regression tests added; live test pending.

## Shared physical targeting arrows — nineteenth slice

User reports group attacks seem good. StartAll now publishes temporary physical targeting arrows from explicit multi-enemy draft assignments, including one arrow to each member of a valid group. The production AttackAssignments geometry cache, colour mapping, vector signature and ownership path render them alongside existing live arrows and unrelated movement vectors. Identical geometry from the live registry is deduplicated. Only the owning seat's published specifications change on a read; minimizing or a read failure removes its arrows, reopening reconstructs them, stopping clears all probe specifications. Removed sources/targets and changed groups are pruned by the existing draft calculation. No saved assignment registry, physical object buttons, targeting callbacks or phase commitment are changed. Single-enemy automatic capacity preview remains without explicit arrows. TTS vector lines are table-wide, not private to player colours. Tests added for projection, group conflicts, shared renderer deduplication and per-seat cleanup. Live test pending.

## Independent Damage draft — twentieth slice

User reports physical targeting lines seem good. StartAll now exposes a Damage mode on the combat preview for ordinary supported fights. Preserve each unblocked printed attack as a stable owner/slot item and pass the seat-local ordered Unit targets and Hero Armour to production DamageCalculation.resolution. Hero Armour uses the same level/native Command formula as production, with the actual owning seat's level. Ready and spent unwounded Units can absorb damage, resistance/Poison/Paralyse/Assassination use the shared resolver; Units with attached Banners are not offered. A Unit may be reserved once across the attack list. The selector left toggles the focused Unit (append order), right advances Unit; Next attack left/right pages attacks. Damage previews update when Block, targets or physical Unit condition changes. Red damage arrows use the shared vector renderer for actual resolved Unit recipients. No physical wound placement, destruction, discard, knockout handling, mitigation effects or phase lock. Unsupported special site/enemy/resource effects are still incomplete; do not treat preview as authoritative. Tests added for separate drafts, resistance, ordered absorption, poison and stale-target cleanup.

## Conservative independent phase lock — twenty-first slice

User reports Damage draft seems good. The Damage view now offers Lock draft for a complete settled ordinary combat preview. The lock is a deep-copied seat-owned runtime snapshot, checked on refresh against early resource amounts, explicit early targets, enemy identity/armour/range/Block outcome, group membership, eligible Unit records, hero armour, ordered damage targets, turn/round identity and the production defenseOutcomeMatches boundary. Regular Attack changes and Attack-phase targeting can continue; no Block, R/S or Damage reassignment via the locked controls. New or removed Block/R/S resource amounts invalidate the conservative lock, even where the production flexible-defense policy might permit a replacement. On mismatch keep frozen damage, show a warning and suppress draft arrows until restored or reset. Right-click Reset (R) explicitly releases only the test lock; a turn/round change observed on refresh expires it. No authoritative wound ledger access, wound delivery or saved-state writes. This is NOT production Apply Wounds. Test locking one seat while changing the other, changing Attack while locked, removing/restoring a Block card, minimizing and reopening, then resetting. Complete combat integration, flexible defense, actual wound delivery and turn ownership remain pending.

## Wound ledger storage ownership — twenty-second slice

User reports conservative draft phase lock seems good. Extracted Combat/WoundLedger.lua storage-only service with explicit seat and active seat. Ordinary live ledger retains combatWoundApplication; other-seat ledgers use lazily allocated string-keyed combatWoundApplicationsBySeat, so identical attack keys cannot overwrite each other. Source, phase-lock, damage, target policy, confirmation/trap and scan fingerprint reads select the owning seat. Encounter reset clears the specified ledger and shuts down UI only for active seat; turn start clears both. Ordinary handoff never promotes another seat preview. Existing active-only Give Wounds permissions, confirmation, transaction/rewind, phase preview and physical delivery are unchanged. StartAll behavior unchanged; probe does not write saved ledgers. Added storage regression and wound-application preview isolation case. Authorized co-op transactions and actual off-turn delivery remain pending.

## Explicit wound transaction identity — twenty-third slice

The existing confirmed Damage transaction now passes its original seat, turn, color and exact ledger through the rewind callback into physical delivery. Revalidate the current editor, active seat, turn and ledger identity; reject stale or mismatched transactions without creating a replacement ledger. The original direct active-player entry point remains for compatibility. Confirmation dialog, global rewind serialization, trap continuation, flexible defense and delivery effects remain otherwise unchanged. Added regression cases for wrong color, wrong turn, different ledger, cleared/recreated ledger and valid transfer. No off-turn physical delivery is enabled; the planning calculator remains non-authoritative. Next: isolate confirmation/phase fingerprints and authorization from active-only calculator state before enabling any co-op commit.

## Explicit wound confirmation inputs — twenty-fourth slice

Extracted the production damage confirmation fingerprint into Combat/WoundConfirmation.lua. The pure service takes explicit ledger, seat, turn, scan readiness, phase preview, assignments and choice data, and refuses missing or mismatched phase snapshots. Confirmation and checkpoint creation use the same validated phase selector, including retries against frozen locks. The live adapter still accepts only the active seat and its live choices; the experimental draft is not an authoritative phase preview. Added isolated two-seat fingerprint regression cases and live adapter checks for mismatched seat/turn and unrelated ledger changes. No new UI, off-turn authorization, physical delivery, or changes to rewind serialization. Next: publish authoritative seat-owned confirmation inputs and define permitted co-op participants before opening any additional commit controls.

## Seat-owned production phase preview — twenty-fifth slice

The production phasePreview is now included in the seat calculation binding (including its nullable reset). Publish the existing completed calculation after automatic target reconciliation rather than during row rendering. The seat runtime exposes a nonallocating, seat/turn-checked phase reader and encounter-local invalidation. Clear uncommitted previews when the calculator shuts down, while leaving a committed phase in the saved wound ledger. Handoff retires the outgoing runtime, and initial binding rejects a mismatched preview. Added runtime tests for identical enemy keys on separate seats, stale turn, absent seat, reset isolation and handoff. No extra deep copy or scan in solo; existing active confirmation still uses live input to detect changes, and experimental planning snapshots are not promoted to authoritative combat. Off-turn production calculation publication and co-op authorization remain pending.

## Co-op participant eligibility — twenty-sixth slice

Added Combat/CombatParticipants.lua to resolve hero seats to real turn-order indices and distinguish active-turn editing from pending distributed city-assault participants. Off-turn eligibility requires a combat-phase city roster entry, an existing face-down reserved turn token, no skip marker, a non-dropped-out hero, no pre-end-turn handoff, and a seated legal owner colour. Black remains active-turn-only. Unsupported special assaults are deliberately not authorized by this initial policy. Confirmed active wound transactions recheck this permission and their exact ledger; all live callers explicitly disable the off-turn path. This is eligibility groundwork, not off-turn commit capability: authoritative off-turn scans, encounter binding, phase publication, consequence ownership and serialized rewind handling still need integration. No new UI or changes to turn advancement, rewards or shared resources. Added standalone eligibility tests and a dummy rejection case for ledger transaction identity.

## Shared consequence projection — twenty-seventh slice

Extracted the production wound-record and pending-consequence accounting unchanged into Combat/WoundConsequences.lua, taking an explicit ledger. Both the production coordinator and independent Damage planning use it; the probe attaches a disposable consequenceDraft (hand, Poison discard, Unit assignments, destruction, Paralysis) to its existing refresh report, never touching saved ledgers. Mark complete=false because knockout, prior self-wounds and staged Attack discards remain unmodeled. No change to displayed totals, commit controls, turn ownership, or physical consequences. Tightened participant policy to reject the configured dummy Mage Knight even when it occupies a normal physical seat. Added tests for identical attack keys, independent consequence drafts, partial commit/retry accounting and dummy identity. Next: isolate authoritative inputs for supported co-op encounters, including phase and consequence completeness, before any commit controls are enabled.

## Experiment closeout — simultaneous planning checkpoint

The user reports the successive live checkpoints have been working. Stop the incremental off-turn execution rollout here and retain the tested independent planning path as an opt-in experimental feature. The combat summary is labelled Planning only. StartAll keeps the existing Black multi-mat test default; pass {showAllOnBlack=false} to test distinct player clients. Both modes rebuild Global XML and remain disposable-save tests, not production features. The original calculator remains the only authoritative calculator for gameplay actions.

Reconciled the Main-WIP bundle-update-475 commit into this branch; the generated bundle inherited from Main-WIP is not an experimental build. Rebundle from the merged source before testing. Main-WIP itself was not changed. Corrected an existing regression's source-location assertion after moving the confirmation fingerprint into its own module. The PowerShell regression runner tools/test-coop-calculator.ps1 executes 25 relevant test files in isolated Lua processes; run it plus the complete existing regression suite and the normal bundle/assembly checks. Neither suite was executed in this closeout session.

Release blockers: the current XML probe cannot safely be auto-started in live gameplay because it replaces Global XML and Stop restores a previous snapshot; separate-client rendering and two/four-seat performance have not been measured. Off-turn calculations do not implement all production effects (notably Knockout, self-wounds, staged discards, special encounters, flexible defense and complex card/Unit effects). Draft locks and consequence projections are never authoritative. Off-turn wound delivery, rewards, combat completion, turn progression and shared resources remain on the original active-turn path. Do not merge this experiment into Main-WIP as a finished production feature or advertise it as independent combat execution.

## Performance gate

Solo remains a single active context and one scan queue. No per-frame polling or extra scans in solo. Measure with the existing tracker profiler before and after state migration, then measure two and four busy seats. Coalesce requests per seat and stagger scans only if needed.

## Validation status

The branch contains a mocked Lua regression test (`tools/test-multiplayer-calculator-probe.lua`) and the Main-WIP observer test. Neither proves the TTS UI capacity or per-client render behaviour. Run them and the existing tracker suite locally; live multiplayer UI testing is required before implementing independent calculation. No live combat, save or rewind behaviour is changed by the probe until explicitly started.

## Main-WIP reconciliation — 2026-12-03

Merged production through 4317884, including separate Combat Influence, automatic nearest eligible targeting, shared Damage/Attack preparation, corrected Agility/Cumbersome spending, and regression coverage. The shared Damage resolver reads the explicit seat's WoundLedger rather than the active-only ledger. Experimental off-turn planning remains non-authoritative; these production changes do not enable independent wound delivery or turn progression. The generated bundle is inherited from Main-WIP and must be regenerated from merged source before TTS testing.

## Static live planning views — next multiplayer checkpoint

The experimental branch now preallocates compact namespaced planning panels in Global XML. Normal game setup/load and turn/seat visibility refreshes route two or more seated real heroes automatically; no runtime XML replacement or snapshot restore is used for this path. Solo, Black/multihand, Grey, dummy, and missing static XML retain the original viewer. The disposable Black console probe remains separate and is not required for live multiplayer. Off-turn players default to My Board; View Current Turn shows the existing authoritative panel (observer only), and View My Board restores their private planning draft. Only the owning seated colour can edit or switch its draft. On its own turn the hero sees the production calculator and the switch is hidden. Hidden drafts pause reading and clear their published arrows; choices are retained and the draft is refreshed on return. Physical vector arrows remain table-wide. The compact off-turn calculator is still an incomplete estimate, not full effect parity or independent wound delivery.

### Separate-client acceptance test (pending)

Rebundle both Lua and XML from this branch. Start a disposable cooperative two-human game on two distinct TTS clients, with both seated on their assigned hero colours (not Black). Do not run StartAll. Verify the active client sees only the production calculator, the other sees only My Board - Planning and a View Current Turn button, and no dummy panel appears. Play different cards/mana on each mat; change a draft choice and target; verify the other client is unchanged. Switch the observer to Current Turn, check live totals update, attempt a production targeting/wound action as observer (must be rejected), switch back and verify the draft choice is retained. End turn, verify the two roles swap without XML rebuild or stale arrows. Repeat after saving/reloading, changing seat colours and reconnecting. Verify a solo/Black game has no switches or auto scans; then repeat with four clients and measure steady-state scan performance. Report any unsupported effect, blank panel, overlap or cross-seat change. Run tools/test-coop-calculator.ps1, all existing regressions and bundle/assembly checks locally. This is not a release sign-off until separate-client rendering and performance pass.

Follow-up safeguards: load hides serialized static panels before restoring seat routing; disconnect triggers the existing visibility reassertion; the planning UI callbacks use the normal error-report wrapper. The co-op runner includes the original viewer routing regression extended with the live My Board / Current Turn modes.

## 2026-12-03 separate-client bootstrap failure

Both clients showed the original calculator with independent observer open/close controls. The four version-476 startup reports (including the two-client 19:41 test) reported all three experimental UI callbacks missing. Comparing the last source commit with rebundle 873b2157 showed `.tts/objects/Global.lua` lost the explicit Probe require while the static XML include remained. The experimental branch now imports Probe from the stable Callbacks module, which is already required by Global.lua, before callback validation. Added a bootstrap regression checking the dependency and executing the real Probe callback publication with dependency stubs, and a read-only `lua Global.call("resourceTrackerExperimentStatus")` diagnostic for actual seat eligibility, XML availability and view routing. Rebundle Lua from current source; XML need not change for this fix. Live test and local regression execution pending.

## Live planning presentation refinement

Separate-client screenshots confirm the bootstrap fix. The static planning Resource Tracker now uses the production header artwork, resource row layout, resource ordering, elemental breakdown and zero-row hiding. The combat panel is a structured enemy table using existing draft results, not the production source-icon renderer. Draft controls remain; actual wound delivery, terrain costs, manual resource changes and unsupported effect calculations remain absent. The view switch sits six units below whichever tracker is displayed and updates with active tracker layout or own tracker resizing. No new XML rebuild. Planning warning remains visible instead of debug read counts. Rebundle Lua and XML and retest. Full production visual and calculation parity and dragging-follow behavior remain pending.
