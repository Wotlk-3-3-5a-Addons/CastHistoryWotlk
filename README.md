# CastHistory

A lightweight cast-history bar for **World of Warcraft 3.3.5a (Wrath of the Lich King)**.

It shows a rolling row of icons for the spells you most recently cast. The newest cast
appears on the **right**, older ones slide left, and the oldest fades off the end of the
row. The damage (or healing) each cast dealt is printed underneath its icon.

Built specifically for private / TrinityCore-based realms — see
[Why it works on private servers](#why-it-works-on-private-servers).

---

## Features

- Rolling row of your last *N* casts (default 5, configurable 1–12).
- Damage totals underneath each icon, including DoT ticks rolled into the parent cast.
- Crits are shown in **yellow** and in a larger font; heals in **green**.
- Misses / dodges / parries / immunes shown as text (`MISS`, `DODGE`, …) when the cast did no damage.
- Optional pet spell and melee swing tracking.
- Idle icons fade away after a configurable timeout.
- Freely movable, position saved per account.
- No dependencies, no libraries, ~490 lines of Lua.

---

## Installation

1. Download the addon (or grab the `CastHistory.zip` release).
2. Extract so that you end up with:

   ```
   World of Warcraft 3.3.5a\Interface\AddOns\CastHistory\CastHistory.toc
   World of Warcraft 3.3.5a\Interface\AddOns\CastHistory\CastHistory.lua
   ```

   The folder **must** be named `CastHistory` — not `CastHistory-main`, which is what
   GitHub's "Download ZIP" gives you. Rename it if needed.
3. Restart the game client (or `/reload` if it was already running).
4. Make sure **CastHistory** is ticked in the AddOns list on the character select screen.

---

## First-time setup

By default the bar sits in the middle of the screen, 150px below centre, and is **locked**
(click-through — it does not eat your mouse clicks).

To move it:

```
/ch unlock      -- shows a demo row and lets you drag the bar
                -- drag it where you want it
/ch lock        -- lock it back down when you're happy
```

Your position is saved automatically.

---

## Slash commands

Both `/ch` and `/casthistory` work. Typing `/ch` on its own prints this list in-game.

| Command | What it does |
|---|---|
| `/ch` | Show the command list |
| `/ch unlock` | Show a demo row and allow dragging the bar |
| `/ch lock` | Lock the bar down again (click-through) |
| `/ch count <n>` | Number of icons in the row. Range **1–12**, default **5** |
| `/ch size <n>` | Icon size in pixels. Range **12–96**, default **36** |
| `/ch expire <n>` | Fade idle icons after *n* seconds. **0 = never**. Default **5** |
| `/ch pet` | Toggle tracking of your pet's spells (default **on**) |
| `/ch melee` | Toggle tracking of melee swings (default **off**) |
| `/ch dot` | Toggle whether DoT tick damage is added to the parent cast (default **on**) |
| `/ch demo` | Fill the row with sample icons so you can see the layout |
| `/ch debug` | Print every detected cast to chat — use this if a spell isn't showing up |
| `/ch reset` | Restore every setting to its default |

### Examples

```
/ch count 8      -- widen the row to 8 icons
/ch size 44      -- bigger icons
/ch expire 0     -- never fade; icons stay until pushed off the end
/ch melee        -- start tracking white hits too
```

---

## Settings reference

These are the saved values (stored in `CastHistoryDB`), with their defaults:

| Setting | Default | Slash command | Notes |
|---|---|---|---|
| `maxIcons` | `5` | `/ch count` | How many casts stay on screen |
| `iconSize` | `36` | `/ch size` | Pixels. Damage text scales with this |
| `spacing` | `4` | — | Gap between icons |
| `expire` | `5` | `/ch expire` | Seconds before an idle icon fades |
| `fadeTime` | `0.40` | — | How long the drop-off fade animation takes |
| `locked` | `true` | `/ch lock` / `unlock` | Locked = click-through |
| `trackPet` | `true` | `/ch pet` | Pet casts and pet damage |
| `trackSwing` | `false` | `/ch melee` | White melee hits, grouped under one "Melee" icon |
| `trackHeal` | `true` | — | Heals show in green |
| `trackDoT` | `true` | `/ch dot` | Periodic ticks add to the original cast's total |
| `point` / `x` / `y` | `CENTER, 0, -150` | drag while unlocked | On-screen position |

To wipe your settings entirely, `/ch reset`, or delete
`WTF\Account\<ACCOUNT>\SavedVariables\CastHistory.lua` while logged out.

---

## How the display reads

```
 [oldest] ... [older] [newer] [NEWEST]      <- newest is always on the right
   2.4k        MISS    18.9k     3102
```

- **White number** — normal damage total for that cast.
- **Yellow, larger number** — that cast crit at some point.
- **Green number** — healing.
- **Grey text** (`MISS`, `DODGE`, `PARRY`, `IMMUNE`, …) — the cast landed no damage.
- **No number** — the spell did no damage and did not miss (buffs, summons, Demonic
  Circle, etc.). The icon still shows so you can see it was cast.

Numbers over one million are abbreviated (`1.4m`).

Damage is attached to the most recent **live** icon for that spell, matched by spell ID
*and* by spell name. Name matching is what makes spells whose damage comes from a
different ID than the cast — Seed of Corruption's detonation, for instance — land on the
right icon.

---

## Why it works on private servers

Most cast trackers listen for the combat-log event `SPELL_CAST_SUCCESS`. TrinityCore-based
servers (Warmane, AzerothCore, and friends) do **not** reliably emit that event for spells
with a cast time — which is why on those realms instants show up fine but Shadow Bolt,
Unstable Affliction, Haunt, Seed of Corruption, Demonic Circle: Summon and Summon Infernal
all silently go missing.

CastHistory instead listens to `UNIT_SPELLCAST_SUCCEEDED`, which comes from the **client's
own** spell system rather than the server combat log, so it fires for everything you
actually cast. The combat log is still used, but only to pull damage numbers.

On 3.3.5a that event's `spellID` argument is not always populated on private-server
clients, so the addon falls back to looking the spell up by name.

---

## Troubleshooting

**A spell never appears.**
Run `/ch debug` and cast it. Every detected cast prints to chat with its name, ID and unit.

- If it prints but no icon shows, the spell has no icon texture the client can resolve.
- If it prints nothing at all, the client isn't firing `UNIT_SPELLCAST_SUCCEEDED` for it —
  channelled spells and some item-triggered effects can behave this way.

Turn debug back off with `/ch debug` again.

**Damage shows on the wrong icon.**
This happens when you cast the same spell twice quickly — the damage attaches to the most
recent live icon of that spell. Increasing `/ch count` gives each cast more room before it
scrolls off.

**DoT ticks are inflating the numbers.**
That's intentional — a DoT's ticks are added to the cast that applied it. `/ch dot` turns
it off.

**The bar eats my mouse clicks.**
You left it unlocked. `/ch lock`.

**The bar is off-screen / I can't find it.**
`/ch reset` puts it back in the middle of the screen.

---

## Compatibility

- **Client:** 3.3.5a (build 12340) only. Interface version `30300`.
- **Realms:** works on Warmane, AzerothCore, TrinityCore and Blizzlike private realms.
- **Dependencies:** none.
- Does not touch the action bars or any protected frame, so it's safe in combat.

---

## License

Free to use and modify.
