# Area mex research

December 2026. Game version `test-32368-452d1d6`, engine `recoil_2026.09.03`. The installed
`cmd_area_mex.lua` was identical to upstream master when checked on 2026-12-28.

## Summary

1. **Upstream improved area mex a week before this was written.** [#10443] (merged 2026-12-21) picks a
   better *position on each spot*. The *order* of spots is still greedy, on straight-line distance.
2. **This widget changes both.** It orders spots by real path distance for the earliest income, and places
   each mex by where the builder really stops.
3. **Against upstream's current version**, metal arrives 3.1% earlier on average (median 1.5%), and it is
   rarely worse. Against the older centered placement it is 5.1% (median 3.6%); upstream's own change
   gives 2.1% of that.
4. **Against paths that strong 1v1 players queued by hand**, metal arrives 1.8% earlier on average
   (median 1.5%). Upstream's current version manages 1.1%.
5. **Not done yet:** splitting work between several builders.

"Earlier" means less *metal delay*: the sum of `worth × time finished` over the mexes.

## Results in the engine

Real builders carried out the orders in the headless engine, at normal build times, on an empty map without
enemies and with plenty of resources.

**An earlier version of this page claimed 4.3% and 4.4%. Those numbers were wrong:** the test used a cheat for
free construction, which also made building instant. A T1 mex really takes about 20 s, which no route shortens.

### Against area mex (`tests/race_widget.lua`)

51 comparable races on 9 maps, 3 to 9 mexes, T1 bot and vehicle constructors.

| Compared with upstream now | Races | Metal delay saved, mean | Median | Better by 1%+ | Worse by 1%+ |
|---|---|---|---|---|---|
| All | 51 | 3.1% | 1.5% | 30 | 2 |
| Same order: only placement differs | 19 | 0.6% | 0.4% | 7 | 1 |
| Different order | 32 | 4.5% | 1.9% | 23 | 1 |

Single results range from 1.8% worse to 30% better. The mean is pulled up by a few areas where the greedy
order sends the builder a long way around. Six more races were not comparable: spots out of reach, or
orders lost by the test. Two of the nine maps were cut short by the test's memory guard.

### Against hand-queued paths (`research/replay_race_widget.lua`)

Source: public duels from BAR's replay service, both players at 27 OS or more, played on the same game version.
A path counts as hand-queued if a builder got 3 or more mexes in a row, each at a different moment. In 26 games
there were 127 of those from non-commander builders, and 111 orders by area mex. 52 paths from 14 games were
compared: same map, builder type, start and spots. None were used to tune the widget. The rest were left out
because the memory guard stopped the run, not because of their results.

| Compared with the player | Metal delay saved, mean | Median | Better by 1%+ | About equal | Worse by 1%+ |
|---|---|---|---|---|---|
| Upstream now | 1.1% | 0.6% | 21 | 23 | 8 |
| **This widget** | **1.8%** | **1.5%** | **34** | **17** | **1** |
| Upstream now, where the widget keeps the player's order (28) | 0.5% | 0.5% | 7 | 17 | 4 |
| **This widget, same 28** | **1.1%** | **1.2%** | **15** | **13** | **0** |

- Strong players are close to the best possible already. The widget mostly saves them the clicking.
- Players choose with things in mind that this does not measure: safety, contesting a spot first, a tower
  that has to cover the mex. A slower path in this table is not necessarily a worse decision.
- 11 paths were skipped as they were too close to where the test's idle enemy stands, and 2 could not be finished
  by anyone. Paths with other buildings queued in between were cut at that point.

### Large areas, and how far a mex can move

Found by the user playing: routes for 19 to 21 mexes doubled back. The races above only had 3 to 9. Above 9 the
search was weaker, and legs it had no time to measure looked shorter than the measured ones. Both are fixed.
Since then tested outside the engine only (`tests/sandbox/`), with real spot layouts:

| Mexes in the area | BAR's order, worse than the best known | Before | Now |
|---|---|---|---|
| 10-14 | 3.4% | 0.6% | 0.0% |
| 15-22 | 7.1% | 1.4% | 0.0% |
| 23-40 | 7.9% | 2.0% | 0.5% |
| 60-90 | 8.1% | 6.1% | 0.7% |

In the engine, 9 races on All That Glitters with 14 to 19 mexes: metal 1.9% earlier than BAR on average, better by 1%
or more in 5 and never worse. The sandbox gains are larger than that, so do not quote them as results. Planning took
70 to 100 ms for such areas, and about 0.4 s for all 152 spots of the map at once.

How far a mex can move and still get all the metal depends on the map's `extractorRadius` and the size of its spots.
Shallow Straits, Argent Strata and Crubick Plains leave 8 to 16 elmos, so mexes there stay about centered. Most maps
leave 34 to 93. Leaving full yield costs 4% or more for good, to save about a second once.

Placing each mex as early as possible on the way there gets about 90% of what the best placement for the whole
route does, and does not depend on estimates. The widget tries both, and BAR's own plan, and takes the best.

### How well the widget predicts travel

Measured per leg on tuning maps, by comparing predicted with real times:

| Found | Effect |
|---|---|
| Uphill slope and shallow water explain why builders seem slower than their top speed | Typical error per leg for vehicles went from 1.3 s to 0.6 s |
| Trees and rocks under a placement are reclaimed first | 15 to 23 s lost each time; the widget now places around them |
| Spots in water or on ledges give no path when asked from their center | One 114 s walk was taken for about 30 s; paths now start where the builder can stand |
| Turning costs nothing measurable, even for vehicles | Not modeled |
| Builders stop about 0.3 s of travel inside build range | Modeled |

The debris benefit is understated in the races: the first builder there clears it for the others.

## How the current command works

Source: [`cmd_area_mex.lua`][area], [`api_resource_spot_builder.lua`][builder].

1. **Start point:** the average position of all selected builders that can make the mex. With shift, the
   last queued position is used instead (#6895).
2. **Spots:** every metal spot whose center is in the circle, minus spots that cannot be built or
   upgraded, and optionally allied ones.
3. **Order** (`orderSpots`): repeatedly take the spot with the lowest `distance² / worth`.
4. **Placement** (`planPlacements`, new in #10443): for that fixed order, dynamic programming picks the
   position on each spot that shortens the route. It avoids overlaps and, for a single builder, counts
   build range on the first approach.
5. **Orders:** every capable builder gets the same full queue. Other builders guard them. With
   shift+space, Build Split cuts the ordered list into consecutive chunks by cost and build power.

## Weaknesses

| Weakness | Effect |
|---|---|
| Greedy order never looks ahead | Leaves a stray spot behind and walks back for it |
| Straight-line distance | Picks a "near" spot that is really a long walk around a cliff |
| No reachability check | The engine walks the builder as close as it can, and drops the order only after repeated movement failures |
| Averaged start point | With builders far apart, plans from a place where none of them are |
| One shared queue | Selected builders all walk the same route together |
| Build Split chunks the greedy route | Ignores where each builder stands |
| Guard or unit-target orders at the end of a queue have no position | Shift planning falls back to where the builder is now |

## First measurements, from a model

Made before the widget existed, to see whether it was worth building.

`research/` holds the tools. A probe widget ran in the real headless engine on 18 installed maps and
sampled 40 areas per map, each with 3 to 9 spots, for a T1 bot and a T1 vehicle constructor (1440
cases, some repeated). The builder starts at a random nearby spot. Path lengths come from the
engine's own pathfinder. `research/analyse.py` compares the current order with exact best orders.

**Metal delay** is the sum of `worth × time finished` over all mexes, so lower means income arrives
earlier. It includes build time, which no ordering can reduce.

### One builder, compared with the current order (1253 comparable cases)

| Order | Walking saved (mean) | Walking saved (best 10% of cases) | Metal delay saved (mean) | Metal delay worse than now |
|---|---|---|---|---|
| Shortest route, straight-line | 2.2% | 10%+ | -0.8% | 19% of cases |
| Shortest route, real paths | 4.2% | 15%+ | 0.4% | 16% |
| Earliest income, straight-line | 0.6% | 5%+ | 0.3% | 6% |
| **Earliest income, real paths** | 1.9% | 10%+ | **1.6%** | **never** |

With 7 to 9 spots, the shortest real-path route saves 8.2% of walking on average, and the earliest-income
order saves 2.9% of metal delay. For 5+ spots the shortest route saves a median of 6 s of walking, a
mean of 12 s, and 35 s or more in the best tenth. Earliest income saves 5% or more in 12% of cases.

**The two goals conflict.** The shortest route often delays income, because it may leave a rich or close
spot until later. The widget should optimize earliest income, perhaps with a small walking penalty.

### Two builders starting together

| Plan | Mean metal delay |
|---|---|
| Current shared queue | 100% |
| Current route cut in two, like Build Split | 99.9% |
| Shared queue, best order | 98.0% |
| Best split with best orders | 96.1% |

Neither always wins: the best split was at least 7.6% *worse* than the current shared queue in a tenth
of cases, and at least 17.8% better in another tenth. A planner should score both and take the better
one. Builders that start apart were not measured; splitting should help them more.

### Reachability

Leaving out areas where nothing was reachable (mostly a cut-off sampled start), **11% of areas held some
spots the builder could not reach**. It is a map trait: common on island, water and plateau maps, and absent on
8 of the 18.

### Cost of asking for paths

Average 0.12 ms per query on the test machine. Per area: median 1 ms, 90th percentile 7 ms, worst 161 ms.
A cap or time budget is needed so that worst case does not cause a visible stutter.

### Limits of these numbers

- Model only: no orders were given.
- Legs run center to center. The gains of #10443's placement step are not modeled, for any order.
- Time assumes top speed: no slopes, turning, acceleration or traffic. That matters most for vehicles.
- Circles and starts are random, not taken from real games. T2, hover, sea and air were not measured.

## Engine facts for the widget

- `Spring.RequestPath(moveDefID, x,y,z, x,y,z, goalRadius)` works from a sandboxed user widget and
  returns at once. The engine keeps unsynced requests separate from game state.
- It returns a **partial path** for unreachable goals. Compare the last waypoint with the goal.
- The builder asks for a path ending within `0.9 * (buildDistance + mex radius)` (`CBuilderCAI`). Use the
  same radius, or spots that can be built from a ledge look unreachable.
- Paths are freed only by garbage collection, so avoid thousands of requests in one frame.
- Aircraft have no `moveDef`: use straight-line distance.
- The pathfinder minimizes travel time, not length. Weighting legs by slope would be more accurate.

## How the widget works

1. Upstream's code finds the spots, the legal placements and its greedy order.
2. **Reach:** builders are grouped by how they move, and each group gets its own route and queue. Spots a group cannot
   get to are left out, with a message. If no group can get to any, the order is given anyway. Groups use the same
   placement for a spot where they can. In the engine, bots, vehicles, planes, hovercraft,
   amphibious constructors and ships all got orders for the spots they can get to.
3. **Order:** paths between the spots, with slope and water, then exact search up to 9 spots and iterated
   local search from there on. The best few orders are then walked through with real paths from where the builder will
   be standing, and the cheapest is taken. Upstream's order is always among them.
4. **Placement:** for that order, the cheapest combination of placements: least walking, nothing to clear away
   first, and near the center if it makes no difference. Mexes that would overlap go back to upstream's.
5. Everything has a time budget. The median was 16 ms per command and the most 54 ms in the races.
   Large areas take longer, see above.

## Drawing a line

Asked for by the user: constructors expand in a direction, not in circles. Dragging draws the way to go, and every spot
within range of it is taken. Each spot has a position along the line. Legs that go back more than 400 along it, or
skip ahead that much at the start, get a large extra cost, so the usual search follows the line without a separate
method. Tested in the sandbox only (`tests/sandbox/line.py`): the headless engine has no mouse and draws nothing.

BAR's picture-in-picture minimap (`gui_pip.lua`) shows a circle for area mex whenever the command is active and the
button is down, wherever that is, and it takes the mouse before other widgets. So the command is put away while drawing,
and lines on that minimap are followed by looking at the mouse on every update.

## Online play

The widget gives orders, so it declares `control = true`. Games with `allowunitcontrolwidgets` off refuse it, and BAR's own
Area Mex, which stays on at all times, does the work there. Of 170 recent duels, 39 had it off. The setting is on by
default. The only way into those games is to get the change into BAR itself.

## Next steps

1. **More real games.** The user has played with it; there are no measurements from real games.
2. **Several builders:** score "together" against "split", and take the better one. As an option at first.
3. **Offer it upstream**, probably as two pull requests: order, then placement.
4. **Later:** danger, covering mexes with a tower.

## Related upstream work

- [#10443] placement along the route, merged. Follow-up fixes [#10538], [#10539], [#10540], also merged.
- [#10445] open: insert an area mex into an existing queue. Touches the same handler.
- [#10353] open: drag from a metal spot to start an area mex.
- [#8034] merged: Build Split for area mex. [#5627] open: an older take on the same idea.

A review comment on #10443 is worth remembering: players share build queues between constructors and
place mexes near defenses, so predictable results matter as well as short routes.

[area]: https://github.com/beyond-all-reason/Beyond-All-Reason/blob/901ff2549/luaui/Widgets/cmd_area_mex.lua
[builder]: https://github.com/beyond-all-reason/Beyond-All-Reason/blob/901ff2549/luaui/Widgets/api_resource_spot_builder.lua
[#10443]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10443
[#10538]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10538
[#10539]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10539
[#10540]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10540
[#10445]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10445
[#10353]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/10353
[#8034]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/8034
[#5627]: https://github.com/beyond-all-reason/Beyond-All-Reason/pull/5627
