# Working Rules for Agents

## Mandatory AI onboarding

Before making project changes, read this file and `ARCHITECTURE.md` in full. Treat them as the current project guidance, but verify implementation details against the current source rather than assuming every historical note is still accurate.

At the start of a task:
- Confirm the repository, current branch, and working-tree state. Preserve existing user changes; never reset, overwrite, stash, or discard them without explicit permission.
- Identify the owning source module from `ARCHITECTURE.md` and inspect the relevant implementation and its callers before editing.
- Trace important dependencies, state ownership, UI entry points, and callbacks far enough to understand the complete behavior being changed.
- Check relevant project data and current scenario/card definitions when a task depends on game content. Do not rely on old conversations, remembered assumptions, generated bundles, or stale snapshots instead of current source.
- If instructions or source leave a material rule/design decision ambiguous, ask before choosing an interpretation that changes gameplay or architecture.

Do not begin by rewriting a subsystem or introducing a new abstraction simply because another implementation would be conventional. Prefer the smallest coherent change that fits the existing architecture.

## AI decision-making and handoff

The repository source and these project documents are the authority for current implementation. Prior chat history, AI-generated summaries, issue descriptions, and assumptions are context only; verify them against the branch being edited.

Do not invent Mage Knight rules, card effects, scenario behavior, or TTS API behavior. When a rule is unclear, identify the uncertainty and ask for clarification or cite the authoritative project/game reference supplied for the task.

Do not silently change established design decisions, remove apparently redundant behavior, broaden scope, or perform unrelated cleanup. Preserve existing functionality unless the requested change requires otherwise. Distinguish a genuine defect from a deliberate manual player procedure or an intentional limitation of the automation.

Explain significant design choices and any non-obvious trade-offs. Report what changed, which files were affected, what validation was actually run, its result, and any checks that could not be run. Never claim a test or validation passed unless it was executed successfully.


## Source authority

The authoritative project code is under `src/`, with `.tts/objects/Global.lua` as the bundler entry point and `.tts/objects/Global.xml` as the Global UI entry point. `Global.xml` only holds `<Include src="UI/Name.xml"/>` lines; the actual UI panels live in `src/UI/` (one file per top-level panel, plus `Defaults.xml`). Edit the `src/UI/` files, not `Global.xml`.

Files under `.tts/objects/*.data.json` are object metadata snapshots. Their embedded `LuaScript`, `LuaScriptState`, and `XmlUI` fields can be stale and must never be used as the source of current code. A compiled Tabletop Simulator save JSON is also reference material for objects/layout only unless the user explicitly says otherwise.

`.tts/bundled/` is generated output. Do not edit generated bundled files as source.

## Mage Knight rules and reference material

The `Rules/` folder contains the project's Mage Knight rules and game reference data. Treat it as the primary project reference for verifying game mechanics, card effects, scenario rules, and other game-specific facts.

When implementing or auditing gameplay behaviour:
- Consult the relevant material in `Rules/` before relying on memory or making assumptions about a rule, card, or scenario.
- Do not invent, simplify, or reinterpret game rules. If the reference material does not clearly resolve an interaction, identify the uncertainty and ask for clarification.
- Distinguish the game's rules/reference material in `Rules/` from the mod's current implementation in `src/`. The implementation may include deliberate automation choices, reminders, limitations, or player-managed procedures.
- If the reference material appears to conflict with the current implementation, report the discrepancy and explain the relevant evidence rather than silently changing gameplay behaviour.
- Do not modify the reference material unless explicitly asked.

For source-of-truth purposes: use `Rules/` to establish what the game rules and data say, `src/` to establish what the mod currently implements, and `ARCHITECTURE.md` to establish where implementation responsibilities belong.

## Git workflow

Work on the repository's current default branch unless the user explicitly requests another branch. Before writing to a named branch, verify that it still exists; do not rely on historical branch names.

Keep changes focused. Prefer one clean commit for one logical change. Do not add temporary workflow/history commits to the final branch when a clean tree/commit can be produced instead.

## Lua and module rules

Tabletop Simulator compatibility is validated against Lua 5.2. Do not introduce syntax that requires a newer Lua version.
Test-only TTS object/UI mocks under `tools/test-*.lua` must declare the arguments accepted by their real TTS API methods, including optional smooth-movement flags. Lua Diagnostics analyzes test mocks alongside `src/`, so zero-argument stubs can create false `redundant-parameter` warnings in production code. Correct the mock rather than adding editor-only casts to `src/`. The project validator checks common TTS mock signatures.


Keep shared helpers defined once. Cross-system helpers belong in `src/Shared.lua` or another clearly owned module; do not duplicate implementations in multiple modules. `require()` does not merge duplicate local functions.
Default file-private helpers to `local function`; keep a function global only when TTS/UI must resolve it by name or another module intentionally calls it as part of that subsystem's public API.
Do not use late module loading to redefine an existing global callback/helper. For cross-cutting behavior, keep one public owner entry point and delegate explicitly to a uniquely named service/base implementation so ownership and call order remain visible and duplicate-global validation stays meaningful.
Keep `mainUIUpdate()` as a coalesced UI dispatcher. Put new presentation work in the narrowest existing refresh domain instead of growing the dispatcher; only bypass a domain for named sources that provably cannot change that domain’s state, with unknown sources always taking the full refresh path.
Keep turn lifecycle callbacks thin. `endTurn` should read as reward gates → per-turn reset → transition; `endRound` should read as checkpoint/interrupts → world refresh → offers/pieces/decks → turn order/tactics → hand deal. Physical combat-object cleanup remains owned by Combat, while generic turn choices and reward sequencing belong in Turn.

Respect module ownership documented in `ARCHITECTURE.md`. When a feature already has a module, make the change there rather than adding another implementation to `PlayingGame.lua`.

Require order in `.tts/objects/Global.lua` matters. `ErrorReporting` loads before `Shared` so shared async/object helpers can use its protected callback machinery. `PlayingGame.GameFlow.Callbacks` loads after UI and Events because its public lifecycle callbacks compose helpers defined by those modules.

Functional object Lua should be moved into Global modules where practical. Placeholder object Lua files may remain so Sebastian's TTS extension clears old object-side scripts when compiling.

Use the existing protected asynchronous boundaries (`safeWaitFrames`, `safeWaitTime`, `safeWaitCondition`, `safeTakeObject`, `safeSpawnObject`, and related helpers) rather than introducing raw delayed/callback boundaries without a reason.

During game setup, never use a fixed time/frame delay to order dependent setup steps when the real dependency can be observed. Chain setup through object callbacks or `safeWaitCondition` checks for the actual requirement (registration, resting/movement completion, container contents, state change, or subsystem-ready flag). Fixed delays are acceptable only for terminal/cosmetic post-setup work that does not gate, supply, or protect another setup step. Visual map setup may remain deliberately paced, but its completion must be signaled explicitly rather than inferred from elapsed time.

Prefer compact Lua and direct changes. Add nil guards when they prevent a real runtime problem or improve diagnosis; do not blanket the code with defensive guards.

For visible scripted movement, use Tabletop Simulator\'s normal/slow smooth movement by default. Pass `fast=false` explicitly (`setPositionSmooth(..., false, false)` / `setRotationSmooth(..., false, false)`) when touching movement code so the intent is unambiguous. Do not use the fast smooth-move mode unless the user explicitly asks for it. Container `takeObject({smooth=true})` is fine when extracting an object; do not replace normal visible movement with fast smooth movement.

Do not add backwards-compatibility or old-save recovery code unless the user explicitly requests it.

## TTS scripting zones, bounds, and object relocation

The player-board scripting zones are **deliberately shallow**. They were originally designed to detect an object being **picked up/lifted off the mat** via a zone-exit event. Do not treat their small Y extent as an accidental configuration error or enlarge the zones as a default fix for pickup/drop problems. A card, Skill, Faction Reward, or enemy can legitimately be above its mat in X/Z while absent from `zone.getObjects()` during a lift or drop.

**General TTS `getBounds()` limitation:** `getBounds()` is not a dependable measure of every object's visible, logical, or trigger footprint. In particular, scripting zones can report zero-sized `getBounds().size` even when their trigger areas have nonzero dimensions. Do not assume an object's bounds represent its scripting-zone geometry or use them as the sole membership test. Check the API behaviour for the object type involved. For scripting-zone X/Z coverage, use the zone's `getPosition()`, `getScale()`, and `getRotation()` (compare in local X/Z coordinates for rotated zones).

Distinguish *current trigger membership* (`zone.getObjects()`) from *logical membership in the play/combat area* while an object is in transit. Previously recognised objects may need temporary position-based recovery until their drop/zone callbacks settle, preserving player-selected options and explicit target assignments. Apply this consistently to cards, Skills, Faction Rewards, and enemy tokens; do not recover arbitrary previously unseen objects or retain objects after a genuine departure. Before adding callback-suppression caches or retry timers for missing objects/retargeting, inspect the shallow-zone intent, current physics state, and X/Z footprint first.

**Mana payments:** Current scripting-zone membership is authoritative. The shallow zones accommodate two stacked cards and a crystal or die touching the zone. Mana outside the relevant play or Unit zone must not pay for an effect, even when its X/Z overlaps a card. Players should rearrange overly tall stacks. Do not recover outside-zone mana using a full-table scan or previously moved GUIDs. Continue to reconcile drops and zone changes, and retain separate transient card/Unit/enemy recovery safeguards.

**Native U / Place Under:** `Player.Action.Under` can change a played card's vertical order without ordinary drop/zone callbacks, including for dice that are jostled above a shallow play zone. Reconcile the rearrangement after physics settles and resample mana dice in the live play zone after delayed physics, excluding held or smooth-moving dice. When a mana payment overlaps several upright cards, select the physically highest *eligible* card (Gold: highest legal card; coloured: highest legal colour match); use X/Z proximity only as an equal-height tie-breaker. Preserve explicit card options and enemy target locks during this process.

## Gameplay automation philosophy

**Scripts should help, remind, and warn — not prevent.** When a player action may depend on an ambiguous rule, table ruling, optional interpretation, or deliberate manual correction, preserve the player's physical choice and continue the normal bookkeeping/automation. Give a concise warning or reminder when useful, but do not silently undo the action, disable the relevant control, pause the subsystem, or otherwise force the script's interpretation.

Use hard prevention only when it protects a mechanical/script invariant, prevents an impossible or corrupt state, or implements an unambiguous rule the project explicitly intends to enforce. When the physical table clearly shows a deliberate player choice, prefer assisting that state over overruling it. Soft safeguards such as the Rewards Claimed reminder pattern are preferred whenever player judgment can resolve the situation.

For Apocalypse Quests, the old Google Sheet / Quest summary sheet used during initial implementation is out of date and is not an authority. Audit and change the current Lua/card behavior directly; do not re-import or “correct” rules from that sheet.
Put Quest-specific exceptions and resolution effects on the per-Quest handler registry instead of adding new GUID chains to generic Quest lifecycle functions. Keep shared Quest progression/offer/cleanup orchestration generic.
Keep `apocalypseQuestResolveStepAction()` as the thin Quest resolution lifecycle: wait/validate → rewind boundary → action-specific resolver. Add new Progress/Complete/Fail behavior to the narrow action resolver or Quest handler rather than growing the dispatcher.


## Persistent state and source of truth

Treat the physical Tabletop Simulator table as the source of truth for game-world facts **only when the current saved table state represents that fact unambiguously**. Players may unlock and manually move pieces despite script guidance; when they do, their physical arrangement is authoritative unless the rules require hidden/history state that the table cannot express.

Do not automatically mirror reconstructable table state into `gStates`. Derived indexes, map graphs, object-location caches, revealed-object scans, and similar runtime conveniences should normally be rebuilt from the table and kept out of saved JSON.

Audit `gStates` slowly and conservatively. Before removing any saved field, ask whether an arbitrary save can reconstruct the same underlying fact correctly from the physical table **at every legal save point**, including midway through turns, combat, scripted movement, setup transitions, and temporary presentation/layout states. If the visible object can be temporarily moved away from the location/state that the field represents, the field may still be required.

For example, do **not** assume `gStates.monsterPlayLocation` is reconstructable from a monster's current position: a save taken during combat may have that monster temporarily sitting on a player board while its map origin still needs to be remembered.

In general:
- Save player/setup decisions, hidden history, once-only flags, unresolved sequence/choice state, and any logical state that cannot be recovered unambiguously from an arbitrary physical save.
- Prefer the table for stable physical facts such as objects that remain in their meaningful game location/state throughout play.
- Keep derived runtime caches outside `gStates` and rebuild them after load.
- When saved metadata and the stable physical table genuinely disagree because a player deliberately changed the table, prefer the table unless that metadata represents hidden/history state rather than duplicated physical state.


### Shared runtime digital map

Movement, Proxy/AI, Quests, Map avatar scans and Combat now share the rebuildable runtime map derived from the physical table. Do not create another saved `gStates` copy of this map.

- `runtimeMapSnapshot()` owns revealed terrain/feature data, exact hex centres and cached neighbour topology.
- `runtimeMapSpatialSnapshot()` overlays fresh physical-object positions and spatial buckets for live shields, enemies, avatars and other map pieces. It is deliberately runtime-only so moving a piece on the table remains authoritative.
- Runtime changes to a terrain hex's logical feature/type must go through `runtimeMapSetHexFeature()` / `runtimeMapSetHexType()`. Do not write `terrainTiles[...].hexFeature/hexType` directly during play, because the shared topology cache must be invalidated with the mutation.
- Generic map identity/geometry belongs in Shared: use `runtimeMapHexKey()`, `runtimeMapHexesAdjacent()`, `runtimeMapHexDistanceMap()`, `runtimeMapWorldToAxial()`, `runtimeMapAxialToWorld()`, `runtimeMapWorldHexDistance()`, and `runtimeMapHexForPosition()` instead of subsystem-prefixed copies.
- `PlayingGame/World/MapTokens.lua` owns runtime-only arrival ordering and physical shared-hex token separation/stacking; scenario modules should call it rather than reimplementing token layout.
- `pursuingRampagers()` and Combat's nearby attack/shield checks use the shared topology/spatial view instead of rescanning the full map.
- End-of-combat scenario completion state should continue to prefer explicit scenario/runtime state when that represents hidden or historical information; use the spatial map only for facts that are physically represented on the table.

Keep these as derived-runtime optimizations. The physical table remains authoritative, and the digital map must be rebuildable after load.

## Blitz scenario conventions

The Blitz representation predates most custom scenarios. It was introduced because **Conquest** has genuinely different scenario values when Blitz is enabled (for example rounds, terrain counts/map shape and city levels), so Blitz cannot be treated only as a generic setup flag.

`scenarioList` may therefore contain a normal row such as `"Conquest"` and a separate sibling row such as `"Conquest Blitz"`. The setup UI toggles between matching sibling rows by adding/removing the literal `" Blitz"` suffix when such a row exists. Treat `gStates.gameScenario` as the selected scenario identity: a Blitz-named row may contain materially different per-player setup data and scenario text.

`gStates.blitz` is the separate common Blitz rules/setup switch. When active it supplies the shared Blitz package (including the Blitz Fame board, an extra Mana Source die, an extra Unit in the offer, and the Blitz starting Fame/Reputation adjustment). Do **not** replace explicit Blitz scenario rows by calculating their rounds, terrain counts, city levels, map shape, or other scenario-specific values from the normal row; those values belong in `scenarioList`.

Use `scenarioDetails.blitzPossible` as scenario metadata:
- `"Yes"` means the scenario is designed to have selectable normal and Blitz forms and should have the appropriate sibling data rows.
- `"On Only"` means Blitz is the intended/required form for that scenario entry.
- `"Off Only"` means the scenario is intended to run without Blitz.

Do not assume every scenario should eventually have both normal and Blitz versions. The system was built to allow that possibility, but many scenarios only have one intended form. In particular, a scenario whose canonical internal name already ends in `" Blitz"` may simply be an on-only scenario, not evidence that a non-Blitz implementation is missing.

When writing scenario-specific runtime code, match the actual `gStates.gameScenario` names represented in `scenarioList`. If behavior is genuinely shared by a normal/Blitz pair, handle both names explicitly or factor a small helper when repetition warrants it. Do not strip `" Blitz"` and assume the two variants are otherwise interchangeable. Conversely, do not create duplicate normal/Blitz branches when the only difference is already covered by the common `gStates.blitz` setup package.

When adding a new scenario, choose its Blitz model deliberately: off-only, on-only, or a true selectable pair. Only add a second scenario row when the Blitz form needs its own scenario data/rules rather than merely the shared Blitz bonuses.

## Canonical game data

Do not use translated display strings as program identity or parse them to infer rules. Store a stable canonical key beside translated presentation text and branch on the key. Map shape logic specifically uses `mapShapeKey`; `mapShape` is display text only.

Avoid using an object's **Name/Nickname or Description** for scripted identification or rule checks. These fields are display-facing, may be translated, and may be edited by players. Prefer:
- **GUID lookup**, preferably registered in `src/Data.lua`, for fixed known objects and components.
- **English-only GM Notes** (or another stable, explicit metadata key) for identifying object types or dynamically created objects where a fixed GUID is inappropriate.

Do not parse English out of translation-tagged Name/Description strings as an identification workaround. Use displayed text only when the feature genuinely concerns what is shown to players, or when no stable identity is available and the exception is clearly justified.

## UI localization

GM Notes are internal script metadata and must remain **English only**. Do not add translation tags to object `GMNotes` fields when localizing the save JSON or object text. Display-facing fields such as Nickname and Description may be localized; script logic should prefer stable GUID/data fields or existing English-only GM Notes rather than translated display text.

Tabletop Simulator may fail to resolve translation-tagged text in Global XML on load. Give every translated Global UI `<Text>` or `<Toggle>` element a unique `id`, so the existing load-time translation reapply pass can restore it with `UI.setAttribute`. For translated text created or changed at runtime, likewise set the text through its element ID after the UI exists. Prefer this existing reapply mechanism over adding a separate localization refresh pass for individual panels.

In the current Tabletop Simulator version targeted by this project, XML/UI `tooltip` attributes do **not** process the `{en}`, `{ru}`, `{zh-tw}`, etc. translation-tag format. Tagged tooltip strings are shown literally. Keep tooltips as plain English unless Tabletop Simulator adds working tooltip localization in a later version and it is explicitly re-tested.

This limitation applies both to tooltips declared in `Global.xml` and tooltips assigned at runtime with `UI.setAttribute(..., "tooltip", ...)`. Do not add translation tags to either form.

Do not add tooltips to object-attached interfaces, including classic object buttons and object Custom UI. TTS object-interface tooltips can appear upside down and cannot be rotated; communicate the necessary guidance through visible labels or other appropriate UI instead. This restriction does not apply to the Global UI.

The script does not manage a player's internal Move/Combat/Interact phases. Do not classify missing phase enforcement as a bug unless a scripted helper gives incorrect guidance or changes game state incorrectly.

## Dummy and Proxy City shields

The Dummy player and Proxy Player do **not** use the same friendly-City shield rule.

- **Dummy:** never place a Dummy shield on a friendly City.
- **Proxy Player:** may place its shield on a friendly City according to the Proxy rules.

Do not copy Proxy shield-placement behavior into Dummy logic, and do not treat a missing Dummy shield on a friendly City as a bug.

## Rewards Claimed lock rules

“Use the Rewards Claimed lock” means a soft player-action safeguard, not a disabled button. Keep **Rewards Claimed** clickable; while the lock is active, clicking it should explain the unresolved action and leave the turn at the reward stage.

Add a short matching reminder to the reward checklist above the button so it completes **“Have you:-”**. Move the clicking player's camera to the problem area when there is a useful physical target (for example the map, Quest area, offer, or play area). If there is no useful camera target, leave the camera alone.

A Rewards Claimed soft lock lasts **30 seconds** from when **Rewards Claimed becomes available after any short scripted cleanup/settling delay**. While an authoritative reminder condition is still outstanding during that window, give the **Rewards Claimed** button a faint orange tint so the player can see that it is in the soft-locked state. After that window expires, the button must allow progression even if the reminder condition is still unresolved, and the tint must clear. The reminder may remain visible while the condition remains true.

Only use a Rewards Claimed lock when the script has authoritative state that the required action is outstanding. Do not infer a mandatory action from ambiguous card movement or from rewards that may have multiple reasons for being claimed.

Hard-disable **Rewards Claimed** only for short asynchronous/script-settling safety windows where player input cannot resolve the condition; those are not Rewards Claimed locks and do not need a **“Have you:-”** reminder.

## Image assets and decals

Every image URL the script applies at runtime (decals, object/custom-token images, etc.) must also be registered as a Custom UI Asset in `src/PlayingGame/Interface/UIAssets.lua` (use the same URL). Otherwise TTS shows a white square for a frame while the image first loads. When adding or changing a scripted decal/image URL, update `UIAssets.lua` in the same change.

## Build/version conventions

When producing numbered release files, keep the Global Lua and Global XML build numbers matched whenever both change. The automatic Lua Error Reporter version must match the Global Lua build number in brackets.

Do not bump a numbered release solely because source modules are being reorganized unless the user asks for a compiled numbered release.

## Validation

Run `tools/validate-project.ps1` before considering a structural change complete. Run it from the repository root in PowerShell. GitHub CI runs the same validator with Lua 5.2 required.

The validator currently checks:
- JSON parsing for repository JSON files, excluding generated `.tts/bundled/` output.
- TTS XML fragment parsing for object XML and `src/UI/` XML, including resolution of XML `<Include>` targets.
- Every statically named `require()` reachable from `.tts/objects/Global.lua` resolves to a source module under `src/`; the dependency graph has no cycles or unreachable modules.
- Duplicate global function definitions within and across `src/` modules.
- Repeated module-level forward declarations.
- Common TTS regression-test mock signatures.
- Risky local `state`/`context` table shadowing patterns.
- Lua 5.2 syntax for Lua files under `src/` and `.tts/objects/`, the generated Global bundle, and source modules wrapped with bundler parameters to check local-variable limits.
- Unstaged and staged Git whitespace errors via `git diff --check` and `git diff --cached --check`.

A local run without `luac5.2` or `luac52` warns and skips Lua parsing unless invoked with `-RequireLua52`. That warning is **not** a successful Lua syntax check. Install/use a Lua 5.2 compiler or rely on the required CI check, and clearly report when local Lua parsing was skipped.

Run relevant focused tests or manual checks in addition to the project validator when the change affects runtime behavior. The validator is a structural/syntax check, not proof that the feature works correctly in Tabletop Simulator. Do not claim runtime behavior was tested unless it was actually exercised in TTS.

## Safe TTS desktop workflow

When syncing a machine that already has an older TTS save: load TTS and the mod first, then pull Git changes, then compile/send the current source from VS Code. Do not save the still-old TTS scripts back over freshly pulled source before compiling.
