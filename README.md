# Time in a Bottle for Horizon

A clean-room Rust port of **Time in a Bottle 6.5.4** (MIT, RealMangoRage) to
Horizon (Minecraft Java 26.3). The bottle, its stored-tick account, and the
block entities it can drive: the **furnace family** (furnace, smoker, blast
furnace) and the **campfire family** (campfire, soul campfire), advanced by
exactly the ticks the bottle spends; and, for a block with no block entity,
the **random-tick roll**: upstream's 1-in-1365 chance per accelerated tick,
run through the host's random tick.

One file installs it. `tiab.hmod` is a single SDK package (mod API `0.2`): the
item, its model, animated texture, eight lang files, recipe and block tag, and
the Rust code that stores and spends ticks, all in one archive under the pin in
`horizon-mod.toml`.

## What it does

- **Store.** While the bottle is carried, the first one in the inventory gains
  one stored tick per game tick (20 a second), up to 622,080,000 ticks. The 36
  main inventory slots come first, as upstream's `findTiabItem` reads them; a
  bottle carried only in the off hand is the account too (a deviation: the
  off hand is the fallback, and `/tiab time` reaches it there). A second line
  tracks every tick ever stored.
- **Spend.** Right-click a furnace or a campfire with the bottle: one use costs
  **600** stored ticks and starts an accelerator that gives the target one
  extra block tick per game tick for 600 game ticks — a furnace cooks, and a
  campfire roasts, at twice the speed for that long. Right-click again to double
  the rate (600 ticks buys 2x, 1,200 buys 4x, and so on), up to **128x**. The
  click is claimed, so a furnace's menu does not open and a campfire's food slot
  is not used.
- **Chunk unload.** A running accelerator whose target's chunk unloads (the
  player walked away) spends nothing while it is unloaded and is kept: it
  resumes when the chunk loads again, as upstream's entity in an unloaded
  chunk does not tick either.
- **Tag.** A block in `#tiab:un_acceleratable` (the jar's own tag: chest,
  grass block) is refused: nothing is spent and no accelerator starts, and the
  block's own use runs instead.
- **Sound.** A successful use plays upstream's note-block harp at the clicked
  block, the note rising with the accelerator's rate (the jar's note table);
  a refused click plays nothing.
- **Creative** pays nothing, as upstream's `canUse` allows; an unfilled bottle
  in survival pays nothing either and starts nothing.
- **Commands.** `/tiab time add|remove <player> <seconds>` (permission level 2)
  and `/tiab info <x> <y> <z> <n>`, a one-line readout of the clock, the
  bottle's account, the live config values and the target's family, timer,
  items and fuel. The target of `/tiab time` must be the acting player (`@s`,
  `@p` or their own name): the pin has no inventory write for another player,
  so a LAN guest's bottle cannot be moved on its behalf.
- **Config.** `config/tiab-server.toml` (a world's `serverconfig/` copy wins)
  carries upstream's four `ITiabConfig` values: `max_stored_time`,
  `ticks_const`, `each_use_duration` and `max_rate_multi`. The file is
  re-read when it changes; a malformed value keeps the last good settings.
- **Floating text.** Every accelerated block shows its remaining seconds and
  its speed multiplier (`x2`, `x4`, …) on **all six faces**, the seconds
  turning red under ten, as upstream's `BlockFaceTextRenderer` draws them; each
  line is centred on its face by upstream's two-character/three-character
  padding, drawn at its 0.02 font scale, and disappears with the budget.

## Build and check

```sh
cargo test                                              # the pure half
cargo clippy --all-targets -- -D warnings
cargo fmt --check
rm -f Cargo.lock                                        # it would be packed
cargo horizon-mod build                                 # target/horizon-mod/tiab.hmod
cargo horizon-mod check tiab.hmod
cargo horizon-mod fits tiab.hmod --build nightly
```

`runtime.rs` is the pure half (the account's arithmetic, one accelerator's rate
and the two families' timer rules); `glue.rs` is the game side. The gaps
(vanilla block entities outside the furnace/campfire families as targets,
other players' inventories, particles, JEI/EMI) are listed in
`notes.md`.

Licence: MIT; the carried assets are upstream's own files, re-created from the
audited jar by `tools/assemble_content.py`. `LICENSE` and `LICENSE-NOTICE.md`
travel inside the package.
