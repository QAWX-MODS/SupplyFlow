# SupplyFlow — v1.0.0

**Quick access. Less interruption.**

SupplyFlow is a quality-of-life mod for Warhammer 40,000: Darktide by QAWX MODS. It adds configurable shortcuts for using supplies through the game's normal action flow.

## Features

- Deploy a medical crate or ammo cache at a valid placement location.
- Use a standard stimm on yourself when the game permits it.
- Use a stimm on a nearby ally; keep the ally in your sights until injection.
- Optional diagnostic logging to the console log, without HUD messages.
- English and French in-game localization.

The game remains responsible for placement, targeting and animations. If a valid action cannot be performed, the request may expire.

## Requirements

- [Darktide Mod Loader](https://www.nexusmods.com/warhammer40kdarktide/mods/19)
- [Darktide Mod Framework](https://www.nexusmods.com/warhammer40kdarktide/mods/8)

## Installation

1. Install the requirements and enable mod loading as directed by their documentation.
2. Extract the `SupplyFlow` folder into `<Darktide>/mods/`.
3. Add `SupplyFlow` to `mods/mod_load_order.txt` if using the standard loader. If you use an alternative loader, follow its instructions.
4. Open Mod Options and assign a separate key to each desired shortcut. Bindings are empty by default. You may reuse the matching in-game slot key.

## Release status and limitations

Version 1.0.0 is the first public release, based on 0.1.0-beta.1. Only version identifiers changed; gameplay logic is unchanged. Not every in-game scenario or combination of mods has been validated. Ally injections, crate return behavior and interrupted or rapid inputs warrant additional validation. No universal compatibility or performance improvement is claimed.

If reporting a problem, include the game version, mod version, reproduction steps and relevant diagnostic log excerpts; remove personal information before sharing.

## Credits and disclosure

QAWX MODS. Developed with generative AI assistance from ChatGPT and Codex, including generation and revision of Lua code, localization and release documentation. Human-directed testing and AI-assisted testing were performed; coverage is not exhaustive.

## License

**Version 1.0.0** remains available under its [original MIT license](https://github.com/QAWX-MODS/SupplyFlow/blob/v1.0.0/LICENSE). The terms below apply to later versions.

**Future versions** are free for personal, non-commercial use, including private modifications.

- Get prior written permission from QAWX MODS before redistributing or republishing any part of the mod, sharing a modified version, or reusing its code in another project.
- Selling the mod or otherwise exploiting it commercially is prohibited. This also applies to the code and modified versions.
- Third-party dependencies retain their own licenses.

For public repositories, [GitHub's terms](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service) govern viewing and forking on GitHub.

See the [full license](LICENSE) or the [copy included with the mod](SupplyFlow/LICENSE).
