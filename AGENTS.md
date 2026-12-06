# Agent instructions (Catch a Comet repo)

Plans, rules and skills live in the Obsidian vault at `D:\Roblox games\Claude`. Read its `AGENTS.md` and `Start Here.md` first, then `_Shared/Routing.md`. `CLAUDE.md` imports this file, so Claude and Codex follow the same rules.

- Scripts here stay **byte-identical** with the Studio place. Edit in Studio, copy here, verify the hash (skill: `_Shared/Skills/Ship a change set.md`).
- New features go in `src/ServerScriptService/Systems/<Feature>.luau` (client: `StarterPlayerScripts/Controllers/`), not the GameServer/GameClient monoliths (skill: `_Shared/Skills/Add a game feature.md`).
- Balance numbers live only in `src/ReplicatedStorage/Config.luau`.
- Never commit secrets, `.rbxl` place files or `.blend` sources. Commit and push after every change set.
- Needs mikey's typed OK first: Robux products or prices, save-data shape (`SCHEMA_VERSION`/`MIGRATIONS`), economy numbers, publishing, game settings, asset or audio uploads.
- Codex: docs and research only in this repo unless mikey asks for code. Claude owns `src/`.
