# Planning lifecycle

`SurvivorBotManager` remains the authoritative world/reactive coordinator. These
modules operate on its existing `b.ai_directive`; there is no second planner,
action queue or navigation engine.

## Island expeditions

`BotBoatTravel` separates a feasible expedition from permission to depart.
Strict admission budgets the current body water and carried drinks for the
approach, sea crossing, visit, and return. Planning can split an inland trip
at a real mainland water source near an available rowboat. The walk to that
source and the subsequent round trip must each fit the prepared water reserve.
An explorer that needs a local drink first uses the existing preparation
attempts; refilling never grants a container.

Boat preparation walks at the speed used by its water budget. It retains the
island goal while drinking and refilling existing bottles, then rechecks strict
admission. Its live preparation leg suspends the plan's execution clock as
`trip_water`; failed or expired legs do not keep it suspended. The preparation
deadline covers the planned walk with a margin for arrival. Night and immediate
safety refusals take precedence over a fixable water deficit, so a nighttime
refusal can defer the goal.

The coordinator routes through the overlap between the mainland and coastal
navigation grids before asking the coastal grid for a pier or pump route.
`BotBoatRegression -- --inland-coast` starts at the inland position
`(45.5, 125.2)` with 79 thirst and no bottles, selects an island through the
ordinary POI picker, prepares at the pier, visits the Cayo, and returns with
survival active. `--inland-thirsty` checks a local drink followed by a second
refill at the departure berth under an accepted exploration plan. Repeat with
`--fallback-nav`; retain the nearby-coast, unprepared, bottled-water, and
stranded-return cases.

## Remote specialists

`BotAdvisorRoles` classifies observations and recovery events. One strategic
queue dispatches at most one decision at a time, with existing per-bot/global
pacing, per-model budgets and a local planner if no suitable pool is available.
Preferred assignments:

| Model | Assignment |
| --- | --- |
| Groq decision model (Qwen by default) | Supplies, hunting, resource expeditions and encounter risk |
| Gemini decision model | Trust and alliance reviews |
| `nvidia/nemotron-3.5-super-vl:free` (reasoning disabled) | Long-term plans, scouting camps and replanning after failure |
| `google/gemma-4-31b-it:free` | Night and storm preparation, clothing and cold |

Configure `OPENROUTER_API_KEY` in the server process environment. A dedicated
Linux build can alternatively read `$XDG_CONFIG_HOME/lastday/openrouter.key`
(default `~/.config/lastday/openrouter.key`) owned by the service account with
mode `0600`. This fallback is checked once per process. No key
belongs in client exports, project settings or source. Endpoint:
`https://openrouter.ai/api/v1/chat/completions`. Only the two exact OpenRouter
IDs above are allowed there, with maximum request/input/output price zero and
no paid plugins, model substitution or redirects. Without the specialist key
or during cooldown, normal Groq/Gemini advice remains available. Free-tier
model IDs die when upstream retires them: a 404/410 vetoes only that model
with escalating strikes (2 min, 10 min, 1 h) and the decision is retried
through the Groq/Gemini chain, while the other specialist stays available;
a dead model inside a chain advances the chain exactly like a daily-quota
429. If no pool can serve, the NPC continues locally. Text chat retains the
existing Groq/Gemini chat models and settings. See `last_decision_provider`,
`last_decision_model` and `last_assignment` in the existing `groq` status block.
Run `tools/debug/BotPlanReliabilityRegression.gd` headless to test routing,
backoff and encounter responses without sending live requests.

- `BotPlanManager`: accepts decisions through the existing parser, preserves
  objective inertia, advances steps, owns execution clocks and terminal results,
  suspends/resumes, and invokes the existing local fallback on real failure.
- `BotGoalValidator`: resolves success purposes, checks real ammunition and
  durability, tracks live allies, validates homes and checks outcome evidence.
- `BotInterruptionManager`: reads the existing reactive state and returns ordered
  reason codes. It also validates short thermal recovery legs, so a dry
  destination cannot justify repeatedly crossing water while hypothermic.
  It never executes combat, navigation, sleep, healing or eating.
- `BotPlanDiagnostics`: bounded structured events, counters and JSON-safe monitor
  projection. It contains no prompts, private model reasoning or credentials.

Dependencies flow from the coordinator into these modules; `BotPlanManager`
also uses the three smaller modules. They never preload the coordinator. World queries are
supplied by the coordinator using its existing methods, allowing isolated tests.

## Single active plan

The existing directive carries `plan_id`, `state`, `step_index`, `total_steps`,
`active_ms`, `suspended_ms`, `interruptions` and `evidence`. Its existing
`_remaining_steps`, `_dest_pos`, `_dest_id`, `_ev0` and `_plan_root` are reused.
Each accepted step keeps the same plan ID. The root objective is `_plan_goal`.

`RUNNING` becomes `SUSPENDED` for incompatible sleep, combat/escape, urgent
survival or an active local resupply job. All simultaneous reasons share one
interval. Reason changes are events, not new plans. Two seconds without an
interruption permit revalidation and resumption. The reactive tick and vital
stats always continue. A rest objective executes while sleeping: real recovery
renews its budget; inactivity without recovery remains detectable.

Only elapsed monotonic suspension time shifts deadlines and progress timestamps.
Reaffirming an equivalent decision does not replenish deadlines. Resumption
rebases the distance after a detour without erasing previously spent active time.
An unresolved local recovery task gets a bounded rescan after three minutes
without measured movement, activity or vital changes. It cannot silently hide
its blockage in the monitor.

The existing no-light supply branch can use the ordinary emergency refuge
radius and, when no heat/refuge is available, the existing warming march.
Preparing light must not block thermal recovery. Warming-leg sampling happens
only when selecting the next short leg (at most six candidates), not every
frame; an already wet actor may leave water without entering deeper water.
Routine `warm_up`/`cool_off` positioning alone does not suspend strategy:
actual thermal danger controls that pause. The existing reactive loop finishes
cooling outside the fire ring before returning to camp chores, reacts to the
nearby fire even if another owned fire is known, and does not recall a healthy
daytime expedition solely for comfort. Sleep admission and heat wake-up share
`GameConst.BOT_HEAT_ALERT_TEMP`.

`COMPLETED`, `FAILED` and `CANCELLED` are retained in `plan_history` (48 events per
NPC) and `last_plan_result`, even after the next plan starts. Replacing an accepted
goal records cancellation; a temporary interruption does not train a failure.
Plans ending after skipped failed steps are recorded as failed/partial, never
as an unqualified success.

## Success and backward compatibility

An optional `purpose` field distinguishes general loot, gear, food, water, ammo,
clothing, tools, weapons and meat. Known legacy goal names also resolve purposes.
Unknown purposes are rejected. `gear_up_at_military_base` always requires a
functional gun with matching ammo, an intact bow with arrows, or an intact steel
axe/knife, using the existing combat ammo rules. A planned raid chooses a known
military destination. Merely proposing a raid cannot enable its loot filter.

Meeting an ally requires a living, cooperating actor at the actual meeting
distance and height; the destination refreshes at most every three seconds and
only after movement over four metres. Hunting for food requires the bot's own
prey credit plus meat. Water cannot complete a food objective. Exploration checks
the pinned location, height and registered visit for POI-mode plans. Rest requires
actual sleep, energy and health recovery.

Old memory fields and plan formats remain readable. New diagnostics fields are
optional. The existing `pending_goals` first step can carry `_runtime` metadata:
identity, step index, totals, pinned destination and chosen ally identity.
Checkpoint metadata is excluded from the advisor's pending-step context to
avoid unnecessary prompt tokens. No absolute uptime clocks
are persisted. Session boot revalidates and rebases clocks; death/respawn does not
resume the plan that killed the bot. Inventory baselines are fresh after boot
because the dedicated world is per session. No save or network schema is removed.

## Monitor and publication

The existing debug snapshot and `status.json` add one `planning` projection.
The ES/EN pages load `tools/web/bot_plans.js`, keeping their tactical map,
inventory, relations, memories, chat and original API/performance statistics.
Polling remains at two seconds with overlap/visibility/unchanged-data guards.
Older servers show an explicit “planning telemetry unavailable” message.
Events show structured decisions and observed outcomes only.

Nothing in this phase deploys itself. A later authorized publication must:

1. Export and deploy the tested dedicated server following `AGENTS.md` (stamp,
   sequential export, native library, service-managed restart, new world).
2. Publish `bot_monitor.html` as the bot site's `index.html`,
   `bot_monitor_en.html` as `index_en.html`, and `bot_plans.js` beside both.
3. Verify the live build and `status.json` contains `bots[].planning`, then open
   both public pages and verify the script loads and transitions appear.

Do not claim the public monitor is updated until these checks are performed.

## Validation commands

Use the repository Godot executable, `--headless --path . --script` and an
absolute script path. `BotPlanContinuityRegression.gd` exercises real manager
transitions with the existing isolated world, all four NPCs, sleep physiology,
goals, chained emergencies, persistence, API suppression and telemetry. Its
clock injection tests eight hours in milliseconds without changing the game
clock. It writes real serialized test snapshots under `build/tmp/`.

`node tools/debug/BotPlanMonitorRegression.cjs` consumes those snapshots.
`BotPlanMonitorBrowser.cjs` uses Playwright (set `PLAYWRIGHT_MODULE` and optionally
`CHROME_PATH`), serves the two actual pages locally, and checks natural polling,
all states, four cards, the map, JS errors and screenshots. Test fixtures are
never published as production `status.json`.

`BotPlanPerformanceRegression.gd` compiles the baseline manager from `f1e1748` in
memory, compares watchdog and full status generation in the same process with
the same four bots, and writes measurements under `build/tmp/`.

`BotNightSurvivalSimRegression.gd` covers the full night and actual dawn
resumption of all four NPCs. Its `--only-s1`, `--only-s17`, `--only-s18` and
`--only-s19` user arguments isolate the full cycle and thermal recovery cases
(place them after `--`). S19 checks actual travel toward the strategic target
after recovery, not only a plan-state transition.

## Boats and coastal travel

`BotBoatTravel` owns only transport while an authoritative bot approaches,
rows or fishes from a boat. The coordinator still ticks survival and inventory
care first. Ashore, ordinary sensing, looting, combat and recovery resume.
Safety returns suspend strategic work through `BotInterruptionManager`;
they must not become evidence that an island is unreachable.

`BotCoastNavigation` builds bounded coastal graphs during world loading.
Island tent waypoints use the same doorway rules as mainland tents. Boat
movement uses the ordinary rowing inputs and physical landing queries.
Reservations cover island visits, are enforced by the authority and are
released on return or death. Saved journeys retain inventory and
`bot_gun_ammo`, including partially filled magazines, without granting supplies.
Marine fishing stays separate from potable-water selection.

Cold recovery checks river depth and **walking** depth at sea, not seabed
depth. A wet bot may leave the water toward dry ground, but a warming route
cannot start on land and cross water. A supported pier is not open water.

Run `tools/debug/BotBoatRegression.gd` normally and with `-- --fallback-nav`.
It covers both islands, real pickups, boat fishing, a safety return using the
survival loop, contested seats and restoration ashore and afloat. Keep the
human `RowboatRegression` and ENet `RowboatNetworkRegression` checks passing.

## Conversation and persuasion

See the [player guide](../../docs/CHAT_SUPERVIVIENTES.md) for example exchanges.
Survivors use direct text chat only. Voice stays between humans; the host
filters both direct packets and group recipients. A late bot reply stays in
its own thread and cannot redirect an open microphone.

`BotDialogue` interprets Spanish and English text. It classifies each message
into dialogue acts — alliance proposals, peace offers, safety-in-numbers
arguments, protection, supply offers, pleas, apologies, flattery, threats,
insults and questions — with per-personality persuasion weights: flattery
softens Elena and bounces off Kael. Negations are resolved before matching
("no te voy a hacer daño" is peace, never a threat).

Three anti-exploit rules keep words honest: repeating the same line tires
the listener, credit per message diminishes with each extra act it carries,
and trust earned by words alone is capped per personality — deeds push
beyond the cap. Conversion thresholds stay per bot (Elena lowest, Kael
highest). A refused alliance answers with a concrete condition the player
can fulfil instead of a generic no, and an accepted pact is a durable peace:
the bot no longer targets the player.

`NetworkManager` echoes the player's message before calling the manager:
questions and actions can produce a reply synchronously. Short follow-ups
use only the most recent exchange with that person. Death and disconnect
clear the conversation, not persistent relationships. The optional model
drafts dialogue using the decision and recent turns; bots act on the
structured intent, not on the generated wording.

- **Reports:** questions and guesses do not teach locations. A water report
  needs a nearby potable access before changing memory, trust or travel.
  Directions use the asker's current position, not the bot's.
- **Rescue:** `_accept_bot_call` records the actor, point and original
  deadline in `_meet_promise`. `assist` suspends the existing plan. Arrival,
  cancellation, a blocked route and a genuine emergency are distinct from
  abandoning a teammate. Emergency calls bypass greetings and model delays.
- **Supplies:** stock queries do not transfer items. A delivery reserves a
  real ground pickup for the recipient. A bot recipient approaches that
  exact drop and credits help on collection. Gifts from players instead
  check the named item and carrying capacity before removing one unit.

Run `BotDialogueRegression`, `BotTeachReplyRegression`, `BotAwarenessRegression`,
`BotHelpPromiseRegression` and `BotConvinceRegression` headless. Run
`tools/debug/ChatSystemRegression.gd` windowed with a working audio driver
for the synthetic waveform test. Run `MultiplayerPickupRegression.gd` with
and without `-- --websocket` for message ordering, reservations and item
condition on two connected clients.
