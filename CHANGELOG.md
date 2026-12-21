# Just A Good Flight Path

## 0.1.0-beta8

- Closing the flight master window no longer raises a Lua error, and it ends the flight master session as it should.

## 0.1.0-beta7

- The picked flight point's gold ring is centred on the boot as it looks (it sat off to one side).

## 0.1.0-beta6

- With Just A Good Map in the flight master window, its flight points win the hover and the click over quest
  markers, dungeon entrances and the rest (needs Just A Good Map 0.6.0-beta8 or later).

## 0.1.0-beta5

- With Just A Good Map installed, a "Just A Good Map" checkbox over the flight master's map puts the whole of
  Just A Good Map there instead: hover a flight point for its time and route, click it to fly. On by
  default; untick it for the flight map (remembered).

## 0.1.0-beta4

- Flight times are shared with your guild and group (hidden addon messages, nothing in chat): a route a guildmate
  or group member has flown shows its exact time before you've flown it yourself. Your own times always come
  first. `/jagfp share` turns it off.
- A cleaner picked flight point on Just A Good Map: slightly bigger, in a thin gold ring, instead of the
  blown-out glow.

## 0.1.0-beta3

- Tells you, with one chat line per addon per session, when a guildmate or group member runs a newer version of
  a Just A Good addon you have (JAGVersion, shared by all JAG addons).
- The flight master's map zooms and pans like Just A Good Map: the wheel zooms smoothly at the cursor, drag to
  pan (it glides on when you let go), right-click to zoom out. Icons, times and routes stay one size.

## 0.1.0-beta2

- Flight times on Just A Good Map are now this addon's own (needs JAGMap 0.6.0-beta4 or later): click a flight
  point to pick it (it grows, lights up and is ringed; clicking another moves the pick, clicking it again drops
  it), and hover another for the time and the way the flight really goes.

## 0.1.0-beta1

- First version: flight master window with flight times, time-left bar while flying, flight times on Just A Good
  Map's flight points, and times learned from your own flights.
- Draggable flight master window over the continent's world map, with zones and their borders.
- Routes drawn the way the flights really go (the game's own flight points), on the flight master's map and on
  Just A Good Map.
