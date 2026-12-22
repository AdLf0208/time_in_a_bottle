//! Game-side glue for Time in a Bottle: the bottle's `tiab:stored_time`
//! account, the accelerator table, the accelerated families' timers, the
//! command bodies and the readout.
//!
//! The accelerator is upstream's `TimeAcceleratorEntity` without the entity:
//! the mod API lets a mod declare a block entity type but not an entity type,
//! so `{level, pos, rate, remaining}` lives here and is spent at
//! `level_tick_post`. Upstream ticks its target through the target's own
//! `BlockEntityTicker`; the API exposes no way to run a vanilla block entity's
//! tick (`block_tick` runs the block's *scheduled* tick, not its block
//! entity's), so the extra ticks are written into the timers that block
//! entity's own tick reads — a furnace's [`fast_forward`], a campfire's four
//! `CookingTimes` — and the engine's own tick still finishes the job.
//!
//! Everything here is glue: the rules are in [`crate::runtime`]. Only
//! [`fast_forward`] and the campfire timer step are the API gap's arithmetic,
//! and both are unit-tested.

use std::sync::{Mutex, MutexGuard};

use mod_api::{
    AttachmentCodec, AttachmentError, AttachmentType, ClientEntitySpec, Compound, ConfigFile,
    EntityDataItem, Holder, HostTransaction, Identifier, ItemKey, ItemPlace, ItemStack, LevelRef,
    PlayerRef, RandomSource, ServerHost, Tag, Text, Transaction,
};

use crate::runtime::{
    Accelerator, Face, FaceLine, Family, Fire, PersistedAccelerator, Settings, StoredTime,
};

/// The live settings the server config carries; upstream's defaults until a
/// config is read (and the last good values if one is malformed).
static SETTINGS: Mutex<Settings> = Mutex::new(Settings::DEFAULT);

/// The settings the rules run with.
pub(crate) fn settings() -> Settings {
    *SETTINGS.lock().unwrap_or_else(|poison| poison.into_inner())
}

/// The mod id: the registry key, the config's owner and the resource namespace.
pub(crate) const MOD_ID: &str = "tiab";

/// Reads one of this mod's config files into the live settings: a valid one
/// replaces them, a malformed one keeps the last good values (upstream's
/// corrected defaults). Another mod's config is not ours to read.
pub(crate) fn read_config(file: &ConfigFile) {
    if file.mod_id != MOD_ID {
        return;
    }
    let Ok(settings) = Settings::parse(&file.text) else {
        return;
    };
    *SETTINGS.lock().unwrap_or_else(|poison| poison.into_inner()) = settings;
}

/// The server's config is dropped as its server stops: back to the defaults
/// until the next world reads its own (upstream's `ModConfigEvent.Unloading`).
pub(crate) fn reset_settings() {
    *SETTINGS.lock().unwrap_or_else(|poison| poison.into_inner()) = Settings::DEFAULT;
}

/// `Registration.TIAB_ITEM`: the bottle's item id.
pub(crate) const BOTTLE: &str = "tiab:time_in_a_bottle";
/// `Registration.STORED_TIME_COMPONENT`: the bottle's account component.
pub(crate) const STORED_TIME: &str = "tiab:stored_time";
/// `TiabMod.TIAB_UN_ACCELERATABLE`: blocks the bottle never accelerates.
pub(crate) const UN_ACCELERATABLE: &str = "tiab:un_acceleratable";
/// `TiabCommand`'s `requires(hasPermission(2))`.
pub(crate) const PERMISSION: u8 = 2;
/// `CampfireBlockEntity`: four cooking slots, `CookingTimes` and `CookingTotalTimes` each.
const CAMPFIRE_SLOTS: usize = 4;

/// One accelerator the port is running, by level and block position.
struct Running {
    level: LevelRef,
    pos: [i32; 3],
    accelerator: Accelerator,
}

/// The accelerators in flight. Upstream keeps each one as an entity in its
/// level; the API cannot declare one, so they are `level_tick_post` state and
/// are not saved (recorded gap).
static RUNNING: Mutex<Vec<Running>> = Mutex::new(Vec::new());

/// The accelerators, for the hooks that add to and spend them.
fn running() -> MutexGuard<'static, Vec<Running>> {
    // A panic while the lock is held cannot corrupt the list: every write below
    // is a push, a field assignment or a `remove` that keeps the vector valid.
    RUNNING.lock().unwrap_or_else(|poison| poison.into_inner())
}

/// The accelerator at `pos` in `level`, if one runs there.
pub(crate) fn accelerator_at(level: LevelRef, pos: [i32; 3]) -> Option<Accelerator> {
    running()
        .iter()
        .find(|running| running.level == level && running.pos == pos)
        .map(|running| running.accelerator)
}

/// Adds an accelerator at `pos`, or replaces the one already there.
pub(crate) fn set_accelerator(level: LevelRef, pos: [i32; 3], accelerator: Accelerator) {
    let mut accelerators = running();
    match accelerators
        .iter_mut()
        .find(|running| running.level == level && running.pos == pos)
    {
        Some(running) => running.accelerator = accelerator,
        None => accelerators.push(Running {
            level,
            pos,
            accelerator,
        }),
    }
}

/// Drops the accelerators of levels that are no longer open: a world reopened
/// gets a new [`LevelRef`], so its old entries can never run again.
pub(crate) fn prune(open: &[LevelRef]) {
    running().retain(|running| open.contains(&running.level));
    loaded_levels().retain(|level| open.contains(level));
}

/// The levels whose saved accelerators this process has already resumed.
static LOADED_LEVELS: Mutex<Vec<LevelRef>> = Mutex::new(Vec::new());

fn loaded_levels() -> MutexGuard<'static, Vec<LevelRef>> {
    LOADED_LEVELS
        .lock()
        .unwrap_or_else(|poison| poison.into_inner())
}

/// Every running accelerator in `level`, as the saved form keeps it.
pub(crate) fn persist_level(host: &mut dyn ServerHost, level: LevelRef) {
    let records: Vec<([i32; 3], Accelerator)> = running()
        .iter()
        .filter(|running| running.level == level)
        .map(|running| (running.pos, running.accelerator))
        .collect();
    let saved = crate::runtime::snapshot(&records);
    let _ = SAVED_ACCELERATORS.set(host.attachments(), Holder::Level, saved);
}

/// Resume `level`'s saved accelerators into the running table, once per
/// level handle: after a restart the table is empty and the level's
/// attachment is the only record (upstream's entity NBT, per level).
pub(crate) fn ensure_loaded(host: &mut dyn ServerHost, level: LevelRef) {
    {
        let mut loaded = loaded_levels();
        if loaded.contains(&level) {
            return;
        }
        loaded.push(level);
    }
    if let Ok(Some(records)) = SAVED_ACCELERATORS.get_existing(host.attachments(), Holder::Level) {
        for (pos, accelerator) in crate::runtime::restore(&records, settings()) {
            set_accelerator(level, pos, accelerator);
        }
    }
}

/// The level's accelerators as its saved attachment: one codec-backed value
/// per level, so a channel's budget survives a relaunch exactly as
/// upstream's entity NBT does (the powah ender-network shape).
static SAVED_ACCELERATORS: AttachmentType<Vec<PersistedAccelerator>> = AttachmentType {
    namespace: "tiab",
    name: "accelerators",
    default: Vec::new,
    codec: Some(AttachmentCodec {
        encode: encode_accelerators,
        decode: decode_accelerators,
    }),
    copy_on_death: false,
    sync: false,
};

#[expect(
    clippy::ptr_arg,
    reason = "the attachment codec signature takes &Vec<PersistedAccelerator>"
)]
fn encode_accelerators(records: &Vec<PersistedAccelerator>) -> Result<Compound, AttachmentError> {
    let entries: Vec<Tag> = records
        .iter()
        .map(|record| {
            Tag::compound([
                ("x", Tag::Int(record.pos[0])),
                ("y", Tag::Int(record.pos[1])),
                ("z", Tag::Int(record.pos[2])),
                ("rate", Tag::Int(record.rate)),
                ("remaining", Tag::Int(record.remaining)),
            ])
        })
        .collect();
    match Tag::compound([("accelerators", Tag::List(entries))]) {
        Tag::Compound(root) => Ok(root),
        _ => Err(AttachmentError::Encode),
    }
}

fn decode_accelerators(root: &Compound) -> Result<Vec<PersistedAccelerator>, AttachmentError> {
    let Some(value) = root.get(&"accelerators".into()) else {
        return Ok(Vec::new());
    };
    let Tag::List(entries) = value else {
        return Err(AttachmentError::Decode);
    };
    let mut records = Vec::new();
    for entry in entries {
        let Tag::Compound(entry) = entry else {
            return Err(AttachmentError::Decode);
        };
        let int = |key: &str| match entry.get(&key.into()) {
            Some(Tag::Int(value)) => Some(*value),
            _ => None,
        };
        let (Some(x), Some(y), Some(z), Some(rate), Some(remaining)) =
            (int("x"), int("y"), int("z"), int("rate"), int("remaining"))
        else {
            return Err(AttachmentError::Decode);
        };
        records.push(PersistedAccelerator {
            pos: [x, y, z],
            rate,
            remaining,
        });
    }
    Ok(records)
}

/// One viewer's floating text for one accelerator: the fake entity id that
/// viewer's client holds, the face and line it draws and the text it currently
/// shows.
struct FakeText {
    level: LevelRef,
    pos: [i32; 3],
    viewer: PlayerRef,
    face: Face,
    slot: u8,
    id: i32,
    shown: String,
    color: &'static str,
    /// The VECTOR3 scale its text-display was spawned with.
    scale: [f32; 3],
    /// Where its text-display was spawned, relative to the block's minimum
    /// corner: the padded anchor the face line carries.
    anchor: [f64; 3],
}

/// Every floating text currently shown, by viewer and block.
static FAKE_TEXTS: Mutex<Vec<FakeText>> = Mutex::new(Vec::new());

fn fake_texts() -> MutexGuard<'static, Vec<FakeText>> {
    FAKE_TEXTS
        .lock()
        .unwrap_or_else(|poison| poison.into_inner())
}

/// The last fake-text spawn refusal, for the `/tiab info` readout.
static LAST_FAKE_REFUSAL: Mutex<String> = Mutex::new(String::new());

fn last_fake_refusal() -> String {
    LAST_FAKE_REFUSAL
        .lock()
        .unwrap_or_else(|poison| poison.into_inner())
        .clone()
}

/// `EntityDataSerializers` wire ids at this pin (`horizon-protocol`
/// entity_data): BYTE, COMPONENT and VECTOR3. The scale is a VECTOR3 at index
/// 12, exactly as the pin's own text-display writer sends it
/// (`horizon-client/src/text_display.rs:233`), decoded as three big-endian
/// `f32` (`read_value`).
const SERIALIZER_BYTE: i32 = 0;
const SERIALIZER_COMPONENT: i32 = 5;
const SERIALIZER_VECTOR3: i32 = 39;

/// A text component's wire form: network NBT for
/// `{"text":"<text>","color":"<color>"}`, as the COMPONENT serializer reads it
/// (`Value::Text` writes `w.nbt`). The pin's network NBT is root-nameless
/// (`read_network`: tag id then payload, `write_network_into` with
/// `name: None`), so there is no root name here: a rooted compound misparses as
/// an empty compound and the text silently renders nothing (runs
/// 49659496649/49666186003, where a summoned control rendered and the fake did
/// not). The text needs no escaping (digits, `s` and `x` only).
fn component_wire(text: &str, color: &str) -> Vec<u8> {
    let mut out = vec![0x0a];
    for (key, value) in [("color", color), ("text", text)] {
        out.push(0x08);
        out.extend_from_slice(&(key.len() as u16).to_be_bytes());
        out.extend_from_slice(key.as_bytes());
        out.extend_from_slice(&(value.len() as u16).to_be_bytes());
        out.extend_from_slice(value.as_bytes());
    }
    out.push(0x00);
    out
}

/// A VECTOR3 value's wire form: three big-endian `f32`, as the pin's
/// `EntityDataSerializers.VECTOR3` reads them.
fn scale_wire(scale: [f32; 3]) -> Vec<u8> {
    scale.iter().flat_map(|value| value.to_be_bytes()).collect()
}

/// The fake `minecraft:text_display` for one face line over `pos`: fixed
/// billboard text (index 15 BYTE = 0) turned to read from that face (the
/// spec's yaw/pitch), anchored just outside it (index 23 COMPONENT = the text)
/// at upstream's font scale (index 12 VECTOR3 = 0.02 on every axis).
/// Upstream's `BlockFaceTextRenderer` draws both lines on every face at
/// `z = 0.51` from the block centre.
fn text_display_spec(pos: [i32; 3], line: &FaceLine) -> Option<ClientEntitySpec> {
    let kind = Identifier::parse("minecraft:text_display").ok()?;
    let mut spec = ClientEntitySpec::new(
        kind,
        [
            f64::from(pos[0]) + line.position[0],
            f64::from(pos[1]) + line.position[1],
            f64::from(pos[2]) + line.position[2],
        ],
    );
    spec.yaw = line.yaw;
    spec.pitch = line.pitch;
    spec.data = vec![
        EntityDataItem::new(
            12,
            SERIALIZER_VECTOR3,
            scale_wire(crate::runtime::TEXT_SCALE_VECTOR),
        ),
        EntityDataItem::new(15, SERIALIZER_BYTE, vec![0]),
        EntityDataItem::new(
            23,
            SERIALIZER_COMPONENT,
            component_wire(&line.line.text, line.line.color),
        ),
    ];
    Some(spec)
}

/// Show every viewer in `level` the floating remaining-time text on every face
/// of each running accelerator there, and take away the rest.
///
/// The pin cannot spawn a vanilla display entity server-side
/// (`level_spawn_entity` takes declared general types and mobs only), so
/// the text is a per-client fake `text_display` per viewer, one per face and
/// line. There is no data-update call for a fake entity, so a changed digit
/// is a remove+respawn; a viewer who changes level forgets the fake and the
/// next tick's sync spawns it again.
pub(crate) fn sync_floating_texts(host: &mut dyn ServerHost, level: LevelRef) {
    let desired: Vec<([i32; 3], FaceLine)> = running()
        .iter()
        .filter(|running| running.level == level)
        .flat_map(|running| {
            crate::runtime::face_lines(running.accelerator.remaining, running.accelerator.rate)
                .into_iter()
                .map(|line| (running.pos, line))
        })
        .collect();
    let viewers: Vec<PlayerRef> = host
        .players()
        .server_players()
        .into_iter()
        .filter(|viewer| viewer.level(&*host) == Some(level))
        .collect();
    let mut fakes = fake_texts();
    fakes.retain(|fake| {
        if fake.level != level {
            return true;
        }
        let keep = viewers.contains(&fake.viewer)
            && desired.iter().any(|(pos, line)| {
                *pos == fake.pos
                    && line.face == fake.face
                    && line.line.slot == fake.slot
                    && line.line.text == fake.shown
                    && line.line.color == fake.color
            });
        if !keep {
            let _ = fake.viewer.remove_client_entity(host, fake.id);
        }
        keep
    });
    for (pos, line) in &desired {
        for viewer in &viewers {
            if fakes.iter().any(|fake| {
                fake.pos == *pos
                    && fake.face == line.face
                    && fake.slot == line.line.slot
                    && fake.viewer == *viewer
            }) {
                continue;
            }
            let Some(spec) = text_display_spec(*pos, line) else {
                continue;
            };
            match viewer.spawn_client_entity(host, spec) {
                Ok(id) => {
                    *LAST_FAKE_REFUSAL
                        .lock()
                        .unwrap_or_else(|poison| poison.into_inner()) = "ok".to_owned();
                    fakes.push(FakeText {
                        level,
                        pos: *pos,
                        viewer: *viewer,
                        face: line.face,
                        slot: line.line.slot,
                        id,
                        shown: line.line.text.clone(),
                        color: line.line.color,
                        scale: crate::runtime::TEXT_SCALE_VECTOR,
                        anchor: line.position,
                    });
                }
                Err(refusal) => {
                    *LAST_FAKE_REFUSAL
                        .lock()
                        .unwrap_or_else(|poison| poison.into_inner()) = format!("{refusal:?}");
                }
            }
        }
    }
}

/// The use sound's dispatches as the listener saw them: lifetime counts per
/// side and the last pitch each side asked for, so a delta is exact however
/// many sounds came before.
#[derive(Clone, Debug, Default)]
struct SoundLog {
    server_count: u32,
    client_count: u32,
    last_server: Option<(f32, [f64; 3])>,
    last_client: Option<f32>,
}

/// The dispatches of the use sound, oldest evidence dropped: the counts are
/// lifetime, the pitches the last each side asked for.
static HEARD: Mutex<SoundLog> = Mutex::new(SoundLog {
    server_count: 0,
    client_count: 0,
    last_server: None,
    last_client: None,
});

impl SoundLog {
    /// Counts one dispatch of the use sound on its side.
    fn record(&mut self, server: bool, pitch: f32, position: [f64; 3]) {
        if server {
            self.server_count += 1;
            self.last_server = Some((pitch, position));
        } else {
            self.client_count += 1;
            self.last_client = Some(pitch);
        }
    }

    /// The readout: `sndn=<server>/<client> snds=<pitch>@<x,y,z> sndc=<pitch>`.
    /// A side that never dispatched reads `-`.
    fn summary(&self) -> String {
        let pitch = |pitch: Option<f32>| {
            pitch.map_or_else(|| "-".to_owned(), |pitch| format!("{pitch:.6}"))
        };
        let at = self.last_server.map_or_else(
            || "-".to_owned(),
            |(pitch, at)| format!("{pitch:.6}@{:.1},{:.1},{:.1}", at[0], at[1], at[2]),
        );
        format!(
            "sndn={}/{} snds={at} sndc={}",
            self.server_count,
            self.client_count,
            pitch(self.last_client)
        )
    }
}

/// Records one `play_level_sound_at_position` dispatch of the use sound; other
/// sounds are ignored (the arena has no note blocks, so every harp is ours).
pub(crate) fn record_heard_sound(server: bool, sound: &str, pitch: f32, position: [f64; 3]) {
    if sound != crate::runtime::USE_SOUND {
        return;
    }
    HEARD
        .lock()
        .unwrap_or_else(|poison| poison.into_inner())
        .record(server, pitch, position);
}

/// The sound listener's readout for `/tiab info`; see [`SoundLog::summary`].
pub(crate) fn sound_summary() -> String {
    HEARD
        .lock()
        .unwrap_or_else(|poison| poison.into_inner())
        .summary()
}

/// The levels whose accelerators moved this tick, and each one's entries.
///
/// The `level_tick_post` pass takes its own level's entries out, ticks them and
/// keeps the survivors, so a level's list can never be ticked twice in a tick.
pub(crate) fn take_for(level: LevelRef) -> Vec<([i32; 3], Accelerator)> {
    let mut accelerators = running();
    let mut taken = Vec::new();
    let mut index = 0;
    while index < accelerators.len() {
        if accelerators[index].level == level {
            let gone = accelerators.remove(index);
            taken.push((gone.pos, gone.accelerator));
        } else {
            index += 1;
        }
    }
    taken
}

/// The bottle's account; [`StoredTime::EMPTY`] when the component is absent
/// (the item's default is the same `{stored: 0, total: 0}`).
pub(crate) fn stored(stack: &ItemStack) -> StoredTime {
    let Some(patch) = stack.components() else {
        return StoredTime::EMPTY;
    };
    let Some(Tag::Compound(data)) = patch.as_nbt().get(&STORED_TIME.into()) else {
        return StoredTime::EMPTY;
    };
    let int = |key: &str| match data.get(&key.into()) {
        Some(Tag::Int(value)) => Some(*value),
        _ => None,
    };
    match (int("stored"), int("total")) {
        (Some(stored), Some(total)) => StoredTime { stored, total },
        _ => StoredTime::EMPTY,
    }
}

/// Writes the account into the stack's component, as upstream's
/// `StoredTimeComponent` (one `{stored, total}` compound).
pub(crate) fn set_stored(stack: &mut ItemStack, time: StoredTime) -> bool {
    let mut data = Compound::new();
    data.insert("stored".into(), Tag::Int(time.stored));
    data.insert("total".into(), Tag::Int(time.total));
    let mut patch = Compound::new();
    patch.insert(STORED_TIME.into(), Tag::Compound(data));
    stack.apply_components(&patch).is_ok()
}

/// The first bottle the account follows: the 36 main inventory slots in
/// order (upstream's `findTiabItem` reads `getInventory().items`), else the
/// off hand (deviation: a bottle carried only there still stores ticks, and
/// `/tiab time` reaches it). `inventory_tick` numbers the off hand -106; the
/// `ctl inventory` readout prints it as slot 504.
pub(crate) fn first_bottle_slot(
    host: &mut dyn ServerHost,
    player: u128,
    bottle: ItemKey,
) -> Option<i32> {
    crate::runtime::account_slots().find(|slot| {
        ItemPlace::PlayerSlot {
            player,
            slot: *slot,
        }
        .resource(host)
        .is_some_and(|resource| resource.item() == bottle)
    })
}

/// The account of the bottle in `slot`.
pub(crate) fn account_in_slot(
    host: &mut dyn ServerHost,
    player: u128,
    slot: i32,
) -> Option<StoredTime> {
    let stack = ItemPlace::PlayerSlot { player, slot }.stack(host)?;
    Some(stored(&stack))
}

/// Replaces the bottle in `slot`'s account, keeping the item and count; true
/// when the write went through.
pub(crate) fn store_in_slot(
    host: &mut dyn ServerHost,
    player: u128,
    slot: i32,
    time: StoredTime,
) -> bool {
    let place = ItemPlace::PlayerSlot { player, slot };
    host.transaction(|host, tx: &Transaction| {
        let wrote = place.edit(host, tx, |stack| {
            set_stored(stack, time);
        });
        Ok::<bool, ()>(wrote)
    })
    .unwrap_or(false)
}

/// The refusal `/tiab info` answers a source without reach or permission. One line, so the
/// harness readout and a player's probe read the same way.
pub(crate) const INFO_DENIED: &str =
    "tiab info: too far away; stand within 6 blocks of the furnace or ask an operator";

/// The extra block ticks one accelerator owes on top of the furnace's own single tick for this
/// game tick: upstream's `TimeAcceleratorEntity.tick` runs the target's ticker `rate` times per
/// game tick in addition to the engine's own tick, so a rate-1 use doubles a furnace's speed.
pub(crate) const fn extra_block_ticks(rate: i32) -> i32 {
    rate
}

/// A furnace's saved timers after `extra` accelerated block ticks.
///
/// Returns `None` when there is nothing to advance: the accelerator runs at
/// rate 1 (vanilla already ticks), the furnace is unlit (the engine lights it,
/// and burns its fuel, on its own tick), or its cook time is not known yet.
///
/// The timer is written **at most at `total`**, never past it: vanilla's own tick completes the
/// cook on `cooking_time_spent >= cooking_total_time`, so a step that would overshoot still
/// counts every tick it can (no part of a rate-1 step is dropped) and the engine stays the one
/// that produces the output. A rate above 1 can overshoot by up to `extra - 1` on the step that
/// completes a cook; upstream runs the furnace's own routine and carries that over, and the
/// difference is recorded in `notes.md`.
pub(crate) fn fast_forward(timer: i32, total: i32, lit: i32, extra: i32) -> Option<(i32, i32)> {
    if extra <= 0 || lit <= 0 || total <= 1 {
        return None;
    }
    let timer = timer.saturating_add(extra).min(total);
    let lit = lit.saturating_sub(extra).max(0);
    Some((timer, lit))
}

/// Whether the target position's chunk is loaded: `LevelRef::block` answers
/// `None` for an unloaded one (`native_level_refs.rs`: `is_loaded_at(..).then(..)`),
/// so a running accelerator over an unloaded chunk can tell "not there yet"
/// from "gone".
pub(crate) fn target_loaded(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> bool {
    level.block(host, pos).is_some()
}

/// The family of the block entity at `pos`, when the accelerator can drive it.
pub(crate) fn family_at(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
) -> Option<Family> {
    let block = level.block(host, pos)?;
    let has_entity = host.block_entity(level, pos).is_some();
    crate::runtime::target_family(&block.id(&*host), has_entity)
}

/// Whether the block at `pos` is in `#tiab:un_acceleratable`.
pub(crate) fn un_acceleratable(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> bool {
    let Some(block) = level.block(host, pos) else {
        return false;
    };
    host.block_in_tag(block, UN_ACCELERATABLE).unwrap_or(false)
}

/// Runs `extra` accelerated block ticks of the block entity at `pos`: the saved timers its own
/// routine reads move forward together, so it cooks and burns fuel at the accelerator's rate.
///
/// One family per entry of [`Family`]: a furnace's `cooking_time_spent`/`lit_time_remaining`, a
/// campfire's four `CookingTimes`. False when there is nothing there to advance (a stale handle, a
/// block outside the families, an unlit furnace, a block without the timers).
pub(crate) fn accelerate(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    extra: i32,
) -> bool {
    match family_at(host, level, pos) {
        Some(Family::Furnace) => fast_forward_furnace(host, level, pos, extra),
        Some(Family::Campfire) => fast_forward_campfire(host, level, pos, extra),
        Some(Family::RandomTick) => fast_forward_random_tick(host, level, pos, extra),
        None => false,
    }
}

/// [`fast_forward`] on the furnace at `pos`, read from and written back to its saved timers.
fn fast_forward_furnace(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    extra: i32,
) -> bool {
    let Some(entity) = host.block_entity(level, pos) else {
        return false;
    };
    let Some(data) = entity.data(&*host) else {
        return false;
    };
    let int = |key: &str| match data.get(&key.into()) {
        Some(Tag::Int(value)) => Some(*value),
        _ => None,
    };
    let (Some(timer), Some(total), Some(lit)) = (
        int("cooking_time_spent"),
        int("cooking_total_time"),
        int("lit_time_remaining"),
    ) else {
        return false;
    };
    let Some((timer, lit)) = fast_forward(timer, total, lit, extra) else {
        return false;
    };
    let mut patch = Compound::new();
    patch.insert("cooking_time_spent".into(), Tag::Int(timer));
    patch.insert("lit_time_remaining".into(), Tag::Int(lit));
    entity.merge_data(host, patch).unwrap_or(false)
}

/// The campfire at `pos` after `extra` accelerated block ticks: every occupied slot's
/// `CookingTimes` entry moves as [`crate::runtime::campfire_progress`] says, and the campfire's
/// own tick drops the finished item at its cooking time.
fn fast_forward_campfire(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    extra: i32,
) -> bool {
    let Some(entity) = host.block_entity(level, pos) else {
        return false;
    };
    let Some(data) = entity.data(&*host) else {
        return false;
    };
    let (Some(progress), Some(total)) = (
        int_array(&data, "CookingTimes"),
        int_array(&data, "CookingTotalTimes"),
    ) else {
        return false;
    };
    let occupied = campfire_slots(&data);
    let fire = match level.block_property(host, pos, "lit").as_deref() {
        Some("true") => Fire::Lit,
        _ => Fire::Unlit,
    };
    let mut next = progress;
    let mut changed = false;
    for slot in 0..CAMPFIRE_SLOTS {
        if !occupied[slot] {
            continue;
        }
        let after = crate::runtime::campfire_progress(progress[slot], total[slot], extra, fire);
        if after != progress[slot] {
            next[slot] = after;
            changed = true;
        }
    }
    if !changed {
        return false;
    }
    let mut patch = Compound::new();
    patch.insert("CookingTimes".into(), Tag::IntArray(next.to_vec()));
    entity.merge_data(host, patch).unwrap_or(false)
}

/// `extra` accelerated iterations of upstream's random-tick roll on the block
/// at `pos`: each draws the level random in `0..1365`, and a zero runs the
/// host's `block_random_tick` once. The host gates that call on the state's
/// random-tick flag, so a block that does not tick randomly simply never
/// changes (the stated deviation in `notes.md` §Deviations 2).
fn fast_forward_random_tick(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    extra: i32,
) -> bool {
    if extra <= 0 {
        return false;
    }
    let Some(draws) = level.with_random(host, |random| {
        (0..extra)
            .map(|_| {
                random
                    .next_int_bound(crate::runtime::RANDOM_TICK_CHANCE)
                    .unwrap_or(1)
            })
            .collect::<Vec<i32>>()
    }) else {
        return false;
    };
    let hits = crate::runtime::random_tick_hits(&draws);
    for _ in 0..hits {
        level.block_random_tick(host, pos);
    }
    hits > 0
}

/// A four-entry integer array from a block entity's saved data (`CookingTimes` and its totals).
fn int_array(data: &Compound, key: &str) -> Option<[i32; CAMPFIRE_SLOTS]> {
    match data.get(&key.into()) {
        Some(Tag::IntArray(values)) => Some(std::array::from_fn(|index| {
            values.get(index).copied().unwrap_or(0)
        })),
        _ => None,
    }
}

/// Which campfire slots hold an item, from its saved `Items` list (`CampfireBlockEntity`'s four
/// `Container` slots, each stack carrying its `Slot` byte). The saved list is the source: a
/// campfire is not a menu container, so the item-handler view of it need not answer.
fn campfire_slots(data: &Compound) -> [bool; CAMPFIRE_SLOTS] {
    let mut occupied = [false; CAMPFIRE_SLOTS];
    let Some(Tag::List(items)) = data.get(&"Items".into()) else {
        return occupied;
    };
    for item in items {
        let Tag::Compound(entry) = item else {
            continue;
        };
        let slot = match entry.get(&"Slot".into()) {
            Some(Tag::Byte(slot)) => usize::from(*slot as u8),
            Some(Tag::Int(slot)) => usize::try_from(*slot).unwrap_or(usize::MAX),
            _ => continue,
        };
        if let Some(cell) = occupied.get_mut(slot) {
            *cell = true;
        }
    }
    occupied
}

/// `/tiab info <x> <y> <z> <n>`: the tick clock, the first bottle's account and
/// the accelerated block entity at `pos`, in one line (the harness readout;
/// upstream has no commands of its own besides `/tiab time`).
///
/// `kind` names the family the line reports; `cook`/`ct` are the first occupied timer and its
/// cooking time, `out` the items the block holds (a furnace's output slot, a campfire's slots) and
/// `lit` the fuel or fire state.
pub(crate) fn info_line(
    host: &mut dyn ServerHost,
    player: u128,
    bottle: ItemKey,
    level: LevelRef,
    pos: [i32; 3],
    sequence: i32,
) -> String {
    let time = first_bottle_slot(host, player, bottle)
        .and_then(|slot| account_in_slot(host, player, slot))
        .unwrap_or(StoredTime::EMPTY);
    let target = target_state(host, level, pos);
    // The block tag the click path reads: 1 when this block is in
    // `#tiab:un_acceleratable` (the info readout makes the tag's membership
    // itself observable, not only its effect on the click).
    let tagged = i32::from(un_acceleratable(host, level, pos));
    let accelerator = accelerator_at(level, pos).map_or_else(
        || "none".to_owned(),
        |accelerator| format!("{}x{}", accelerator.rate, accelerator.remaining),
    );
    let clock = level.day_time(&*host).unwrap_or(-1);
    let settings = settings();
    // One guard for the whole readout: `FAKE_TEXTS` is not reentrant.
    let fake_guard = fake_texts();
    let mut shown: Vec<(u8, String)> = fake_guard
        .iter()
        .filter(|fake| fake.level == level && fake.pos == pos)
        .map(|fake| (fake.slot, format!("{}/{}", fake.shown, fake.color)))
        .collect();
    shown.sort();
    shown.dedup();
    let faketext = shown
        .into_iter()
        .map(|(_, line)| line)
        .collect::<Vec<_>>()
        .join("+");
    let fakes = fake_guard
        .iter()
        .filter(|fake| fake.level == level && fake.pos == pos)
        .count();
    let faces = Face::ALL
        .iter()
        .filter(|face| {
            fake_guard
                .iter()
                .any(|fake| fake.level == level && fake.pos == pos && fake.face == **face)
        })
        .map(|face| face.name())
        .collect::<Vec<_>>()
        .join(",");
    let scales: Vec<[f32; 3]> = fake_guard
        .iter()
        .filter(|fake| fake.level == level && fake.pos == pos)
        .map(|fake| fake.scale)
        .collect();
    let fakescale = crate::runtime::scale_readout(&scales);
    // The anchors in face then line order, so the first entry is the first
    // face line: upstream centres each line by its own padding.
    let mut anchors: Vec<(Face, u8, [f64; 3])> = fake_guard
        .iter()
        .filter(|fake| fake.level == level && fake.pos == pos)
        .map(|fake| (fake.face, fake.slot, fake.anchor))
        .collect();
    anchors.sort_by_key(|(face, slot, _)| (*face, *slot));
    anchors.dedup_by_key(|(face, slot, _)| (*face, *slot));
    let anchors: Vec<[f64; 3]> = anchors.into_iter().map(|(_, _, anchor)| anchor).collect();
    let fakeanchor = crate::runtime::anchor_readout(&anchors);
    drop(fake_guard);
    let sounds = sound_summary();
    format!(
        "tiab {},{},{} n={sequence} t={clock} stored={} total={} tagged={tagged} kind={} cook={} ct={} out={} lit={} cfg_use={} cfg_maxrate={} cfg_ticks={} cfg_maxstored={} acc={accelerator} {sounds} fakes={fakes} faketext={faketext} faces={faces} fakeanchor={fakeanchor} fakescale={fakescale} fakeerr={}",
        pos[0],
        pos[1],
        pos[2],
        time.stored,
        time.total,
        target.kind,
        target.cook,
        target.total,
        target.out,
        target.lit,
        settings.each_use_ticks(),
        settings.max_rate(),
        settings.ticks_const,
        settings.max_stored_time,
        last_fake_refusal()
    )
}

/// What `/tiab info` reports of the block at `pos`: the family and its timers.
struct TargetState {
    /// `furnace`, `campfire` or `none`.
    kind: &'static str,
    /// The cook timer (a furnace's `cooking_time_spent`, a campfire's first occupied slot).
    cook: i32,
    /// The cooking time that timer runs to.
    total: i32,
    /// The items the block holds: a furnace's output slot, a campfire's occupied slots.
    out: u32,
    /// A furnace's `lit_time_remaining`, or a campfire's `lit` state as 1/0.
    lit: i32,
}

/// The state of the block entity at `pos`; `kind = none` when it is not a family this mod drives.
fn target_state(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> TargetState {
    let none = TargetState {
        kind: "none",
        cook: -1,
        total: 0,
        out: 0,
        lit: 0,
    };
    let Some(family) = family_at(host, level, pos) else {
        return none;
    };
    let Some(entity) = host.block_entity(level, pos) else {
        return none;
    };
    let Some(data) = entity.data(&*host) else {
        return none;
    };
    let int = |key: &str| match data.get(&key.into()) {
        Some(Tag::Int(value)) => Some(*value),
        _ => None,
    };
    match family {
        Family::Furnace => TargetState {
            kind: "furnace",
            cook: int("cooking_time_spent").unwrap_or(-1),
            total: int("cooking_total_time").unwrap_or(0),
            out: ItemPlace::BlockEntity {
                level,
                pos,
                side: None,
                slot: 2,
            }
            .amount(host),
            lit: int("lit_time_remaining").unwrap_or(0),
        },
        Family::Campfire => {
            let progress = int_array(&data, "CookingTimes").unwrap_or([0; CAMPFIRE_SLOTS]);
            let total = int_array(&data, "CookingTotalTimes").unwrap_or([0; CAMPFIRE_SLOTS]);
            let occupied = campfire_slots(&data);
            let first = occupied.iter().position(|slot| *slot);
            let out = occupied.iter().filter(|slot| **slot).count() as u32;
            let lit = i32::from(matches!(
                level.block_property(host, pos, "lit").as_deref(),
                Some("true")
            ));
            TargetState {
                kind: "campfire",
                cook: first.map_or(-1, |slot| progress[slot]),
                total: first.map_or(0, |slot| total[slot]),
                out,
                lit,
            }
        }
        Family::RandomTick => TargetState {
            kind: "random",
            cook: -1,
            total: 0,
            out: 0,
            lit: 0,
        },
    }
}

/// The two `%s` halves of a `HH:MM:SS` clock, as the carried lang keys take
/// them.
pub(crate) fn clock_parts(ticks: i32) -> [Text; 3] {
    let clock = StoredTime::clock_text(ticks, settings());
    let mut parts = clock.split(':');
    let mut next = || Text::literal(parts.next().unwrap_or("00").to_owned());
    [next(), next(), next()]
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Upstream's `TimeAcceleratorEntity.tick` runs the target's ticker `rate` times on top
    /// of the engine's own tick, so a rate-1 accelerator owes exactly one extra block tick a
    /// game tick (the first use is the 2x speed the item promises). The in-game leg's E phase
    /// measured 600 block ticks for a 600-tick rate-1 use, which is what this pins.
    #[test]
    fn a_rate_one_accelerator_owes_one_extra_tick() {
        assert_eq!(extra_block_ticks(1), 1);
        assert_eq!(extra_block_ticks(2), 2);
        assert_eq!(fast_forward(10, 200, 100, 0), None);
    }

    #[test]
    fn the_timer_advances_by_the_extra_ticks() {
        assert_eq!(fast_forward(10, 200, 100, 1), Some((11, 99)));
        assert_eq!(fast_forward(10, 200, 100, 63), Some((73, 37)));
    }

    #[test]
    fn the_cook_timer_is_capped_at_its_total() {
        // The timer is written at most at the total, never past it: vanilla's own tick is what
        // completes the cook (`cooking_time_spent >= cooking_total_time`), and a timer written
        // at the total still counts the whole accelerated step. A timer short of it is
        // advanced normally, so at rate 1 no accelerated tick is ever lost.
        assert_eq!(fast_forward(199, 200, 100, 1), Some((200, 99)));
        assert_eq!(fast_forward(199, 200, 100, 63), Some((200, 37)));
        assert_eq!(fast_forward(150, 200, 100, 63), Some((200, 37)));
        assert_eq!(fast_forward(10, 200, 100, 1), Some((11, 99)));
    }

    #[test]
    fn the_fuel_runs_out_at_the_accelerated_rate_and_stops_at_zero() {
        assert_eq!(fast_forward(0, 200, 100, 63), Some((63, 37)));
        assert_eq!(fast_forward(0, 200, 10, 63), Some((63, 0)));
    }

    #[test]
    fn an_unlit_or_unmeasured_furnace_is_left_alone() {
        // The engine lights the furnace and burns its fuel on its own tick.
        assert_eq!(fast_forward(10, 200, 0, 63), None);
        assert_eq!(fast_forward(10, 0, 100, 63), None);
        assert_eq!(fast_forward(10, 1, 100, 63), None);
    }

    /// The sound counts are lifetime, not a window: more dispatches than any
    /// window keeps still count, and the last pitch is the newest. (A first
    /// hosted run counted a capped ring and its delta saturated at 4/4, so the
    /// upgrade assertion read 0 new sounds; this pins the corrected readout.)
    #[test]
    fn the_sound_counts_are_lifetime_and_the_last_pitch_is_newest() {
        assert_eq!(SoundLog::default().summary(), "sndn=0/0 snds=- sndc=-");
        let mut log = SoundLog::default();
        for step in 0..12 {
            let pitch = 0.5 + step as f32;
            log.record(true, pitch, [f64::from(step), 0.0, 0.0]);
            log.record(false, pitch, [f64::from(step), 0.0, 0.0]);
        }
        assert_eq!(log.server_count, 12);
        assert_eq!(log.client_count, 12);
        assert_eq!(
            log.summary(),
            "sndn=12/12 snds=11.500000@11.0,0.0,0.0 sndc=11.500000"
        );
    }
}
