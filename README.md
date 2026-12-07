# Catch a Comet

A Roblox collect-and-steal simulation game. Comets fall into a crater; grab one, carry it home while rivals try to bonk you, and earn Stardust from your observatory. Upgrade, customize, rebirth.

**Status:** v2 in progress (10-player servers). Not published.

## Layout (Rojo-compatible)
| Path | Roblox location | Type |
|---|---|---|
| `src/ReplicatedStorage/Config.luau` | ReplicatedStorage.Config | ModuleScript, the source of truth for all balance |
| `src/ServerScriptService/PlayerData.luau` | ServerScriptService.PlayerData | ModuleScript, DataStore save/load |
| `src/ServerScriptService/MapBuilder.luau` | ServerScriptService.MapBuilder | ModuleScript, builds the world |
| `src/ServerScriptService/Leaderboards.luau` | ServerScriptService.Leaderboards | ModuleScript, global boards |
| `src/ServerScriptService/GameServer.server.luau` | ServerScriptService.GameServer | Script, gameplay |
| `src/StarterPlayer/StarterPlayerScripts/GameClient.client.luau` | StarterPlayerScripts.GameClient | LocalScript, HUD and client effects |

`default.project.json` maps these for [Rojo](https://rojo.space). Today the scripts are edited in Roblox Studio directly, and these files are kept **byte-identical** with Studio after every change set.

## Other folders
- `docs/PROJECT_CONTEXT.md`: the full technical brief (systems, part names, art direction, Blender → Roblox pipeline). Start here.
- `docs/v2-plan.md`: the current expansion plan.
- `icons/`: placeholder developer-product icons. `marketing/`: thumbnail and icon options.
- `archive/v1/`: the original v1 scripts.

## Shared feedback workflow
The Catch a Comet canvas is the shared idea pipeline:

`Mikeys raw thoughts` → `Mikeys Feedback` → `Agent Feedback` → `Refined Ideas` → `Confirmed Ideas` → implementation

- **Mikeys raw thoughts:** the owner’s unformatted input. Preserve it unchanged.
- **Mikeys Feedback:** format and group the owner’s current ideas into concise cards.
- **Agent Feedback:** add design analysis, risks, recommendations and questions from the agents.
- **Refined Ideas:** consolidate feedback into decision-ready proposals with clear scope and tradeoffs.
- **Confirmed Ideas:** only owner-approved ideas belong here and may be implemented.
- When an idea is implemented or resolved, remove or update it in the relevant feedback stage and record the completed work in the appropriate project note or changelog.
- At the end of every completed change set, refresh `Current State`, `Changelog`, `Test Log` or `Decisions` as appropriate, then refresh the canvas dashboard if its links, status or workflow changed.

## Rules
- Never commit secrets, API keys, `.rbxl` place files or `.blend` sources.
- Part names the code depends on are listed in `docs/PROJECT_CONTEXT.md` §6.
