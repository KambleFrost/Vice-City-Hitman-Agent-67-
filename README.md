# Vice City Hitman (Agent 67)

Turn your in-game phone into a hitman's job line. An Unknown Number texts you contracts. Accept, haggle
or walk away, track down the target, make the hit and get paid into your BuckMe account.

**Version:** 0.9.6 (beta)
**Source code:** [`hitman_contracts.luau`](hitman_contracts.luau). This is the complete mod, a plain Luau script with no build step.

## Supported versions

| Component | Version |
| --- | --- |
| GTA VI game build | 1.0.2.1 |
| LarpMoreBetter | 8.1 |
| VISE loader | 1.0.1 |

Other versions, including VISE 1.1.0, have not been tested.

The mod also needs VISE's standard script libraries in `scripts\lib` (`phone_comms`, `npc_director`, `world_nav`,
`game_ui`, `vise_helpers` and the files they use).

## Installation

1. Download `hitman_contracts.luau`.
2. Copy it into `LarpMoreBetter 8.1\LarpMoreBetter-0.8.1\bin\scripts`
3. Keep the file name exactly `hitman_contracts.luau`. A name with spaces or brackets, such as
   `hitman_contracts (2).luau`, stops your rank and stats from being saved.
4. In `vise.ini`, set `enable_overlay = true`.
5. Start the game.

## How to play

1. Press F8, or open your phone and click **Contracts** twice. Contracts are off when the game starts.
2. Read the text from Unknown Number, then accept, decline or ask for more.
3. Follow the GPS to the Target Zone.
4. Find your target from the description and confirm them through binoculars. Moving targets are marked for you.
5. Make the hit, follow the client's terms and go for the bonus.

## Features

- Three clients with their own voices, and haggling over fees
- Short, medium and long distance jobs
- Moving targets
- VIP targets with armed bodyguards (from Contractor rank)
- Ambush jobs
- Indoor targets in some shops and gas stations, tracked by the client
- Surveillance photo of your target ($200, taken from your fee; F9 takes one too)
- Knife and long-range bonuses, plus "quiet" and "no police" terms
- Five ranks with rising pay, and stats in the Contracts app

## Troubleshooting

- "can't start, failed to load from scripts/lib": the libraries named after that message are missing.
- Anything else: check `vise.log`. The mod's entries start with `hitman`.

## Credits

Location data from "GTA VI Landmarks Data" by [gtadb.org](https://map.gtadb.org) and contributors,
licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), via the Kerosene locations list.
Reformatted and filtered for this mod.
