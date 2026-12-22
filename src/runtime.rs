// Time in a Bottle: the stored tick account and one accelerator's arithmetic.
//
// This is the pure half of the port (upstream `StoredTimeComponent`,
// `ITiabConfig` and the two numbers `TiabItem` and `TimeAcceleratorEntity`
// work with). It is also this crate's library: `cargo test` exercises it
// without a game, and horizon-mixins injects the same file as
// `crate::game::tiab`. No game type may appear here.
//
// Every constant is read from the 1.21.1 sources recorded in `FINDINGS.md`:
// `ITiabConfig` (the four defaults), `TiabItem.getEachUseDuration` /
// `getEnergyCost`, and `TimeAcceleratorEntity.tick`. The constants are the
// defaults: a server's config file can carry other values, [`Settings::parse`]
// reads them and every rule takes the `Settings` it runs with.

/// `ITiabConfig.TICKS_CONST()`: one stored tick per game tick.
pub const TICKS_CONST: i32 = 20;

/// `ITiabConfig.EACH_USE_DURATION()`: one use lasts thirty seconds.
pub const EACH_USE_DURATION_SECONDS: i32 = 30;

/// `TiabItem.getEachUseDuration()`: `TICKS_CONST * EACH_USE_DURATION`.
pub const EACH_USE_TICKS: i32 = TICKS_CONST * EACH_USE_DURATION_SECONDS;

/// `ITiabConfig.MAX_STORED_TIME()`: 360 days of ticks.
pub const MAX_STORED_TIME: i32 = 622_080_000;

/// `ITiabConfig.MAX_RATE_MULTI()`: the rate ceiling is `2^(n-1)`.
pub const MAX_RATE_MULTI: i32 = 8;

/// The fastest acceleration, one doubled step below `MAX_RATE_MULTI`.
pub const MAX_RATE: i32 = 1 << (MAX_RATE_MULTI - 1);

/// The most `max_rate_multi` may be: the rate is `1 << (n - 1)` in an `i32`.
pub const MAX_RATE_MULTI_LIMIT: i32 = 31;

/// The server config file this port registers, as written when missing:
/// upstream's four `ITiabConfig` values with their own comments.
pub const DEFAULT_CONFIG: &str = "\
# Time in a Bottle (Horizon). Upstream's ITiabConfig values; a world's
# serverconfig/ copy of this file overrides it.

# Max Stored Time Possible in ticks
max_stored_time = 622080000

# Ticks constant in ticks
ticks_const = 20

# Each use Duration in seconds
each_use_duration = 30

# Define maximum time the items can be used continuously. Corresponding to
# maximum times faster: Eg. 2^8=256
max_rate_multi = 8
";

/// The carried lang key of the tooltip's stored-time line. Every locale file
/// in `assets/tiab/lang/` translates it with the three `%s` the tooltip passes
/// (the `HH:MM:SS` parts).
pub const TOOLTIP_STORED_KEY: &str = "item.tiab.time_in_a_bottle.tooltip.stored_time";

/// The carried lang key of the tooltip's total-accumulated line.
pub const TOOLTIP_TOTAL_KEY: &str = "item.tiab.time_in_a_bottle.tooltip.total_accumulated_time";

/// The four values upstream's `ITiabConfig` reads from its server config.
///
/// [`DEFAULT`](Self::DEFAULT) is the constants above; a running game holds the
/// values its server config file carries and hands them to every rule that
/// reads one, so this module stays free of live state.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Settings {
    /// `max_stored_time`: the cap on spendable ticks.
    pub max_stored_time: i32,
    /// `ticks_const`: stored ticks per second, and per end-of-second step.
    pub ticks_const: i32,
    /// `each_use_duration`: seconds one use lasts.
    pub each_use_duration: i32,
    /// `max_rate_multi`: the rate ceiling is `2^(n-1)`.
    pub max_rate_multi: i32,
}

impl Settings {
    /// The config's built-in defaults: the four `ITiabConfig` values.
    pub const DEFAULT: Self = Self {
        max_stored_time: MAX_STORED_TIME,
        ticks_const: TICKS_CONST,
        each_use_duration: EACH_USE_DURATION_SECONDS,
        max_rate_multi: MAX_RATE_MULTI,
    };

    /// `TiabItem.getEachUseDuration()`: `ticks_const * each_use_duration`.
    #[must_use]
    pub const fn each_use_ticks(self) -> i32 {
        self.ticks_const * self.each_use_duration
    }

    /// The fastest rate: upstream's `2^(max_rate_multi - 1)`.
    #[must_use]
    pub const fn max_rate(self) -> i32 {
        1 << (self.max_rate_multi - 1)
    }

    /// The settings a config file's text describes.
    ///
    /// The file is TOML by convention and only the four `ITiabConfig` keys are
    /// read: a `key = value` line, with section headers and other keys
    /// ignored. A value must be positive, `max_rate_multi` at most
    /// [`MAX_RATE_MULTI_LIMIT`], and the use duration's product must fit an
    /// `i32`.
    ///
    /// # Errors
    /// [`ConfigError::NotAnInteger`] for a value that is not a whole number,
    /// [`ConfigError::OutOfRange`] for one the rules cannot use.
    pub fn parse(text: &str) -> Result<Self, ConfigError> {
        let mut settings = Self::DEFAULT;
        for line in text.lines() {
            let line = line.split('#').next().unwrap_or("").trim();
            if line.is_empty() || line.starts_with('[') {
                continue;
            }
            let Some((key, value)) = line.split_once('=') else {
                continue;
            };
            let (key, value) = (key.trim(), value.trim());
            match key {
                "max_stored_time" | "ticks_const" | "each_use_duration" | "max_rate_multi" => {}
                _ => continue,
            }
            let parsed = value
                .parse::<i32>()
                .map_err(|_| ConfigError::NotAnInteger {
                    key: key.to_owned(),
                    value: value.to_owned(),
                })?;
            let usable = |value: i32| {
                (value > 0)
                    .then_some(value)
                    .ok_or_else(|| ConfigError::OutOfRange {
                        key: key.to_owned(),
                        value,
                    })
            };
            match key {
                "max_stored_time" => settings.max_stored_time = usable(parsed)?,
                "ticks_const" => settings.ticks_const = usable(parsed)?,
                "each_use_duration" => settings.each_use_duration = usable(parsed)?,
                "max_rate_multi" if parsed <= MAX_RATE_MULTI_LIMIT => {
                    settings.max_rate_multi = usable(parsed)?;
                }
                _ => {
                    return Err(ConfigError::OutOfRange {
                        key: key.to_owned(),
                        value: parsed,
                    });
                }
            }
        }
        if settings
            .ticks_const
            .checked_mul(settings.each_use_duration)
            .is_none()
        {
            return Err(ConfigError::OutOfRange {
                key: "each_use_duration".to_owned(),
                value: settings.each_use_duration,
            });
        }
        Ok(settings)
    }
}

impl Default for Settings {
    fn default() -> Self {
        Self::DEFAULT
    }
}

/// A config file whose text the settings cannot be read from.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ConfigError {
    /// A known key's value is not a whole number.
    NotAnInteger {
        /// The config key.
        key: String,
        /// The text it held.
        value: String,
    },
    /// A known key's value is outside what the rules can use.
    OutOfRange {
        /// The config key.
        key: String,
        /// The value it held.
        value: i32,
    },
}

impl std::fmt::Display for ConfigError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotAnInteger { key, value } => write!(f, "{key} is not a whole number: {value}"),
            Self::OutOfRange { key, value } => write!(f, "{key} is out of range: {value}"),
        }
    }
}

impl std::error::Error for ConfigError {}

/// Upstream's `StoredTimeComponent`: the bottle's account.
///
/// `stored` is what can still be spent (capped); `total` is every tick the
/// bottle has ever stored (upstream never caps it).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct StoredTime {
    /// Spendable ticks, never above the configured maximum.
    pub stored: i32,
    /// Every tick stored so far.
    pub total: i32,
}

impl StoredTime {
    /// A bottle that has stored nothing.
    pub const EMPTY: Self = Self {
        stored: 0,
        total: 0,
    };

    /// `TiabItem.tickBottle`: add `ticks` to both counters.
    ///
    /// `stored` stops at `settings.max_stored_time`; `total` keeps growing. A negative
    /// or overflow would break upstream's `isPositive` guard, so such a step
    /// leaves the account unchanged.
    pub fn accumulate(self, ticks: i32, settings: Settings) -> Self {
        if ticks < 0 {
            return self;
        }
        let (Some(stored), Some(total)) = (
            self.stored.checked_add(ticks),
            self.total.checked_add(ticks),
        ) else {
            // Upstream's `isPositive` guard reads a wrapped sum as negative;
            // refusing the step keeps a broken account rather than one that
            // claims more time than the configured maximum.
            return self;
        };
        Self {
            stored: stored.min(settings.max_stored_time),
            total,
        }
    }

    /// `TiabItem.canUse` + the spend: take `cost`, or nothing when short.
    ///
    /// The caller checks the result with `is_some` (a bottle that cannot pay
    /// is upstream's `SUCCESS` with no change).
    pub fn spend(self, cost: i32) -> Option<Self> {
        if cost < 0 || self.stored < cost {
            return None;
        }
        Some(Self {
            stored: self.stored - cost,
            total: self.total,
        })
    }

    /// `/tiab time remove`: take `ticks`, never below zero.
    ///
    /// Upstream's command computes `-min(seconds, stored / TICKS_CONST) * TICKS_CONST`
    /// before the same guard, so a removal larger than the balance empties it.
    pub fn remove(self, ticks: i32) -> Self {
        if ticks <= 0 {
            return self;
        }
        Self {
            stored: self.stored.saturating_sub(ticks).max(0),
            total: self.total,
        }
    }

    /// The tooltip's `Stored time HH:MM:SS` / `Total accumulated time HH:MM:SS`.
    pub fn clock_text(ticks: i32, settings: Settings) -> String {
        let seconds = ticks.max(0) / settings.ticks_const;
        let (hours, minutes, seconds) = (seconds / 3_600, seconds % 3_600 / 60, seconds % 60);
        format!("{hours:02}:{minutes:02}:{seconds:02}")
    }
}

/// One accelerator: upstream's `TimeAcceleratorEntity` state without the entity.
///
/// `rate` is how many block-entity ticks it runs each game tick; `remaining`
/// is how many game ticks it still runs for.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Accelerator {
    /// Block-entity ticks per game tick, 1..=[`MAX_RATE`].
    pub rate: i32,
    /// Game ticks left before it removes itself.
    pub remaining: i32,
}

impl Accelerator {
    /// `TiabItem.useOn`'s first use: rate 1 for one whole use.
    pub fn new(settings: Settings) -> Self {
        Self {
            rate: 1,
            remaining: settings.each_use_ticks(),
        }
    }

    /// One game tick of acceleration: the block ticks to run now, and the
    /// accelerator after the tick (`None` when this was its last one).
    ///
    /// `TimeAcceleratorEntity.tick` runs its block ticks first, then
    /// `remaining -= 1`, then removes the entity at `<= 0`, so the last tick
    /// still accelerates and `remaining` counts the ticks left including the
    /// current one.
    pub fn run_tick(self) -> (i32, Option<Self>) {
        let remaining = self.remaining - 1;
        (
            self.rate,
            (remaining > 0).then_some(Self { remaining, ..self }),
        )
    }

    /// `TiabItem.getEnergyCost`: 600 at rate 1, else `rate / 2 * 600`.
    pub fn upgrade_cost(self, settings: Settings) -> i32 {
        if self.rate <= 1 {
            settings.each_use_ticks()
        } else {
            self.rate / 2 * settings.each_use_ticks()
        }
    }

    /// The next rate, or `None` at [`MAX_RATE`] (upstream's `SUCCESS`).
    pub fn next_rate(self, settings: Settings) -> Option<i32> {
        (self.rate < settings.max_rate()).then(|| self.rate * 2)
    }

    /// `TiabItem.useOn`'s later use: double the rate and add half of the time
    /// already used up (`settings.each_use_ticks()` - `remaining`, halved).
    ///
    /// `None` at the configured ceiling; the caller has already charged
    /// [`Self::upgrade_cost`].
    pub fn upgrade(self, settings: Settings) -> Option<Self> {
        let rate = self.next_rate(settings)?;
        let used_up = settings.each_use_ticks() - self.remaining;
        Some(Self {
            rate,
            remaining: self.remaining + used_up / 2,
        })
    }
}

impl Default for Accelerator {
    fn default() -> Self {
        Self::new(Settings::DEFAULT)
    }
}

/// `Commands.LEVEL_GAMEMASTERS`: an operator may read a furnace anywhere.
pub const DIAGNOSTIC_PERMISSION: u8 = 2;

/// The server's block-interaction reach, rounded up: 4.5 blocks standing, 5 in creative. A
/// readout within it is the ordinary interaction path — the same distance the player could
/// right-click the furnace from.
pub const INFO_REACH: f64 = 6.0;

/// Whether a source may read the diagnostic at `distance`: an operator anywhere, everyone else
/// only where they could open the block themselves. An unreadable distance is never close.
#[must_use]
pub fn info_permitted(permission: Option<u8>, distance: Option<f64>) -> bool {
    match permission {
        // No player behind the source: the console (and a command block) may read anywhere,
        // as the vanilla data commands do.
        None => true,
        Some(level) if level >= DIAGNOSTIC_PERMISSION => true,
        Some(_) => distance.is_some_and(|distance| distance.is_finite() && distance <= INFO_REACH),
    }
}

/// The block-entity families the accelerator can drive.
///
/// Upstream's `TimeAcceleratorEntity` runs the clicked block entity's own tick `rate` times a game
/// tick, whatever it is. The pin exposes no way to run a vanilla block entity's tick (`notes.md`
/// §5), so a family is accelerated by advancing the saved timers its own routine reads, and each
/// family the port can do that for is one entry here.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Family {
    /// `minecraft:furnace`, `smoker`, `blast_furnace`: `cooking_time_spent`,
    /// `cooking_total_time` and `lit_time_remaining`.
    Furnace,
    /// `minecraft:campfire`, `soul_campfire`: the four `CookingTimes`/`CookingTotalTimes` slots.
    Campfire,
    /// No block entity: upstream's random-tick path, run through the host's
    /// `block_random_tick` (which itself gates on the state's random-tick flag).
    RandomTick,
}

/// A campfire's fire state: its own tick cooks while it is lit and cools while it is not.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Fire {
    /// `lit=true`: `CampfireBlockEntity.cookTick`.
    Lit,
    /// `lit=false`: `CampfireBlockEntity.cooldownTick`.
    Unlit,
}

/// The family of the block entity at `block`, when the accelerator can drive it.
///
/// `None` is upstream's `FAIL` and the readout's "not this mod's state": the click is not claimed
/// (the block's own `use` runs) and no timer is touched.
#[must_use]
pub fn accelerated_family(block: &str) -> Option<Family> {
    match block {
        "minecraft:furnace" | "minecraft:smoker" | "minecraft:blast_furnace" => {
            Some(Family::Furnace)
        }
        "minecraft:campfire" | "minecraft:soul_campfire" => Some(Family::Campfire),
        _ => None,
    }
}

/// Upstream's chance for one accelerated random tick: `TimeAcceleratorEntity.tick`
/// rolls 1 in 1365 per iteration of its `rate` loop.
pub const RANDOM_TICK_CHANCE: i32 = 1365;

/// The target family for a click on `block`, given whether it has a block entity.
///
/// The timer families win by id; a block with no block entity is a random-tick
/// target (the host's random tick no-ops unless the state ticks randomly); a
/// block entity outside the families stays upstream's `FAIL`.
#[must_use]
pub fn target_family(block: &str, has_block_entity: bool) -> Option<Family> {
    match accelerated_family(block) {
        Some(family) => Some(family),
        None if !has_block_entity => Some(Family::RandomTick),
        None => None,
    }
}

/// How many of `draws` (each a `next_int_bound(RANDOM_TICK_CHANCE)` result) hit
/// the 1-in-1365 roll.
#[must_use]
pub fn random_tick_hits(draws: &[i32]) -> i32 {
    draws.iter().filter(|draw| **draw == 0).count() as i32
}

/// The family an accelerator may drive once `#tiab:un_acceleratable` has had
/// its veto: upstream's `useOn` answers `FAIL` for a tagged block, so a tagged
/// target is none even when its family would otherwise be driveable.
#[must_use]
pub fn tagged_target(family: Option<Family>, tagged: bool) -> Option<Family> {
    if tagged { None } else { family }
}

/// What a due accelerator does on one game tick, once its target was read.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TargetTick {
    /// The target is loaded and driveable: run this tick's accelerated ticks.
    Run,
    /// The target's chunk is not loaded: keep the accelerator unchanged.
    Wait,
    /// The target is loaded but no longer tickable: drop the accelerator.
    Drop,
}

/// The action for one due accelerator.
///
/// An unloaded target is [`TargetTick::Wait`]: upstream's entity in an
/// unloaded chunk is neither ticked nor removed, so its budget must survive
/// the unload and resume. A loaded target runs while its family survives the
/// tag veto and is dropped otherwise (upstream removes the entity).
#[must_use]
pub fn target_tick(loaded: bool, family: Option<Family>) -> TargetTick {
    match (loaded, family) {
        (false, _) => TargetTick::Wait,
        (true, Some(_)) => TargetTick::Run,
        (true, None) => TargetTick::Drop,
    }
}

/// One accelerator as the level's saved form keeps it: its position in that
/// level and its live budget (upstream's entity NBT `{position, timeRate,
/// remainingTime}`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PersistedAccelerator {
    pub pos: [i32; 3],
    pub rate: i32,
    pub remaining: i32,
}

/// The saved form of the accelerators running in one level: exhausted ones
/// are not saved (upstream removes the entity at zero).
#[must_use]
pub fn snapshot(records: &[([i32; 3], Accelerator)]) -> Vec<PersistedAccelerator> {
    records
        .iter()
        .filter(|(_, accelerator)| accelerator.remaining > 0)
        .map(|(pos, accelerator)| PersistedAccelerator {
            pos: *pos,
            rate: accelerator.rate,
            remaining: accelerator.remaining,
        })
        .collect()
}

/// The accelerators a saved level resumes: a record with no budget or no
/// rate is dropped, an over-ceiling rate is clamped to [`MAX_RATE`].
#[must_use]
pub fn restore(
    records: &[PersistedAccelerator],
    settings: Settings,
) -> Vec<([i32; 3], Accelerator)> {
    records
        .iter()
        .filter(|record| record.rate >= 1 && record.remaining > 0)
        .map(|record| {
            (
                record.pos,
                Accelerator {
                    rate: record.rate.min(settings.max_rate()),
                    remaining: record.remaining,
                },
            )
        })
        .collect()
}

/// The floating text over an accelerated block: upstream's renderer shows
/// the remaining time in seconds (`remainingTime / 20` plus an `s`), or
/// nothing once the budget is exhausted and the accelerator removes itself.
#[must_use]
pub fn floating_text(remaining: i32) -> Option<String> {
    (remaining > 0).then(|| format!("{}s", remaining / 20))
}

/// One floating line over an accelerated block: which line it is, its text and
/// the colour it draws in.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FloatingLine {
    /// 0 for the remaining seconds, 1 for the rate line.
    pub slot: u8,
    /// The line's text.
    pub text: String,
    /// The text's colour: `"red"` under ten seconds, `"white"` otherwise.
    pub color: &'static str,
}

/// The floating lines over an accelerator, as upstream's
/// `TimeAcceleratorEntityRenderer` draws them: the remaining seconds (red
/// under ten) and the rate line `"x" + 2 * getTimeRate()`.
#[must_use]
pub fn floating_lines(remaining: i32, rate: i32) -> Vec<FloatingLine> {
    let mut lines = Vec::new();
    if remaining <= 0 {
        return lines;
    }
    if let Some(text) = floating_text(remaining) {
        lines.push(FloatingLine {
            slot: 0,
            text,
            color: floating_color(remaining),
        });
    }
    if rate > 0 {
        lines.push(FloatingLine {
            slot: 1,
            text: format!("x{}", rate.saturating_mul(2)),
            color: "white",
        });
    }
    lines
}

/// The colour of the remaining-seconds line: upstream renders it red under ten
/// seconds and white from ten up.
#[must_use]
pub fn floating_color(remaining: i32) -> &'static str {
    if remaining / 20 < 10 { "red" } else { "white" }
}

/// One face of a block, as upstream's `BlockFaceTextRenderer.Face` names the
/// six sides it draws the floating lines on.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Face {
    /// The top face (+Y).
    Up,
    /// The bottom face (−Y).
    Down,
    /// The north face (−Z).
    North,
    /// The south face (+Z).
    South,
    /// The west face (−X).
    West,
    /// The east face (+X).
    East,
}

impl Face {
    /// Every face, in the order the `/tiab info` readout lists them.
    pub const ALL: [Self; 6] = [
        Self::Up,
        Self::Down,
        Self::North,
        Self::South,
        Self::West,
        Self::East,
    ];

    /// The face's name in the `/tiab info` readout.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            Self::Up => "up",
            Self::Down => "down",
            Self::North => "north",
            Self::South => "south",
            Self::West => "west",
            Self::East => "east",
        }
    }

    /// The yaw and pitch a text on this face turns to so it reads from outside
    /// that face: the engine orients a fixed billboard by the entity's
    /// rotation (`text_display::matrix`), and `yaw` 0/90/180/270 faces
    /// south/west/north/east, `pitch` −90/90 faces up/down.
    #[must_use]
    pub fn yaw_pitch(self) -> (f32, f32) {
        match self {
            Self::Up => (0.0, -90.0),
            Self::Down => (0.0, 90.0),
            Self::North => (180.0, 0.0),
            Self::South => (0.0, 0.0),
            Self::West => (90.0, 0.0),
            Self::East => (270.0, 0.0),
        }
    }

    /// Where a line's text starts on this face, relative to the block's
    /// minimum corner: just outside the face (upstream draws at `z = 0.51`
    /// from the centre) at `height`, the line's own `TEXT_1PX_*` value
    /// (`BlockFaceTextRenderer.Face.of`), shifted along the face by the
    /// line's padding so it is centred (`TimeAcceleratorEntityRenderer`
    /// passes `PADDING_2CHAR`/`_3CHAR` as the face-local x).
    fn anchor(self, height: f64, text: &str) -> [f64; 3] {
        let padding = text_padding(text);
        match self {
            Self::Up => [0.5 - padding, 1.01, 0.5 - height],
            Self::Down => [0.5 - padding, -0.01, height - 0.5],
            Self::North => [0.5 + padding, height, -0.01],
            Self::South => [0.5 - padding, height, 1.01],
            Self::West => [-0.01, height, 0.5 - padding],
            Self::East => [1.01, height, 0.5 + padding],
        }
    }
}

/// `TimeAcceleratorEntityRenderer.PADDING_2CHAR`: the shift upstream gives a
/// two-character line so it is centred on its face.
pub const PADDING_2CHAR: f64 = 0.11;

/// `TimeAcceleratorEntityRenderer.PADDING_3CHAR`: the shift for a
/// three-character line (upstream has exactly these two constants).
pub const PADDING_3CHAR: f64 = 0.19;

/// The anchor shift for a line of `text`: upstream centres each line by half
/// its width with exactly two constants, `PADDING_2CHAR` for a two-character
/// string and `PADDING_3CHAR` for anything else (a `"100s"` still takes the
/// three-character padding).
#[must_use]
pub fn text_padding(text: &str) -> f64 {
    if text.chars().count() == 2 {
        PADDING_2CHAR
    } else {
        PADDING_3CHAR
    }
}

/// One line of floating text on one face of an accelerated block.
#[derive(Clone, Debug, PartialEq)]
pub struct FaceLine {
    /// The face it is drawn on.
    pub face: Face,
    /// The line itself: the remaining seconds or the rate.
    pub line: FloatingLine,
    /// Where the text starts, relative to the block's minimum corner (the
    /// block occupies `0..1` on each axis).
    pub position: [f64; 3],
    /// The text's yaw, so it reads from outside this face.
    pub yaw: f32,
    /// The text's pitch.
    pub pitch: f32,
}

/// The floating lines on every face of an accelerated block.
///
/// Upstream's `TimeAcceleratorEntityRenderer` draws both lines on all six
/// faces (`BlockFaceTextRenderer.Face.valuesList()`) at `z = 0.51` from the
/// block centre: the seconds at `TEXT_1PX_ABOVE_MIDDLE` (0.7063), the rate at
/// `TEXT_1PX_BELOW_MIDDLE` (0.4375).
#[must_use]
pub fn face_lines(remaining: i32, rate: i32) -> Vec<FaceLine> {
    let lines = floating_lines(remaining, rate);
    let mut texts = Vec::with_capacity(Face::ALL.len() * lines.len());
    for face in Face::ALL {
        let (yaw, pitch) = face.yaw_pitch();
        for line in &lines {
            // Slot 0 is the seconds line (TEXT_1PX_ABOVE_MIDDLE), 1 the rate
            // line (TEXT_1PX_BELOW_MIDDLE).
            let height = if line.slot == 0 { 0.7063 } else { 0.4375 };
            texts.push(FaceLine {
                face,
                line: line.clone(),
                position: face.anchor(height, &line.text),
                yaw,
                pitch,
            });
        }
    }
    texts
}

/// Upstream's floating-text scale: `BlockFaceTextRenderer.drawText` scales the
/// font by `0.02` (`BlockFaceTextRenderer.java:32`), which is the VECTOR3 scale
/// the fake text-display entities send.
pub const TEXT_SCALE: f32 = 0.02;

/// The scale vector a floating line is drawn at: one component per axis.
pub const TEXT_SCALE_VECTOR: [f32; 3] = [TEXT_SCALE; 3];

/// The `/tiab info` readout of the scales the shown texts carry: `none` when
/// there are none, else each distinct vector's components, `+`-separated.
#[must_use]
pub fn scale_readout(scales: &[[f32; 3]]) -> String {
    let mut distinct: Vec<[f32; 3]> = Vec::new();
    for scale in scales {
        if !distinct.contains(scale) {
            distinct.push(*scale);
        }
    }
    if distinct.is_empty() {
        return "none".to_owned();
    }
    distinct
        .iter()
        .map(|scale| format!("{:.2},{:.2},{:.2}", scale[0], scale[1], scale[2]))
        .collect::<Vec<_>>()
        .join("+")
}

/// The `/tiab info` readout of the anchors the shown texts sit at: `none`
/// when there are none, else each distinct anchor's components,
/// `+`-separated.
#[must_use]
pub fn anchor_readout(anchors: &[[f64; 3]]) -> String {
    let mut distinct: Vec<[f64; 3]> = Vec::new();
    for anchor in anchors {
        if !distinct.contains(anchor) {
            distinct.push(*anchor);
        }
    }
    if distinct.is_empty() {
        return "none".to_owned();
    }
    distinct
        .iter()
        .map(|anchor| format!("{:.4},{:.4},{:.4}", anchor[0], anchor[1], anchor[2]))
        .collect::<Vec<_>>()
        .join("+")
}

/// `SoundEvents.NOTE_BLOCK_HARP`: the one sound upstream's use plays
/// (`CommonSoundHelper.playNoteBlockHarpSound`).
pub const USE_SOUND: &str = "minecraft:block.note_block.harp";

/// `CommonSoundHelper`'s volume for the use sound (`0.5F`, every note).
pub const USE_SOUND_VOLUME: f32 = 0.5;

/// The harp pitch `CommonSoundHelper.playSound` picks after a use left the
/// accelerator at `rate`: its note table's entry for the rate (a note block's
/// pitch, one semitone a step). A rate not in the table takes the default note.
#[expect(
    clippy::approx_constant,
    reason = "upstream's note-block pitch literals (0.707107F, 1.414214F), not the mathematical constants they round to"
)]
#[must_use]
pub fn use_sound_pitch(rate: i32) -> f32 {
    match rate {
        1 => 0.707_107,
        2 => 0.793_701,
        4 => 0.890_899,
        8 => 0.943_874,
        16 => 1.059_463,
        32 => 1.189_207,
        64 => 1.334_84,
        128 => 1.414_214,
        256 => 1.587_401,
        512 => 1.781_797,
        _ => 1.887_749,
    }
}

/// Where a block's sound plays: the centre of the block, as Java's
/// `Level.playSound(…, BlockPos, …)` adds `0.5` to each coordinate.
#[must_use]
pub fn sound_position(pos: [i32; 3]) -> [f64; 3] {
    [
        f64::from(pos[0]) + 0.5,
        f64::from(pos[1]) + 0.5,
        f64::from(pos[2]) + 0.5,
    ]
}

/// Whether `block` is in the furnace family: the timing keys and output slot the readout reports.
#[must_use]
pub fn furnace_block(block: &str) -> bool {
    accelerated_family(block) == Some(Family::Furnace)
}

/// What `extra` accelerated block ticks do to one campfire slot's `CookingTimes` entry.
///
/// A lit campfire's own tick raises every occupied slot by one and completes the cook at
/// `progress >= total`; the accelerated steps therefore raise the timer, held at the slot's
/// cooking time so the campfire's own tick still finishes the job. An unlit campfire runs
/// `cooldownTick`, which lowers the progress by two a tick and never below zero.
#[must_use]
pub fn campfire_progress(progress: i32, total: i32, extra: i32, fire: Fire) -> i32 {
    if extra <= 0 {
        return progress.max(0);
    }
    match fire {
        Fire::Lit => progress.max(0).saturating_add(extra).min(total.max(0)),
        // `cooldownTick` runs `progress - 2` clamped at zero, once a tick.
        Fire::Unlit => progress
            .saturating_sub(extra.saturating_mul(2))
            .max(0)
            .min(total.max(0)),
    }
}

/// The off-hand slot in the numbering `inventory_tick` and
/// [`ItemPlace::PlayerSlot`](mod_api::ItemPlace) use (the `ctl inventory`
/// readout prints it as slot 504).
pub const OFF_HAND_SLOT: i32 = -106;

/// The slots the bottle's account may live in, in the order it is taken: the
/// 36 main inventory slots first (upstream's `findTiabItem` reads
/// `getInventory().items`), then the off hand.
pub fn account_slots() -> impl Iterator<Item = i32> {
    (0..36).chain([OFF_HAND_SLOT])
}

/// `/tiab time add|remove <seconds>`: upstream clamps to
/// `max_stored_time / ticks_const` seconds, then multiplies by `ticks_const`.
pub fn seconds_to_ticks(seconds: i32, settings: Settings) -> i32 {
    if seconds <= 0 {
        return 0;
    }
    seconds.min(settings.max_stored_time / settings.ticks_const) * settings.ticks_const
}

/// Whether a `/tiab time` target names the acting player.
///
/// `@s` and `@p` resolve to the source player, and the player's own name
/// matches itself. Any other target is refused before the account is read: the
/// API has no inventory write for another player (`notes.md` §Deviations 3), so
/// a slice cannot move a LAN guest's bottle on its behalf.
#[must_use]
pub fn target_is_acting(target: &str, acting: &str) -> bool {
    matches!(target, "@s" | "@p") || target == acting
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The default settings, for the rules every baseline test runs at.
    const D: Settings = Settings::DEFAULT;

    fn clock(hours: i32, minutes: i32, seconds: i32) -> String {
        format!("{hours:02}:{minutes:02}:{seconds:02}")
    }

    #[test]
    fn accumulate_adds_the_ticks_and_the_total() {
        let after = StoredTime::EMPTY.accumulate(TICKS_CONST, D);
        assert_eq!(
            after,
            StoredTime {
                stored: 20,
                total: 20
            }
        );
        let again = after.accumulate(TICKS_CONST, D);
        assert_eq!(
            again,
            StoredTime {
                stored: 40,
                total: 40
            }
        );
    }

    #[test]
    fn accumulate_caps_only_the_stored_amount() {
        let nearly_full = StoredTime {
            stored: MAX_STORED_TIME - 10,
            total: 10,
        };
        let after = nearly_full.accumulate(TICKS_CONST, D);
        assert_eq!(
            after,
            StoredTime {
                stored: MAX_STORED_TIME,
                total: 30,
            }
        );
    }

    #[test]
    fn accumulate_ignores_a_step_that_would_go_negative() {
        let bottle = StoredTime {
            stored: 100,
            total: 200,
        };
        assert_eq!(bottle.accumulate(-1, D), bottle);
        assert_eq!(bottle.accumulate(i32::MAX, D), bottle);
    }

    #[test]
    fn spend_refuses_more_than_is_stored() {
        let short = StoredTime {
            stored: EACH_USE_TICKS - 1,
            total: 0,
        };
        assert_eq!(short.spend(EACH_USE_TICKS), None);
    }

    #[test]
    fn spend_leaves_exactly_the_remainder_of_the_total() {
        let full = StoredTime {
            stored: EACH_USE_TICKS,
            total: 5_000,
        };
        assert_eq!(
            full.spend(EACH_USE_TICKS),
            Some(StoredTime {
                stored: 0,
                total: 5_000
            })
        );
        let fat = StoredTime {
            stored: EACH_USE_TICKS + 100,
            total: 5_000,
        };
        assert_eq!(
            fat.spend(EACH_USE_TICKS),
            Some(StoredTime {
                stored: 100,
                total: 5_000
            })
        );
    }

    #[test]
    fn remove_takes_ticks_but_never_below_zero() {
        let bottle = StoredTime {
            stored: 100,
            total: 900,
        };
        assert_eq!(
            bottle.remove(40),
            StoredTime {
                stored: 60,
                total: 900
            }
        );
        assert_eq!(
            bottle.remove(1_000),
            StoredTime {
                stored: 0,
                total: 900
            }
        );
    }

    #[test]
    fn each_use_is_thirty_seconds_of_ticks() {
        assert_eq!(EACH_USE_TICKS, 600);
        assert_eq!(EACH_USE_TICKS, TICKS_CONST * EACH_USE_DURATION_SECONDS);
    }

    #[test]
    fn the_first_use_costs_one_use() {
        let fresh = Accelerator::new(D);
        assert_eq!(fresh.rate, 1);
        assert_eq!(fresh.remaining, EACH_USE_TICKS);
        assert_eq!(fresh.upgrade_cost(D), EACH_USE_TICKS);
    }

    #[test]
    fn upgrade_cost_is_half_the_new_rate() {
        let at = |rate| Accelerator {
            rate,
            remaining: EACH_USE_TICKS,
        };
        assert_eq!(at(2).upgrade_cost(D), 600);
        assert_eq!(at(4).upgrade_cost(D), 1_200);
        assert_eq!(at(8).upgrade_cost(D), 2_400);
        assert_eq!(at(64).upgrade_cost(D), 19_200);
        assert_eq!(at(MAX_RATE).upgrade_cost(D), 38_400);
    }

    #[test]
    fn the_rate_doubles_up_to_the_ceiling() {
        let at = |rate| Accelerator {
            rate,
            remaining: EACH_USE_TICKS,
        };
        assert_eq!(at(1).next_rate(D), Some(2));
        assert_eq!(at(64).next_rate(D), Some(MAX_RATE));
        assert_eq!(at(MAX_RATE).next_rate(D), None);
        assert_eq!(MAX_RATE, 128);
    }

    #[test]
    fn an_upgrade_adds_half_the_used_up_time() {
        let running = Accelerator {
            rate: 1,
            remaining: 400,
        };
        // 200 ticks of the use are gone; half of them come back.
        assert_eq!(
            running.upgrade(D),
            Some(Accelerator {
                rate: 2,
                remaining: 500
            })
        );
    }

    #[test]
    fn an_upgrade_at_the_ceiling_is_refused() {
        let fastest = Accelerator {
            rate: MAX_RATE,
            remaining: 300,
        };
        assert_eq!(fastest.upgrade(D), None);
    }

    #[test]
    fn a_new_accelerator_runs_for_exactly_one_use() {
        let mut accelerator = Accelerator::new(D);
        let mut game_ticks = 0;
        let mut block_ticks = 0;
        loop {
            let (now, next) = accelerator.run_tick();
            game_ticks += 1;
            block_ticks += now;
            let Some(next) = next else { break };
            accelerator = next;
            assert!(game_ticks <= EACH_USE_TICKS, "still running after one use");
        }
        assert_eq!(game_ticks, EACH_USE_TICKS);
        assert_eq!(block_ticks, EACH_USE_TICKS);
    }

    #[test]
    fn a_game_tick_runs_the_rate_in_block_ticks() {
        let slow = Accelerator::new(D);
        assert_eq!(slow.run_tick().0, 1);
        let fast = Accelerator {
            rate: MAX_RATE,
            remaining: 1,
        };
        assert_eq!(fast.run_tick().0, MAX_RATE);
    }

    #[test]
    fn seconds_become_ticks_with_upstreams_clamp() {
        assert_eq!(seconds_to_ticks(0, D), 0);
        assert_eq!(seconds_to_ticks(1, D), TICKS_CONST);
        assert_eq!(seconds_to_ticks(30, D), EACH_USE_TICKS);
        assert_eq!(
            seconds_to_ticks(i32::MAX, D),
            MAX_STORED_TIME / TICKS_CONST * TICKS_CONST
        );
        assert_eq!(seconds_to_ticks(-5, D), 0);
    }

    #[test]
    fn clock_text_is_hours_minutes_seconds_of_stored_time() {
        assert_eq!(StoredTime::clock_text(0, D), clock(0, 0, 0));
        assert_eq!(StoredTime::clock_text(TICKS_CONST, D), clock(0, 0, 1));
        assert_eq!(
            StoredTime::clock_text(TICKS_CONST * 3_661, D),
            clock(1, 1, 1)
        );
        assert_eq!(
            StoredTime::clock_text(MAX_STORED_TIME, D),
            clock(24 * 360, 0, 0)
        );
    }

    /// The review finding: `/tiab info` is a remote readout of a block's timers and of the
    /// output slot behind it. It is allowed where the player could open the furnace himself
    /// (within block reach) and, as an administrative read, anywhere for an operator; an
    /// unknown distance is never "close".
    #[test]
    fn a_diagnostic_read_needs_reach_or_permission() {
        assert!(
            !info_permitted(Some(0), Some(INFO_REACH + 1.0)),
            "far, no op"
        );
        assert!(info_permitted(Some(0), Some(INFO_REACH)), "at reach");
        assert!(info_permitted(None, Some(2.0)), "the console");
        assert!(
            info_permitted(Some(DIAGNOSTIC_PERMISSION), Some(500.0)),
            "op"
        );
        assert!(!info_permitted(Some(0), None), "unreadable is refused");
        assert!(!info_permitted(Some(0), Some(f64::NAN)), "not a distance");
    }

    /// Only the furnace family has the `cooking_time_spent`/`lit_time_remaining` payload and
    /// the output slot the readout reports; another container's slot 2 is not this mod's.
    #[test]
    fn only_the_furnace_family_is_read() {
        for block in [
            "minecraft:furnace",
            "minecraft:smoker",
            "minecraft:blast_furnace",
        ] {
            assert!(furnace_block(block), "{block}");
        }
        for block in [
            "minecraft:chest",
            "minecraft:hopper",
            "tiab:time_in_a_bottle",
        ] {
            assert!(!furnace_block(block), "{block}");
        }
    }

    /// Upstream accelerates any block entity, and a campfire is the second family whose saved
    /// timers this port can advance: its four cooking slots. A block with neither timers nor a
    /// known family is left to its own `use` (upstream's `FAIL`).
    #[test]
    fn the_campfire_family_is_the_second_accelerated_target() {
        assert_eq!(
            accelerated_family("minecraft:campfire"),
            Some(Family::Campfire)
        );
        assert_eq!(
            accelerated_family("minecraft:soul_campfire"),
            Some(Family::Campfire)
        );
        assert_eq!(
            accelerated_family("minecraft:furnace"),
            Some(Family::Furnace)
        );
        for block in [
            "minecraft:chest",
            "minecraft:hopper",
            "minecraft:grass_block",
        ] {
            assert_eq!(accelerated_family(block), None, "{block}");
        }
        assert!(!furnace_block("minecraft:campfire"));
    }

    /// A lit campfire cooks each occupied slot a tick at a time; `rate` extra block ticks raise
    /// the timer by `rate`, which is what makes the potato finish in half the game ticks.
    #[test]
    fn a_lit_campfire_advances_by_the_extra_ticks() {
        assert_eq!(campfire_progress(10, 600, 1, Fire::Lit), 11);
        assert_eq!(campfire_progress(10, 600, 63, Fire::Lit), 73);
        assert_eq!(campfire_progress(0, 600, 128, Fire::Lit), 128);
    }

    /// The timer stops at the slot's cooking time: the campfire's own tick completes the cook on
    /// `progress >= total`, so writing past it would only lose ticks (the furnace family's shape).
    #[test]
    fn a_campfire_timer_stops_at_its_cooking_time() {
        assert_eq!(campfire_progress(599, 600, 1, Fire::Lit), 600);
        assert_eq!(campfire_progress(590, 600, 63, Fire::Lit), 600);
        assert_eq!(campfire_progress(0, 600, i32::MAX, Fire::Lit), 600);
    }

    /// `cooldownTick`: an unlit campfire lowers every progress by two a tick, never below zero.
    /// The accelerated steps do the same, `rate` times.
    #[test]
    fn an_unlit_campfire_cools_two_ticks_a_tick() {
        assert_eq!(campfire_progress(100, 600, 1, Fire::Unlit), 98);
        assert_eq!(campfire_progress(100, 600, 63, Fire::Unlit), 0);
        assert_eq!(campfire_progress(3, 600, 2, Fire::Unlit), 0);
    }

    /// An empty slot holds no timer, and no accelerated step may invent one.
    #[test]
    fn an_empty_campfire_slot_stays_empty() {
        assert_eq!(campfire_progress(0, 0, 1, Fire::Lit), 0);
        assert_eq!(campfire_progress(0, 0, 128, Fire::Lit), 0);
        assert_eq!(campfire_progress(0, 0, 63, Fire::Unlit), 0);
        assert_eq!(campfire_progress(42, 600, 0, Fire::Lit), 42);
    }

    /// The timer families win by id, whatever entity presence says.
    #[test]
    fn the_timer_families_win_over_the_random_roll() {
        assert_eq!(
            target_family("minecraft:furnace", true),
            Some(Family::Furnace)
        );
        assert_eq!(
            target_family("minecraft:campfire", true),
            Some(Family::Campfire)
        );
    }

    /// A block entity outside the timer families is upstream's `FAIL` kept:
    /// its tick cannot be run at this pin.
    #[test]
    fn a_block_entity_outside_the_families_stays_a_fail() {
        assert_eq!(target_family("minecraft:chest", true), None);
        assert_eq!(target_family("minecraft:hopper", true), None);
    }

    /// No block entity: a random-tick target. The host gates the rolled tick
    /// on the state's random-tick flag, so a non-ticking block's rolls no-op
    /// (the stated deviation: upstream refuses that click up front).
    #[test]
    fn a_block_without_an_entity_is_a_random_tick_target() {
        assert_eq!(
            target_family("minecraft:farmland", false),
            Some(Family::RandomTick)
        );
        assert_eq!(
            target_family("minecraft:wheat", false),
            Some(Family::RandomTick)
        );
        assert_eq!(
            target_family("minecraft:stone", false),
            Some(Family::RandomTick)
        );
    }

    /// One hit per zero draw: upstream's 1-in-1365 roll per accelerated tick.
    #[test]
    fn a_random_roll_hits_one_time_in_1365() {
        assert_eq!(RANDOM_TICK_CHANCE, 1365);
        assert_eq!(random_tick_hits(&[]), 0);
        assert_eq!(random_tick_hits(&[1, 2, 3]), 0);
        assert_eq!(random_tick_hits(&[0]), 1);
        assert_eq!(random_tick_hits(&[0, 5, 0, 1364]), 2);
        assert_eq!(random_tick_hits(&[0, 0, 0]), 3);
    }

    /// `#tiab:un_acceleratable` is upstream's veto on every target family: its
    /// two carried blocks are a chest (a block entity outside the families) and
    /// a grass block (no block entity, so a random-tick target otherwise).
    #[test]
    fn a_tagged_block_is_never_a_target() {
        for family in [Family::Furnace, Family::Campfire, Family::RandomTick] {
            assert_eq!(tagged_target(Some(family), true), None, "{family:?}");
        }
        assert_eq!(tagged_target(None, true), None);
    }

    /// The tag is the only thing the veto adds: an untagged block keeps the
    /// family `target_family` gave it.
    #[test]
    fn an_untagged_block_keeps_its_family() {
        for family in [Family::Furnace, Family::Campfire, Family::RandomTick] {
            assert_eq!(
                tagged_target(Some(family), false),
                Some(family),
                "{family:?}"
            );
        }
        assert_eq!(tagged_target(None, false), None);
    }

    /// An unloaded target keeps the accelerator: upstream's entity in an
    /// unloaded chunk is not ticked and not removed, so its budget waits.
    #[test]
    fn an_unloaded_target_waits_without_spending() {
        assert_eq!(target_tick(false, None), TargetTick::Wait);
        assert_eq!(target_tick(false, Some(Family::Furnace)), TargetTick::Wait);
    }

    /// A loaded target runs while it is a family and is dropped otherwise.
    #[test]
    fn a_loaded_target_runs_or_is_dropped() {
        assert_eq!(target_tick(true, Some(Family::Campfire)), TargetTick::Run);
        assert_eq!(target_tick(true, None), TargetTick::Drop);
    }

    fn persisted(pos: [i32; 3], rate: i32, remaining: i32) -> PersistedAccelerator {
        PersistedAccelerator {
            pos,
            rate,
            remaining,
        }
    }

    /// The saved form keeps a running accelerator's budget exactly.
    #[test]
    fn a_snapshot_keeps_a_running_accelerators_budget() {
        let saved = snapshot(&[(
            [202, 101, 0],
            Accelerator {
                rate: 4,
                remaining: 517,
            },
        )]);
        assert_eq!(saved, [persisted([202, 101, 0], 4, 517)]);
    }

    /// An exhausted accelerator is removed upstream, so it is not saved.
    #[test]
    fn a_snapshot_drops_an_exhausted_accelerator() {
        let saved = snapshot(&[
            ([1, 2, 3], Accelerator::new(D)),
            (
                [4, 5, 6],
                Accelerator {
                    rate: 1,
                    remaining: 0,
                },
            ),
        ]);
        assert_eq!(saved, [persisted([1, 2, 3], 1, EACH_USE_TICKS)]);
    }

    /// A resumed level gets its accelerators back with budget intact.
    #[test]
    fn a_restore_resumes_the_saved_budget() {
        let resumed = restore(&[persisted([202, 101, -6], 32, 541)], D);
        assert_eq!(
            resumed,
            [(
                [202, 101, -6],
                Accelerator {
                    rate: 32,
                    remaining: 541
                }
            )]
        );
    }

    /// Records with no budget or no rate cannot resume; an over-ceiling
    /// rate clamps to the ceiling upstream enforces.
    #[test]
    fn a_restore_drops_dead_records_and_clamps_the_rate() {
        let resumed = restore(
            &[
                persisted([0, 0, 0], 1, 0),
                persisted([1, 1, 1], 1, -5),
                persisted([2, 2, 2], 0, 100),
                persisted([3, 3, 3], 999, 100),
            ],
            D,
        );
        assert_eq!(
            resumed,
            [(
                [3, 3, 3],
                Accelerator {
                    rate: MAX_RATE,
                    remaining: 100
                }
            )]
        );
    }

    /// The floating text over a running accelerator is its remaining
    /// seconds, as upstream's renderer draws it.
    #[test]
    fn a_running_accelerator_shows_its_remaining_seconds() {
        assert_eq!(floating_text(541), Some("27s".to_owned()));
        assert_eq!(floating_text(600), Some("30s".to_owned()));
        assert_eq!(floating_text(20), Some("1s".to_owned()));
        assert_eq!(floating_text(19), Some("0s".to_owned()));
        assert_eq!(floating_text(1), Some("0s".to_owned()));
    }

    /// An exhausted accelerator shows no text (upstream removes it).
    #[test]
    fn an_exhausted_accelerator_shows_no_text() {
        assert_eq!(floating_text(0), None);
        assert_eq!(floating_text(-3), None);
    }

    /// The renderer draws the rate line beside the seconds:
    /// `"x" + 2 * getTimeRate()`.
    #[test]
    fn an_accelerator_shows_its_rate_line() {
        assert_eq!(
            floating_lines(541, 1)[1],
            FloatingLine {
                slot: 1,
                text: "x2".to_owned(),
                color: "white",
            }
        );
        assert_eq!(
            floating_lines(541, 64)[1],
            FloatingLine {
                slot: 1,
                text: "x128".to_owned(),
                color: "white",
            }
        );
    }

    /// The seconds line is red under ten seconds, white from ten up.
    #[test]
    fn the_seconds_line_turns_red_under_ten_seconds() {
        assert_eq!(floating_lines(200, 1)[0].color, "white");
        assert_eq!(floating_lines(199, 1)[0].color, "red");
        assert_eq!(floating_lines(20, 1)[0].color, "red");
    }

    /// Both lines, seconds first, and none once the budget is spent.
    #[test]
    fn the_two_lines_are_the_seconds_then_the_rate() {
        let lines = floating_lines(541, 2);
        assert_eq!(lines.len(), 2);
        assert_eq!((lines[0].slot, lines[0].text.as_str()), (0, "27s"));
        assert_eq!((lines[1].slot, lines[1].text.as_str()), (1, "x4"));
        assert!(floating_lines(0, 2).is_empty());
    }

    /// Every face carries both lines: six faces times the seconds and the rate.
    #[test]
    fn every_face_carries_both_lines() {
        let faces = face_lines(541, 2);
        assert_eq!(faces.len(), 12);
        let lines = floating_lines(541, 2);
        let want: Vec<(u8, &str, &str)> = lines
            .iter()
            .map(|line| (line.slot, line.text.as_str(), line.color))
            .collect();
        for face in Face::ALL {
            let got: Vec<(u8, &str, &str)> = faces
                .iter()
                .filter(|text| text.face == face)
                .map(|text| (text.line.slot, text.line.text.as_str(), text.line.color))
                .collect();
            assert_eq!(
                got,
                want,
                "{} carries the seconds then the rate",
                face.name()
            );
        }
    }

    /// Each face's text sits just outside that face (upstream draws at 0.51
    /// from the centre), at the lines' own heights on the side faces.
    #[test]
    fn each_face_text_sits_just_outside_its_face() {
        let faces = face_lines(541, 2);
        assert_eq!(faces.len(), 12);
        for text in &faces {
            let (axis, outside) = match text.face {
                Face::Up => (1, 1.01),
                Face::Down => (1, -0.01),
                Face::North => (2, -0.01),
                Face::South => (2, 1.01),
                Face::West => (0, -0.01),
                Face::East => (0, 1.01),
            };
            let p = text.position;
            assert!(
                (p[axis] - outside).abs() < 1e-9,
                "{} is not just outside its face: {:?}",
                text.face.name(),
                p
            );
            let h = if text.line.slot == 0 { 0.7063 } else { 0.4375 };
            if !matches!(text.face, Face::Up | Face::Down) {
                assert!(
                    (p[1] - h).abs() < 1e-9,
                    "{} is not at {h}: {:?}",
                    text.face.name(),
                    p
                );
            }
        }
    }

    /// The two lines on a face never land on the same point: they are
    /// upstream's 0.2688 apart (0.7063 - 0.4375) on the height axis, plus the
    /// 0.08 between the two paddings ("27s" takes 0.19, "x4" 0.11) on the
    /// face's horizontal axis.
    #[test]
    fn the_two_lines_on_a_face_never_share_a_point() {
        let faces = face_lines(541, 2);
        assert_eq!(faces.len(), 12);
        for face in Face::ALL {
            let on_face: Vec<&FaceLine> = faces.iter().filter(|text| text.face == face).collect();
            assert_eq!(on_face.len(), 2, "{} carries two lines", face.name());
            let (seconds, rate) = (on_face[0].position, on_face[1].position);
            assert_ne!(seconds, rate, "{}", face.name());
            let apart: f64 = (0..3).map(|axis| (seconds[axis] - rate[axis]).abs()).sum();
            assert!(
                (apart - 0.3488).abs() < 1e-9,
                "{} lines are {apart} apart",
                face.name()
            );
        }
    }

    /// No face text once the budget is spent: upstream removes the entity.
    #[test]
    fn no_face_text_once_the_budget_is_spent() {
        assert!(face_lines(0, 2).is_empty());
        assert!(face_lines(-3, 2).is_empty());
    }

    /// The floating text carries upstream's font scale: `BlockFaceTextRenderer`
    /// draws every line at 0.02, which is the VECTOR3 scale the fake
    /// text-display entities send (the pin's own writer sends index 12 this way).
    #[test]
    fn the_text_scale_is_upstreams_font_scale() {
        assert_eq!(TEXT_SCALE, 0.02);
        assert_eq!(TEXT_SCALE_VECTOR, [0.02, 0.02, 0.02]);
    }

    /// The readout names each distinct scale vector the shown texts carry, and
    /// `none` when nothing is shown (an exhausted block has no fake texts).
    #[test]
    fn a_scale_readout_names_each_distinct_vector() {
        assert_eq!(scale_readout(&[]), "none");
        assert_eq!(scale_readout(&[[0.02; 3]; 12]), "0.02,0.02,0.02");
        assert_eq!(
            scale_readout(&[[0.02; 3], [0.03; 3], [0.02; 3]]),
            "0.02,0.02,0.02+0.03,0.03,0.03"
        );
    }

    /// Upstream keeps exactly two paddings and picks the two-character one
    /// only for a two-character line: `PADDING_2CHAR` 0.11, else
    /// `PADDING_3CHAR` 0.19 (`TimeAcceleratorEntityRenderer:17-18,27,31`).
    #[test]
    fn the_text_padding_is_upstreams_two_character_table() {
        assert_eq!(text_padding("x2"), PADDING_2CHAR);
        assert_eq!(text_padding("9s"), PADDING_2CHAR);
        assert_eq!(text_padding("16s"), PADDING_3CHAR);
        assert_eq!(text_padding("x10"), PADDING_3CHAR);
        assert_eq!(text_padding("100s"), PADDING_3CHAR);
    }

    /// A line is centred on its face: the anchor shifts along the face by the
    /// line's padding, so the two Up-face lines of a running accelerator sit
    /// 0.19 - 0.11 = 0.08 apart on x.
    #[test]
    fn the_up_face_anchor_shifts_by_the_lines_padding() {
        let seconds = Face::Up.anchor(0.7063, "16s");
        let rate = Face::Up.anchor(0.7063, "x2");
        assert_eq!(seconds[0], 0.5 - PADDING_3CHAR);
        assert_eq!(rate[0], 0.5 - PADDING_2CHAR);
        let apart = (seconds[0] - rate[0]).abs();
        assert!((apart - 0.08).abs() < 1e-9, "{apart} is not 0.08");
        // The other axis carries the height, unchanged by the padding.
        assert_eq!(seconds[2], 0.5 - 0.7063);
    }

    /// The readout names each distinct anchor, and `none` when nothing is
    /// shown.
    #[test]
    fn an_anchor_readout_names_each_distinct_anchor() {
        assert_eq!(anchor_readout(&[]), "none");
        let once = [[0.31, 1.01, -0.2063]];
        assert_eq!(anchor_readout(&once), "0.3100,1.0100,-0.2063");
        let twice = [[0.31, 1.01, -0.2063], [0.31, 1.01, -0.2063]];
        assert_eq!(anchor_readout(&twice), "0.3100,1.0100,-0.2063");
    }

    /// Snapshot then restore is the identity on every live record.
    #[test]
    fn a_snapshot_round_trips_through_a_restore() {
        let live = [
            ([202, 101, 0], Accelerator::new(D)),
            (
                [202, 101, -6],
                Accelerator {
                    rate: 128,
                    remaining: 900,
                },
            ),
        ];
        assert_eq!(restore(&snapshot(&live), D), live.to_vec());
    }

    /// The four values come from the config: each one changes what the rules
    /// derive from it, not just what a getter echoes.
    #[test]
    fn the_settings_derive_their_use_and_rate_from_the_config() {
        let settings = Settings::default();
        assert_eq!(settings.each_use_ticks(), 600);
        assert_eq!(settings.max_rate(), 128);
        let shorter = Settings {
            each_use_duration: 10,
            ..Settings::DEFAULT
        };
        assert_eq!(shorter.each_use_ticks(), 200);
        let slower = Settings {
            max_rate_multi: 6,
            ..Settings::DEFAULT
        };
        assert_eq!(slower.max_rate(), 32);
    }

    /// The registered default text is exactly the defaults: a file written
    /// from it reads back as `Settings::DEFAULT`, and a changed line does not.
    #[test]
    fn the_default_config_text_is_the_default_settings() {
        assert_eq!(Settings::parse(DEFAULT_CONFIG), Ok(Settings::DEFAULT));
        let changed = DEFAULT_CONFIG.replace("each_use_duration = 30", "each_use_duration = 10");
        assert_ne!(Settings::parse(&changed), Ok(Settings::DEFAULT));
    }

    /// Every key upstream's NeoForge config defines is read under its own name.
    #[test]
    fn a_config_text_sets_every_value() {
        let text = "max_stored_time = 100000\nticks_const = 10\neach_use_duration = 5\nmax_rate_multi = 4\n";
        assert_eq!(
            Settings::parse(text),
            Ok(Settings {
                max_stored_time: 100_000,
                ticks_const: 10,
                each_use_duration: 5,
                max_rate_multi: 4,
            })
        );
    }

    /// A config is TOML: comments, section headers and keys of other mods are
    /// not this mod's values.
    #[test]
    fn a_config_text_ignores_comments_sections_and_unknown_keys() {
        let text = "# a comment\n[general]\nmax_stored_time = 500\nother_mods_key = 7\nmystery\n";
        assert_eq!(
            Settings::parse(text),
            Ok(Settings {
                max_stored_time: 500,
                ..Settings::DEFAULT
            })
        );
    }

    /// A value that is not a whole number is refused, naming the key.
    #[test]
    fn a_config_value_that_is_not_a_number_is_refused() {
        assert_eq!(
            Settings::parse("each_use_duration = ten"),
            Err(ConfigError::NotAnInteger {
                key: "each_use_duration".to_owned(),
                value: "ten".to_owned(),
            })
        );
    }

    /// A value the rules cannot use is refused: zero or negative values, a
    /// rate shift that would overflow, a use duration whose product would.
    #[test]
    fn a_config_value_out_of_range_is_refused() {
        for text in [
            "ticks_const = 0",
            "max_stored_time = -1",
            "max_rate_multi = 0",
            "max_rate_multi = 32",
            "ticks_const = 2000000000",
        ] {
            assert!(
                matches!(Settings::parse(text), Err(ConfigError::OutOfRange { .. })),
                "{text}"
            );
        }
    }

    /// A shorter use duration runs a shorter budget and charges for it.
    #[test]
    fn a_use_lasts_its_configured_duration() {
        let settings = Settings {
            each_use_duration: 10,
            ..Settings::DEFAULT
        };
        let accelerator = Accelerator::new(settings);
        assert_eq!(accelerator.remaining, 200);
        assert_eq!(accelerator.upgrade_cost(settings), 200);
    }

    /// The cap on the account is the configured maximum.
    #[test]
    fn a_stored_amount_caps_at_the_configured_maximum() {
        let settings = Settings {
            max_stored_time: 100,
            ..Settings::DEFAULT
        };
        let bottle = StoredTime {
            stored: 90,
            total: 0,
        };
        assert_eq!(
            bottle.accumulate(20, settings),
            StoredTime {
                stored: 100,
                total: 20
            }
        );
    }

    /// The ceiling is `2^(max_rate_multi - 1)`.
    #[test]
    fn the_rate_ceiling_follows_max_rate_multi() {
        let settings = Settings {
            max_rate_multi: 6,
            ..Settings::DEFAULT
        };
        let at = |rate| Accelerator {
            rate,
            remaining: 100,
        };
        assert_eq!(at(16).next_rate(settings), Some(32));
        assert_eq!(at(32).next_rate(settings), None);
    }

    /// A saved record clamps to the configured ceiling.
    #[test]
    fn a_restore_clamps_to_the_configured_ceiling() {
        let settings = Settings {
            max_rate_multi: 4,
            ..Settings::DEFAULT
        };
        assert_eq!(
            restore(&[persisted([0, 0, 0], 64, 100)], settings)[0]
                .1
                .rate,
            8
        );
    }

    /// Seconds convert with the configured ticks per second, clamped at the
    /// configured maximum.
    #[test]
    fn seconds_clamp_at_the_configured_maximum() {
        let settings = Settings {
            max_stored_time: 100,
            ticks_const: 10,
            ..Settings::DEFAULT
        };
        assert_eq!(seconds_to_ticks(5, settings), 50);
        assert_eq!(seconds_to_ticks(1_000, settings), 100);
    }

    /// `/tiab time` reaches only the acting player: the two source selectors
    /// and the player's own name, matched exactly. Another player's name is
    /// refused (no inventory write for another player), `@a` is refused (it
    /// can name someone else), and a name is case-sensitive, so a differently
    /// cased spelling is a different player.
    #[test]
    fn only_the_acting_player_can_be_targeted() {
        assert!(target_is_acting("@s", "AdLf0208"));
        assert!(target_is_acting("@p", "AdLf0208"));
        assert!(target_is_acting("AdLf0208", "AdLf0208"));
        assert!(!target_is_acting("Guest", "AdLf0208"));
        // A name is matched exactly: another case is another player, `@a` can
        // name someone else, and no name matches nothing.
        assert!(!target_is_acting("adlf0208", "AdLf0208"));
        assert!(!target_is_acting("@a", "AdLf0208"));
        assert!(!target_is_acting("", "AdLf0208"));
    }

    /// The clock text divides by the configured ticks per second.
    #[test]
    fn the_clock_text_uses_the_configured_ticks_per_second() {
        let settings = Settings {
            ticks_const: 10,
            ..Settings::DEFAULT
        };
        assert_eq!(StoredTime::clock_text(10, settings), clock(0, 0, 1));
    }

    /// Upstream plays one note-block harp sound per successful use, and the
    /// note follows the accelerator's new rate through its table.
    #[expect(
        clippy::approx_constant,
        reason = "the expected pitches are upstream's literals, compared exactly"
    )]
    #[test]
    fn the_use_sound_follows_upstreams_note_table() {
        assert_eq!(USE_SOUND, "minecraft:block.note_block.harp");
        assert_eq!(USE_SOUND_VOLUME, 0.5);
        for (rate, pitch) in [
            (1, 0.707_107),
            (2, 0.793_701),
            (4, 0.890_899),
            (8, 0.943_874),
            (16, 1.059_463),
            (32, 1.189_207),
            (64, 1.334_84),
            (128, 1.414_214),
            (256, 1.587_401),
            (512, 1.781_797),
        ] {
            assert_eq!(use_sound_pitch(rate), pitch, "rate {rate}");
        }
    }

    /// A rate outside the table (0, a non-power, past 512) takes the default note.
    #[test]
    fn a_rate_off_the_table_takes_the_default_note() {
        for rate in [0, 3, 5, 100, 1023] {
            assert_eq!(use_sound_pitch(rate), 1.887_749, "rate {rate}");
        }
    }

    /// A block's level sound plays at the block's centre, not its corner.
    #[test]
    fn a_blocks_sound_plays_at_its_centre() {
        assert_eq!(sound_position([10, -3, 4]), [10.5, -2.5, 4.5]);
    }

    /// The account follows the first bottle of the 36 main inventory slots
    /// (upstream's `findTiabItem`) and, only when none is there, the off hand:
    /// the main slots come first, in order, and the off hand is last.
    #[test]
    fn the_off_hand_is_the_accounts_last_slot() {
        let slots: Vec<i32> = account_slots().collect();
        assert_eq!(slots.len(), 37, "36 main slots + the off hand: {slots:?}");
        assert_eq!(
            slots[..36],
            (0..36).collect::<Vec<_>>()[..],
            "the main slots in order"
        );
        assert_eq!(slots[36], OFF_HAND_SLOT, "the off hand comes last");
        assert_eq!(OFF_HAND_SLOT, -106, "inventory_tick's off-hand number");
    }

    /// One flat lang file's template for `key`: None when the file has no such
    /// key. The carried files are flat `"key": "value"` JSON and the package has
    /// no JSON dependency, so the lookup is this module's own.
    fn lang_value(json: &str, key: &str) -> Option<String> {
        let needle = format!("\"{key}\"");
        let rest = &json[json.find(&needle)? + needle.len()..];
        let rest = rest.trim_start().strip_prefix(':')?.trim_start();
        let rest = rest.strip_prefix('"')?;
        let end = rest.find('"')?;
        Some(rest[..end].to_owned())
    }

    /// The jar ships eight locales and the package carries all of them. Every
    /// one must translate both tooltip keys with the three `%s` the tooltip
    /// passes: a missing key renders the raw key, and a template with fewer
    /// placeholders would drop part of the `HH:MM:SS` clock.
    #[test]
    fn every_carried_locale_translates_both_tooltip_keys() {
        let locales = [
            ("en_us", include_str!("../assets/tiab/lang/en_us.json")),
            ("es_ar", include_str!("../assets/tiab/lang/es_ar.json")),
            ("es_es", include_str!("../assets/tiab/lang/es_es.json")),
            ("es_mx", include_str!("../assets/tiab/lang/es_mx.json")),
            ("pt_br", include_str!("../assets/tiab/lang/pt_br.json")),
            ("tr_tr", include_str!("../assets/tiab/lang/tr_tr.json")),
            ("uk_ua", include_str!("../assets/tiab/lang/uk_ua.json")),
            ("zh_cn", include_str!("../assets/tiab/lang/zh_cn.json")),
        ];
        for (code, json) in locales {
            for key in [TOOLTIP_STORED_KEY, TOOLTIP_TOTAL_KEY] {
                let template = lang_value(json, key)
                    .unwrap_or_else(|| panic!("{code} carries no template for {key}"));
                assert_eq!(
                    template.matches("%s").count(),
                    3,
                    "{code} {key}: {template:?} does not take the three clock parts"
                );
            }
        }
        let es_es = include_str!("../assets/tiab/lang/es_es.json");
        assert_eq!(
            lang_value(es_es, TOOLTIP_STORED_KEY).as_deref(),
            Some("Tiempo Almacenado %s:%s:%s"),
            "the Spanish the in-game phase renders"
        );
        assert_eq!(
            lang_value(es_es, TOOLTIP_TOTAL_KEY).as_deref(),
            Some("Tiempo Total Acumulado %s:%s:%s")
        );
    }
}
