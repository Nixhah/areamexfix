# Area mex research

December 2026. Game version `test-32368-452d1d6`, engine `recoil_2026.09.03`. The installed
`cmd_area_mex.lua` was identical to upstream master when checked on 2026-12-28.

## Summary

1. **Upstream improved area mex a week before this was written.** [#10443] (merged 2026-12-21) picks a
   better *position on each spot*. The *order* of spots is still greedy, on straight-line distance.
2. **This widget changes both.** It orders spots by real path distance for the earliest income, and places
   each mex by where the builder really stops.
3. **Against upstream's current version**, metal arrives 4.3% earlier on average (median 2.0%). Against
   the older centered placement it is 8.9% (median 6.4%), of which upstream's own change gives 4.6%.
4. **Against paths that strong 1v1 players queued by hand**, metal arrives 4.4% earlier on average
   (median 2.9%). Upstream's current version manages 1.8%.
5. **Not done yet:** splitting work between several builders.

"Earlier" means less *metal delay*: the sum of `worth × time finished` over the mexes.

## Results in the engine

Real builders carried out the orders in the headless engine, on an empty map without enemies and with free
construction. Two runs with identical orders differ by about 1 to 2%, sometimes 4%.

### Against area mex (`tests/race_widget.lua`)

84 comparable races on 9 maps, 3 to 9 mexes, T1 bot and vehicle constructors.

| Compared with upstream now | Races | Metal delay saved, mean | Median | Better by 1%+ | Worse by 1%+ |
|---|---|---|---|---|---|
| All | 84 | 4.3% | 2.0% | 52 | 14 |
| Same order: only placement differs | 43 | 1.1% | 1.0% | 21 | 7 |
| Different order | 41 | 7.6% | 5.0% | 31 | 7 |

Single results range from 15% worse to 60% better. The big wins are mostly routes where the greedy order
sends the builder the long way around. Eight more races were not comparable: one side did not finish
the same number of mexes, because of unreachable spots or a lost test order.

### Against hand-queued paths (`research/replay_race_widget.lua`)

Source: 26 public duels from BAR's replay service, both players at 27 OS or more, played on the same
game version. A path counts as hand-queued if a builder got 3 or more mexes in a row, each at a different
moment. There were 127 of those from non-commander builders, and 111 orders by area mex. 66 paths of 3 to
9 mexes from 21 games were compared: same map, builder type, start and spots.

| Compared with the player | Metal delay saved, mean | Median | Better by 1%+ | About equal | Worse by 1%+ |
|---|---|---|---|---|---|
| Upstream now | 1.8% | 1.5% | 39 | 15 | 12 |
| **This widget** | **4.4%** | **2.9%** | **56** | **8** | **2** |
| Upstream now, where the widget keeps the player's order (42) | 0.2% | 1.1% | 22 | 10 | 10 |
| **This widget, same 42** | **2.4%** | **2.1%** | **34** | **7** | **1** |

- The widget picked the same order as the player in 42 of 66 paths. There, its placement alone was
  better than the player's.
- Players choose with things in mind that this does not measure: safety, contesting a spot first, a tower
  that has to cover the mex. A slower path in this table is not necessarily a worse decision.
- Left out: 16 paths too close to where the test's idle enemy stands, and 4 that not all three finished.
  In two of those the test lost the widget's orders; on a rerun it built as many as the others.
- Paths with other buildings queued in between were cut at that point, so long mixed queues are missing.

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
2. **Reach:** a path to each spot. Those no selected builder can reach go last, with a message.
3. **Order:** paths between the spots, then the best order by exact search up to 9 spots, and by local search
   from there on. It is refined with a model that walks from stop to stop, with build range.
4. **Placement:** for that order, the cheapest combination of placements in the same model, including the
   direction paths take around obstacles. Mexes that would overlap go back to upstream's placement.
5. Path queries and searching have time budgets. Typical cost is 5 ms, 27 ms at most in the races, 50 ms
   for 21 spots, and up to 180 ms for a whole map with 134 spots.

## Online play

The widget gives orders, so it declares `control = true`. Games with `allowunitcontrolwidgets` off refuse
it, and it then leaves BAR's own area mex in place. Of 170 recent duels, 39 had it off. The setting is on by
default. The only way into those games is to get the change into BAR itself.

## Next steps

1. **Try it in real games.** Nothing here was tested by a person playing.
2. **Several builders:** score "together" against "split", and take the better one. As an option at first.
3. **Offer it upstream**, probably as two pull requests: order, then placement.
4. **Later:** slope and turning in travel times, danger, covering mexes with a tower.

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
