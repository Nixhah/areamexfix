# Area mex research

December 2026. Game version `test-32368-452d1d6`, engine `recoil_2026.09.03`. The installed
`cmd_area_mex.lua` was identical to upstream master when checked on 2026-12-28.

## Summary

1. **Upstream improved this command a week before this was written.** [#10443] (merged 2026-12-21) now picks
   the best build *position on each spot*. It did not change how the *order* of spots is chosen.
2. **The order is still greedy**, and uses straight-line distance, ignoring cliffs and water.
3. **Swapping in a smarter algorithm on straight-line distance is not worth it.** The gain comes from
   real path distance, which widgets can get from the engine cheaply.
4. **The average gain is modest.** The current order is already optimal for income in 59% of sampled
   areas. The benefit is concentrated in larger areas and in maps with obstacles.
5. **Two gaps look more valuable than ordering alone:** splitting work between several builders, and
   spots the builder cannot reach.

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

## Measurements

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

- Model only: no orders were given and no builder was watched walking a route.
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

## Recommended plan

1. **Replacement widget with earliest-income order on real paths.** Keep upstream's placement step
   after it. The exact method (subset dynamic programming) is practical to about 10 spots; above that,
   use greedy plus local swaps, and never return an order scoring worse than the current one.
2. **Reachability:** put unreachable spots last or skip them, and tell the player. Skipping silently
   would look like a bug.
3. **Several builders:** start from each builder's own position, score "together" against "split", and
   take the better one. This changes behavior players rely on, so make it an option at first.
4. **Validate in the real engine** by giving both orders to real builders headless and timing them.
5. **Later:** slope-aware times, danger avoidance, refining order and placement together.

Step 1 could be offered upstream, since it only changes how `orderSpots` measures and searches.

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
