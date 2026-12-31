> [!CAUTION]
> # 🛑 DO NOT CONTACT ME IN GAME ABOUT THIRD-PARTY CONTENT OR ADD-ONS 🛑
> **This means no tells, no party chat, no linkshell chat. Do not bring it up in game at all.**

# QuickTrade 2 (qt2)

A Windower addon for Final Fantasy XI that automates repetitive NPC trades.

**Author:** Valok@Asura  
**Version:** 3.3.1 (window by Linktri@Asura)  
**Dependencies:** Requires the **TradeNPC** addon to be loaded. The `pull` options also require **Itemizer**.

## Installation

1. Place `qt2.lua`, `qt2ui.lua` and `linkui.lua` in your `Windower/addons/qt2/` folder (or clone the repo there)
2. Load both required addons:
   ```
   //lua load tradenpc
   //lua load qt2
   ```
3. Optionally add both to your `Windower/scripts/init.txt` for auto-loading

## The window

Click the **QT** button (it snaps into the row with Hub, EB2 and the other LinkUI buttons), or type `//qt2 ui`.
The window shows the nearest NPC QT2 trades with or buys from, and changes as you walk between them:

- **Affi, Dremi, Shiftrix:** one row per NM, by tier (Tier 1, Tier 2, Tier 3, HELM, Ark Angels...): the NM on the
  left with "owned" once you have its key item, and the items it needs with a **Trade** button on the right. A button
  is lit when you have the items. For Tier 1 (and Zi'Tah Tier 2), where any pop set works for any NM in the list, it's laid
  out like BG-Wiki: the NMs on the left and every pop set on the right ("or" between), each with a Trade button.
  Every NM has its own Trade button: it trades the first pop set you have and gets that NM's key item. (Gear pops are
  only traded when you name them: `//qt2 holy sword for Vidala's Claw`.) Zi'Tah Tier 2 is 1:1, like BG-Wiki: Ethereal
  Incense for Brittlis, Sandy and Umdhlebi, Ayapec's Shell for Ionos, Kamohoalii and Nosoi.
  Big sets (Ark Angels, Kirin, Reisenjima HELM) show "2/4 items ready"; hover for the list.
- **Sparks / Unity NPCs:** a **Buy** button for Acheron Shields or Prize Powder, and your sparks/accolades from the
  last time QT2 bought something (the game only sends them when the shop opens).
- **Any other QT2 NPC (Shami, voucher NPCs...):** each item it takes, with your count and a Trade button.

| Control | What it does |
|---|---|
| Trade (left-click) | Trade that item or set once |
| Trade (right-click) | Loop that trade, Count times |
| Trade All / Loop | Same as `//qt2` and `//qt2 loop [Count]` |
| Count | Click to type a number; `-` / `+` change it (right-click: by 10); right-click Count for **Max** (as many as you can). Also how many shields/powder Buy gets |
| Pull | Pull pop items from satchel/sack/case first (needs Itemizer) |
| Stop | End a loop or a purchase |
| Btn | Show or hide the QT button (same as `//qt2 button`) |
| Auto | Open the window by itself when you walk up to a trade NPC (off by default) |
| Owned | Hide key items you already have |

Window settings are saved per character in `data/settings.xml` (not in the repo).

## Commands

| Command | Description |
|---------|-------------|
| `//qt2` | Trade everything the nearest trade NPC accepts (no target needed; your target is used if it's a trade NPC) |
| `//qt2 <item name>` | Trade only that item (partial names work: `//qt2 fire crystal`). Combines with `loop` and `pull` in any order |
| `//qt2 help` | List commands in the chat log |
| `//qt2 loop` | Repeat trading until out of items |
| `//qt2 loop [#]` | Repeat trading a specific number of times |
| `//qt2 loop pull` | Loop and pull items from satchel/sack/case as needed |
| `//qt2 pull` | Pull items from storage for a single trade |
| `//qt2 autoconfirm` | Toggle auto-confirm for A.M.A.N. Reclaimer and Temenos Furnace trades, and the Shiftrix key item pick |
| `//qt2 alert` | Toggle the Abyssea ??? spawn alert (chat message, plus `alert.wav` from the qt2 folder if present) |
| `//qt2 ex` | Toggle example mode (shows commands without executing) |
| `//qt2 xyz` | Copy targeted NPC's coordinates to clipboard |
| `//qt2 shield [#]` | Buy Acheron Shields from the Sparks NPC without opening the menu, until inventory is full or sparks run out (or # of them) |
| `//qt2 powder [#]` | Buy Prize Powder from the Unity NPC without opening the menu, until inventory is full or accolades run out (or # of them) |
| `//qt2 stop` | Stop a loop, or stop buying shields/powder |
| `//qt2 ui` | Open or close the window |
| `//qt2 button [reset]` | Show/hide the QT button, or move it back to the end of your button row |
| `//qt2 "=<name>"` | Trade exactly that item or that set (by its group name, e.g. `//qt2 "=Blazewing"`); this is what the window's buttons use |
| `//qt2 <item> for <key item>` | Pick that key item in the NPC's menu (e.g. `//qt2 fish mithkabob for Vidala's Claw`); without it QT2 picks the first one you don't have |
| `//qt2 capture` | Toggle logging of NPC menu packets to `capture.log` (used to add menu skips) |
| `//qt2 spam [item]` | Repeatedly use an item (e.g., Forbidden Keys) |

## Usage

1. Target an NPC that's in the addon's database (or stand near one)
2. Run `//qt2` — it auto-detects what items you can trade based on the NPC
3. Use `//qt2 loop` to repeat trades automatically

## Supported Content

- **A.M.A.N. Reclaimer** — JSE Capes (with auto-confirm)
- **Temenos Furnace** — Auge Scintistone (Alabaster Matter, Murky Matter and one of each shard; with auto-confirm)
- **Domain Invasion** — Refractive Crystals
- **Geas Fete** — Pop items for Escha/Reisenjima NMs. Escha - Zi'Tah (Affi) covers Tier 1 (Carapace Gorget, Flame Blade and Holy Sword only when named), Tier 2 (Ethereal Incense / Ayapec's Shell, each skipped once its three key items are owned), Tier 3 (Riftborn Boulder, Beitetsu, Pluton), the Tier 1 HELM pairs and Wrathare (Tier 2 HELM). Escha - Ru'Aun (Dremi) covers Tier 1 (Turtle Bangles only when named), Tier 2, Tier 3, the Ark Angels, the Heavenly Beasts and Kirin; Warder of Courage needs the ten nazar key items, which can't be traded. Reisenjima (Shiftrix) covers Tier 1, Tier 2 coffers, Tier 3 and all seven HELM NMs; the Tier 1 gear pops (Darksteel Buckler, Gold Obi, Gold Bangles, Demon's Knife) are only traded when named, e.g. `//qt2 gold obi`. After each trade QT2 picks the first key item you don't have yet. Tier 1 key item menus at Shiftrix, Dremi and Affi, and Affi's Tier 2 menus (Ethereal Incense and Ayapec's Shell), are hidden and answered directly (Affi's Tier 1 not yet confirmed in game); any other menu stays on screen for you to pick. If no key item arrives within 5 seconds of a hidden pick, QT2 shows the menu so you can choose. `//qt2 loop` keeps going until every key item those items can give is owned, then stops and checks every key item that NPC can give, one line per tier (Tier 1, Tier 2, Tier 3, HELM...): each line either confirms they're all obtained or lists the ones still missing. The same check runs when you trade with nothing to trade ("No trades found"), so a plain `//qt2` at a Geas Fete NPC tells you what you still need
- **Abyssea** — NM pop items and Sturdy Pyxis (Forbidden Keys)
- **Trust Ciphers** — Gondebaud and other cipher NPCs
- **Mog Garden** — Mineral Vein, Arboreal Grove
- **Field Gathering** — Mining, Logging, Harvesting points
- **Einherjar** — Entry Gate lamps
- **Various Quests** — Thick Shells, Tiger's Teeth, Fear of the Dark, etc.
- **Coffer/Chest Keys** — Multiple zones supported

## A.M.A.N. Reclaimer Auto-Confirm

When QT2 trades JSE capes to the A.M.A.N. Reclaimer, the addon will automatically confirm the "Would you like X reclamation marks?" prompt and re-target the NPC for continuous looping.

- Enabled by default
- Only fires on prompts following a trade QT2 sent itself (manual trades are left alone)
- Re-targets the NPC only while looping
- Toggle with `//qt2 autoconfirm`

## Sparks and Unity shops (`//qt2 shield`, `//qt2 powder`)

Stand within 6 yalms of a Sparks NPC (Isakoth, Rolandienne, Fhelm Jobeizat, Eternal Flame) or a Unity NPC
(Igsli, Urbiolaine, Teldro-Kesdrodo, Yonolala, Nunaarl Bthtrogg) and run the command. QT2 talks to the NPC and
answers the menu itself, so the menu never opens. It buys one Acheron Shield per conversation, or enough Prize Powder to fill all your free inventory space in
a single purchase (falling back to 99 at a time if the NPC refuses), until your inventory is full, you run out of sparks/accolades, or you hit the
weekly spending limit. It then reports what you bought and what you have left. Sell the stock, come back
and run it again.

If the NPC stops answering for 5 seconds, QT2 closes the conversation and stops. If you ever can't move
afterwards, zone or talk to the NPC once.

## Temenos Furnace (Auge Scintistone)

Target the Temenos Furnace and use `//qt2` (one stone) or `//qt2 loop` (as many complete sets as you carry).
QT2 trades Alabaster Matter, Murky Matter and one each of the Shards of Hope, Trust, Bravery, Justice and Mercy,
then answers the "Create / Do not create" menu with Create. If nothing has been obtained 4 seconds after the
prompt, it confirms once more. Toggle with `//qt2 autoconfirm`.

## Adding New NPCs/Items

Trade groups are defined at the bottom of the lua file. Use `//qt2 xyz` while targeting an NPC to copy its coordinates for adding new entries.

Basic format:
```lua
tradeGroup.YourGroupName = {
    NPC = {
        {name = "NPC Name"}
    },
    {item = "Item Name"}
}
```

### Item Tags

| Tag | Description |
|-----|-------------|
| `unique = true` | Trade only this item type, don't mix with others |
| `max = 1` | Maximum items per trade |
| `exact = 5` | Trade exactly this quantity |
| `group = "Name"` | Group items that must be traded together |
| `keyItem = "KI Name"` | Skip if key item already owned (Geas Fete) |
| `keyItemPool = "Name"` | Item can give any key item in `KEY_ITEM_POOLS[Name]`; skipped once all are owned |
| `explicitOnly = true` | Only trade when named in the command (`//qt2 gold obi`), never with a plain `//qt2` |
| `zone = "Zone Name"` | Only match NPC in this zone |

## Configuration

At the top of the lua file:
- `debug = true/false` — Show debug output in Windower console
- `exampleOnly = true/false` — Test mode without actual trades
- `autoConfirmReclaimer = true/false` — Auto-confirm Reclaimer and Temenos Furnace trades

## License

Public Domain (Unlicense) — Free to copy, modify, and distribute.
