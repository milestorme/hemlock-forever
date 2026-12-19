# Hemlock Forever

**Rogue poison restocking for WoW Forever 1.60.1**

· [Changelog](CHANGELOG.md)

Set how many poisons and how much Flash Powder you want to carry. At a poison vendor, Hemlock checks your bags, works out which ingredients you still need and buys them. You can stop there or confirm each poison batch as you go.

If your target is **20 Instant Poison II** and you already have **8**, Hemlock plans for the remaining **12**. Any ingredients in your bags come off the shopping list first.

## Your first vendor visit

1. On a rogue who has learned Poisons, type `/hemlock scan`. Let the Poisons window load so Hemlock can remember your recipes.
2. Visit a poison vendor. **Right-click a poison button** beside the merchant window to set your target. Set a Flash Powder target the same way.
3. **Right-click the minimap icon** and choose a mode below. Shift-click the icon to run it immediately while the vendor is open.
4. If you chose **Buy and make**, confirm the batches you want and stand still while crafting. Declining a batch leaves its ingredients in your bags.

| Mode | When you open a poison vendor |
| --- | --- |
| **Off** (default) | Use the vendor buttons manually. Left-click to buy supplies, then click again to craft. |
| **Buy reagents** | Restock ingredients and Flash Powder. Craft later with `/hemlock craft`. |
| **Buy and make** | Restock supplies, then prompt you to craft each poison type. |

**Flash Powder has its own Auto Buy toggle.** If enabled, it can restock at vendors that sell it even when the main mode is Off. Disable both settings for fully manual shopping.

### Control your spending

Hemlock asks before an order exceeds **10 gold** by default. Change **Ask above (gold)** in settings or type `/hemlock goldcap 5` to ask above 5 gold. This also applies to Flash Powder Auto Buy.

Setting the threshold to **0 disables the gold prompt**. Manual poison purchase confirmation is a separate setting. If only part of an order arrives, the summary lists missing items and estimates the cost of what reached your bags.

## Everyday controls

| Where | Action | Result |
| --- | --- | --- |
| Minimap | Hover | See what you're short of. |
| Minimap | Left-click | Open or close settings. |
| Minimap | Right-click | Choose a mode, start a run or craft from your bags. |
| Minimap | Shift-click | Start a run at the current vendor. With automation off, this requests a one-time Buy and make run. |
| Minimap | Drag | Move the icon around the minimap. |
| Vendor | Hover a poison | Check which rank Hemlock remembers. |
| Vendor | Right-click | Change a target or hide a button. |

**Red** means you're short. **Green** means you're stocked. By default, **Ignore Lower Ranks** counts only the highest learned rank Hemlock knows about. Turn it off to count all ranks together.

Hemlock tracks **Instant**, **Deadly**, **Crippling**, **Wound** and **Mind-numbing Poison**, plus **Flash Powder**.

## Quick fixes

| Problem | What to try |
| --- | --- |
| New rank missing or recipe unknown | Run `/hemlock scan` after training, let Poisons load, then try again. |
| Already have the ingredients | Open Poisons and type `/hemlock craft`. This never buys supplies. |
| Minimap icon hidden | Type `/hemlock ui` and enable the minimap button. |
| Vendor button hidden | Type `/hemlock reset` to restore excluded buttons. Your targets stay intact. |
| Crafting stopped | Stand still, check bag space and confirm the next prompt. |

For a bug report, include the addon version, what you clicked and the output of `/hemlock vrstatus`. For a single poison, try `/hemdebug Instant Poison`.

## Manual installation

Extract the **HemlockForever** folder into `World of Warcraft\_forever_\Interface\AddOns\`. Check that the file sits directly at `AddOns\HemlockForever\HemlockForever.toc`, then start the game. The required libraries are included.

Original Hemlock by Antiarc and Grome. WoW Forever port by Hexx.
