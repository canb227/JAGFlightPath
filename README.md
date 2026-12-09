# Just A Good Flight Path

How long every flight takes, for World of Warcraft: Forever. Part of the Just A Good (JAG) addons.

- **Flight master window**: the continent's world map (its zones and borders), with every destination you can reach listed beside it, each
  with its flight time, stops and cost. Search it, sort it (quickest first, by name or by zone), and click a row or
  a node on the map to fly. The map zooms with the mouse wheel and pans by dragging, like Just A Good Map
  (right-click zooms out). Hovering shows the way the flight really goes (its own points from the game's files),
  and with nothing hovered the map shows every direct flight from here.
- **Time left while flying**: a bar in the game's own timer style under the top of the screen, with where you're
  going and how long is left. `/jagfp move` to put it somewhere else.
- **On Just A Good Map** (only if you have it): click a flight point to time flights from it, then hover any
  other flight point for the time from there, with the way the flight really goes drawn on the map. With nothing picked, times are from the flight point
  nearest to you. In the flight master window, Just A Good Map takes the flight map's place (on by default: the
  "Just A Good Map" checkbox above the map switches it) (hover a flight point for its time and route, click it to fly).

Times start as estimates from each flight's real route (its length in the game's own files over the taxi's speed)
and become exact once you've flown a route: every flight you take is timed and remembered, and the taxi speed is
fitted to your flights, so the estimates for routes you haven't flown get better too. Estimated times show as
`~1:23`, flown ones as `1:23`.

Times are shared: every flight you time goes to your guild and group in hidden addon messages (nothing shows in
chat), and theirs come to you, so a route someone in your guild has flown shows its exact time before you've flown
it. Only each player's own flights are sent, and a time far off the route's length is thrown away. Your own flights
always win over shared ones. `/jagfp share` turns it off.

## Commands

`/jagfp` (or `/jagflightpath`) lists them:

| Command | What it does |
|---|---|
| `/jagfp window` | our flight master window on or off (off: the game's own window, with the time in its tooltips); drag the window by its title or border to move it, `/jagfp window reset` puts it back |
| `/jagfp hud` | the time-left bar on or off |
| `/jagfp move` | drag the time-left bar somewhere else; `/jagfp move reset` puts it back |
| `/jagfp maptimes` | times under the flight map's icons on or off |
| `/jagfp time crossroads to orgrimmar` | how long a flight takes |
| `/jagfp stats` | flights recorded, the fitted taxi speed, flight masters known |
| `/jagfp share` | share flight times with your guild and group, and use theirs, on or off (on by default) |
| `/jagfp report` | say in chat how long each flight took against its estimate |
| `/jagfp forget yes` | forget every recorded time |

## For other addons

The global `JAGFlightPath` has `Estimate(fromNodeID, toNodeID)` (seconds, route, and "recorded", "shared" or "estimate"),
`RouteLine(route)` (the world points it flies through), `GetOrigin()`, `ToggleOrigin(nodeID)`, `AddTooltipLines(tooltip, nodeID)` and `RegisterCallback(fn)`.

## License

MIT.
