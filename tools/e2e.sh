#!/usr/bin/env bash
# In-game check for Time in a Bottle: the bottle stores ticks and spends them
# accelerating a block entity by exactly the ticks spent.
#
# Every mod command is typed with `ctl chat "/cmd"` because `ctl command` runs
# the console path and bypasses the native `perform_command` hook.
#
# The End, in the void at x=200. Three furnaces stand on the stone floor with 64
# iron ore and 64 coal each, so all cook for the whole run:
#   A at z=0, the survival target;
#   B at z=4, the untouched furnace control;
#   C at z=8, the creative target.
# Two lit campfires with one potato each boil at z=10 (the accelerated one) and
# z=12 (the untouched control): the second accelerated family.
#
# `/tiab info <x> <y> <z>` prints one atomic line: the game clock, the first
# bottle's stored/total account and the target's family, timers, items and (for
# a furnace) fuel. One line with the clock makes every assertion exact — the
# bottle gains 20 stored ticks at the end of every second (`TiabMod`), so
#   spent = 20 * (floor(t1/20) - floor(t0/20)) - (stored1 - stored0)
# and a furnace's "total cooked" is `out * 200 + cook`, so against the control
# furnace its extra block ticks are exact to the tick. A campfire's `cook` is
# the first occupied slot's `CookingTimes` entry, which rises once a game tick
# and once more per accelerated tick, so against the control campfire the extra
# block ticks are exact to the tick there too.
#
# Default run:
#  A  the bottle registers; an unknown tiab id is refused; the three furnaces cook;
#  B  carrying the bottle stores exactly one tick a game tick (20 a second);
#  C  creative mode pays nothing (upstream's `canUse`): an unfilled bottle runs
#     its 600-tick budget (a completed cook can lose one accelerated tick,
#     notes.md §5), and the account does not change;
#  D  in survival an unfilled bottle pays for nothing (no account change, no
#     acceleration);
#  E  a bottle with 600+ stored ticks pays exactly 600 for one use, which runs
#     its 600-tick budget; a second click at the remainder does not upgrade;
#  F  two uses from 1,200 stored ticks cost exactly 1,200 and run at rate 2; a
#     third click cannot reach rate 4;
#  L  the server config drives the four ITiabConfig values: a use costs and runs
#     600 at the defaults, 200 after each_use_duration is reloaded to 10, and the
#     ceiling and cap readouts follow max_rate_multi/max_stored_time; restoring
#     the file brings 600 back (the default-values control is phase L's first use);
#  G  a campfire is a target too: one paid use makes its potato's timer run at
#     two game ticks a tick, the control campfire runs at one, the accelerated
#     potato finishes and drops as a baked potato while the control is still raw;
#  H  the carried shaped recipe crafts exactly one bottle in a real crafting
#     table and consumes every ingredient (controls: no clock, clock alone);
#  M  #tiab:un_acceleratable refuses the click: the tagged grass block starts
#     no accelerator while the untagged dirt control starts one.
#  N  a use plays upstream's note-block harp at the clicked block, its pitch the
#     note table's entry for the new rate (0.707107 at rate 1, 0.793701 at rate
#     2), and a refused click plays none; the mod listens to the level's own
#     play_level_sound_at_position dispatch and `/tiab info` reports it.
#  O  a bottle carried only in the off hand is the account: it stores ticks and
#     `/tiab time add @s 5` reaches it; the main-inventory bottle still wins
#     when both exist (the off hand is the fallback, as findTiabItem reads the
#     main inventory first);
#  P  the furnace family's other two ids: a smoker and a blast furnace read as
#     kind=furnace with their own cooking time (the recipe's 200 over the
#     block's fast-cooking 2x speed = 100, while the plain furnace is 200), and
#     the bottle's delivered block ticks advance their cook on top of the game
#     ticks, against an untouched control of the same block.
#  Q  the fast-cooking ids' fuel burn is one lit tick per tick: a fresh coal
#     buys ~800 lit ticks in a smoker and ~1600 in a plain furnace (the 2x is
#     the fuel's burn-time provider at light-up, not a two-per-tick burn), and
#     an accelerated smoker's lit falls by exactly the game ticks it lived plus
#     the accelerated ticks delivered, its untouched control by its own ticks.
#  R  the campfire family's second id: a soul campfire reads kind=campfire,
#     ct=600, and over a window its first CookingTimes slot advances by exactly
#     the game ticks plus the delivered accelerated ticks while an untouched
#     soul campfire advances by its own ticks.
#  S  the unlit campfire's cooldown: a lit campfire cooks its potato past 300,
#     then lit=false is set and the bottle clicked on it; over a window its first
#     CookingTimes slot falls by exactly twice the game ticks plus the delivered
#     accelerated ticks (its own cooldown and the accelerator each take two a
#     tick), while an untouched unlit control falls by twice its own ticks.
#  T  the fuel boundary inside one accelerated step: a furnace accelerated to
#     rate 8 with its coal taken out and one lit tick merged in delivers no
#     accelerated ticks once that tick burns out (the cook falls two a game tick,
#     the unlit furnace's own cooldown) while the accelerator's budget keeps
#     falling, and a fuelled control furnace without an accelerator relights
#     from its coal and cooks one a tick.
#  U  /tiab time remove is asserted for itself (every other phase used it only
#     as a 9999-tick reset): with a bottle holding 200+ stored ticks one remove
#     of 5 s takes exactly 100, leaves total untouched and answers "Removed 5
#     seconds"; with no bottle carried the command answers upstream's refusal
#     line.
#  V  a remove larger than the balance clamps at zero: a fresh bottle holding
#     under one second (stored < 20, read just after a boundary) is emptied by
#     a 5 s remove, so the next read is exactly the ticks re-stored since the
#     first one (never negative), total moves by that accrual alone, and the
#     reply still says "Removed 5 seconds".
#  W  the /tiab time refusal branches: a non-acting target answers "Only the
#     acting player can be targeted at this pin" and a non-integer second
#     "Seconds must be a whole number", neither touching the account; a
#     level-0 player (a second world opened WITHOUT commands: the singleplayer
#     owner is level 4 while Allow Commands is on, and deop does not lower
#     that) is refused with "You do not have permission to use this command"
#     and the account moves by its accrual alone.
#  X  the /tiab info reach refusal: 10 blocks from a furnace a level-0 player's
#     read answers the denial line and prints no readout, the same block reads
#     once they step within reach, and back in the commands world an operator
#     reads it from 10 blocks (the permission bypass, not reach);
#  Y  the /tiab info argument parse refusal: a non-integer coordinate and a
#     non-integer n each answer "tiab info needs x y z n" with no readout,
#     then a well-formed read of the same block still prints one; the
#     five-word form (no n) is the command tree's answer, recorded;
#  Z  the carried lang files render in game: with the client language es_es
#     the tooltip's own two translation keys render as the carried Spanish
#     templates (a chat component resolves through the same client language
#     manager the tooltip uses), en_us renders the English ones, and the
#     bottle's hovered tooltip is captured in the inventory in both languages;
#  AA the carried creative tab registers and lists the bottle: in the creative
#     inventory the mod tab is the first tab of page 1, reached with the page
#     button; its display slots hold exactly tiab:time_in_a_bottle and nothing
#     else, and the frame shows the carried es_es title over it. The screen
#     draws tabs as sprites, not labelled widgets, so this is the parsed route;
#  AB the creative search tab finds the bottle by its English name: the content
#     loader joins every mod item to the search tab's items and lines
#     (`mod_content.rs::creative_tabs`), so typing "Time in a Bottle" into the
#     focused box (the search tab is column 6 of the top row, on every page)
#     shows exactly tiab:time_in_a_bottle in the display slots; selecting
#     another tab clears the box (`Creative::select`) and the whole list
#     returns, and a non-matching query shows nothing;
#  AC the two-player target: the host opens its world to LAN and a second game
#     instance joins as Guest carrying a bottle. The guest's own
#     `/tiab time add @s 5` answers "Added 5 seconds" and its account rises by
#     exactly 100 plus the end-of-second accrual; the host's
#     `/tiab time add Guest 5` answers "Only the acting player can be targeted
#     at this pin" and the guest's account moves by its accrual alone; and the
#     guest client's own bottle component carries the added ticks (the write
#     reaching the guest's client, §Deviations 13).
#  AD the guest's own bottle use: the same guest, beside the arena furnace and
#     carrying a bottle with 600+ ticks, selects the bottle and right-clicks
#     the furnace. Both sockets read the one rate-1 accelerator (the guest's
#     `acc=1x…` and the host's agree), the guest's account falls by exactly
#     600 plus its accrual, and the host's own bottle pays nothing.
#  AE the guest's upgrade of a running accelerator: the host starts a rate-1
#     accelerator on the arena furnace, then the guest clicks the same furnace
#     with its own bottle. Both sockets read the one rate-2 accelerator (the
#     guest's `acc=2x…` and the host's agree), the guest's account falls by
#     exactly 600 (the rate-2 upgrade cost) plus its accrual, and the host's
#     bottle pays nothing.
#  AF the rate ceiling's refusal branch: eight clicks on the arena furnace walk
#     the rate 1, 2, …, 128, and a ninth click at 128 answers SUCCESS without
#     charging, without playing the use sound and without changing the
#     accelerator: it stays 128x, its remaining falls by the elapsed game ticks
#     only, and the account moves by its accrual alone.
#  AG the ceiling under a reloaded config: with max_rate_multi = 7 (the ceiling
#     64, proved by /tiab info's cfg_maxrate) seven clicks walk the arena
#     furnace 1x..64x, and an eighth click at 64 answers SUCCESS without
#     charging, without playing the use sound and without changing the
#     accelerator: it stays 64x, its remaining falls by the elapsed game ticks
#     only, and the account moves by its accrual alone. The reloaded value, not
#     the 128 constant, is what refuses; the defaults are restored after.
#  AH the stored-time cap under a reloaded config: with max_stored_time = 5000
#     (ticks_const = 20, proved by /tiab info's cfg_maxstored) a carried bottle
#     driven past the cap by /tiab time add (clamped to 250 s = 5,000 ticks)
#     reads stored exactly 5,000, and over the next accrued seconds stored
#     stays 5,000 while total keeps rising; the pre-reload readout is the
#     control (cap 622,080,000). The defaults are restored after.
#  AI a malformed config keeps the last good settings: with each_use_duration =
#     10 live (cfg_use=200, a use costing and running exactly 200) writing
#     each_use_duration = notanumber leaves cfg_use=200 and the next use costs
#     and runs 200 again; restoring the file reads the 600 default back
#     (§Deviations 4's residue).
#  AK a config reload does not retune a running accelerator (§Deviations 4's
#     other half): a running rate-1 accelerator stays rate 1 across a live
#     reload to each_use_duration = 10 / max_rate_multi = 7, its remaining
#     falling by exactly the elapsed game ticks and its cook still advancing by
#     the delivered ticks, while a fresh use starts at the reloaded 200-tick
#     budget and costs exactly 200.
#  AL the tag veto on a running accelerator (tagged_target's level_tick_post
#     call site): running accelerators on untagged dirt blocks read acc=none
#     with no floating text once the tag's chest replaces one block and the
#     tag's grass block (the same random-tick family as the dirt) replaces
#     another, while the third untagged block's accelerator keeps running; the
#     veto holds over a second window.
#  AM the off-hand click: the main hand holds a non-bottle item and the bottle
#     sits in the off hand; a sneaking click on the furnace (both hands full, so
#     the block's own use is skipped and the off-hand pass of startUseItem
#     reaches right_click_block) starts the accelerator and pays exactly 600
#     from the off-hand bottle while the main-hand stack stays untouched.
#  AN the accelerator across a chunk unload: with a paid rate-1 accelerator
#     running on a furnace, the player is walked far enough that the furnace's
#     chunk unloads (ctl block answers loaded=false), waits 100 ticks there and
#     comes back (loaded=true). The accelerator must still read 1x: its
#     remaining fell only by the ticks it lived while the chunk was loaded (the
#     unloaded span, measured from the game clock on both sides, is exactly
#     what it must not have spent), and its cook advanced by the delivered
#     ticks. A second loaded window reads the exact one-tick-a-tick fall.
#  AO multi-record persistence: the level attachment is a list, but only one
#     saved accelerator had ever been read back in game (J). Two furnaces run at
#     once at different rates (one click = 1x, two = 2x) with different
#     remainings, a third stays untouched; after a quit and a relaunch of the
#     same world each resumes its own rate and its own remaining (no reset, no
#     swap), the control has none, and over 60 more ticks each remaining falls
#     exactly one a tick (rate 2 delivers two block ticks a game tick; its
#     remaining still falls one).
#
# The mod is one SDK package (`tiab.hmod`: the item, its assets/data and the
# code), so the game must be a launcher-built one that carries it — there is no
# `--dev-mod content` any more, and the old EMBEDDED/CONTROL legs (a separate
# content mod and a bundle-embedded copy) retired with the `.hnmod` format.
# Point `GAME=` at the launcher-built `horizon-client` of an instance with
# `tiab.hmod` installed; see notes.md, "Migration to the SDK format".
#
# SELFTEST=1 flips L's reloaded use-budget assertion by one tick (it must FAIL),
# proving the config family's leg can fail, and G's exhaustion assertion, which
# runs after L in the same leg; SELFTEST=2 flips E's 600 to 601; SELFTEST=3
# flips I's decay assertion (it must FAIL); SELFTEST=4 flips J's restart
# assertion to a fresh-600 budget (it must FAIL); SELFTEST=5 flips K's
# rate-line expectation (and then its parsed remaining) by one step (it must
# FAIL); SELFTEST=6 flips M's tagged-click refusal (it must FAIL); SELFTEST=7
# flips N's second-note expectation to the first note (it must FAIL);
# SELFTEST=8 flips K's six-face list to five faces (it must FAIL);
# SELFTEST=9 flips O's off-hand add expectation by one tick (it must FAIL);
# SELFTEST=10 flips K's text scale to 0.03 (it must FAIL);
# SELFTEST=11 flips K's seconds-line anchor to the two-character padding (it must FAIL);
# SELFTEST=12 flips P's smoker cooking time by one tick (it must FAIL);
# SELFTEST=13 flips Q's fast-cooker lit factor to two per delivered tick (it must FAIL);
# SELFTEST=14 flips R's accelerated soul-campfire advance by one tick (it must FAIL);
# SELFTEST=15 flips S's unlit cooling factor from two a tick to one (it must FAIL);
# SELFTEST=16 expects T's post-boundary cook to keep advancing at the rate (it must FAIL);
# SELFTEST=17 expects U's remove to have taken 101 ticks (it must FAIL);
# SELFTEST=18 expects V's post-remove residual one tick high (it must FAIL);
# SELFTEST=19 expects W's refused add to have landed 100 ticks (it must FAIL);
# SELFTEST=20 expects X's far read to have printed a readout (it must FAIL);
# SELFTEST=21 expects Y's malformed read to have printed a readout (it must FAIL);
# SELFTEST=22 expects the es_es render in English (it must FAIL);
# SELFTEST=23 expects the creative tab empty (it must FAIL);
# SELFTEST=24 expects the name search empty (it must FAIL);
# SELFTEST=25 expects the LAN guest's own add to have landed one tick more (it must FAIL).
# SELFTEST=26 expects the LAN guest's own use to have cost one tick more (it must FAIL);
# SELFTEST=27 expects the LAN guest's upgrade to have cost one tick more (it must FAIL);
# SELFTEST=28 expects the ninth click at the 128x ceiling to have reached 256x (it must FAIL).
# SELFTEST=29 expects the eighth click at the reloaded 64x ceiling to have reached 128x (it must FAIL).
# SELFTEST=30 expects the reloaded 5,000-tick cap to have let the accrual through (it must FAIL).
# SELFTEST=31 expects a malformed config to reset the use budget to the 600 default (it must FAIL);
# SELFTEST=33 expects the running accelerator to be re-rated to 2x by the config reload (it must FAIL).
# SELFTEST=34 expects the tag veto to leave a running accelerator on the chest alive (it must FAIL).
# SELFTEST=35 expects the off-hand click to have paid from the main hand (it must FAIL).
# SELFTEST=36 expects the unloaded window to have spent the accelerator's ticks too (it must FAIL).
# SELFTEST=37 expects the second saved accelerator to come back at rate 1 (reset) (it must FAIL).
set -Eeuo pipefail
export LC_ALL=C
[ -z "${TIAB_DEBUG:-}" ] || set -x

CLONE=${CLONE:-$(cd "$(dirname "$0")/../../.." && pwd)}
PORT=${PORT:-$CLONE}
# Hosted layout: the repo root IS the port root, so the campaign-layout
# candidate above names no manifest (run 49642690207 died at phase H on
# $PORT/tools/recipe_check.py); fall back to this script's own port root.
[ -f "$PORT/horizon-mod.toml" ] || PORT=$(cd "$(dirname "$0")/.." && pwd)
# The control client and the game must be the same build: point both at the
# instance the launcher built (its game carries `tiab.hmod`, its ctl speaks the
# same protocol). Neither the SDK layout nor the retired `.hnmod` leg leaves one
# under the port, so the defaults are the shared pair of the *previous* pin only
# as a fallback for the ctl; the game has no default.
PIN_BIN=$CLONE/ports/_shared/bin/horizon-7ec3f5b
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/tiab-e2e.sock}
# The guest's own control socket: the two-player phase launches a second game
# instance and drives it on this one (the hosted workflow env exports GSOCK).
GSOCK=${GSOCK:-/tmp/opencode/tiab-e2e-guest.sock}
SELFTEST=${SELFTEST:-0}
KEEP=${KEEP:-0}
WORLD=TiabE2E
# The second world the permission branch opens: a new world WITHOUT commands,
# where the singleplayer owner reads as permission level 0.
WORLD_PERM=TiabPermE2E
# Where the arena stands: the End's void, far from the central island.
X0=200
AX=$((X0 + 2))
BX=$((X0 + 2))
BZ=4
CX=$((X0 + 2))
CZ=8
# The two campfires: the accelerated one and its control.
GCZ=10
HCZ=12
# The two soul campfires (the same family's second id): accelerated and control.
RCZ=7
RHCZ=9
# The two campfires for the unlit cooldown: accelerated and control.
SCZ=13
SHCZ=14
ORE=64
COAL=64
USE_TICKS=600

command -v jq >/dev/null || { echo "missing jq (every assertion parses a ctl reply)" >&2; exit 1; }
[ -n "$GAME" ] || {
    echo "set GAME= to the launcher-built horizon-client of an instance with tiab.hmod installed" >&2
    echo "EXIT:2"
    exit 2
}
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
# The control client has no per-port build in the SDK layout: use the shared one
# (`ports/tools/shared-bin.sh env`), or pass CTL= from the same build as GAME.
"$CTL" --help >/dev/null 2>&1 || { echo "missing horizon-ctl: $CTL (pass CTL=)" >&2; exit 1; }

mkdir -p /tmp/opencode
SCRATCH=$(mktemp -d /tmp/opencode/tiab-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
# The LAN guest's socket: a second game instance joined to the host's world.
gctl() { "$CTL" --socket "$GSOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() {
    echo "FAIL: $*" >&2
    ctl logs --lines 60 >&2 || true
    if [ -S "${GSOCK:-}" ]; then gctl logs --lines 40 >&2 || true; fi
    # Repeat the verdict after the dump: check-slice.py reads a log's tail
    # for its PASS/FAIL line, and 60 dump lines would bury the first one.
    echo "FAIL: $*" >&2
    exit 1
}
on_error() { echo "FAIL: line $1: '$2' exited $?" >&2; ctl logs --lines 40 >&2 || true; }
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

cleanup() {
    local status=$?
    if [ -S "${GSOCK:-}" ]; then gctl quit >/dev/null 2>&1 || true; fi
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    # Last line of every run: `check-e2e-logs.py` reads it as the verdict.
    echo "EXIT:$status"
}
trap cleanup EXIT

launch() { # launch [WORLD] [survival]
    local world=${1:-$WORLD} mode=${2:-creative}
    rm -f "$SOCK"
    cd "$SCRATCH"
    # `--offscreen`, not `--headless`: `click-slot` (the recipe phase) answers
    # "no renderer yet" on a headless game, because it clicks the drawn screen.
    # An offscreen window draws without showing one.
    # `--creative` is left out for the second world: a new world's Allow
    # Commands follows it (title/create_world.rs commands()), and the
    # permission branch needs a player below level 2.
    local args=(--game "$GAME" --world "$world" --seed 20261105)
    if [ "$mode" = creative ]; then
        args+=(--creative)
    fi
    args+=(--offscreen --wait --resources "$RES")
    "$CTL" --socket "$SOCK" launch "${args[@]}" >/dev/null
    ctl wait-ready 120
    ctl wait 40
}

block_name() { ctl block "$1" "$2" "$3" | jq -r '.block // empty'; }
block_prop() { # block_prop X Y Z prop
    ctl block "$1" "$2" "$3" | jq -r '.state' | grep -o "$4=[a-z0-9_]*" | cut -d= -f2 || true
}

# The End's void at X0: a stone floor and clear air above it.
arena() {
    ctl command "execute in minecraft:the_end run tp @s $X0.5 104 0.5" >/dev/null
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5 >/dev/null
        if [ "$(ctl block "$X0" 100 0 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the End arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 100 -14 $((X0 + 4)) 100 14 minecraft:stone" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 101 -14 $((X0 + 4)) 108 14 minecraft:air" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5" >/dev/null
    ctl wait 20
    [ "$(block_name "$X0" 100 0)" = "minecraft:stone" ] || fail "the arena floor is not stone"
    [ "$(block_name "$X0" 101 0)" = "minecraft:air" ] || fail "the arena air above the floor is not air"
}

# `/tiab info X Y Z`: one line with the clock, the bottle's account and the
# target. Fills "<P>_T", "<P>_STORED", "<P>_TOTAL", "<P>_KIND", "<P>_COOK",
# "<P>_CT" (the cooking time), "<P>_OUT", "<P>_LIT", "<P>_ACC".
LAST_T=-1
INFO_SEQ=0
info() { # info X Y Z PREFIX [runner]
    local x=$1 y=$2 z=$3 prefix=$4 runner=${5:-ctl} line t tries=0
    INFO_SEQ=$((INFO_SEQ + 1))
    while :; do
        # Every request carries its own sequence number, so a stale reply can
        # never be mistaken for this one; resend while it is missing.
        $runner chat "/tiab info $x $y $z $INFO_SEQ" >/dev/null
        $runner wait 3 >/dev/null
        line=$($runner messages 20 | jq -r '.chat[]' | grep "^tiab $x,$y,$z n=$INFO_SEQ " | tail -1 || true)
        if [ -z "$line" ]; then
            line=$($runner logs --lines 200 2>/dev/null \
                | sed -n 's/.*\[CHAT\] \(tiab [0-9]*,[0-9]*,[0-9]* n=[0-9]* .*acc=[a-z0-9x]*\).*/\1/p' \
                | grep "^tiab $x,$y,$z n=$INFO_SEQ " | tail -1 || true)
        fi
        if [ -n "$line" ]; then
            t=$(sed -n 's/.* t=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
            if [ -n "$t" ] && [ "$t" -gt "$LAST_T" ]; then break; fi
        fi
        tries=$((tries + 1))
        [ "$tries" -lt 10 ] || fail "no /tiab info reply for $x,$y,$z (sequence $INFO_SEQ, last: ${line:-none})"
        $runner wait 3 >/dev/null
    done
    LAST_T=$t
    local stored total kind cook ct out lit acc fakes faketext faces fakescale fakeanchor fakeerr tagged sndn snds sndc
    stored=$(sed -n 's/.* stored=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    total=$(sed -n 's/.* total=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    tagged=$(sed -n 's/.* tagged=\([01]\) .*/\1/p' <<<"$line")
    kind=$(sed -n 's/.* kind=\([a-z]*\) .*/\1/p' <<<"$line")
    cook=$(sed -n 's/.* cook=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    ct=$(sed -n 's/.* ct=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    out=$(sed -n 's/.* out=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    lit=$(sed -n 's/.* lit=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
    acc=$(sed -n 's/.* acc=\([a-z0-9x]*\).*/\1/p' <<<"$line")
    sndn=$(sed -n 's/.* sndn=\([0-9][0-9]*\/[0-9][0-9]*\) .*/\1/p' <<<"$line")
    snds=$(sed -n 's/.* snds=\([^ ]*\) .*/\1/p' <<<"$line")
    sndc=$(sed -n 's/.* sndc=\([^ ]*\) .*/\1/p' <<<"$line")
    fakes=$(sed -n 's/.* fakes=\([0-9][0-9]*\) .*/\1/p' <<<"$line")
    faketext=$(sed -n 's/.* faketext=\([^ ]*\) .*/\1/p' <<<"$line")
    faces=$(sed -n 's/.* faces=\([a-z,]*\) .*/\1/p' <<<"$line")
    fakescale=$(sed -n 's/.* fakescale=\([^ ]*\) .*/\1/p' <<<"$line")
    fakeanchor=$(sed -n 's/.* fakeanchor=\([^ ]*\) .*/\1/p' <<<"$line")
    cfg_use=$(sed -n 's/.* cfg_use=\([0-9][0-9]*\) .*/\1/p' <<<"$line")
    cfg_maxrate=$(sed -n 's/.* cfg_maxrate=\([0-9][0-9]*\) .*/\1/p' <<<"$line")
    cfg_ticks=$(sed -n 's/.* cfg_ticks=\([0-9][0-9]*\) .*/\1/p' <<<"$line")
    cfg_maxstored=$(sed -n 's/.* cfg_maxstored=\([0-9][0-9]*\) .*/\1/p' <<<"$line")
    fakeerr=$(sed -n 's/.* fakeerr=\(.*\)$/\1/p' <<<"$line")
    [ -n "$stored" ] && [ -n "$total" ] && [ -n "$kind" ] && [ -n "$cook" ] && [ -n "$ct" ] \
        && [ -n "$out" ] && [ -n "$lit" ] && [ -n "$acc" ] && [ -n "$cfg_use" ] \
        && [ -n "$tagged" ] && [ -n "$sndn" ] && [ -n "$snds" ] && [ -n "$sndc" ] \
        || fail "the info line did not parse: $line"
    printf -v "${prefix}_T" '%s' "$t"
    printf -v "${prefix}_SNDN" '%s' "$sndn"
    printf -v "${prefix}_SNDS" '%s' "$snds"
    printf -v "${prefix}_SNDC" '%s' "$sndc"
    printf -v "${prefix}_STORED" '%s' "$stored"
    printf -v "${prefix}_TOTAL" '%s' "$total"
    printf -v "${prefix}_TAGGED" '%s' "$tagged"
    printf -v "${prefix}_KIND" '%s' "$kind"
    printf -v "${prefix}_COOK" '%s' "$cook"
    printf -v "${prefix}_CT" '%s' "$ct"
    printf -v "${prefix}_OUT" '%s' "$out"
    printf -v "${prefix}_LIT" '%s' "$lit"
    printf -v "${prefix}_LINE" '%s' "$line"
    printf -v "${prefix}_FAKES" '%s' "${fakes:-0}"
    printf -v "${prefix}_FAKETEXT" '%s' "$faketext"
    printf -v "${prefix}_FACES" '%s' "$faces"
    printf -v "${prefix}_FAKESCALE" '%s' "$fakescale"
    printf -v "${prefix}_FAKEANCHOR" '%s' "$fakeanchor"
    printf -v "${prefix}_FAKEERR" '%s' "$fakeerr"
    printf -v "${prefix}_CFG_USE" '%s' "$cfg_use"
    printf -v "${prefix}_CFG_MAXRATE" '%s' "$cfg_maxrate"
    printf -v "${prefix}_CFG_TICKS" '%s' "$cfg_ticks"
    printf -v "${prefix}_CFG_MAXSTORED" '%s' "$cfg_maxstored"
    # `acc=RESTxREMAINING`, or `none`: the accelerator at this position.
    if [ "$acc" = none ]; then
        printf -v "${prefix}_RATE" '%s' -1
        printf -v "${prefix}_REM" '%s' 0
    else
        printf -v "${prefix}_RATE" '%s' "${acc%x*}"
        printf -v "${prefix}_REM" '%s' "${acc#*x}"
    fi
    echo "  $line" >&2
}

# One parsed field of an info snapshot: `field PREFIX NAME` is `${PREFIX_NAME}`
# (indirect, so a phase proof can be one function run for several blocks).
field() { # field PREFIX NAME
    local name="${1}_${2}"
    printf '%s' "${!name}"
}

# The stored ticks the bottle paid between two reads: the account gains 20 at
# the end of every second and loses only what a use costs.
spent_between() { # spent_between S0 T0 S1 T1
    # A command is handled before the tick's level pass, so a read at t sees the
    # state before that tick's end-of-second step: count the steps in [t0, t1).
    echo $(( 20 * ((($4 - 1) / 20) - (($2 - 1) / 20)) - ($3 - $1) ))
}

# A furnace's total cooked ticks, from an info snapshot.
cooked() { # cooked PREFIX
    local prefix=$1
    echo $(( ${prefix}_OUT * 200 + ${prefix}_COOK ))
}

# The extra block ticks a furnace got beyond the game clock, against B:
# extra PREFIX0 PREFIX1 B0 B1
extra_ticks() {
    local a0=$1 a1=$2 b0=$3 b1=$4
    echo $(( ($(cooked "$a1") - $(cooked "$a0") - (${a1}_T - ${a0}_T))
           - ($(cooked "$b1") - $(cooked "$b0") - (${b1}_T - ${b0}_T)) ))
}

place_furnace() { # place_furnace X Y Z
    ctl command "execute in minecraft:the_end run setblock $1 $2 $3 minecraft:furnace" >/dev/null
    ctl wait 4 >/dev/null
    [ "$(block_name "$1" "$2" "$3")" = "minecraft:furnace" ] || fail "no furnace at $1,$2,$3"
    ctl container "$1" "$2" "$3" minecraft:iron_ore "$ORE" >/dev/null
    ctl wait 2 >/dev/null
    ctl container "$1" "$2" "$3" minecraft:coal "$COAL" >/dev/null
    ctl wait 4 >/dev/null
}

# Put ITEM in the hotbar and select it: `select` only looks at the hotbar, and a
# `give` into a cleared inventory lands there. (The inventory screen is not used:
# `ctl screen` hangs at this pin, `ctl menu` lists an incomplete inventory.)
hold() { # hold ITEM
    ctl select "$1" >/dev/null 2>&1 || fail "$1 is not in the hotbar; give it after clear @s"
}

# Hold the bottle and right-click the furnace's west face (the player teleports
# beside it). `ctl use-item` is a player right-click, so the native
# `right_click_block` hook hears it.
use_on() { # use_on X Y Z [FACE]
    ctl command "execute in minecraft:the_end run tp @s $(($1 - 1)).5 $2 $(($3)).5" >/dev/null
    ctl wait 2 >/dev/null
    hold tiab:time_in_a_bottle
    ctl wait 2 >/dev/null
    ctl look-at-block "$1" "$2" "$3" "${4:-west}" >/dev/null
    ctl wait 2 >/dev/null
    ctl use-item >/dev/null
    ctl wait 2 >/dev/null
}

# Put one ITEM on the block at X Y Z with a player right-click (a campfire's own
# `use` places food). The aim is the block's top face: a campfire is 7/16 high, so
# a standing player's eye is above its side faces and `look-at-block <x y z> west`
# answers "no face of block … is visible from here".
put_food() { # put_food X Y Z ITEM
    ctl command "execute in minecraft:the_end run tp @s $(($1 - 1)).5 $2 $(($3)).5" >/dev/null
    ctl wait 2 >/dev/null
    hold "$4"
    ctl wait 2 >/dev/null
    ctl look-at-block "$1" "$2" "$3" up >/dev/null
    ctl wait 2 >/dev/null
    ctl use-item >/dev/null
    ctl wait 3 >/dev/null
}

# The furnace family's other two ids, driven exactly like the furnace: the
# readout names the family (kind=furnace) and the block's own cooking time, and
# over a window the cook advances by the game ticks it lived plus the
# accelerated ticks the accelerator delivered, against an untouched control.
#
# Their cooking time is the recipe's 200 over the block's fast-cooking speed:
# `minecraft:block/fast_cooking` is true for a smoker and a blast furnace, and
# `cooking/speed_default` then resolves to `cooking/fast_speed_multiplier` 2.0
# (the pinned data), so `cooking_total_time` = 100 there and 200 on a plain
# furnace (phase A). A furnace's "total cooked" is `out * ct + cook` for every
# id of the family, which makes the comparison exact to the tick.
#
# The accelerated timer can lose up to one accelerated tick per completed cook
# (the fast-forward writes at most at the cooking time and the block's own tick
# then discards its increment; notes.md §5), so the advance is bounded below by
# the delivered ticks minus one per cook, exactly as phase E bounds it.
prove_fast_cooker() { # prove_fast_cooker LABEL X Y Z CTRL_Z BLOCK INPUT SELFTEST_ID
    local label=$1 x=$2 y=$3 z=$4 cz=$5 block=$6 input=$7 invert=$8
    local p0=${label}0 p2=${label}2 p3=${label}3 c0=${label}c0 c3=${label}c3
    local expect_ct=100 verdict="" ct elapsed delivered acc ctl_adv ctl_elapsed cooks loss
    ctl command "execute in minecraft:the_end run setblock $x $y $z $block" >/dev/null
    ctl command "execute in minecraft:the_end run setblock $x $y $cz $block" >/dev/null
    ctl wait 4 >/dev/null
    [ "$(block_name "$x" "$y" "$z")" = "$block" ] || fail "no $block at $x,$y,$z"
    [ "$(block_name "$x" "$y" "$cz")" = "$block" ] || fail "no control $block at $x,$y,$cz"
    ctl container "$x" "$y" "$z" "$input" 64 >/dev/null
    ctl container "$x" "$y" "$cz" "$input" 64 >/dev/null
    ctl wait 2 >/dev/null
    ctl container "$x" "$y" "$z" minecraft:coal 64 >/dev/null
    ctl container "$x" "$y" "$cz" minecraft:coal 64 >/dev/null
    ctl wait 6 >/dev/null
    # /tiab info needs reach: stand beside the block before reading it.
    ctl command "execute in minecraft:the_end run tp @s $(($x - 1)).5 $y $(($z)).5" >/dev/null
    ctl wait 2 >/dev/null
    info "$x" "$y" "$z" "$p0"
    info "$x" "$y" "$cz" "$c0"
    [ "$(field "$p0" KIND)" = furnace ] \
        || fail "the readout calls the $block '$(field "$p0" KIND)', expected furnace (the furnace family's id branch)"
    [ "$(field "$c0" KIND)" = furnace ] || fail "the readout calls the control $block '$(field "$c0" KIND)'"
    [ "$(field "$p0" COOK)" -ge 0 ] || fail "the $block is not cooking (cook $(field "$p0" COOK): $(field "$p0" LINE))"
    [ "$(field "$p0" LIT)" -gt 0 ] || fail "the $block is not lit (lit $(field "$p0" LIT): $(field "$p0" LINE))"
    [ "$(field "$c0" RATE)" = -1 ] || fail "the control $block already carries an accelerator ($(field "$c0" LINE))"
    if [ "$invert" != 0 ] && [ "$SELFTEST" = "$invert" ]; then
        expect_ct=$((expect_ct + 1))
        verdict=" (selftest: must fail)"
        echo "  (selftest: expecting the $block cooking time $expect_ct)"
    fi
    [ "$(field "$p0" CT)" = "$expect_ct" ] \
        || fail "the $block's cooking time is $(field "$p0" CT), expected $expect_ct (the recipe's 200 over the fast-cooking 2x speed)$verdict"
    use_on "$x" "$y" "$z"
    [ "$(ctl state | jq -r '.screen')" = "playing" ] || fail "the $block menu opened on a claimed use"
    info "$x" "$y" "$z" "$p2"
    [ "$(field "$p2" RATE)" = 1 ] || fail "the $block use started at rate $(field "$p2" RATE), expected 1"
    [ "$(field "$p2" REM)" -gt 0 ] || fail "no accelerator on the $block after the use ($(field "$p2" LINE))"
    ctl wait 10 >/dev/null
    info "$x" "$y" "$z" "$p3"
    info "$x" "$y" "$cz" "$c3"
    ct=$(field "$p0" CT)
    [ "$(field "$p3" CT)" = "$ct" ] || fail "the $block's cooking time changed mid-window ($ct -> $(field "$p3" CT))"
    elapsed=$(( $(field "$p3" T) - $(field "$p2" T) ))
    delivered=$(( $(field "$p2" REM) - $(field "$p3" REM) ))
    acc=$(( ($(field "$p3" OUT) - $(field "$p2" OUT)) * ct + $(field "$p3" COOK) - $(field "$p2" COOK) ))
    ctl_adv=$(( ($(field "$c3" OUT) - $(field "$c0" OUT)) * ct + $(field "$c3" COOK) - $(field "$c0" COOK) ))
    ctl_elapsed=$(( $(field "$c3" T) - $(field "$c0" T) ))
    cooks=$(( $(field "$p3" OUT) - $(field "$p2" OUT) ))
    loss=$(( cooks + 1 ))
    echo "  $block: ct=$ct cook $(field "$p2" COOK) -> $(field "$p3" COOK) (out +$cooks) over $elapsed game ticks with $delivered delivered: total cooked advanced $acc, expected $((elapsed + delivered)) less at most $loss at cook boundaries; control advanced $ctl_adv over $ctl_elapsed"
    [ "$delivered" -gt 0 ] || fail "the $block accelerator delivered no block ticks"
    [ "$acc" -le $((elapsed + delivered)) ] \
        || fail "the $block advanced $acc cooked ticks, more than the $elapsed game ticks plus $delivered delivered"
    [ "$acc" -ge $((elapsed + delivered - loss)) ] \
        || fail "the $block advanced $acc cooked ticks, expected $((elapsed + delivered)) less at most $loss lost at cook boundaries"
    [ "$ctl_adv" -eq "$ctl_elapsed" ] \
        || fail "the control $block advanced $ctl_adv cooked ticks over $ctl_elapsed game ticks"
}

echo "== launch (The End arena, the package carries the item) =="
launch
arena

echo "== A: the bottle registers, and three furnaces cook =="
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl inventory | jq -e '[.hotbar[], .main[] | select(.item == "tiab:time_in_a_bottle")] | length >= 1' >/dev/null \
    || fail "the bottle item did not register: $(ctl inventory | jq -c '{hotbar,main}')"
if ctl give tiab:not_a_real_item 1 >/dev/null 2>&1; then
    fail "an unknown tiab id was accepted"
fi
place_furnace "$AX" 101 0
place_furnace "$BX" 101 "$BZ"
place_furnace "$CX" 101 "$CZ"
ctl wait 20 >/dev/null
info "$AX" 101 0 a
info "$BX" 101 "$BZ" b
info "$CX" 101 "$CZ" c
[ "$a_COOK" -ge 0 ] && [ "$b_COOK" -ge 0 ] && [ "$c_COOK" -ge 0 ] || fail "a furnace is missing"
[ "$a_KIND" = furnace ] || fail "the readout calls the furnace '$a_KIND'"
[ "$a_CT" = 200 ] || fail "the furnace's cooking time is $a_CT, expected 200"
[ "$(block_prop "$AX" 101 0 lit)" = "true" ] || fail "furnace A is not lit"
echo "  bottle in the inventory (an unknown id is refused); A cook $a_COOK, B cook $b_COOK, C cook $c_COOK"

echo "== B: carrying the bottle stores exactly one tick a game tick =="
info "$AX" 101 0 bpre
# The account gains 20 only at an end-of-second boundary, so a read taken
# right after phase A can still be 0 on a slow runner (run 50434642661 read
# stored=0 here and failed): wait, bounded, for the first boundary instead of
# treating "no boundary yet" as a defect. A bottle that never stores still
# fails after the bound.
for _ in 1 2 3 4 5; do
    if [ "$bpre_STORED" -gt 0 ]; then break; fi
    ctl wait 20 >/dev/null
    info "$AX" 101 0 bpre
done
[ "$bpre_STORED" -gt 0 ] || fail "phase B needs a stored balance before the remove, has $bpre_STORED"
say "tiab time remove @s 9999"
info "$AX" 101 0 b0
# The remove->read window spans two ctl chats and info()'s wait/poll, so a
# 20-tick accrual boundary can fall inside it and re-store 20 before the
# read (Tier G run 49437713785: total 60->80, stored 20 — on slow lavapipe
# that crossing is deterministic). Asserting stored==0 at window end is
# therefore a timing race, not a product check. Account for the boundary
# instead, with the same (t-1)/20 count spent_between uses:
#   total delta == ACCRUED exactly  (accrual is exact; remove never touches
#                                    total, upstream TiabCommand.java:91)
#   b0_STORED <= ACCRUED            (everything stored at bpre was removed;
#                                    only post-remove re-accrual may remain)
# If the remove did nothing, b0_STORED would be bpre_STORED + ACCRUED,
# which fails the second line because bpre_STORED > 0; a partial remove
# fails the same way. The old exact-zero case is subsumed (0 <= ACCRUED).
ACCRUED=$(( 20 * (((b0_T - 1) / 20) - ((bpre_T - 1) / 20)) ))
[ $((b0_TOTAL - bpre_TOTAL)) -eq "$ACCRUED" ] \
    || fail "total grew $((b0_TOTAL - bpre_TOTAL)) ticks over the remove window (t=$bpre_T..$b0_T), expected exactly $ACCRUED (20 a second)"
[ "$b0_STORED" -le "$ACCRUED" ] \
    || fail "the bottle still holds $b0_STORED stored ticks after the remove: more than the $ACCRUED ticks re-stored at second boundaries inside the remove->read window, so the remove did not empty the account (pre-remove stored $bpre_STORED at t=$bpre_T, read stored $b0_STORED total $b0_TOTAL at t=$b0_T)"
echo "  remove window: stored $bpre_STORED (t=$bpre_T total $bpre_TOTAL) -> $b0_STORED (t=$b0_T total $b0_TOTAL); $ACCRUED re-stored at boundaries inside the window"
ctl wait 200 >/dev/null
info "$AX" 101 0 b1
GAIN=$((b1_STORED - b0_STORED))
EXPECTED=$(( 20 * (((b1_T - 1) / 20) - ((b0_T - 1) / 20)) ))
[ "$GAIN" -eq "$EXPECTED" ] \
    || fail "the bottle gained $GAIN ticks over $((b1_T - b0_T)) game ticks, expected $EXPECTED (20 a second)"
# `total` is every tick ever stored and the remove only empties `stored`
# (upstream's `StoredTimeComponent`), so total only grows.
[ "$b1_TOTAL" -ge "$b1_STORED" ] || fail "total ($b1_TOTAL) is below stored ($b1_STORED)"
echo "  $((b1_T - b0_T)) game ticks: stored $b0_STORED -> $b1_STORED (exactly $EXPECTED)"

echo "== C: creative mode pays nothing (upstream's canUse) =="
info "$CX" 101 "$CZ" c0
info "$BX" 101 "$BZ" cb0
use_on "$CX" 101 "$CZ"
info "$CX" 101 "$CZ" c1
SPENT=$(spent_between "$c0_STORED" "$c0_T" "$c1_STORED" "$c1_T")
[ "$SPENT" -eq 0 ] || fail "a creative use cost $SPENT stored ticks, expected 0"
ctl wait 1200 >/dev/null
info "$CX" 101 "$CZ" c2
info "$BX" 101 "$BZ" cb2
CREATIVE_EXTRA=$(extra_ticks c1 c2 cb0 cb2)
# `c1` read the accelerator's remaining budget in the same line: the furnace
# must advance by that many block ticks over the rest of its life. The
# fast-forward writes the cook timer at most at its cooking time, so a furnace
# tick that starts already there completes the cook but its own increment is
# lost — up to one accelerated tick per completed cook (`notes.md` §5; measured
# 1 in 9 cooks here, and 2 in ~100 probes with no campfire in the world).
[ "$c1_RATE" = 1 ] || fail "a creative use started at rate $c1_RATE, expected 1"
[ "$c1_REM" -gt 0 ] || fail "no accelerator after the creative use ($c1_LINE)"
C_COOKS=$((c2_OUT - c1_OUT))
C_LOSS=$((c1_RATE * C_COOKS))
[ "$CREATIVE_EXTRA" -le "$c1_REM" ] \
    || fail "a creative use ran $CREATIVE_EXTRA block ticks, more than its remaining $c1_REM"
[ "$CREATIVE_EXTRA" -ge $((c1_REM - C_LOSS)) ] \
    || fail "a creative use ran $CREATIVE_EXTRA block ticks, expected $c1_REM with at most $C_LOSS lost over $C_COOKS cooks"
echo "  creative use: spent 0, ran $CREATIVE_EXTRA of its $c1_REM remaining block ticks (at most $C_LOSS can be lost over $C_COOKS cooks)"

ctl command "gamemode survival" >/dev/null
ctl wait 10 >/dev/null

echo "== D: an unfilled bottle pays for nothing in survival =="
say "tiab time remove @s 9999"
info "$AX" 101 0 d0
info "$BX" 101 "$BZ" db0
use_on "$AX" 101 0
[ "$(ctl state | jq -r '.screen')" = "playing" ] || fail "the furnace menu opened on a refused use"
info "$AX" 101 0 d1
SPENT=$(spent_between "$d0_STORED" "$d0_T" "$d1_STORED" "$d1_T")
[ "$SPENT" -eq 0 ] || fail "an unfilled bottle paid $SPENT stored ticks"
ctl wait 300 >/dev/null
info "$AX" 101 0 d2
info "$BX" 101 "$BZ" db2
REFUSED_EXTRA=$(extra_ticks d1 d2 db0 db2)
[ "$REFUSED_EXTRA" -eq 0 ] || fail "an unfilled bottle ran $REFUSED_EXTRA block ticks"
echo "  survival, nothing stored: spent 0, ran $REFUSED_EXTRA block ticks, no menu"

echo "== E: a paid use costs exactly 600 and runs exactly 600 block ticks =="
# 580 carried ticks are not enough; the account is past 600 after this window.
info "$AX" 101 0 e0
[ "$e0_STORED" -lt "$USE_TICKS" ] || fail "the refusal check needs under 600 stored, has $e0_STORED"
ctl wait 620 >/dev/null
info "$AX" 101 0 e1
info "$BX" 101 "$BZ" eb1
[ "$e1_STORED" -ge "$USE_TICKS" ] || fail "620 carried ticks left only $e1_STORED stored"
use_on "$AX" 101 0
# A second click cannot pay the 600-tick upgrade with what is left.
use_on "$AX" 101 0
info "$AX" 101 0 e2
SPENT=$(spent_between "$e1_STORED" "$e1_T" "$e2_STORED" "$e2_T")
[ "$SPENT" -eq "$USE_TICKS" ] || fail "one paid use cost $SPENT stored ticks, expected $USE_TICKS"
ctl wait 5 >/dev/null
[ "$(block_prop "$AX" 101 0 lit)" = "true" ] || fail "the accelerated furnace's lit state is false"
ctl wait 1200 >/dev/null
info "$AX" 101 0 e3
info "$BX" 101 "$BZ" eb3
SPENT_EXTRA=$(extra_ticks e2 e3 eb1 eb3)
[ "$e2_RATE" = 1 ] || fail "the paid use started at rate $e2_RATE, expected 1"
E_COOKS=$((e3_OUT - e2_OUT))
E_LOSS=$((e2_RATE * E_COOKS))
if [ "$SELFTEST" = 2 ]; then
    echo "  (selftest: asserting the use ran one block tick too many)"
    [ "$SPENT_EXTRA" -eq $((e2_REM + 1)) ] || fail "the use ran $SPENT_EXTRA block ticks, expected $((e2_REM + 1))"
else
    [ "$SPENT_EXTRA" -le "$e2_REM" ] \
        || fail "the use ran $SPENT_EXTRA block ticks, more than its remaining $e2_REM"
    [ "$SPENT_EXTRA" -ge $((e2_REM - E_LOSS)) ] \
        || fail "the use ran $SPENT_EXTRA block ticks, expected $e2_REM with at most $E_LOSS lost over $E_COOKS cooks"
fi
echo "  one use: cost exactly $SPENT stored ticks, ran $SPENT_EXTRA of its $e2_REM remaining block ticks (at most $E_LOSS can be lost over $E_COOKS cooks)"

echo "== F: 1,200 stored ticks buy two uses; a third cannot reach rate 4 =="
say "tiab time remove @s 9999"
info "$AX" 101 0 f0
say "tiab time add @s 60"
info "$AX" 101 0 f1
info "$BX" 101 "$BZ" fb1
use_on "$AX" 101 0
use_on "$AX" 101 0
use_on "$AX" 101 0
info "$AX" 101 0 f2
SPENT=$(spent_between "$f1_STORED" "$f1_T" "$f2_STORED" "$f2_T")
[ "$SPENT" -eq 1200 ] || fail "two uses cost $SPENT stored ticks, expected 1200 (the third is refused)"
ctl wait 1200 >/dev/null
info "$AX" 101 0 f3
info "$BX" 101 "$BZ" fb3
RATE_EXTRA=$(extra_ticks f2 f3 fb1 fb3)
[ "$f2_RATE" = 2 ] || fail "two uses left rate $f2_RATE, expected 2"
# At rate R the furnace gets R block ticks a game tick from the accelerator, so
# beyond its own tick it gains R x its remaining game ticks. The fast-forward
# writes the cook timer at most at its cooking time, so the step that completes
# a cook loses its own increment (and up to R-1 of the write on the step that
# lands exactly on the cap): at most R ticks per completed cook (`notes.md` §5).
EXPECTED_EXTRA=$((f2_RATE * f2_REM))
COOKS=$((f3_OUT - f2_OUT))
MAX_LOSS=$((f2_RATE * COOKS))
echo "  two uses: cost $SPENT, remaining ${f2_RATE}x${f2_REM}, ran $RATE_EXTRA block ticks (at most $MAX_LOSS of $EXPECTED_EXTRA can be lost finishing a cook)"
[ "$RATE_EXTRA" -le "$EXPECTED_EXTRA" ] \
    || fail "a rate-2 use ran $RATE_EXTRA extra block ticks, more than ${f2_RATE}x$f2_REM"
[ "$RATE_EXTRA" -ge $((EXPECTED_EXTRA - MAX_LOSS)) ] \
    || fail "a rate-2 use ran $RATE_EXTRA extra block ticks, expected ${f2_RATE}x$f2_REM with at most $MAX_LOSS dropped over $COOKS cooks"

echo "== L: the server config drives the ITiabConfig values =="
# Upstream keeps its four ITiabConfig values in a SERVER config
# (NeoForgeTiabMod.java:41 registerConfig(ModConfig.Type.SERVER, ...), keys
# max_stored_time/ticks_const/each_use_duration/max_rate_multi). The game writes
# the default text on the world's first open and re-reads the file once a second,
# so this phase changes each_use_duration live and checks the spend and the
# budget against the default-value use before it. ticks_const stays 20 in every
# write: the harness's 20-tick accrual arithmetic depends on it.
CFG=$SCRATCH/config/tiab-server.toml
for _ in $(seq 1 40); do [ -f "$CFG" ] && break; ctl wait 5 >/dev/null; done
[ -f "$CFG" ] || fail "the server config was not written at $CFG"
grep -qx 'each_use_duration = 30' "$CFG" || fail "the default config text is not upstream's: $(cat "$CFG")"
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
for z in -2 -4; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:furnace" >/dev/null
done
ctl wait 6 >/dev/null
say "tiab time remove @s 9999"
say "tiab time add @s 60"
info "$AX" 101 -2 l0
[ "$l0_CFG_USE" = 600 ] || fail "the default use budget is $l0_CFG_USE, expected 600 ($l0_LINE)"
[ "$l0_CFG_MAXRATE" = 128 ] || fail "the default rate ceiling is $l0_CFG_MAXRATE, expected 128 ($l0_LINE)"
[ "$l0_CFG_TICKS" = 20 ] || fail "the default ticks constant is $l0_CFG_TICKS, expected 20 ($l0_LINE)"
[ "$l0_CFG_MAXSTORED" = 622080000 ] || fail "the default stored cap is $l0_CFG_MAXSTORED, expected 622080000 ($l0_LINE)"
use_on "$AX" 101 -2
info "$AX" 101 -2 l1
[ "$l1_RATE" = 1 ] || fail "the default use started at rate $l1_RATE, expected 1 ($l1_LINE)"
[ "$l1_REM" -gt 500 ] && [ "$l1_REM" -le 600 ] || fail "the default use started a $l1_REM-tick budget, expected the 600 one ($l1_LINE)"
SPENT=$(spent_between "$l0_STORED" "$l0_T" "$l1_STORED" "$l1_T")
[ "$SPENT" -eq 600 ] || fail "the default use cost $SPENT stored ticks, expected 600"
cat > "$CFG" <<'CONF'
max_stored_time = 100000
ticks_const = 20
each_use_duration = 10
max_rate_multi = 7
CONF
ctl wait 60 >/dev/null
info "$AX" 101 -2 l2
EXPECTED_USE=200
L_VERDICT=""
if [ "$SELFTEST" = 1 ]; then
    EXPECTED_USE=201
    # The workflow accepts a non-zero generic inverted leg only when its log
    # carries this marker (the template's "(selftest, must fail)" convention).
    L_VERDICT=" (selftest, must fail)"
    echo "  (selftest: expecting the reloaded use budget to be $EXPECTED_USE)"
fi
[ "$l2_CFG_USE" = "$EXPECTED_USE" ] || fail "the reloaded use budget is $l2_CFG_USE, expected $EXPECTED_USE (did the config reload fire?)$L_VERDICT"
[ "$l2_CFG_MAXRATE" = 64 ] || fail "the reloaded rate ceiling is $l2_CFG_MAXRATE, expected 64 ($l2_LINE)"
[ "$l2_CFG_MAXSTORED" = 100000 ] || fail "the reloaded stored cap is $l2_CFG_MAXSTORED, expected 100000 ($l2_LINE)"
[ "$l2_RATE" = 1 ] && [ "$l2_REM" -gt 0 ] && [ "$l2_REM" -le 600 ] \
    || fail "the running accelerator changed with the config: $l2_LINE"
use_on "$AX" 101 -4
info "$AX" 101 -4 l3
[ "$l3_RATE" = 1 ] || fail "the reloaded use started at rate $l3_RATE, expected 1 ($l3_LINE)"
[ "$l3_REM" -gt 150 ] && [ "$l3_REM" -le 200 ] || fail "a use under each_use_duration 10 started a $l3_REM-tick budget, expected the 200 one ($l3_LINE)"
SPENT=$(spent_between "$l2_STORED" "$l2_T" "$l3_STORED" "$l3_T")
[ "$SPENT" -eq 200 ] || fail "a use under each_use_duration 10 cost $SPENT stored ticks, expected 200"
echo "  the config reloaded: use 600 -> $l2_CFG_USE, ceiling 128 -> $l2_CFG_MAXRATE, cap 622080000 -> $l2_CFG_MAXSTORED; the use cost 200 and runs a 200-tick budget (the default use cost 600 and runs 600)"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 -2 l4
[ "$l4_CFG_USE" = 600 ] || fail "after restoring the defaults the use budget is $l4_CFG_USE, expected 600 ($l4_LINE)"
[ "$l4_CFG_MAXRATE" = 128 ] || fail "after restoring the defaults the rate ceiling is $l4_CFG_MAXRATE, expected 128 ($l4_LINE)"

echo "== G: a campfire is a target too, at exactly the accelerator's rate =="
# A fresh inventory: one bottle (the account) and two potatoes.
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl give minecraft:potato 2 >/dev/null
ctl wait 4 >/dev/null
for z in "$GCZ" "$HCZ"; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:campfire[lit=true]" >/dev/null
done
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 "$GCZ")" = "minecraft:campfire" ] || fail "no campfire at $AX,101,$GCZ"
[ "$(block_prop "$AX" 101 "$GCZ" lit)" = "true" ] || fail "the accelerated campfire is not lit"
[ "$(block_name "$BX" 101 "$HCZ")" = "minecraft:campfire" ] || fail "no campfire at $BX,101,$HCZ"
put_food "$AX" 101 "$GCZ" minecraft:potato
put_food "$BX" 101 "$HCZ" minecraft:potato
info "$AX" 101 "$GCZ" g0
info "$BX" 101 "$HCZ" gb0
[ "$g0_KIND" = campfire ] || fail "the readout calls the campfire '$g0_KIND'"
[ "$g0_OUT" = 1 ] || fail "the accelerated campfire holds $g0_OUT potatoes, expected 1"
[ "$g0_CT" = 600 ] || fail "the campfire's cooking time is $g0_CT, expected 600"
[ "$g0_LIT" = 1 ] || fail "the readout says the campfire is unlit (lit=$g0_LIT)"
[ "$gb0_OUT" = 1 ] || fail "the control campfire holds $gb0_OUT potatoes, expected 1"
say "tiab time add @s 60"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Added 60 seconds"))' >/dev/null \
    || fail "/tiab time add did not answer 'Added 60 seconds': $(ctl messages 10 | jq -c '.chat')"
# The campfire is 7/16 high: its top face is the visible one (see `put_food`).
use_on "$AX" 101 "$GCZ" up
info "$AX" 101 "$GCZ" g1
[ "$g1_RATE" = 1 ] || fail "the campfire use started at rate $g1_RATE, expected 1"
[ "$g1_REM" -gt 0 ] || fail "no accelerator on the campfire after the use ($g1_LINE)"
ctl wait 100 >/dev/null
info "$AX" 101 "$GCZ" g2
info "$BX" 101 "$HCZ" gb2
ELAPSED=$((g2_T - g1_T))
DELIVERED=$((g1_REM - g2_REM))
ACC_ADVANCE=$((g2_COOK - g1_COOK))
CTL_ADVANCE=$((gb2_COOK - gb0_COOK))
echo "  over $ELAPSED game ticks the campfire's timer advanced $ACC_ADVANCE ($DELIVERED of them accelerated); the control's advanced $CTL_ADVANCE"
[ "$DELIVERED" -gt 0 ] || fail "the accelerator delivered no campfire ticks"
if [ "$SELFTEST" = 1 ]; then
    echo "  (selftest: asserting the campfire took one tick too many)"
    [ "$ACC_ADVANCE" -eq $((ELAPSED + DELIVERED + 1)) ] \
        || fail "the campfire's timer advanced $ACC_ADVANCE, expected $((ELAPSED + DELIVERED + 1))"
else
    [ "$ACC_ADVANCE" -eq $((ELAPSED + DELIVERED)) ] \
        || fail "the campfire's timer advanced $ACC_ADVANCE, expected the $ELAPSED game ticks plus the $DELIVERED accelerated ticks"
fi
[ "$CTL_ADVANCE" -eq "$((gb2_T - gb0_T))" ] \
    || fail "the control campfire's timer advanced $CTL_ADVANCE, expected exactly its $((gb2_T - gb0_T)) game ticks"
[ "$g2_COOK" -lt "$g2_CT" ] || fail "the campfire finished before the assertion window ended"
# Watch the accelerated potato finish; the control one is still raw. The
# drop read is polled (bounded): on the slow hosted renderer the finished
# potato's item entity occasionally reads back empty on a single query
# (measured flake in hosted runs 49560939195/49599455749); the assertions
# on both campfires below are unchanged.
ctl command "execute in minecraft:the_end run tp @s $(($AX - 2)).5 101 $((GCZ + 2)).5" >/dev/null
ctl wait 250 >/dev/null
DROPPED=0
for _ in 1 2 3; do
    info "$AX" 101 "$GCZ" g3
    [ "$g3_OUT" = 0 ] || { ctl wait 50 >/dev/null; continue; }
    # A dropped stack's reply is `{kind: "item", item: {item: "<id>", count: n}}`.
    DROPPED=$(ctl entities 6 minecraft:item | jq '[.entities[] | select(.item.item == "minecraft:baked_potato")] | length')
    [ "$DROPPED" -ge 1 ] && break
    ctl wait 50 >/dev/null
done
info "$BX" 101 "$HCZ" gb3
[ "$g3_OUT" = 0 ] || fail "the accelerated campfire still holds $g3_OUT potatoes (cook $g3_COOK)"
[ "$gb3_OUT" = 1 ] || fail "the control campfire finished as well: out $gb3_OUT cook $gb3_COOK"
[ "$gb3_COOK" -gt 0 ] && [ "$gb3_COOK" -lt 600 ] \
    || fail "the control campfire's cook is $gb3_COOK, expected a half-cooked potato"
[ "$DROPPED" -ge 1 ] || fail "the accelerated campfire dropped no baked potato: $(ctl entities 6 | jq -c '[.entities[] | select(.kind == "item") | .item]')"
echo "  the accelerated potato finished and dropped ($DROPPED baked potato); the control is still cooking (cook $gb3_COOK)"

echo "== H: the carried recipe crafts exactly one bottle in a real table =="
CTX=$((AX + 2))
CTZ=$((GCZ - 12))
ctl command "execute in minecraft:the_end run setblock $CTX 101 $CTZ minecraft:crafting_table" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$CTX" 101 "$CTZ")" = "minecraft:crafting_table" ] || fail "no crafting table at $CTX,101,$CTZ"
python3 "$PORT/tools/recipe_check.py" "$SOCK" "$CTL" "$CTX" 101 "$CTZ" \
    || fail "the carried recipe check failed"

echo "== I: a randomly-ticking block rolls its random tick at 1/1365 =="
# Vanilla random ticks off (snake_case rule id), so the only random ticks in
# this phase are the accelerator's rolled block_random_tick calls. An oak
# leaves block at distance 7 (no log within reach) decays - removed by its
# own random tick - deterministic per landed roll, no probability involved.
# (Farmland was tried first: at 15/16 high no aim from beside it lands - its
# west face is under a standing eye and the up face is not visible from
# there; leaves are a full cube, so the furnace-proven west click works.)
ctl command "gamerule random_tick_speed 0" >/dev/null
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -6 minecraft:oak_leaves[distance=7,persistent=false]" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -10 minecraft:oak_leaves[distance=7,persistent=false]" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -6)" = "minecraft:oak_leaves" ] || fail "no leaves at $AX,101,-6"
[ "$(block_name "$AX" 101 -10)" = "minecraft:oak_leaves" ] || fail "no control leaves at $AX,101,-10"
# Creative uses doubling 1 -> 128, each verified by its readout and retried
# (replies logged). The decay can land mid-ramp (at rate 32 a click cycle is
# ~600 rolls, a ~36% hit chance): once the block is gone the phase stops
# clicking - the decay under vanilla-off is itself the proof - and the rolls
# delivered are bounded from the readout clocks [LO,HI] across windows.
click_leaves() { # one west-face use on the accelerated leaves, aim-verified
    ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -5.5" >/dev/null
    ctl wait 4 >/dev/null
    hold tiab:time_in_a_bottle
    ctl wait 2 >/dev/null
    # look-at-block's pitch settles over rendered frames on the slow hosted
    # renderer (observed -63° landing, -43°/+35°/-3° missing): re-aim until
    # the crosshair state actually targets the leaves, then use it.
    local aim_tries=0 tgt=""
    while :; do
        ctl look-at-block "$AX" 101 -6 west >/dev/null 2>&1 || true
        ctl wait 3 >/dev/null
        tgt=$(ctl state 2>/dev/null | jq -r '.target.block // empty')
        [ "$tgt" = "minecraft:oak_leaves" ] && break
        local now_block
        now_block=$(block_name "$AX" 101 -6)
        { [ "$now_block" = "minecraft:air" ] || [ -z "$now_block" ]; } && break
        aim_tries=$((aim_tries + 1))
        [ "$aim_tries" -lt 6 ] || break
    done
    ctl use-item || true
    ctl wait 2 >/dev/null
}
ROLLS_LO=0
ROLLS_HI=0
PREV_T=""
PREV_RATE=0
DECAYED=0
click_until_rate() { # EXPECTED_RATE
    local want=$1 tries=0
    while :; do
        local now_block
        now_block=$(block_name "$AX" 101 -6)
        { [ "$now_block" = "minecraft:air" ] || [ -z "$now_block" ]; } && { DECAYED=1; return 0; }
        click_leaves
        info "$AX" 101 -6 ic
        if [ -n "$PREV_T" ]; then
            ROLLS_LO=$((ROLLS_LO + PREV_RATE * (ic_T - PREV_T)))
            ROLLS_HI=$((ROLLS_HI + ic_RATE * (ic_T - PREV_T)))
        fi
        PREV_T=$ic_T
        PREV_RATE=$ic_RATE
        [ "$ic_RATE" = "$want" ] && return 0
        tries=$((tries + 1))
        [ "$tries" -lt 6 ] || fail "the leaves accelerator is at rate $ic_RATE after $tries clicks, expected $want ($ic_LINE)"
    done
}
click_until_rate 1
for want in 2 4 8 16 32 64 128; do
    [ "$DECAYED" = 1 ] && break
    click_until_rate "$want"
done
if [ "$DECAYED" = 0 ]; then
    now_block=$(block_name "$AX" 101 -6)
    { [ "$now_block" = "minecraft:air" ] || [ -z "$now_block" ]; } && DECAYED=1
fi
if [ "$DECAYED" = 0 ]; then
    # Still standing after the ramp: let the 128x rolls run their course.
    info "$AX" 101 -6 i1
    [ "$i1_RATE" = 128 ] || fail "the leaves accelerator is at rate $i1_RATE, expected 128 ($i1_LINE)"
    ctl wait 250 >/dev/null
    ROLLS_LO=$((ROLLS_LO + 128 * 250))
    ROLLS_HI=$((ROLLS_HI + 128 * 250))
fi
ACC_BLOCK=$(block_name "$AX" 101 -6)
[ -z "$ACC_BLOCK" ] && ACC_BLOCK="minecraft:air"
CTL_BLOCK=$(block_name "$AX" 101 -10)
echo "  rolls delivered before decay: between $ROLLS_LO and $ROLLS_HI at 1/1365 (decayed during ramp: $DECAYED): accelerated=$ACC_BLOCK control=$CTL_BLOCK"
if [ "$SELFTEST" = 3 ]; then
    echo "  (selftest: asserting the accelerated leaves did NOT decay)"
    [ "$ACC_BLOCK" = "minecraft:oak_leaves" ] \
        || fail "the accelerated leaves became $ACC_BLOCK, expected them to stay oak_leaves (selftest)"
else
    [ "$ACC_BLOCK" = "minecraft:air" ] \
        || fail "the accelerated leaves are $ACC_BLOCK, expected minecraft:air after a landed random tick decayed them"
fi
[ "$CTL_BLOCK" = "minecraft:oak_leaves" ] \
    || fail "the control leaves became $CTL_BLOCK with vanilla random ticks off, expected them to stay oak_leaves"

echo "== J: an accelerator survives a world restart mid-budget =="
ctl command "gamerule random_tick_speed 3" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -12 minecraft:furnace" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -13 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -12)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,-12"
use_on "$AX" 101 -12
info "$AX" 101 -12 j0
[ "$j0_RATE" = 1 ] || fail "the restart-leg use started at rate $j0_RATE, expected 1 ($j0_LINE)"
ctl wait 30 >/dev/null
info "$AX" 101 -12 j1
info "$AX" 101 -13 jc0
[ "$jc0_RATE" = -1 ] || fail "the control furnace has an accelerator before restart ($jc0_LINE)"
echo "  before quit: remaining $j1_REM at t=$j1_T"
ctl quit >/dev/null 2>&1 || true
sleep 2
echo "== relaunch the same world =="
launch
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -11.5" >/dev/null
ctl wait 10 >/dev/null
info "$AX" 101 -12 j2
[ "$j2_RATE" = 1 ] || fail "after restart the furnace accelerator is at rate $j2_RATE, expected 1 ($j2_LINE)"
if [ "$SELFTEST" = 4 ]; then
    echo "  (selftest: asserting the budget reset to a fresh 600)"
    [ "$j2_REM" -eq 600 ] \
        || fail "after restart remaining is $j2_REM, expected a fresh 600 (selftest)"
else
    [ "$j2_REM" -gt 0 ] && [ "$j2_REM" -le "$j1_REM" ] \
        || fail "after restart remaining $j2_REM did not resume from pre-quit $j1_REM"
    [ "$j2_REM" -ge $((j1_REM - 400)) ] \
        || fail "after restart remaining $j2_REM fell too far from pre-quit $j1_REM"
fi
info "$AX" 101 -13 jc1
[ "$jc1_RATE" = -1 ] || fail "the control furnace gained an accelerator across restart ($jc1_LINE)"
ctl wait 60 >/dev/null
info "$AX" 101 -12 j3
DT=$((j3_T - j2_T))
DROPPED=$((j2_REM - j3_REM))
echo "  after restart: remaining $j2_REM -> $j3_REM over $DT ticks (dropped $DROPPED)"
[ "$j3_REM" -lt "$j2_REM" ] || fail "remaining did not advance after restart ($j2_REM -> $j3_REM at t=$j2_T..$j3_T)"
[ "$DROPPED" -ge $((DT - 5)) ] && [ "$DROPPED" -le $((DT + 5)) ] \
    || fail "remaining dropped $DROPPED over $DT ticks, expected one a tick"

# The two floating lines over an accelerated block must agree with its
# accelerator readout: the remaining seconds, the red-under-10s colour and the
# rate line (upstream's "x" + 2 * getTimeRate()). INVERT flips the rate
# expectation (SELFTEST=5).
assert_lines() { # assert_lines LABEL REM RATE FAKETEXT [INVERT]
    local label=$1 rem=$2 rate=$3 got=$4 invert=${5:-0}
    local secs=$((rem / 20)) color=white
    [ "$secs" -lt 10 ] && color=red
    local mult=$((2 * rate))
    [ "$invert" = 1 ] && mult=$((mult + 2))
    local want="${secs}s/${color}+x${mult}/white"
    [ "$got" = "$want" ] \
        || fail "$label floating text is '$got', expected '$want'"
}

echo "== K: floating remaining-time text over accelerated blocks =="
# A second furnace beside phase J's (still running, far less budget): two
# distinct remaining values, two texts. Upstream draws both lines on all six
# faces of the block (BlockFaceTextRenderer.Face); each face is one fixed
# billboard per line, so a running accelerator carries 6 faces x 2 lines and
# the readout lists the faces. The two frames (above and beside the block) are
# taken in this same leg and read-opened against the parsed windows.
SHOT_DIR=${SHOT_DIR:-/tmp/opencode/tiab-shots}
mkdir -p "$SHOT_DIR"
ctl command "execute in minecraft:the_end run setblock $AX 101 -11 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
use_on "$AX" 101 -11
info "$AX" 101 -11 kA
[ "$kA_RATE" = 1 ] || fail "the phase K furnace started at rate $kA_RATE, expected 1 ($kA_LINE)"
info "$AX" 101 -12 kB
[ "$kB_RATE" = 1 ] || fail "phase J's furnace is not still running at phase K ($kB_LINE)"
# Refresh phase J's budget (creative, free): its remaining is otherwise too
# small to survive the fade below at a distinct value. A second creative use
# doubles the rate and adds half of the time already used up.
use_on "$AX" 101 -12
info "$AX" 101 -12 kB1
[ "$kB1_RATE" = 2 ] || fail "the refresh click did not double phase J's furnace to rate 2 ($kB1_LINE)"

# Viewpoint 1: a view-only camera above the block, looking down at its top
# face (the camera does not move the player, so nothing falls).
ctl camera pose "$AX.5" 105 -10.5 180 90 >/dev/null
ctl wait 20 >/dev/null
ctl screenshot "$SHOT_DIR/phasek-above-s${SELFTEST}.png" >/dev/null
ctl camera off >/dev/null
info "$AX" 101 -11 kA2
info "$AX" 101 -12 kB2
[ "$kA2_FAKES" = 12 ] || fail "expected twelve floating text entities over the phase K block -11 (6 faces x seconds + rate), got $kA2_FAKES (fakeerr=$kA2_FAKEERR: $kA2_LINE)"
[ "$kB2_FAKES" = 12 ] || fail "expected twelve floating text entities over phase J's block -12 (6 faces x seconds + rate), got $kB2_FAKES (fakeerr=$kB2_FAKEERR: $kB2_LINE)"
[ "$kA2_FAKEERR" = ok ] || fail "the last floating-text spawn was refused: $kA2_FAKEERR ($kA2_LINE)"

# Viewpoint 2: beside the block, looking at its west face.
ctl command "execute in minecraft:the_end run tp @s $(($AX - 4)).5 101 -11.5" >/dev/null
ctl wait 4 >/dev/null
ctl look-at-block "$AX" 101 -11 west >/dev/null
# Let the chat overlay fade before the frame (run 49644522873's phasek frame
# had the fresh info lines across exactly the band the text renders in).
ctl wait 240 >/dev/null
ctl screenshot "$SHOT_DIR/phasek-s${SELFTEST}.png" >/dev/null
info "$AX" 101 -11 kA2b
info "$AX" 101 -12 kB2b
[ "$kA2b_FAKES" = 12 ] || fail "expected twelve floating text entities beside the phase K block -11, got $kA2b_FAKES (fakeerr=$kA2b_FAKEERR: $kA2b_LINE)"
echo "  screenshot windows: the above frame is just before the block -11 read $kA2_REM (t=$kA2_T) = $((kA2_REM / 20))s, the beside frame just before $kA2b_REM (t=$kA2b_T) = $((kA2b_REM / 20))s; block -12 $kB2_REM (t=$kB2_T) .. $kB2b_REM (t=$kB2b_T) = $((kB2_REM / 20))s..$((kB2b_REM / 20))s (a frame shows the seconds a few ticks before its read)"
[ "$kA2_REM" -gt "$kA2b_REM" ] || fail "block -11 remaining did not fall across the two frames ($kA2_REM at $kA2_T -> $kA2b_REM at $kA2b_T)"
[ "$kB2_REM" -gt "$kB2b_REM" ] || fail "block -12 remaining did not fall across the two frames ($kB2_REM at $kB2_T -> $kB2b_REM at $kB2b_T)"
# The two lines must be the accelerator's own numbers: seconds (red under ten)
# and the rate line, shown on all six faces. SELFTEST=5 inverts the rate line
# first, then the seconds; SELFTEST=8 expects the six-face list one face short.
EXPECTED_FACES=up,down,north,south,west,east
VERDICT=""
if [ "$SELFTEST" = 8 ]; then
    EXPECTED_FACES=up,down,north,south,west
    # The workflow accepts a non-zero inverted leg only when its log carries
    # this marker (the template's "(selftest: must fail)" convention).
    VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting five faces)"
fi
[ "$kA2_FACES" = "$EXPECTED_FACES" ] \
    || fail "block -11 floating text is on faces '$kA2_FACES', expected '$EXPECTED_FACES'$VERDICT"
# The twelve texts carry upstream's 0.02 font scale on every axis (the
# VECTOR3 scale entry the pin's own text-display writer sends); SELFTEST=10
# expects 0.03 instead and must fail.
EXPECTED_SCALE=0.02,0.02,0.02
SCALE_VERDICT=""
if [ "$SELFTEST" = 10 ]; then
    EXPECTED_SCALE=0.03,0.03,0.03
    SCALE_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the floating text scale 0.03)"
fi
[ "$kA2_FAKESCALE" = "$EXPECTED_SCALE" ] \
    || fail "block -11 floating text scale is '$kA2_FAKESCALE', expected '$EXPECTED_SCALE'$SCALE_VERDICT"
[ "$kB2_FAKESCALE" = "0.02,0.02,0.02" ] \
    || fail "block -12 floating text scale is '$kB2_FAKESCALE', expected '0.02,0.02,0.02' ($kB2_LINE)"
# The lines are centred on their face: upstream shifts each anchor by
# PADDING_2CHAR (0.11) for a two-character text and PADDING_3CHAR (0.19) for a
# three-character one (TimeAcceleratorEntityRenderer:17-18,27,31). The first
# two anchors are the Up face's seconds line ("<n>s", three chars while over
# ten seconds) and rate line ("x2", two chars): x = 0.5 - padding, so 0.3100
# and 0.3900, 0.08 apart. SELFTEST=11 expects the seconds line at the
# two-character padding and must fail.
[ $((kA2_REM / 20)) -ge 10 ] \
    || fail "phase K block -11 has under ten seconds left ($kA2_REM ticks): the three-character padding is not exercised"
[ "$kA2_RATE" = 1 ] || fail "phase K block -11 is at rate $kA2_RATE, expected 1 (the x2 line)"
ANCHOR_FIRST=${kA2_FAKEANCHOR%%+*}
ANCHOR_REST=${kA2_FAKEANCHOR#*+}
ANCHOR_SECOND=${ANCHOR_REST%%+*}
EXPECTED_FIRST=0.3100,1.0100,-0.2063
EXPECTED_SECOND=0.3900,1.0100,0.0625
ANCHOR_VERDICT=""
if [ "$SELFTEST" = 11 ]; then
    EXPECTED_FIRST=$EXPECTED_SECOND
    ANCHOR_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the seconds line at the two-character padding)"
fi
[ "$ANCHOR_FIRST" = "$EXPECTED_FIRST" ] \
    || fail "block -11 first face line anchor is '$ANCHOR_FIRST', expected '$EXPECTED_FIRST'$ANCHOR_VERDICT ($kA2_LINE)"
[ "$ANCHOR_SECOND" = "$EXPECTED_SECOND" ] \
    || fail "block -11 rate line anchor is '$ANCHOR_SECOND', expected '$EXPECTED_SECOND' ($kA2_LINE)"
jq -en --arg a "${ANCHOR_FIRST%%,*}" --arg b "${ANCHOR_SECOND%%,*}" \
    '(($b | tonumber) - ($a | tonumber)) as $d | $d > 0.0799 and $d < 0.0801' >/dev/null \
    || fail "block -11 anchors are '${ANCHOR_FIRST%%,*}' and '${ANCHOR_SECOND%%,*}', not upstream's 0.08 apart (PADDING_3CHAR - PADDING_2CHAR)$ANCHOR_VERDICT ($kA2_LINE)"
if [ "$SELFTEST" = 5 ]; then
    echo "  (selftest: inverting block -11's rate line)"
    assert_lines "phase K block -11" "$kA2_REM" "$kA2_RATE" "$kA2_FAKETEXT" 1
else
    assert_lines "phase K block -11" "$kA2_REM" "$kA2_RATE" "$kA2_FAKETEXT"
fi
assert_lines "phase K block -12" "$kB2_REM" "$kB2_RATE" "$kB2_FAKETEXT"
EXPECTED_A=$kA2_REM
if [ "$SELFTEST" = 5 ]; then
    EXPECTED_A=$((kA2_REM + 1))
    echo "  (selftest: expecting the block at -11 to show $EXPECTED_A)"
fi
[ "$EXPECTED_A" -eq "$kA2_REM" ] \
    || fail "phase K parsed remaining is $kA2_REM, expected $EXPECTED_A (selftest)"
# Both budgets run out: no text over an exhausted block.
ctl wait 700 >/dev/null
info "$AX" 101 -11 kA3
[ "$kA3_RATE" = -1 ] || fail "the phase K furnace still has an accelerator after its budget ($kA3_LINE)"
[ "$kA3_FAKES" = 0 ] || fail "floating text is still shown over the exhausted block -11 (fakes=$kA3_FAKES: $kA3_LINE)"
[ "$kA3_FAKESCALE" = none ] || fail "floating text scale is still reported over the exhausted block -11 (fakescale=$kA3_FAKESCALE: $kA3_LINE)"
[ "$kA3_FAKEANCHOR" = none ] || fail "floating text anchors are still reported over the exhausted block -11 (fakeanchor=$kA3_FAKEANCHOR: $kA3_LINE)"
ctl look-at-block "$AX" 101 -11 west >/dev/null || true
ctl wait 240 >/dev/null
ctl screenshot "$SHOT_DIR/phasek2-s${SELFTEST}.png" >/dev/null
echo "  screenshot2 parsed: block -11 exhausted (acc=none)"

echo "== M: #tiab:un_acceleratable refuses the click, its untagged control accelerates =="
# The carried tag names minecraft:chest (a block entity outside the families)
# and minecraft:grass_block (no block entity: a random-tick target without the
# tag). Dirt is not tagged and is the same shape of target, so the pair
# isolates the tag: the tagged click must start nothing, the control must
# start one accelerator.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -8 minecraft:grass_block" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -7 minecraft:dirt" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -8)" = "minecraft:grass_block" ] || fail "no grass_block at $AX,101,-8"
[ "$(block_name "$AX" 101 -7)" = "minecraft:dirt" ] || fail "no control dirt at $AX,101,-7"
info "$AX" 101 -8 m0
info "$AX" 101 -7 mb0
[ "$m0_TAGGED" = 1 ] || fail "the grass block is not in #tiab:un_acceleratable (tagged=$m0_TAGGED: $m0_LINE)"
[ "$mb0_TAGGED" = 0 ] || fail "the control dirt is in #tiab:un_acceleratable (tagged=$mb0_TAGGED: $mb0_LINE)"
[ "$m0_RATE" = -1 ] && [ "$mb0_RATE" = -1 ] || fail "a target already has an accelerator before the clicks"
use_on "$AX" 101 -8
info "$AX" 101 -8 m1
use_on "$AX" 101 -7
info "$AX" 101 -7 mb1
if [ "$SELFTEST" = 6 ]; then
    echo "  (selftest: asserting the tagged block DID start an accelerator)"
    [ "$m1_RATE" -gt 0 ] || fail "the tagged grass block started no accelerator, expected one (selftest)"
else
    [ "$m1_RATE" = -1 ] || fail "the tagged grass block started an accelerator ($m1_LINE), expected none: it is in #tiab:un_acceleratable"
fi
[ "$mb1_RATE" = 1 ] || fail "the untagged dirt control started no rate-1 accelerator ($mb1_LINE)"
[ "$mb1_REM" -gt 0 ] || fail "the control accelerator has no remaining budget ($mb1_LINE)"
echo "  tagged grass_block: acc=none (tagged=$m0_TAGGED); untagged dirt control: acc=${mb1_RATE}x${mb1_REM} (tagged=$mb0_TAGGED)"

echo "== N: a use plays upstream's note-block harp, its note the new rate's =="
# Upstream's CommonSoundHelper.playNoteBlockHarpSound: NOTE_BLOCK_HARP at the
# clicked block (volume 0.5, blocks source), the pitch its note table gives the
# rate the use left the accelerator at. The mod listens to the level's own
# play_level_sound_at_position dispatch and /tiab info reports the counts and
# last pitch per side, so this asserts what the level sent, not what the code
# meant to send: a stub that never plays fails here.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 2 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 2)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,2"
SOUND_AT="$((AX)).5,101.5,2.5"
info "$AX" 101 2 n0
N0_SERVER=${n0_SNDN%%/*}
use_on "$AX" 101 2
info "$AX" 101 2 n1
N1_SERVER=${n1_SNDN%%/*}
[ "$N1_SERVER" -eq $((N0_SERVER + 1)) ] \
    || fail "the first use dispatched $((N1_SERVER - N0_SERVER)) harp sounds on the server, expected exactly 1 ($n1_LINE)"
[ "$n1_SNDS" = "0.707107@$SOUND_AT" ] \
    || fail "the rate-1 use's harp is '$n1_SNDS', expected '0.707107@$SOUND_AT' (upstream's first note at the block centre; $n1_LINE)"
use_on "$AX" 101 2
info "$AX" 101 2 n2
N2_SERVER=${n2_SNDN%%/*}
[ "$N2_SERVER" -eq $((N1_SERVER + 1)) ] \
    || fail "the upgrade use dispatched $((N2_SERVER - N1_SERVER)) harp sounds on the server, expected exactly 1 ($n2_LINE)"
if [ "$SELFTEST" = 7 ]; then
    echo "  (selftest: expecting the doubled rate to replay the first note)"
    [ "$n2_SNDS" = "0.707107@$SOUND_AT" ] \
        || fail "the rate-2 use's harp is '$n2_SNDS', expected '0.707107@$SOUND_AT' (selftest)"
else
    [ "$n2_SNDS" = "0.793701@$SOUND_AT" ] \
        || fail "the rate-2 use's harp is '$n2_SNDS', expected '0.793701@$SOUND_AT' (the second note; $n2_LINE)"
fi
# A refused click (phase M's tagged grass block) plays nothing.
use_on "$AX" 101 -8
info "$AX" 101 -8 n3
N3_SERVER=${n3_SNDN%%/*}
[ "$N3_SERVER" -eq "$N2_SERVER" ] \
    || fail "a refused click dispatched $((N3_SERVER - N2_SERVER)) harp sounds, expected 0 ($n3_LINE)"
echo "  harp dispatches: rate 1 -> $n1_SNDS, rate 2 -> $n2_SNDS, refused click -> none (server total $N3_SERVER)"

echo "== O: the account reaches the off-hand bottle =="
# The account follows the first bottle in the 36 main inventory slots
# (upstream's findTiabItem), else the off hand: inventory_tick numbers the
# off hand -106 (`ctl inventory` prints it as slot 504) and
# ItemPlace::PlayerSlot reads and writes it there. This phase proves the
# fallback (an off-hand-only bottle stores ticks and /tiab time add reaches
# it) and the priority (a main-inventory bottle still wins).
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s weapon.offhand with tiab:time_in_a_bottle" >/dev/null
ctl wait 6 >/dev/null
ctl status | jq -e '.offhand.item == "tiab:time_in_a_bottle"' >/dev/null \
    || fail "the bottle is not in the off hand: $(ctl status | jq -c '{offhand}')"
info "$AX" 101 0 o0
ctl wait 60 >/dev/null
info "$AX" 101 0 o1
O_ACCRUED=$(( 20 * (((o1_T - 1) / 20) - ((o0_T - 1) / 20)) ))
[ $((o1_TOTAL - o0_TOTAL)) -eq "$O_ACCRUED" ] \
    || fail "the off-hand bottle's total grew $((o1_TOTAL - o0_TOTAL)) over $((o1_T - o0_T)) game ticks, expected $O_ACCRUED (20 a second): an off-hand-only bottle does not store ticks"
[ $((o1_STORED - o0_STORED)) -eq "$O_ACCRUED" ] \
    || fail "the off-hand bottle's stored grew $((o1_STORED - o0_STORED)), expected $O_ACCRUED"
say "tiab time add @s 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Added 5 seconds"))' >/dev/null \
    || fail "/tiab time add did not answer 'Added 5 seconds': $(ctl messages 10 | jq -c '.chat')"
info "$AX" 101 0 o2
O_ACCRUED=$(( 20 * (((o2_T - 1) / 20) - ((o1_T - 1) / 20)) ))
O_ADDED=$(( o2_TOTAL - o1_TOTAL - O_ACCRUED ))
if [ "$SELFTEST" = 9 ]; then
    echo "  (selftest: expecting the off-hand add to have landed 101 ticks)"
    [ "$O_ADDED" -eq 101 ] \
        || fail "the add landed $O_ADDED ticks on the off-hand bottle, expected 101 (selftest: must fail)"
else
    [ "$O_ADDED" -eq 100 ] \
        || fail "the add landed $O_ADDED ticks on the off-hand bottle, expected 100 (5 seconds x 20)"
fi
echo "  off hand only: stored $o0_STORED -> $o1_STORED over $((o1_T - o0_T)) game ticks; /tiab time add @s 5 landed $O_ADDED ticks"
# Control: a main-inventory bottle is still the account, exactly as before.
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 6 >/dev/null
info "$AX" 101 0 p0
say "tiab time add @s 5"
ctl wait 3 >/dev/null
info "$AX" 101 0 p1
P_ACCRUED=$(( 20 * (((p1_T - 1) / 20) - ((p0_T - 1) / 20)) ))
P_ADDED=$(( p1_TOTAL - p0_TOTAL - P_ACCRUED ))
[ "$P_ADDED" -eq 100 ] \
    || fail "the main-inventory control bottle received $P_ADDED ticks, expected 100"
# Priority: with both bottles the main-inventory one is the account (the off
# hand is only the fallback), and it is far from empty while the fresh
# off-hand bottle reads zero.
ctl command "item replace entity @s weapon.offhand with tiab:time_in_a_bottle" >/dev/null
ctl wait 4 >/dev/null
info "$AX" 101 0 q0
[ "$q0_STORED" -ge 100 ] \
    || fail "with bottles in the main inventory and the off hand the account read $q0_STORED stored, expected the main bottle (>= 100): the off hand is not the fallback"
echo "  main-inventory control: /tiab time add landed $P_ADDED ticks; with both bottles the account is the main one (stored $q0_STORED)"

echo "== P: the furnace family's other two ids: smoker and blast furnace =="
# `accelerated_family` covers all three furnace ids, but only minecraft:furnace
# was placed in game. Each fast-cooking block gets its own recipe (a smoker
# smokes food, a blast furnace blasts ore) and an untouched control of the same
# block; SELFTEST=12 inverts the smoker's cooking time and must fail.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
prove_fast_cooker smoker "$AX" 101 14 13 minecraft:smoker minecraft:potato 12
prove_fast_cooker blast "$AX" 101 6 5 minecraft:blast_furnace minecraft:iron_ore 0

echo "== Q: a fast-cooking id's fuel burn: one lit tick per accelerated tick =="
# The smoker's 2x fuel burn is not a two-per-tick decrement. The engine's own
# furnace tick lowers lit_time_remaining by one for every kind
# (crates/horizon-client/src/furnace.rs:147 `self.lit_remaining -= 1;`), and
# the 2x lives in the fuel's burn-time provider, evaluated with the block's
# fast-cooking flag when the fuel is lit: cooking/time_coal.json is
# `1600 / (fast ? cooking/fast_burn_time_reduction_factor
#              : cooking/normal_burn_time_reduction_factor)` (factors 2 and
# 1; FurnaceKind::fast() is smoker/blast furnace,
# horizon-client-render/src/containers.rs:156). Upstream's accelerator runs
# that same tick per accelerated tick, so the port's one-for-one lit
# decrement is the faithful rule, not a gap. This phase proves both halves in
# game: a fresh coal buys ~800 lit ticks in a smoker and ~1600 in a plain
# furnace, and an accelerated smoker's lit falls by exactly the game ticks it
# lived plus the accelerated ticks delivered, its untouched control by its
# own ticks alone. SELFTEST=13 inverts the per-tick factor to two and fails.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
for z in -5 -9; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:smoker" >/dev/null
done
ctl command "execute in minecraft:the_end run setblock $AX 101 -3 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -5)" = "minecraft:smoker" ] || fail "no smoker at $AX,101,-5"
[ "$(block_name "$AX" 101 -9)" = "minecraft:smoker" ] || fail "no control smoker at $AX,101,-9"
[ "$(block_name "$AX" 101 -3)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,-3"
for z in -5 -9; do
    ctl container "$AX" 101 "$z" minecraft:potato 64 >/dev/null
    ctl wait 2 >/dev/null
    ctl container "$AX" 101 "$z" minecraft:coal 64 >/dev/null
done
ctl container "$AX" 101 -3 minecraft:iron_ore 64 >/dev/null
ctl wait 2 >/dev/null
ctl container "$AX" 101 -3 minecraft:coal 64 >/dev/null
ctl wait 6 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $((AX - 1)).5 101 -6.5" >/dev/null
ctl wait 2 >/dev/null
info "$AX" 101 -5 q0
info "$AX" 101 -9 qc0
info "$AX" 101 -3 qf0
[ "$(field q0 KIND)" = furnace ] || fail "the readout calls the smoker '$(field q0 KIND)'"
[ "$(field q0 CT)" = 100 ] || fail "the smoker's cooking time is $(field q0 CT), expected 100 (the fast-cooking 2x speed)"
[ "$(field qf0 CT)" = 200 ] || fail "the furnace's cooking time is $(field qf0 CT), expected 200"
# A fresh coal's lit budget is the fuel's 1600 over the burn-time reduction
# factor the fast-cooking flag selects: 2 in a smoker, 1 in a furnace.
[ "$(field q0 LIT)" -le 800 ] && [ "$(field q0 LIT)" -ge 700 ] \
    || fail "a smoker's fresh coal budget reads $(field q0 LIT), expected about 800 (1600 over the fast-cooking 2x burn)"
[ "$(field qf0 LIT)" -le 1600 ] && [ "$(field qf0 LIT)" -ge 1500 ] \
    || fail "a furnace's fresh coal budget reads $(field qf0 LIT), expected about 1600"
[ $(( $(field qf0 LIT) - $(field q0 LIT) )) -ge 700 ] \
    || fail "the smoker's fuel budget is not about half the furnace's ($(field q0 LIT) vs $(field qf0 LIT)): the 2x burn is not in the fuel budget"
use_on "$AX" 101 -5
info "$AX" 101 -5 q1
[ "$(field q1 RATE)" = 1 ] || fail "the smoker use started at rate $(field q1 RATE), expected 1"
[ "$(field q1 REM)" -gt 0 ] || fail "no accelerator on the smoker after the use ($(field q1 LINE))"
ctl wait 10 >/dev/null
info "$AX" 101 -5 q2
info "$AX" 101 -9 qc2
ELAPSED=$(( $(field q2 T) - $(field q1 T) ))
DELIVERED=$(( $(field q1 REM) - $(field q2 REM) ))
LIT_FALL=$(( $(field q1 LIT) - $(field q2 LIT) ))
FACTOR=1
Q_VERDICT=""
if [ "$SELFTEST" = 13 ]; then
    FACTOR=2
    Q_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting two lit ticks per delivered accelerated tick)"
fi
EXPECTED_LIT=$((ELAPSED + FACTOR * DELIVERED))
QC_ELAPSED=$(( $(field qc2 T) - $(field qc0 T) ))
QC_FALL=$(( $(field qc0 LIT) - $(field qc2 LIT) ))
echo "  smoker: lit fell $LIT_FALL over $ELAPSED game ticks with $DELIVERED delivered (expected $EXPECTED_LIT at factor $FACTOR); control fell $QC_FALL over $QC_ELAPSED"
[ "$DELIVERED" -gt 0 ] || fail "the smoker accelerator delivered no block ticks"
[ "$(field q2 LIT)" -gt 0 ] || fail "the smoker's fuel ran out inside the window ($(field q2 LINE))"
[ "$LIT_FALL" -eq "$EXPECTED_LIT" ] \
    || fail "the smoker's lit fell $LIT_FALL over $ELAPSED game ticks with $DELIVERED accelerated ticks delivered, expected $EXPECTED_LIT$Q_VERDICT"
[ "$QC_FALL" -eq "$QC_ELAPSED" ] \
    || fail "the control smoker's lit fell $QC_FALL over $QC_ELAPSED game ticks, expected exactly its own ticks"

echo "== R: the campfire family's second id: soul campfire =="
# `accelerated_family` names both campfire ids and the unit test covers the
# branch, but phase G placed only minecraft:campfire in game. A soul campfire
# is the same block entity shape (four CookingTimes its own cookTick raises),
# so the same exact-timer proof applies: place it lit with one potato, click
# the bottle on it, and over a window the first CookingTimes slot must advance
# by exactly the game ticks it lived plus the accelerated ticks delivered,
# while an untouched soul campfire advances by its own ticks alone.
# SELFTEST=14 asserts one tick more and must fail.
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl give minecraft:potato 2 >/dev/null
ctl wait 4 >/dev/null
for z in "$RCZ" "$RHCZ"; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:soul_campfire[lit=true]" >/dev/null
done
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 "$RCZ")" = "minecraft:soul_campfire" ] || fail "no soul campfire at $AX,101,$RCZ"
[ "$(block_prop "$AX" 101 "$RCZ" lit)" = "true" ] || fail "the accelerated soul campfire is not lit"
[ "$(block_name "$AX" 101 "$RHCZ")" = "minecraft:soul_campfire" ] || fail "no control soul campfire at $AX,101,$RHCZ"
put_food "$AX" 101 "$RCZ" minecraft:potato
put_food "$AX" 101 "$RHCZ" minecraft:potato
info "$AX" 101 "$RCZ" r0
info "$AX" 101 "$RHCZ" rb0
[ "$r0_KIND" = campfire ] || fail "the readout calls the soul campfire '$r0_KIND'"
[ "$r0_OUT" = 1 ] || fail "the accelerated soul campfire holds $r0_OUT potatoes, expected 1"
[ "$r0_CT" = 600 ] || fail "the soul campfire's cooking time is $r0_CT, expected 600"
[ "$r0_LIT" = 1 ] || fail "the readout says the soul campfire is unlit (lit=$r0_LIT)"
[ "$rb0_OUT" = 1 ] || fail "the control soul campfire holds $rb0_OUT potatoes, expected 1"
use_on "$AX" 101 "$RCZ" up
info "$AX" 101 "$RCZ" r1
[ "$r1_RATE" = 1 ] || fail "the soul campfire use started at rate $r1_RATE, expected 1"
[ "$r1_REM" -gt 0 ] || fail "no accelerator on the soul campfire after the use ($r1_LINE)"
ctl wait 100 >/dev/null
info "$AX" 101 "$RCZ" r2
info "$AX" 101 "$RHCZ" rb2
ELAPSED=$((r2_T - r1_T))
DELIVERED=$((r1_REM - r2_REM))
ACC_ADVANCE=$((r2_COOK - r1_COOK))
CTL_ADVANCE=$((rb2_COOK - rb0_COOK))
echo "  over $ELAPSED game ticks the soul campfire's timer advanced $ACC_ADVANCE ($DELIVERED of them accelerated); the control's advanced $CTL_ADVANCE"
[ "$DELIVERED" -gt 0 ] || fail "the accelerator delivered no soul campfire ticks"
R_VERDICT=""
if [ "$SELFTEST" = 14 ]; then
    R_VERDICT=" (selftest: must fail)"
    echo "  (selftest: asserting the soul campfire took one tick too many)"
    [ "$ACC_ADVANCE" -eq $((ELAPSED + DELIVERED + 1)) ] \
        || fail "the soul campfire's timer advanced $ACC_ADVANCE, expected $((ELAPSED + DELIVERED + 1))$R_VERDICT"
else
    [ "$ACC_ADVANCE" -eq $((ELAPSED + DELIVERED)) ] \
        || fail "the soul campfire's timer advanced $ACC_ADVANCE, expected the $ELAPSED game ticks plus the $DELIVERED accelerated ticks"
fi
[ "$CTL_ADVANCE" -eq "$((rb2_T - rb0_T))" ] \
    || fail "the control soul campfire's timer advanced $CTL_ADVANCE, expected exactly its $((rb2_T - rb0_T)) game ticks"
[ "$r2_COOK" -lt "$r2_CT" ] || fail "the soul campfire finished before the assertion window ended"

echo "== S: an unlit campfire cools two a tick, its own cooldown and the accelerator's =="
# `campfire_progress(.., Fire::Unlit)` is unit-tested (an_unlit_campfire_cools_
# two_ticks_a_tick) but no in-game phase placed an unlit campfire. A lit
# campfire's own cookTick raises its first CookingTimes slot a tick; once the
# potato has cooked past 300 the block is set to lit=false (the same block, so
# the block entity keeps its Items and CookingTimes) and the bottle is clicked
# on it. An unlit campfire's cooldownTick takes two off each occupied slot a
# tick, and every accelerated step takes another two, so over a window the
# first slot must fall by exactly 2 * (elapsed game ticks + delivered
# accelerated ticks), while an untouched unlit control falls by 2 * its own
# ticks. SELFTEST=15 asserts a 1x factor and must fail.
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl give minecraft:potato 2 >/dev/null
ctl wait 4 >/dev/null
for z in "$SCZ" "$SHCZ"; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:campfire[lit=true]" >/dev/null
done
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 "$SCZ")" = "minecraft:campfire" ] || fail "no campfire at $AX,101,$SCZ"
[ "$(block_name "$AX" 101 "$SHCZ")" = "minecraft:campfire" ] || fail "no control campfire at $AX,101,$SHCZ"
put_food "$AX" 101 "$SCZ" minecraft:potato
put_food "$AX" 101 "$SHCZ" minecraft:potato
s0_COOK=0
for _ in $(seq 1 40); do
    info "$AX" 101 "$SCZ" s0
    [ "$s0_COOK" -gt 300 ] && break
    ctl wait 20 >/dev/null
done
[ "$s0_COOK" -gt 300 ] || fail "the lit campfire never cooked past 300 (cook=$s0_COOK)"
# lit=false on the same block: the block entity is valid for both states, so
# its potato and timers survive (asserted below, out=1).
for z in "$SCZ" "$SHCZ"; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:campfire[lit=false]" >/dev/null
done
ctl wait 4 >/dev/null
[ "$(block_prop "$AX" 101 "$SCZ" lit)" = "false" ] || fail "the accelerated campfire is still lit after lit=false"
[ "$(block_prop "$AX" 101 "$SHCZ" lit)" = "false" ] || fail "the control campfire is still lit after lit=false"
info "$AX" 101 "$SCZ" s1
info "$AX" 101 "$SHCZ" sb1
[ "$s1_KIND" = campfire ] || fail "the readout calls the unlit campfire '$s1_KIND'"
[ "$s1_OUT" = 1 ] || fail "the unlit campfire holds $s1_OUT potatoes, expected 1 (did setblock drop the block entity?)"
[ "$s1_LIT" = 0 ] || fail "the readout says lit=$s1_LIT after lit=false"
[ "$s1_CT" = 600 ] || fail "the unlit campfire's cooking time is $s1_CT, expected 600"
[ "$s1_COOK" -gt 0 ] || fail "the unlit campfire's timer is already at its floor ($s1_LINE)"
[ "$sb1_OUT" = 1 ] || fail "the control unlit campfire holds $sb1_OUT potatoes, expected 1"
say "tiab time add @s 60"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Added 60 seconds"))' >/dev/null \
    || fail "/tiab time add did not answer 'Added 60 seconds': $(ctl messages 10 | jq -c '.chat')"
use_on "$AX" 101 "$SCZ" up
info "$AX" 101 "$SCZ" s2
[ "$s2_RATE" = 1 ] || fail "the unlit campfire use started at rate $s2_RATE, expected 1"
[ "$s2_REM" -gt 0 ] || fail "no accelerator on the unlit campfire after the use ($s2_LINE)"
ctl wait 40 >/dev/null
info "$AX" 101 "$SCZ" s3
info "$AX" 101 "$SHCZ" sb3
ELAPSED=$((s3_T - s2_T))
DELIVERED=$((s2_REM - s3_REM))
ACC_FALL=$((s2_COOK - s3_COOK))
CTL_FALL=$((sb1_COOK - sb3_COOK))
FACTOR=2
S_VERDICT=""
if [ "$SELFTEST" = 15 ]; then
    FACTOR=1
    S_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting a 1x cooling factor)"
fi
EXPECTED_FALL=$((FACTOR * (ELAPSED + DELIVERED)))
echo "  unlit campfire: timer fell $ACC_FALL over $ELAPSED game ticks with $DELIVERED delivered (expected $EXPECTED_FALL at factor $FACTOR); control fell $CTL_FALL over $((sb3_T - sb1_T))"
[ "$DELIVERED" -gt 0 ] || fail "the unlit campfire accelerator delivered no block ticks"
[ "$s3_COOK" -gt 0 ] || fail "the unlit campfire hit its floor inside the window, so its fall is clamped ($s3_LINE)"
[ "$ACC_FALL" -eq "$EXPECTED_FALL" ] \
    || fail "the unlit campfire's timer fell $ACC_FALL over $ELAPSED game ticks with $DELIVERED accelerated ticks delivered, expected $EXPECTED_FALL at factor $FACTOR$S_VERDICT"
[ "$CTL_FALL" -eq "$((2 * (sb3_T - sb1_T)))" ] \
    || fail "the control unlit campfire's timer fell $CTL_FALL, expected exactly twice its $((sb3_T - sb1_T)) game ticks"

echo "== T: a fuel boundary inside one accelerated step =="
# The accelerator fast-forwards the saved timers; it cannot run the furnace's
# own tick. When the last lit tick of a fuel burns out, that game tick's
# accelerated ticks are therefore dropped: upstream's per-tick loop consumes
# the next fuel inside the same tick and keeps going. This phase pins the drop.
# The furnace at z=$FTZ is accelerated to rate 8, its coal taken out and one lit
# tick merged in: the engine's own tick burns it, the accelerator delivers
# nothing afterwards (the cook falls two a game tick, the unlit furnace's own
# cooldown) while the accelerator's remaining budget keeps falling. The
# fuelled control at z=$TCZ, with no accelerator, relights from its coal and
# cooks one a tick, so the drop is the accelerator's, not the furnace's.
# SELFTEST=16 expects the accelerated ticks to keep cooking after the
# boundary and must fail.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 100 15 $((X0 + 4)) 100 18 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 101 15 $((X0 + 4)) 108 18 minecraft:air" >/dev/null
ctl wait 6 >/dev/null
FTZ=16
TCZ=17
for z in "$FTZ" "$TCZ"; do
    ctl command "execute in minecraft:the_end run setblock $AX 101 $z minecraft:furnace" >/dev/null
done
ctl wait 4 >/dev/null
for z in "$FTZ" "$TCZ"; do
    ctl container "$AX" 101 "$z" minecraft:iron_ore 64 >/dev/null
    ctl wait 2 >/dev/null
    ctl container "$AX" 101 "$z" minecraft:coal 64 >/dev/null
done
ctl wait 6 >/dev/null
# Four creative uses: rate 1 -> 2 -> 4 -> 8 on the furnace at z=$FTZ.
for _ in 1 2 3 4; do use_on "$AX" 101 "$FTZ"; done
info "$AX" 101 "$FTZ" t8
[ "$t8_RATE" = 8 ] || fail "the fuel-boundary accelerator reached rate $t8_RATE, expected 8 after four uses"
# The last lit tick, with the coal gone: the next step has nothing left to burn.
ctl command "execute in minecraft:the_end run item replace block $AX 101 $FTZ container.1 with air" >/dev/null
ctl command "execute in minecraft:the_end run data merge block $AX 101 $FTZ {lit_time_remaining:1,lit_total_time:1,cooking_time_spent:150,cooking_total_time:200}" >/dev/null
ctl command "execute in minecraft:the_end run data merge block $AX 101 $TCZ {lit_time_remaining:1,lit_total_time:1,cooking_time_spent:0,cooking_total_time:200}" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 "$FTZ" tp0
info "$AX" 101 "$TCZ" tc0
ctl wait 6 >/dev/null
info "$AX" 101 "$FTZ" tp1
info "$AX" 101 "$TCZ" tc1
ELAPSED=$((tp1_T - tp0_T))
ACC_ADVANCE=$((tp1_COOK - tp0_COOK))
CTL_ADVANCE=$((tc1_COOK - tc0_COOK))
CTL_ELAPSED=$((tc1_T - tc0_T))
echo "  fuel boundary: over $ELAPSED game ticks the accelerated cook advanced $ACC_ADVANCE (the accelerator spent $((tp0_REM - tp1_REM)) of its remaining); the fuelled control's advanced $CTL_ADVANCE with lit $tc0_LIT -> $tc1_LIT"
[ "$tp0_LIT" = 0 ] && [ "$tp1_LIT" = 0 ] \
    || fail "the boundary furnace reads lit=$tp0_LIT then $tp1_LIT, expected 0 (did the coal removal or the merge fail?)"
[ "$tp0_REM" -gt "$tp1_REM" ] \
    || fail "the accelerator's remaining did not fall across the window ($tp0_REM -> $tp1_REM)"
[ "$tc1_LIT" -gt 1000 ] \
    || fail "the fuelled control furnace reads lit=$tc1_LIT, expected a fresh coal: it did not relight"
[ "$CTL_ADVANCE" -eq "$CTL_ELAPSED" ] \
    || fail "the fuelled control's cook advanced $CTL_ADVANCE over $CTL_ELAPSED game ticks, expected exactly its own ticks"
if [ "$SELFTEST" = 16 ]; then
    echo "  (selftest: expecting the rate-8 step to keep cooking after the boundary)"
    [ "$ACC_ADVANCE" -eq $((9 * ELAPSED)) ] \
        || fail "the cook advanced $ACC_ADVANCE over $ELAPSED game ticks after the fuel boundary, expected $((9 * ELAPSED)) (the furnace's own tick plus the rate-8 step) (selftest: must fail)"
else
    [ "$ACC_ADVANCE" -eq $((-2 * ELAPSED)) ] \
        || fail "the cook advanced $ACC_ADVANCE over $ELAPSED game ticks after the fuel boundary, expected $((-2 * ELAPSED)): the unlit furnace's own cooldown, with the accelerated ticks dropped at zero lit"
fi

echo "== U: /tiab time remove takes exactly five seconds from the account =="
# Every earlier phase used `tiab time remove @s 9999` only as a reset, so the
# remove branch's own reply and decrement were never asserted. With a bottle
# holding 200+ stored ticks, one remove of 5 s takes exactly 100 (5 x 20),
# leaves `total` untouched and answers "Removed 5 seconds"; with no bottle
# carried the command answers upstream's refusal line. SELFTEST=17 expects 101.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 6 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 0.5" >/dev/null
ctl wait 2 >/dev/null
say "tiab time add @s 10"
ctl wait 3 >/dev/null
info "$AX" 101 0 u0
[ "$u0_STORED" -ge 200 ] || fail "phase U needs 200+ stored ticks before the remove, has $u0_STORED ($u0_LINE)"
say "tiab time remove @s 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Removed 5 seconds"))' >/dev/null \
    || fail "/tiab time remove did not answer 'Removed 5 seconds': $(ctl messages 10 | jq -c '.chat')"
info "$AX" 101 0 u1
U_ACCRUED=$(( 20 * (((u1_T - 1) / 20) - ((u0_T - 1) / 20)) ))
U_REMOVED=$(spent_between "$u0_STORED" "$u0_T" "$u1_STORED" "$u1_T")
# remove never touches total (upstream TiabCommand.java:91): the only total
# movement inside the window is the end-of-second accrual, exactly.
[ $((u1_TOTAL - u0_TOTAL)) -eq "$U_ACCRUED" ] \
    || fail "the remove moved total by $((u1_TOTAL - u0_TOTAL)) over the window (t=$u0_T..$u1_T), expected exactly the $U_ACCRUED accrued ticks"
U_EXPECT=100
U_VERDICT=""
if [ "$SELFTEST" = 17 ]; then
    U_EXPECT=101
    U_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the remove to have taken 101 ticks)"
fi
[ "$U_REMOVED" -eq "$U_EXPECT" ] \
    || fail "the remove took $U_REMOVED ticks, expected $U_EXPECT (5 seconds x 20)$U_VERDICT"
echo "  /tiab time remove @s 5: stored $u0_STORED (t=$u0_T) -> $u1_STORED (t=$u1_T); $U_ACCRUED accrued inside the window, so the remove took $U_REMOVED ticks"
# No bottle carried: the command refuses with upstream's line and takes nothing.
ctl command "clear @s" >/dev/null
ctl wait 4 >/dev/null
say "tiab time remove @s 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("No Time in a bottle item in inventory"))' >/dev/null \
    || fail "with no bottle /tiab time remove did not answer the refusal: $(ctl messages 10 | jq -c '.chat')"
echo "  with no bottle: the refusal line is answered"

echo "== V: an over-balance /tiab time remove clamps the account at zero =="
# Every earlier phase used `tiab time remove @s 9999` only as a reset, so the
# clamp of a remove larger than the balance had no assertion of its own (its
# unit rule is `remove_takes_ticks_but_never_below_zero`, runtime.rs). A fresh
# bottle holds under one second (stored < 20) and is read just after a
# boundary, so the 5 s remove (100 ticks) lands before the next end-of-second
# step: the next read is exactly the ticks re-stored since the first one
# (never negative), `total` moves by that accrual alone (remove never touches
# it), and the reply is still "Removed 5 seconds". SELFTEST=18 expects one
# tick more than the residual.
ctl command "gamemode creative" >/dev/null
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 0.5" >/dev/null
ctl wait 2 >/dev/null
V_READY=0
for _ in 1 2 3 4 5 6 7 8; do
    ctl command "clear @s" >/dev/null
    ctl give tiab:time_in_a_bottle 1 >/dev/null
    ctl wait 1 >/dev/null
    info "$AX" 101 0 v0
    # t%20 in 1..=10: the last boundary is 1..10 ticks past (done), the next
    # is 10..19 ticks away, well after the remove executes.
    PHASE=$((v0_T % 20))
    if [ "$v0_STORED" -lt 20 ] && [ "$PHASE" -ge 1 ] && [ "$PHASE" -le 10 ]; then
        V_READY=1
        break
    fi
done
[ "$V_READY" = 1 ] \
    || fail "no read with stored < 20 just after a boundary (last: $v0_LINE)"
say "tiab time remove @s 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Removed 5 seconds"))' >/dev/null \
    || fail "the over-balance remove did not answer 'Removed 5 seconds': $(ctl messages 10 | jq -c '.chat')"
info "$AX" 101 0 v1
V_ACCRUED=$(( 20 * (((v1_T - 1) / 20) - ((v0_T - 1) / 20)) ))
[ $((v1_TOTAL - v0_TOTAL)) -eq "$V_ACCRUED" ] \
    || fail "the over-balance remove moved total by $((v1_TOTAL - v0_TOTAL)) over the window (t=$v0_T..$v1_T), expected exactly the $V_ACCRUED accrued ticks"
V_EXPECT=$V_ACCRUED
V_VERDICT=""
if [ "$SELFTEST" = 18 ]; then
    V_EXPECT=$((V_ACCRUED + 1))
    V_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting $V_EXPECT stored ticks left, one more than the accrual)"
fi
[ "$v1_STORED" -ge 0 ] \
    || fail "the bottle reads a negative stored value $v1_STORED after the remove"
[ "$v1_STORED" -eq "$V_EXPECT" ] \
    || fail "after removing 5 s from $v0_STORED stored ticks the bottle reads $v1_STORED (t=$v0_T..$v1_T), expected $V_EXPECT: the $V_ACCRUED ticks re-stored since the read$V_VERDICT"
echo "  over-balance remove: stored $v0_STORED (t=$v0_T) -> $v1_STORED (t=$v1_T); $V_ACCRUED accrued inside the window, never negative"

echo "== W: the /tiab time refusal branches (target, seconds, permission) =="
# The command path is asserted for add (O), remove (U) and the clamp (V); its
# three refusal branches were unproven. The two non-permission branches run
# where the player is an operator: the target resolves before the account is
# read and the seconds parse after it, so a broken branch would add 100 ticks
# to the acting player's bottle.
ctl command "gamemode creative" >/dev/null
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 0.5" >/dev/null
ctl wait 2 >/dev/null
info "$AX" 101 0 w0
say "tiab time add NotAPlayer 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Only the acting player can be targeted at this pin"))' >/dev/null \
    || fail "/tiab time add NotAPlayer did not answer the target refusal: $(ctl messages 10 | jq -c '.chat')"
echo "  a non-acting target: the target line is answered"
say "tiab time add @s xyz"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Seconds must be a whole number"))' >/dev/null \
    || fail "/tiab time add @s xyz did not answer the seconds refusal: $(ctl messages 10 | jq -c '.chat')"
echo "  a non-integer second: the seconds line is answered"
info "$AX" 101 0 w1
W_ACCRUED=$(( 20 * (((w1_T - 1) / 20) - ((w0_T - 1) / 20)) ))
[ $((w1_TOTAL - w0_TOTAL)) -eq "$W_ACCRUED" ] \
    || fail "the two refused commands moved total by $((w1_TOTAL - w0_TOTAL)) over the window (t=$w0_T..$w1_T), expected exactly the $W_ACCRUED accrued ticks"
[ $((w1_STORED - w0_STORED)) -eq "$W_ACCRUED" ] \
    || fail "the two refused commands moved stored by $((w1_STORED - w0_STORED)) over the window (t=$w0_T..$w1_T), expected exactly the $W_ACCRUED accrued ticks"

# The permission branch needs a player below level 2. The singleplayer owner
# reads as level 4 whenever the world allows commands (`Player.permissions()`,
# the owner's `allow_commands` branch in native_player_modes.rs), and `deop`
# does not lower that: the owner's level is not the operator list's. So this leg
# opens a second world WITHOUT --creative (a new world's Allow Commands follows
# it): the owner is level 0 there and the same command is refused before it
# reads the account. SELFTEST=19 expects the add to have landed anyway.
ctl quit >/dev/null 2>&1 || true
sleep 2
echo "== W (continued): the permission refusal in a world without commands =="
launch "$WORLD_PERM" survival
# Creative so the arena teleport cannot kill the player; the game mode does not
# change the permission level.
ctl command "gamemode creative" >/dev/null
arena
# A new world's clock starts over, and info() rejects a read at or below the
# previous one.
LAST_T=-1
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 6 >/dev/null
info "$AX" 101 0 w2
say "tiab time add @s 5"
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("You do not have permission to use this command"))' >/dev/null \
    || fail "a level-0 player's /tiab time add did not answer the permission refusal: $(ctl messages 10 | jq -c '.chat')"
info "$AX" 101 0 w3
W3_ACCRUED=$(( 20 * (((w3_T - 1) / 20) - ((w2_T - 1) / 20)) ))
W3_EXPECT=$((w2_STORED + W3_ACCRUED))
W3_VERDICT=""
if [ "$SELFTEST" = 19 ]; then
    W3_EXPECT=$((W3_EXPECT + 100))
    W3_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the refused add to have landed 100 ticks)"
fi
[ $((w3_TOTAL - w2_TOTAL)) -eq "$W3_ACCRUED" ] \
    || fail "the refused add moved total by $((w3_TOTAL - w2_TOTAL)) over the window (t=$w2_T..$w3_T), expected exactly the $W3_ACCRUED accrued ticks"
[ "$w3_STORED" -eq "$W3_EXPECT" ] \
    || fail "after the refused add the bottle reads $w3_STORED stored (t=$w2_T..$w3_T), expected $W3_EXPECT: the $W3_ACCRUED ticks accrued and nothing added$W3_VERDICT"
echo "  a level-0 player: the permission line is answered; stored $w2_STORED -> $w3_STORED ($W3_ACCRUED accrued, nothing added)"

echo "== X: the /tiab info reach refusal (and the operator's read) =="
# `/tiab info` is a diagnostic readout of a block's timers and its output slot:
# runtime::info_permitted allows it within INFO_REACH (6 blocks) or, as an
# administrative read, anywhere for an operator. Phase W proved this world's
# owner is below level 2; the same owner stands 10 blocks from a furnace here.
#
# A readout the source may not see: `/tiab info` answers the denial line and
# prints no readout. The request carries its own sequence number like info()'s,
# so the absent readout is attributed exactly (a stale line can never be
# mistaken for this one). SELFTEST=20 inverts the expectation (the far read must
# have printed a readout) and must fail.
info_denied() { # info_denied X Y Z PREFIX
    local x=$1 y=$2 z=$3 prefix=$4 seq chats logs denial=0 readout=0 expect=0 verdict=""
    INFO_SEQ=$((INFO_SEQ + 1)); seq=$INFO_SEQ
    say "tiab info $x $y $z $seq"
    ctl wait 3 >/dev/null
    chats=$(ctl messages 20 | jq -r '.chat[]')
    logs=$(ctl logs --lines 200 2>/dev/null || true)
    grep -qF "too far away; stand within 6 blocks of the furnace or ask an operator" <<<"$chats" \
        && denial=1
    if grep -q "^tiab $x,$y,$z n=$seq " <<<"$chats" \
        || grep -q "tiab $x,$y,$z n=$seq " <<<"$logs"; then
        readout=1
    fi
    if [ "$SELFTEST" = 20 ]; then
        expect=1
        verdict=" (selftest: must fail)"
        echo "  (selftest: expecting the far read $x,$y,$z to print a readout)"
    fi
    if [ "$expect" = 0 ]; then
        [ "$denial" = 1 ] \
            || fail "a far /tiab info ($x,$y,$z, sequence $seq) did not answer the denial line; chat: $(tr '\n' '|' <<<"$chats")"
        [ "$readout" = 0 ] \
            || fail "a far /tiab info ($x,$y,$z, sequence $seq) printed a readout"
    else
        [ "$readout" = 1 ] \
            || fail "selftest: the far /tiab info ($x,$y,$z, sequence $seq) printed no readout$verdict"
    fi
    printf -v "${prefix}_DENIAL" '%s' "$denial"
    printf -v "${prefix}_READOUT" '%s' "$readout"
    echo "  far read $x,$y,$z (sequence $seq): denial=$denial readout=$readout"
}

ctl command "execute in minecraft:the_end run setblock $AX 101 0 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 0)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,0 in the permission world"
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -9.5" >/dev/null
ctl wait 2 >/dev/null
info_denied "$AX" 101 0 x0
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -4.5" >/dev/null
ctl wait 2 >/dev/null
info "$AX" 101 0 x1
[ "$x1_KIND" = furnace ] || fail "within reach the readout calls the furnace '$x1_KIND' ($x1_LINE)"
echo "  within reach: the same block reads (kind=$x1_KIND, acc=$x1_RATE x $x1_REM)"

# Back in the commands world the operator reads the same block from the same
# distance: the permission bypass, not reach, is what allows it.
ctl quit >/dev/null 2>&1 || true
sleep 2
echo "== X (continued): the operator reads the same block from 10 blocks =="
launch
LAST_T=-1
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -9.5" >/dev/null
ctl wait 2 >/dev/null
info "$AX" 101 0 x2
[ "$x2_KIND" = furnace ] || fail "the operator's far readout calls the furnace '$x2_KIND' ($x2_LINE)"
echo "  at 10 blocks an operator reads it: kind=$x2_KIND, t=$x2_T"

echo "== Y: the /tiab info argument parse refusal =="
# The last unasserted command branch: the arm that answers
# "tiab info needs x y z n" when the six-word request's numbers do not parse
# (src/lib.rs, the `let (Ok(x), Ok(y), Ok(z), Ok(n)) = (...) else` arm). Two
# forms reach it: a non-integer coordinate and a non-integer sequence number.
# A fresh furnace at z=1 gives the requests a position no earlier readout
# names, so any readout for it is theirs. A five-word request without `n`
# never reaches the arm (the pattern is six words exactly): it falls through
# to the command tree, which answers its own parse error - recorded, not
# asserted as the mod's line. SELFTEST=21 inverts the first expected reply
# (the malformed request must have printed a readout) and must fail.
ctl command "execute in minecraft:the_end run setblock $AX 101 1 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 1)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,1"
say "tiab info $AX 101 x 5"
ctl wait 3 >/dev/null
say "tiab info $AX 101 0 x"
ctl wait 3 >/dev/null
Y_CHATS=$(ctl messages 50 | jq -r '.chat[]')
Y_NEEDS=$(grep -cF "tiab info needs x y z n" <<<"$Y_CHATS" || true)
Y_READS=$(grep -cE "^tiab $AX,101,1 n=" <<<"$Y_CHATS" || true)
[ "$Y_NEEDS" -eq 2 ] \
    || fail "the two malformed /tiab info requests answered the needs line $Y_NEEDS time(s), expected 2; chat: $(tr '\n' '|' <<<"$Y_CHATS")"
if [ "$SELFTEST" = 21 ]; then
    echo "  (selftest: expecting the malformed /tiab info to have printed a readout)"
    [ "$Y_READS" -eq 1 ] \
        || fail "selftest: the malformed /tiab info printed no readout for $AX,101,1 (selftest: must fail)"
else
    [ "$Y_READS" -eq 0 ] \
        || fail "a malformed /tiab info printed a readout for $AX,101,1: $(grep -E "^tiab $AX,101,1 n=" <<<"$Y_CHATS")"
fi
echo "  a non-integer coordinate and a non-integer n: the needs line is answered twice, no readout for either"
# The five-word form (no n): the arm matches six words exactly, so the tree
# answers. Recorded for the brief's first case; no mod-line claim. The needs
# count must not grow (a five-word request is not the arm).
say "tiab info $AX 101 1"
ctl wait 3 >/dev/null
Y_CHATS2=$(ctl messages 50 | jq -r '.chat[]')
Y_NEEDS2=$(grep -cF "tiab info needs x y z n" <<<"$Y_CHATS2" || true)
[ "$Y_NEEDS2" -eq "$Y_NEEDS" ] \
    || fail "the five-word /tiab info answered the needs line ($Y_NEEDS -> $Y_NEEDS2); the arm matches six words exactly"
# `ctl messages` is newest first: the two newest lines are the tree's error and
# its context line; tac prints them in reading order.
echo "  five words (no n): no needs line, the tree answers: $(head -2 <<<"$Y_CHATS2" | tac | tr '\n' '|')"
info "$AX" 101 1 y1
[ "$y1_KIND" = furnace ] || fail "after the refusals the same block reads '$y1_KIND' ($y1_LINE)"
echo "  the same block still reads: kind=$y1_KIND, t=$y1_T"

echo "== Z: the carried lang files render in game (es_es, then en_us) =="
# The jar ships eight locales and the package carries them, but only en_us's
# keys are covered by the unit tests: no in-game phase proved a non-English
# locale renders. The client language is an option (options-set lang is the
# options screen's own path: options.rs "lang" => load_language), and a
# Text::translate crosses to the client in a chat component exactly as the
# tooltip's lines do, so /tellraw with the tooltip's own keys and clock parts
# renders through the same client language manager. The bottle's real tooltip
# is hovered in the inventory afterwards and captured for the frame verdict.
# SELFTEST=22 expects the es_es render in English and must fail.
STORED_KEY=item.tiab.time_in_a_bottle.tooltip.stored_time
TOTAL_KEY=item.tiab.time_in_a_bottle.tooltip.total_accumulated_time
lang_line() { # lang_line KEY H M S -> the newest chat line after the tellraw
    local before after i
    before=$(ctl messages 1 | jq -r '.chat[0] // ""')
    ctl command "tellraw @s {\"translate\":\"$1\",\"with\":[\"$2\",\"$3\",\"$4\"]}" >/dev/null
    for i in 1 2 3 4 5; do
        ctl wait 2 >/dev/null
        after=$(ctl messages 1 | jq -r '.chat[0] // ""')
        [ "$after" != "$before" ] && break
    done
    printf '%s' "$after"
}
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 6 >/dev/null
say "tiab time add @s 20"
ctl wait 3 >/dev/null
info "$AX" 101 1 z0
Z_SECS=$((z0_STORED / 20))
Z_H=$(printf '%02d' $((Z_SECS / 3600)))
Z_M=$(printf '%02d' $((Z_SECS % 3600 / 60)))
Z_S=$(printf '%02d' $((Z_SECS % 60)))
ctl options-set lang es_es >/dev/null
ctl wait 3 >/dev/null
Z_ES_STORED=$(lang_line "$STORED_KEY" "$Z_H" "$Z_M" "$Z_S")
Z_ES_EXPECT="Tiempo Almacenado $Z_H:$Z_M:$Z_S"
Z_VERDICT=""
if [ "$SELFTEST" = 22 ]; then
    Z_ES_EXPECT="Stored time $Z_H:$Z_M:$Z_S"
    Z_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the es_es render in English)"
fi
[ "$Z_ES_STORED" = "$Z_ES_EXPECT" ] \
    || fail "in es_es the tooltip's stored-time key renders '$Z_ES_STORED', expected '$Z_ES_EXPECT'$Z_VERDICT"
Z_ES_TOTAL=$(lang_line "$TOTAL_KEY" "$Z_H" "$Z_M" "$Z_S")
[ "$Z_ES_TOTAL" = "Tiempo Total Acumulado $Z_H:$Z_M:$Z_S" ] \
    || fail "in es_es the tooltip's total-accumulated key renders '$Z_ES_TOTAL', expected 'Tiempo Total Acumulado $Z_H:$Z_M:$Z_S'"
echo "  es_es: '$Z_ES_STORED' / '$Z_ES_TOTAL'"
ctl options-set lang en_us >/dev/null
ctl wait 3 >/dev/null
Z_EN_STORED=$(lang_line "$STORED_KEY" "$Z_H" "$Z_M" "$Z_S")
[ "$Z_EN_STORED" = "Stored time $Z_H:$Z_M:$Z_S" ] \
    || fail "in en_us the same key renders '$Z_EN_STORED', expected 'Stored time $Z_H:$Z_M:$Z_S' (the language, not the file, is what changed)"
echo "  en_us: '$Z_EN_STORED' (the same key, the other language)"
# The bottle's own tooltip: hover hotbar slot 0 in the inventory and capture
# the frame in both languages. The digits may advance by a second between the
# read and the hover; the frame verdict reads the line and the clock's shape.
ctl options-set lang es_es >/dev/null
ctl wait 3 >/dev/null
ctl open-inventory >/dev/null
ctl wait 3 >/dev/null
Z_SLOT=$(ctl ui | jq -r '.widgets[] | select(.id == "slot-0") | "\(.bounds[0] + 8) \(.bounds[1] + 8) \(.stack.item // "none")"' | head -1)
read -r ZX ZY Z_ITEM <<<"$Z_SLOT"
[ "$Z_ITEM" = "tiab:time_in_a_bottle" ] \
    || fail "hotbar slot 0 carries '$Z_ITEM', not the bottle: $(ctl ui | jq -c '[.widgets[] | select(.kind == "slot") | {id, stack}]' | head -c 600)"
ctl scroll-at "$ZX" "$ZY" 0 >/dev/null
ctl wait 3 >/dev/null
ctl screenshot "$SHOT_DIR/phasez-tooltip-es_es-s${SELFTEST}.png" >/dev/null
ctl close >/dev/null
ctl options-set lang en_us >/dev/null
ctl wait 3 >/dev/null
ctl open-inventory >/dev/null
ctl wait 3 >/dev/null
ctl scroll-at "$ZX" "$ZY" 0 >/dev/null
ctl wait 3 >/dev/null
ctl screenshot "$SHOT_DIR/phasez-tooltip-en_us-s${SELFTEST}.png" >/dev/null
ctl close >/dev/null
echo "  tooltip frames: es_es and en_us over hotbar slot 0 at $ZX,$ZY"
info "$AX" 101 1 z1

echo "== AA: the carried creative tab lists the bottle =="
# `data/tiab/horizon/creative_tab/tiab.json` (written by assemble_content.py
# from upstream's `Registration.TIAB_CREATIVE_TAB`: icon and one item, the
# title the item's own translation key) is the last carried data family with
# no in-game assertion. The creative screen draws its tabs as plain sprites,
# not labelled widgets (`record_as` is never called there; only the pad
# registers them as focus targets), so `ctl click <id>` cannot name a tab.
# The mod tab is the first tab of page 1 (ten tabs to a page, and tiab is the
# only mod installed), the `>` page button selects it, and the parsed check
# reads the tab's own display slots (900..944 = the tab's item list).
# `es_es` is set first so the title drawn over the panel is the carried
# Spanish one, read in the frame verdict.
# SELFTEST=23 expects the tab empty and must fail.
ctl options-set lang es_es >/dev/null
ctl wait 3 >/dev/null
ctl open-inventory >/dev/null
ctl wait 3 >/dev/null
AA_UI=$(ctl ui)
AA_SCREEN=$(jq -r '.screen' <<<"$AA_UI")
[ "$AA_SCREEN" = creative ] || fail "open-inventory opened '$AA_SCREEN', not the creative screen"
AA_W=$(jq -r '.gui_size[0] | floor' <<<"$AA_UI")
AA_H=$(jq -r '.gui_size[1] | floor' <<<"$AA_UI")
AA_OX=$(( (AA_W - 195) / 2 ))
AA_OY=$(( (AA_H - 136) / 2 ))
aa_display_items() { # the selected tab's display slots: one item id per non-empty slot
    ctl ui | jq -r '[.widgets[] | select(.kind == "slot")
        | select((.id | sub("^slot-"; "") | tonumber) >= 900)
        | .stack.item] | map(select(. != null)) | .[]'
}
# NeoForge's page buttons sit 20 square, 50 above the screen's left and right
# edges: click the right one to show page 1 (the mods' page).
ctl click-at $((AA_OX + 195 - 10)) $((AA_OY - 40)) >/dev/null
ctl wait 3 >/dev/null
AA_ITEMS=$(aa_display_items | tr '\n' ' ')
AA_ITEMS=${AA_ITEMS% }
AA_EXPECT=tiab:time_in_a_bottle
AA_VERDICT=""
if [ "$SELFTEST" = 23 ]; then
    AA_EXPECT=""
    AA_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the creative tab empty)"
fi
[ "$AA_ITEMS" = "$AA_EXPECT" ] \
    || fail "the creative tab shows '$AA_ITEMS', expected '$AA_EXPECT'$AA_VERDICT"
# The tab's own button (column 0 of the top row, y = -28..4 from the panel):
# clicking it keeps the same tab and the same list.
ctl click-at $((AA_OX + 13)) $((AA_OY - 14)) >/dev/null
ctl wait 3 >/dev/null
AA_ITEMS2=$(aa_display_items | tr '\n' ' ')
AA_ITEMS2=${AA_ITEMS2% }
[ "$AA_ITEMS2" = "$AA_ITEMS" ] \
    || fail "clicking the tab changed its list: '$AA_ITEMS' -> '$AA_ITEMS2'"
echo "  page 1's first tab holds exactly: $AA_ITEMS"
ctl screenshot "$SHOT_DIR/phaseaa-creative-tab-s${SELFTEST}.png" >/dev/null
ctl close >/dev/null
ctl options-set lang en_us >/dev/null
ctl wait 3 >/dev/null

echo "== AB: the creative search tab finds the bottle by name =="
# The content loader joins every mod item to the search tab under its English
# name (`mod_content.rs::creative_tabs`, the `items` and `lines` it writes),
# and no phase has searched for the bottle. The search tab is column 6 of the
# top row, shown on every page: its icon rect is (ox + 169, oy - 28) 26x32, so
# the click is its centre. The tab focuses its own box, and `ctl type` reaches
# it through `creative_search_edit`. Display slots 900..944 are the shown list
# (ItemPickerMenu). Selecting another tab empties the box (`Creative::select`),
# so going back to the search tab asserts the unfiltered list again, and a
# query that matches nothing asserts an empty one.
# SELFTEST=24 expects the name search empty and must fail.
ctl open-inventory >/dev/null
ctl wait 3 >/dev/null
AB_UI=$(ctl ui)
AB_SCREEN=$(jq -r '.screen' <<<"$AB_UI")
[ "$AB_SCREEN" = creative ] || fail "open-inventory opened '$AB_SCREEN', not the creative screen"
AB_W=$(jq -r '.gui_size[0] | floor' <<<"$AB_UI")
AB_H=$(jq -r '.gui_size[1] | floor' <<<"$AB_UI")
AB_OX=$(( (AB_W - 195) / 2 ))
AB_OY=$(( (AB_H - 136) / 2 ))
ab_display_items() { # the shown tab's display slots: one item id per non-empty slot
    ctl ui | jq -r '[.widgets[] | select(.kind == "slot")
        | select((.id | sub("^slot-"; "") | tonumber) >= 900)
        | .stack.item] | map(select(. != null)) | .[]'
}
ab_display_count() {
    ab_display_items | awk 'NF { n++ } END { print n + 0 }'
}
ctl click-at $((AB_OX + 169 + 13)) $((AB_OY - 28 + 16)) >/dev/null
ctl wait 3 >/dev/null
AB_QUERY="Time in a Bottle"
ctl type "$AB_QUERY" >/dev/null
ctl wait 3 >/dev/null
AB_ITEMS=$(ab_display_items | tr '\n' ' ')
AB_ITEMS=${AB_ITEMS% }
AB_EXPECT=tiab:time_in_a_bottle
AB_VERDICT=""
if [ "$SELFTEST" = 24 ]; then
    AB_EXPECT=""
    AB_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the name search empty)"
fi
[ "$AB_ITEMS" = "$AB_EXPECT" ] \
    || fail "the search for '$AB_QUERY' shows '$AB_ITEMS', expected '$AB_EXPECT'$AB_VERDICT"
ctl screenshot "$SHOT_DIR/phaseab-search-match-s${SELFTEST}.png" >/dev/null
# Clear the box: another tab, then the search tab back (select() empties it).
ctl click-at $((AB_OX + 13)) $((AB_OY - 14)) >/dev/null
ctl wait 3 >/dev/null
ctl click-at $((AB_OX + 169 + 13)) $((AB_OY - 28 + 16)) >/dev/null
ctl wait 3 >/dev/null
AB_CLEARED=$(ab_display_count)
[ "$AB_CLEARED" -eq 45 ] \
    || fail "an empty search box shows $AB_CLEARED display items, expected a full page of 45"
AB_FIRST=$(ab_display_items | sed -n '1p')
[ "$AB_FIRST" != "tiab:time_in_a_bottle" ] \
    || fail "the cleared search still starts with the bottle: $AB_FIRST"
ctl screenshot "$SHOT_DIR/phaseab-search-cleared-s${SELFTEST}.png" >/dev/null
# A query that matches nothing empties the shown list.
ctl type "zzz" >/dev/null
ctl wait 3 >/dev/null
AB_NONE=$(ab_display_count)
[ "$AB_NONE" -eq 0 ] \
    || fail "a non-matching search shows $AB_NONE display items, expected none"
ctl close >/dev/null
echo "  search '$AB_QUERY' shows exactly: $AB_ITEMS"
echo "  cleared box shows $AB_CLEARED items (first $AB_FIRST); 'zzz' shows $AB_NONE"

# The two-player rig: a second game instance on its own control socket and
# home, joined to the host's LAN world. Everything it reads is parsed state
# (chat replies, inventory components), so it runs --headless (no renderer).
guest_launch() {
    rm -f "$GSOCK"
    HORIZON_HOME=$SCRATCH/guest "$CTL" --socket "$GSOCK" launch \
        --game "$GAME" --headless --resources "$RES" --no-pause \
        > "$SCRATCH/guest-launch.log" 2>&1
    # The guest starts at the title screen: there is no world yet, so
    # `wait-ready` (which waits for a spawned player and settled terrain)
    # cannot succeed here. The launch itself waited for the socket to answer;
    # poll `hello` once more in case the game is still coming up.
    local tries
    for tries in $(seq 1 120); do
        if "$CTL" --socket "$GSOCK" hello >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done
    tail -40 "$SCRATCH/guest-launch.log" >&2 || true
    fail "the guest game never answered on $GSOCK"
}

guest_join() { # guest_join PORT
    local reply st="" tries guests=0
    # Let the title screen finish opening, as solcarrot's guest rig does.
    sleep 3
    reply=$("$CTL" --socket "$GSOCK" connect "127.0.0.1:$1" Guest 2>&1 || true)
    echo "  guest connect: $reply"
    for tries in $(seq 1 150); do
        st=$(timeout 30 "$CTL" --socket "$GSOCK" state 2>/dev/null || true)
        guests=$(timeout 30 "$CTL" --socket "$SOCK" lan status 2>/dev/null | jq -r '[.guests[] | select(.loaded)] | length' 2>/dev/null || echo 0)
        if [ "$guests" -ge 1 ] \
            && [ "$(jq -r '.screen // ""' <<<"$st")" = playing ] \
            && [ "$(jq -r '.player != null' <<<"$st")" = true ]; then
            echo "  guest joined after $tries checks (the host sees $guests guest)"
            return 0
        fi
        sleep 2
    done
    tail -40 "$SCRATCH/guest-launch.log" >&2 || true
    fail "the guest never joined (last state: ${st:-none})"
}

# The guest's own bottle components from its client-side inventory: exactly
# what its tooltip reads (§Deviations 13).
guest_bottle_components() {
    gctl inventory | jq -r '[.hotbar[], .main[], .offhand] | map(select(.item == "tiab:time_in_a_bottle")) | .[0].components // empty'
}

ginfo() { # ginfo PREFIX: the guest's /tiab info read of the arena furnace
    info "$AX" 101 0 "$1" gctl
}

echo "== AC: a LAN guest's own /tiab time add lands; the host cannot target it =="
# The two-player target (§Deviations 3 and 13): /tiab time is proved for the
# acting player only, and the bottle's client copy is proved to carry a
# server-side write. Needs a second player: the host opens its world to LAN and
# a second game instance joins as Guest carrying a bottle.
ctl close >/dev/null 2>&1 || true
ctl quit >/dev/null 2>&1 || true
sleep 2
launch
arena
ctl command "execute in minecraft:the_end run setblock $AX 101 0 minecraft:furnace" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 0)" = "minecraft:furnace" ] || fail "no furnace at $AX,101,0 for the guest readout"
# A fresh world session: both players share one day clock, but the previous
# world's reads were another clock.
LAST_T=-1
PORT_NUMBER=$(ctl lan open 0 commands | jq -r '.port')
[ "$PORT_NUMBER" != null ] || fail "the host did not open its world to LAN: $(ctl lan status)"
echo "  LAN port $PORT_NUMBER"
guest_launch
guest_join "$PORT_NUMBER"
# Both players stand by the arena furnace: the guest's /tiab info then reads
# the real target, not whatever block sits at those coordinates elsewhere.
ctl command "execute in minecraft:the_end run tp Guest 200.5 101 1.5" >/dev/null
ctl wait 5 >/dev/null
# The guest must be an operator to run /tiab time (its permission level is 2);
# `lan op` is the host's own guest-operator control at this pin.
ctl lan op Guest 4 >/dev/null
ctl wait 10 >/dev/null
ctl command "give Guest tiab:time_in_a_bottle" >/dev/null
ctl wait 10 >/dev/null
gctl inventory | jq -e '[.hotbar[], .main[] | select(.item == "tiab:time_in_a_bottle")] | length >= 1' >/dev/null \
    || fail "the bottle did not reach the guest: $(gctl inventory | jq -c '{hotbar,main}')"
ginfo ac0
gctl chat "/tiab time add @s 5" >/dev/null
gctl wait 3 >/dev/null
gctl messages 10 | jq -e '.chat | any(test("Added 5 seconds"))' >/dev/null \
    || fail "the guest's own /tiab time add did not answer 'Added 5 seconds': $(gctl messages 10 | jq -c '.chat')"
ginfo ac1
AC1_ACCRUED=$(( 20 * (((ac1_T - 1) / 20) - ((ac0_T - 1) / 20)) ))
AC_ADD=100
AC_VERDICT=""
if [ "$SELFTEST" = 25 ]; then
    AC_ADD=101
    AC_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the guest's add to have landed 101 ticks)"
fi
[ $((ac1_STORED - ac0_STORED)) -eq $((AC_ADD + AC1_ACCRUED)) ] \
    || fail "the guest's own add moved stored by $((ac1_STORED - ac0_STORED)) (t=$ac0_T..$ac1_T), expected 100 plus the $AC1_ACCRUED accrued ticks$AC_VERDICT"
[ $((ac1_TOTAL - ac0_TOTAL)) -eq $((AC_ADD + AC1_ACCRUED)) ] \
    || fail "the guest's own add moved total by $((ac1_TOTAL - ac0_TOTAL)) (t=$ac0_T..$ac1_T), expected 100 plus the $AC1_ACCRUED accrued ticks$AC_VERDICT"
echo "  guest's own add: stored $ac0_STORED -> $ac1_STORED, total $ac0_TOTAL -> $ac1_TOTAL over $((ac1_T - ac0_T)) game ticks ($AC1_ACCRUED accrued)"
ginfo ac2
ctl chat "/tiab time add Guest 5" >/dev/null
ctl wait 3 >/dev/null
ctl messages 10 | jq -e '.chat | any(test("Only the acting player can be targeted at this pin"))' >/dev/null \
    || fail "the host's /tiab time add Guest did not answer the target refusal: $(ctl messages 10 | jq -c '.chat')"
ginfo ac3
AC3_ACCRUED=$(( 20 * (((ac3_T - 1) / 20) - ((ac2_T - 1) / 20)) ))
[ $((ac3_STORED - ac2_STORED)) -eq "$AC3_ACCRUED" ] \
    || fail "the host's refused add moved the guest's stored by $((ac3_STORED - ac2_STORED)) (t=$ac2_T..$ac3_T), expected only the $AC3_ACCRUED accrued ticks"
[ $((ac3_TOTAL - ac2_TOTAL)) -eq "$AC3_ACCRUED" ] \
    || fail "the host's refused add moved the guest's total by $((ac3_TOTAL - ac2_TOTAL)) (t=$ac2_T..$ac3_T), expected only the $AC3_ACCRUED accrued ticks"
echo "  host targeting the guest: refused; the guest's account moved by its $AC3_ACCRUED accrued ticks alone"
# The client copy (§Deviations 13): the guest client's own bottle component
# must carry the add. It can trail the server by at most one boundary.
AC_COMP=$(guest_bottle_components)
AC_CLIENT=$(grep -oE '"stored"[ :=]*[0-9]+|stored[ :=]+[0-9]+' <<<"$AC_COMP" | grep -oE '[0-9]+' | head -1 || true)
[ -n "$AC_CLIENT" ] || fail "the guest client's bottle carries no stored component: '$AC_COMP'"
[ "$AC_CLIENT" -ge $((ac0_STORED + 100)) ] \
    || fail "the guest client's bottle reads stored=$AC_CLIENT, below the $((ac0_STORED + 100)) the guest's own add wrote: the write did not reach the guest client (§Deviations 13)"
[ "$AC_CLIENT" -le $((ac3_STORED + 40)) ] \
    || fail "the guest client's bottle reads stored=$AC_CLIENT, more than two accrual boundaries ahead of the server's $ac3_STORED"
echo "  guest client bottle components: $AC_COMP (server stored $ac3_STORED at t=$ac3_T)"

echo "== AD: a LAN guest's own use spends its account, not the host's =="
# The guest's bottle use (slice 31): the right-click path run by a second
# player. The guest stands beside the arena furnace with a bottle holding a
# budget, right-clicks the furnace, and both sockets read the one accelerator
# while only the guest's account pays.
ctl command "execute in minecraft:the_end run tp Guest $(($AX - 1)).5 101 0.5" >/dev/null
ctl wait 4 >/dev/null
# The guest pays only in survival (upstream's canUse: a creative use is free).
ctl command "gamemode survival Guest" >/dev/null
ctl wait 4 >/dev/null
# Exactly one bottle, in the hotbar (`select` reads only the hotbar), then
# 60 seconds = 1,200 ticks: two uses' worth, so the 600-tick spend leaves a
# positive balance.
ctl command "clear Guest" >/dev/null
ctl command "give Guest tiab:time_in_a_bottle" >/dev/null
ctl wait 6 >/dev/null
gctl select tiab:time_in_a_bottle >/dev/null 2>&1 \
    || fail "the guest's bottle is not in its hotbar: $(gctl inventory | jq -c '{hotbar,main}')"
gctl chat "/tiab time add @s 60" >/dev/null
gctl wait 3 >/dev/null
gctl messages 10 | jq -e '.chat | any(test("Added 60 seconds"))' >/dev/null \
    || fail "the guest's /tiab time add did not answer 'Added 60 seconds': $(gctl messages 10 | jq -c '.chat')"
# The host's own bottle: the account the second half of the assertion reads,
# given a balance so a missing bottle cannot make that half vacuous.
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl chat "/tiab time add @s 5" >/dev/null
ctl wait 3 >/dev/null
# A left-over accelerator from an earlier phase would make the guest's click
# an upgrade (rate 2), not a fresh use: let any run out first.
for _ in $(seq 1 20); do
    ginfo adpre
    [ "$adpre_RATE" = -1 ] && break
    ctl wait 40 >/dev/null
done
[ "$adpre_RATE" = -1 ] || fail "the furnace still carries an accelerator before the guest's use ($adpre_LINE)"
ginfo ad0
info "$AX" 101 0 had0
[ "$ad0_STORED" -ge "$USE_TICKS" ] \
    || fail "the guest's bottle holds $ad0_STORED stored ticks, below a use's $USE_TICKS"
[ "$had0_STORED" -ge 100 ] \
    || fail "the host's bottle holds $had0_STORED stored ticks after its 100-tick add: the host read is not a bottle account"
gctl look-at-block "$AX" 101 0 west >/dev/null
gctl wait 2 >/dev/null
gctl use-item >/dev/null
gctl wait 5 >/dev/null
[ "$(gctl state | jq -r '.screen')" = playing ] \
    || fail "the furnace menu opened on the guest's use (the click was not claimed)"
ginfo ad1
info "$AX" 101 0 had1
[ "$ad1_RATE" = 1 ] || fail "the guest's use started rate $ad1_RATE, expected 1 ($ad1_LINE)"
[ "$had1_RATE" = 1 ] || fail "the host's read of the same furnace shows rate $had1_RATE after the guest's use ($had1_LINE)"
AD_DT=$(( had1_T - ad1_T ))
[ $(( ad1_REM - had1_REM )) -ge 0 ] && [ $(( ad1_REM - had1_REM )) -le $(( AD_DT + 2 )) ] \
    || fail "the two sockets disagree on the accelerator: guest ${ad1_RATE}x${ad1_REM} at t=$ad1_T, host ${had1_RATE}x${had1_REM} at t=$had1_T"
GUEST_SPENT=$(spent_between "$ad0_STORED" "$ad0_T" "$ad1_STORED" "$ad1_T")
HOST_SPENT=$(spent_between "$had0_STORED" "$had0_T" "$had1_STORED" "$had1_T")
AD_COST=$USE_TICKS
AD_VERDICT=""
if [ "$SELFTEST" = 26 ]; then
    AD_COST=$((AD_COST + 1))
    AD_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the guest's use to have cost $AD_COST)"
fi
[ "$GUEST_SPENT" -eq "$AD_COST" ] \
    || fail "the guest's use cost $GUEST_SPENT stored ticks (t=$ad0_T..$ad1_T), expected $AD_COST$AD_VERDICT"
[ "$HOST_SPENT" -eq 0 ] \
    || fail "the host's bottle paid $HOST_SPENT stored ticks for the guest's use (t=$had0_T..$had1_T), expected 0 (only its accrual)"
ctl look-at-block "$AX" 101 0 west >/dev/null
ctl wait 2 >/dev/null
ctl screenshot "$SHOT_DIR/phasead-guest-use-s${SELFTEST}.png" >/dev/null
echo "  guest's use: cost $GUEST_SPENT stored ticks, the host's bottle paid $HOST_SPENT; acc ${ad1_RATE}x${ad1_REM} (guest, t=$ad1_T) / ${had1_RATE}x${had1_REM} (host, t=$had1_T)"

echo "== AE: a LAN guest's upgrade of the host's accelerator =="
# The guest's *upgrade* (slice 32): the host starts a rate-1 accelerator on the
# arena furnace, then the guest clicks the same furnace with its own bottle.
# The upgrade doubles the rate and costs the new rate's half-use (600 at rate
# 2), charged to the guest's own hand; the host's bottle pays nothing.
# A left-over accelerator from AD would make the host's click an upgrade: let
# it run out first.
for _ in $(seq 1 40); do
    ginfo aepre
    [ "$aepre_RATE" = -1 ] && break
    ctl wait 40 >/dev/null
done
[ "$aepre_RATE" = -1 ] || fail "the furnace still carries an accelerator before the host's use ($aepre_LINE)"
# The guest pays the rate-2 upgrade cost (600): top its bottle up first.
gctl chat "/tiab time add @s 60" >/dev/null
gctl wait 3 >/dev/null
# The host's own bottle, in its hand: cleared and re-given so `select` finds it
# in the hotbar, with a balance so a wrong-player charge could not pass unseen.
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl chat "/tiab time add @s 5" >/dev/null
ctl wait 3 >/dev/null
ginfo ae0
info "$AX" 101 0 hae0
[ "$ae0_STORED" -ge "$USE_TICKS" ] \
    || fail "the guest's bottle holds $ae0_STORED stored ticks, below the rate-2 upgrade's $USE_TICKS"
[ "$hae0_STORED" -ge 100 ] \
    || fail "the host's bottle holds $hae0_STORED stored ticks after its 100-tick add: the host read is not a bottle account"
# The host starts a rate-1 accelerator (the host is creative in this world, so
# its own use pays nothing; the guest's upgrade below is the paid one).
# An entity standing in front of the targeted block wins the client's pick, so
# the block is never used: the guest steps out of the host's ray first (and the
# host later steps out of the guest's). Measured in run 50801497289, where the
# host's use at the guest's own position started nothing.
ctl command "execute in minecraft:the_end run tp Guest 200.5 101 1.5" >/dev/null
ctl wait 2 >/dev/null
use_on "$AX" 101 0
ginfo ae1
info "$AX" 101 0 hae1
[ "$ae1_RATE" = 1 ] || fail "the host's use started rate $ae1_RATE, expected 1 ($ae1_LINE)"
[ "$hae1_RATE" = 1 ] || fail "the guest's read of the host's accelerator shows rate $hae1_RATE ($hae1_LINE)"
# The guest upgrades the running accelerator with its own bottle: it returns to
# the west face and the host moves out of its ray.
ctl command "execute in minecraft:the_end run tp Guest 201.5 101 0.5" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 200.5 101 0.5" >/dev/null
ctl wait 2 >/dev/null
gctl select tiab:time_in_a_bottle >/dev/null 2>&1 \
    || fail "the guest's bottle is not in its hotbar: $(gctl inventory | jq -c '{hotbar,main}')"
gctl look-at-block "$AX" 101 0 west >/dev/null
gctl wait 2 >/dev/null
gctl use-item >/dev/null
gctl wait 5 >/dev/null
[ "$(gctl state | jq -r '.screen')" = playing ] \
    || fail "the furnace menu opened on the guest's upgrade (the click was not claimed)"
ginfo ae2
info "$AX" 101 0 hae2
[ "$ae2_RATE" = 2 ] || fail "the guest's upgrade left rate $ae2_RATE, expected 2 ($ae2_LINE)"
[ "$hae2_RATE" = 2 ] || fail "the host's read of the same furnace shows rate $hae2_RATE after the guest's upgrade ($hae2_LINE)"
AE_DT=$(( hae2_T - ae2_T ))
[ $(( ae2_REM - hae2_REM )) -ge 0 ] && [ $(( ae2_REM - hae2_REM )) -le $(( AE_DT + 4 )) ] \
    || fail "the two sockets disagree on the upgraded accelerator: guest ${ae2_RATE}x${ae2_REM} at t=$ae2_T, host ${hae2_RATE}x${hae2_REM} at t=$hae2_T"
GUEST_UPGRADED=$(spent_between "$ae0_STORED" "$ae0_T" "$ae2_STORED" "$ae2_T")
HOST_UPGRADED=$(spent_between "$hae0_STORED" "$hae0_T" "$hae2_STORED" "$hae2_T")
AE_COST=$USE_TICKS
AE_VERDICT=""
if [ "$SELFTEST" = 27 ]; then
    AE_COST=$((AE_COST + 1))
    AE_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the guest's upgrade to have cost $AE_COST)"
fi
[ "$GUEST_UPGRADED" -eq "$AE_COST" ] \
    || fail "the guest's upgrade cost $GUEST_UPGRADED stored ticks (t=$ae0_T..$ae2_T), expected $AE_COST$AE_VERDICT"
[ "$HOST_UPGRADED" -eq 0 ] \
    || fail "the host's bottle paid $HOST_UPGRADED stored ticks for the guest's upgrade (t=$hae0_T..$hae2_T), expected 0 (only its accrual)"
ctl look-at-block "$AX" 101 0 west >/dev/null
ctl wait 2 >/dev/null
ctl screenshot "$SHOT_DIR/phaseae-guest-upgrade-s${SELFTEST}.png" >/dev/null
echo "  guest's upgrade: cost $GUEST_UPGRADED stored ticks, the host's bottle paid $HOST_UPGRADED; acc ${ae2_RATE}x${ae2_REM} (guest, t=$ae2_T) / ${hae2_RATE}x${hae2_REM} (host, t=$hae2_T)"
gctl quit >/dev/null 2>&1 || true

echo "== AF: the rate ceiling refuses a further upgrade at 128x =="
# The ceiling's refusal branch (slice 33): `Accelerator::next_rate` answers
# `None` at the configured maximum (`rate >= 2^(MAX_RATE_MULTI-1)`), and the
# click then answers SUCCESS without charging, without playing the use sound
# and without changing the accelerator (upstream's `TiabItem.useOn` does
# nothing there). No in-game phase had ever reached 128x.
# AE's accelerator must be gone first: a running one would turn the first
# click into an upgrade.
for _ in $(seq 1 60); do
    info "$AX" 101 0 afpre
    [ "$afpre_RATE" = -1 ] && break
    ctl wait 40 >/dev/null
done
[ "$afpre_RATE" = -1 ] || fail "the furnace still carries an accelerator before the ceiling ramp ($afpre_LINE)"
# A funded bottle in the player's own hand, in survival: creative pays nothing
# anyway, so the ninth click's "charges nothing" would be vacuous there.
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl chat "/tiab time add @s 8000" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 0 af0
# The whole ramp costs 600 + 600 + 1,200 + 2,400 + 4,800 + 9,600 + 19,200 +
# 38,400 = 76,800 stored ticks (each upgrade costs half the new rate's 600);
# 8,000 s = 160,000 leaves enough that the ninth click could pay the 38,400 a
# 128 -> 256 upgrade would cost - so its refusal is the ceiling's, not a
# short balance's.
[ "$af0_STORED" -ge 76800 ] \
    || fail "the bottle holds $af0_STORED stored ticks, below the ramp's 76,800 ($af0_LINE)"
AF_RATE=1
for step in $(seq 1 8); do
    use_on "$AX" 101 0
    info "$AX" 101 0 "af$step"
    step_rate=$(field "af$step" RATE)
    [ "$step_rate" = "$AF_RATE" ] \
        || fail "click $step left rate $step_rate, expected $AF_RATE ($(field "af$step" LINE))"
    AF_RATE=$((AF_RATE * 2))
done
# The ninth click at the ceiling: the snapshot before it and after it.
info "$AX" 101 0 af8
AF_SNDN=$af8_SNDN AF_REM=$af8_REM AF_T=$af8_T AF_STORED=$af8_STORED AF_TOTAL=$af8_TOTAL
# The balance must afford the upgrade the ceiling refuses: otherwise the
# ninth click's no-op would also be explained by the "cannot afford" branch.
AF_UPGRADE_COST=$((af8_RATE / 2 * USE_TICKS))
[ "$af8_STORED" -ge "$AF_UPGRADE_COST" ] \
    || fail "the bottle holds $af8_STORED stored ticks, less than the $AF_UPGRADE_COST a 128 -> 256 upgrade would cost: the ninth click would be refused for its balance, not the ceiling ($af8_LINE)"
use_on "$AX" 101 0
[ "$(ctl state | jq -r '.screen')" = playing ] \
    || fail "the furnace menu opened on the ninth click (the ceiling click was not claimed SUCCESS)"
info "$AX" 101 0 af9
AF_DT=$((af9_T - AF_T))
AF_DROPPED=$((AF_REM - af9_REM))
AF_ACCRUED=$(( 20 * (((af9_T - 1) / 20) - ((AF_T - 1) / 20)) ))
AF_EXPECT_RATE=128
AF_VERDICT=""
if [ "$SELFTEST" = 28 ]; then
    AF_EXPECT_RATE=256
    AF_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the ninth click to reach 256x)"
fi
[ "$af9_RATE" = "$AF_EXPECT_RATE" ] \
    || fail "the ninth click left rate $af9_RATE, expected $AF_EXPECT_RATE$AF_VERDICT ($af9_LINE)"
[ "$AF_DROPPED" -ge $((AF_DT - 1)) ] && [ "$AF_DROPPED" -le $((AF_DT + 1)) ] \
    || fail "remaining fell $AF_DROPPED over $AF_DT ticks, expected the elapsed ticks only ($AF_REM -> $af9_REM)"
AF_CHARGED=$(spent_between "$AF_STORED" "$AF_T" "$af9_STORED" "$af9_T")
[ "$AF_CHARGED" -eq 0 ] \
    || fail "the refused click charged $AF_CHARGED stored ticks, expected 0"
[ $((af9_TOTAL - AF_TOTAL)) -eq "$AF_ACCRUED" ] \
    || fail "total moved by $((af9_TOTAL - AF_TOTAL)), expected the $AF_ACCRUED accrued ticks"
[ "$af9_SNDN" = "$AF_SNDN" ] \
    || fail "the refused click changed the sound count ($AF_SNDN -> $af9_SNDN), expected none"
ctl screenshot "$SHOT_DIR/phaseaf-ceiling-s${SELFTEST}.png" >/dev/null
echo "  the ramp walked 1x..128x; the ninth click left acc=${af9_RATE}x${af9_REM}, remaining $AF_REM -> $af9_REM over $AF_DT ticks (dropped $AF_DROPPED), the account moving by its $AF_ACCRUED accrued ticks alone, sndn $AF_SNDN unchanged"

echo "== AG: the reloaded config's ceiling (64x) refuses a further upgrade =="
# The reloaded ceiling's refusal branch (slice 34): phase L proves the live
# `max_rate_multi` readout (128 -> 64 after a reload) but the click's ceiling
# branch had only ever run at the default 128 (AF). With max_rate_multi = 7
# the ceiling is 64, so seven clicks walk 1x..64x and an eighth answers
# SUCCESS without charging, without playing the use sound and without moving
# the accelerator past 64 - the reloaded value, not the 128 constant, refuses.
# AF's ninth click left a rate-128 accelerator: a running one would turn the
# first click into an upgrade and its rate 128 is already above the reloaded
# ceiling (so the first click would be refused), so wait it out first (its
# remaining falls one a game tick).
for _ in $(seq 1 80); do
    info "$AX" 101 0 agpre
    [ "$agpre_RATE" = -1 ] && break
    ctl wait 40 >/dev/null
done
[ "$agpre_RATE" = -1 ] || fail "the furnace still carries an accelerator before the reloaded-ceiling ramp ($agpre_LINE)"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 7
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ag0
[ "$ag0_CFG_MAXRATE" = 64 ] || fail "the reloaded rate ceiling is $ag0_CFG_MAXRATE, expected 64 ($ag0_LINE)"
# A funded bottle in the player's own hand, in survival: creative pays nothing
# anyway, so the eighth click's "charges nothing" would be vacuous there.
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl chat "/tiab time add @s 8000" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 0 ag1
# The whole ramp costs 600 + 600 + 1,200 + 2,400 + 4,800 + 9,600 + 19,200 =
# 38,400 stored ticks (each upgrade costs half the new rate's 600); 8,000 s =
# 160,000 leaves enough that the eighth click could pay the 19,200 a 64 -> 128
# upgrade would cost - so its refusal is the reloaded ceiling's, not a short
# balance's.
[ "$ag1_STORED" -ge 57600 ] \
    || fail "the bottle holds $ag1_STORED stored ticks, below the ramp's 38,400 plus the 19,200 the refused upgrade would cost ($ag1_LINE)"
AG_RATE=1
for step in $(seq 1 7); do
    use_on "$AX" 101 0
    info "$AX" 101 0 "ag$step"
    step_rate=$(field "ag$step" RATE)
    [ "$step_rate" = "$AG_RATE" ] \
        || fail "click $step left rate $step_rate, expected $AG_RATE ($(field "ag$step" LINE))"
    AG_RATE=$((AG_RATE * 2))
done
# The eighth click at the reloaded ceiling: the snapshot before it and after it.
info "$AX" 101 0 ag7
AG_SNDN=$ag7_SNDN AG_REM=$ag7_REM AG_T=$ag7_T AG_STORED=$ag7_STORED AG_TOTAL=$ag7_TOTAL
# The balance must afford the upgrade the ceiling refuses: otherwise the
# eighth click's no-op would also be explained by the "cannot afford" branch.
AG_UPGRADE_COST=$((ag7_RATE / 2 * USE_TICKS))
[ "$ag7_STORED" -ge "$AG_UPGRADE_COST" ] \
    || fail "the bottle holds $ag7_STORED stored ticks, less than the $AG_UPGRADE_COST a 64 -> 128 upgrade would cost: the eighth click would be refused for its balance, not the reloaded ceiling ($ag7_LINE)"
use_on "$AX" 101 0
[ "$(ctl state | jq -r '.screen')" = playing ] \
    || fail "the furnace menu opened on the eighth click (the ceiling click was not claimed SUCCESS)"
info "$AX" 101 0 ag8
AG_DT=$((ag8_T - AG_T))
AG_DROPPED=$((AG_REM - ag8_REM))
AG_ACCRUED=$(( 20 * (((ag8_T - 1) / 20) - ((AG_T - 1) / 20)) ))
AG_EXPECT_RATE=64
AG_VERDICT=""
if [ "$SELFTEST" = 29 ]; then
    AG_EXPECT_RATE=128
    AG_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the eighth click to reach 128x)"
fi
[ "$ag8_RATE" = "$AG_EXPECT_RATE" ] \
    || fail "the eighth click left rate $ag8_RATE, expected $AG_EXPECT_RATE$AG_VERDICT ($ag8_LINE)"
[ "$AG_DROPPED" -ge $((AG_DT - 1)) ] && [ "$AG_DROPPED" -le $((AG_DT + 1)) ] \
    || fail "remaining fell $AG_DROPPED over $AG_DT ticks, expected the elapsed ticks only ($AG_REM -> $ag8_REM)"
AG_CHARGED=$(spent_between "$AG_STORED" "$AG_T" "$ag8_STORED" "$ag8_T")
[ "$AG_CHARGED" -eq 0 ] \
    || fail "the refused click charged $AG_CHARGED stored ticks, expected 0"
[ $((ag8_TOTAL - AG_TOTAL)) -eq "$AG_ACCRUED" ] \
    || fail "total moved by $((ag8_TOTAL - AG_TOTAL)), expected the $AG_ACCRUED accrued ticks"
[ "$ag8_SNDN" = "$AG_SNDN" ] \
    || fail "the refused click changed the sound count ($AG_SNDN -> $ag8_SNDN), expected none"
ctl screenshot "$SHOT_DIR/phaseag-reloaded-ceiling-s${SELFTEST}.png" >/dev/null
echo "  the ramp walked 1x..64x under max_rate_multi=7; the eighth click left acc=${ag8_RATE}x${ag8_REM}, remaining $AG_REM -> $ag8_REM over $AG_DT ticks (dropped $AG_DROPPED), the account moving by its $AG_ACCRUED accrued ticks alone, sndn $AG_SNDN unchanged"
# Restore the defaults for the rest of the run.
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ag9
[ "$ag9_CFG_MAXRATE" = 128 ] || fail "after restoring the defaults the rate ceiling is $ag9_CFG_MAXRATE, expected 128 ($ag9_LINE)"

echo "== AH: the stored-time cap under a reloaded config =="
# The bottle's stored cap at a reloaded value (slice 35): phase L reloaded
# max_stored_time (622,080,000 -> 100,000) and read the cap back, but the cap's
# effect on the account has only ever been proven by the unit test
# `the_stored_time_is_capped_but_the_total_is_not`. With max_stored_time = 5000
# and ticks_const = 20, /tiab time add clamps its seconds at 250 (= 5,000
# ticks), so an add of 9999 seconds drives the carried bottle past the cap:
# stored must stop at exactly 5,000 while total keeps rising.
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
info "$AX" 101 0 ah0
[ "$ah0_CFG_MAXSTORED" = 622080000 ] \
    || fail "the pre-reload stored cap is $ah0_CFG_MAXSTORED, expected 622080000 ($ah0_LINE)"
[ "$ah0_STORED" -lt 5000 ] \
    || fail "the bottle already holds $ah0_STORED before the reload: the 5,000 read would not be the cap ($ah0_LINE)"
cat > "$CFG" <<'CONF'
max_stored_time = 5000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ah1
[ "$ah1_CFG_MAXSTORED" = 5000 ] \
    || fail "the reloaded stored cap is $ah1_CFG_MAXSTORED, expected 5000 ($ah1_LINE)"
[ "$ah1_STORED" -lt 5000 ] \
    || fail "the bottle sits at $ah1_STORED before the add ($ah1_LINE)"
ctl chat "/tiab time add @s 9999" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 0 ah2
AH_ACCRUED=$(( 20 * (((ah2_T - 1) / 20) - ((ah1_T - 1) / 20)) ))
[ "$ah2_STORED" = 5000 ] \
    || fail "after the 9999-second add stored is $ah2_STORED, expected exactly the 5000 cap ($ah2_LINE)"
[ $((ah2_TOTAL - ah1_TOTAL)) -eq $((5000 + AH_ACCRUED)) ] \
    || fail "total moved by $((ah2_TOTAL - ah1_TOTAL)), expected the 5000 added ticks plus the $AH_ACCRUED accrued"
ctl wait 40 >/dev/null
info "$AX" 101 0 ah3
AH_ACCRUED2=$(( 20 * (((ah3_T - 1) / 20) - ((ah2_T - 1) / 20)) ))
[ "$AH_ACCRUED2" -gt 0 ] \
    || fail "no accrual boundary passed in the 40-tick window (t $ah2_T -> $ah3_T): total cannot be shown to keep rising"
AH_EXPECT_STORED=5000
AH_VERDICT=""
if [ "$SELFTEST" = 30 ]; then
    # If the cap held on the add but not on accrual, stored would be exactly
    # the cap plus the ticks accrued since the add read; the inversion expects it.
    AH_EXPECT_STORED=$((5000 + AH_ACCRUED2))
    AH_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the accrual past the cap: stored $AH_EXPECT_STORED)"
fi
[ "$ah3_STORED" = "$AH_EXPECT_STORED" ] \
    || fail "after $AH_ACCRUED2 accrued ticks stored is $ah3_STORED, expected $AH_EXPECT_STORED$AH_VERDICT ($ah3_LINE)"
[ $((ah3_TOTAL - ah2_TOTAL)) -eq "$AH_ACCRUED2" ] \
    || fail "total moved by $((ah3_TOTAL - ah2_TOTAL)) in the capped window, expected the $AH_ACCRUED2 accrued"
ctl screenshot "$SHOT_DIR/phaseah-reloaded-cap-s${SELFTEST}.png" >/dev/null
echo "  the cap reloaded 622080000 -> $ah1_CFG_MAXSTORED; the 9999-second add left stored exactly ${ah2_STORED} (total +$((ah2_TOTAL - ah1_TOTAL)) = 5000 added + $AH_ACCRUED accrued), and over $AH_ACCRUED2 more accrued ticks stored stayed ${ah3_STORED} while total rose to $ah3_TOTAL"
# Restore the defaults for the rest of the run.
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ah4
[ "$ah4_CFG_MAXSTORED" = 622080000 ] \
    || fail "after restoring the defaults the stored cap is $ah4_CFG_MAXSTORED, expected 622080000 ($ah4_LINE)"

echo "== AI: a malformed config keeps the last good settings =="
# §Deviations 4's residue (slice 36): phase L only ever wrote valid config
# files, so "a malformed value keeps the last good settings instead of
# upstream's corrected defaults" was unit-tested (Settings::parse refuses it,
# a_config_value_that_is_not_a_number_is_refused) but never proven in game. The
# game re-reads a changed file once a second and hands its text to the mod
# (native_configs.rs); glue::read_config ignores a text it cannot parse. This
# phase writes a valid non-default value, reads it back, then writes a
# malformed one: the last good value must still be live and a use must still
# cost and run it. Restoring the file brings the defaults back.
# SELFTEST=31 expects the 600 default after the malformed write (must FAIL).
for _ in $(seq 1 30); do
    info "$AX" 101 0 aipre
    [ "$aipre_RATE" = -1 ] && break
    ctl wait 20 >/dev/null
done
[ "$aipre_RATE" = -1 ] || fail "the furnace still carries an accelerator before the malformed-config phase ($aipre_LINE)"
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
say "tiab time add @s 60"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 10
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ai0
[ "$ai0_CFG_USE" = 200 ] || fail "the valid reload reads use $ai0_CFG_USE, expected 200 ($ai0_LINE)"
use_on "$AX" 101 0
info "$AX" 101 0 ai1
[ "$ai1_RATE" = 1 ] || fail "the use under each_use_duration 10 started at rate $ai1_RATE, expected 1 ($ai1_LINE)"
[ "$ai1_REM" -gt 150 ] && [ "$ai1_REM" -le 200 ] \
    || fail "the use under each_use_duration 10 started a $ai1_REM-tick budget, expected the 200 one ($ai1_LINE)"
AI_SPENT=$(spent_between "$ai0_STORED" "$ai0_T" "$ai1_STORED" "$ai1_T")
[ "$AI_SPENT" -eq 200 ] || fail "the use under each_use_duration 10 cost $AI_SPENT stored ticks, expected 200"
# Let the 200-tick accelerator run out: the next click must start a fresh one,
# not upgrade this one.
for _ in $(seq 1 30); do
    info "$AX" 101 0 aiw
    [ "$aiw_RATE" = -1 ] && break
    ctl wait 20 >/dev/null
done
[ "$aiw_RATE" = -1 ] || fail "the 200-tick accelerator did not run out before the malformed write ($aiw_LINE)"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = notanumber
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ai2
AI_EXPECT_USE=200
AI_VERDICT=""
if [ "$SELFTEST" = 31 ]; then
    AI_EXPECT_USE=600
    AI_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the malformed config to reset the use budget to $AI_EXPECT_USE)"
fi
[ "$ai2_CFG_USE" = "$AI_EXPECT_USE" ] \
    || fail "after the malformed config the use budget is $ai2_CFG_USE, expected $AI_EXPECT_USE (did the last good settings survive?)$AI_VERDICT"
use_on "$AX" 101 0
info "$AX" 101 0 ai3
[ "$ai3_RATE" = 1 ] || fail "the use after the malformed write started at rate $ai3_RATE, expected 1 ($ai3_LINE)"
[ "$ai3_REM" -gt 150 ] && [ "$ai3_REM" -le 200 ] \
    || fail "the use after the malformed write started a $ai3_REM-tick budget, expected the 200 one ($ai3_LINE)"
AI_SPENT2=$(spent_between "$ai2_STORED" "$ai2_T" "$ai3_STORED" "$ai3_T")
[ "$AI_SPENT2" -eq 200 ] || fail "the use after the malformed write cost $AI_SPENT2 stored ticks, expected 200"
ctl screenshot "$SHOT_DIR/phaseai-malformed-config-s${SELFTEST}.png" >/dev/null
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 0 ai4
[ "$ai4_CFG_USE" = 600 ] || fail "after restoring the defaults the use budget is $ai4_CFG_USE, expected 600 ($ai4_LINE)"
echo "  the malformed text kept the last good settings: cfg_use stayed $ai2_CFG_USE and a use still cost $AI_SPENT2 ticks with a $ai3_REM-tick budget; restoring the file read $ai4_CFG_USE back"

echo "== AJ: #tiab:un_acceleratable's second member reads tagged, a barrel does not =="
# The carried tag names minecraft:chest and minecraft:grass_block. Phase M read
# the grass block (tagged=1) and a dirt control (tagged=0) but never the chest,
# the tag's other member; the chest's block entity is outside the accelerated
# families, so the click is refused with or without the tag and the readout is
# the only way to see the membership. A barrel is the same shape of block entity
# (a container outside the families) and is NOT tagged: its tagged=0 proves the
# read is the tag, not "any container". The dirt control proves the click path
# itself in this phase - an untagged block with no block entity starts an
# accelerator - so the chest's acc=none is a refusal, not a dead click.
# SELFTEST=32 expects the chest untagged (must FAIL).
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -9 minecraft:chest" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -5 minecraft:barrel" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -4 minecraft:dirt" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -9)" = "minecraft:chest" ] || fail "no chest at $AX,101,-9"
[ "$(block_name "$AX" 101 -5)" = "minecraft:barrel" ] || fail "no barrel at $AX,101,-5"
[ "$(block_name "$AX" 101 -4)" = "minecraft:dirt" ] || fail "no control dirt at $AX,101,-4"
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -6.5" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 -9 aj0
info "$AX" 101 -5 ajb0
info "$AX" 101 -4 ajd0
AJ_EXPECT_TAGGED=1
AJ_VERDICT=""
if [ "$SELFTEST" = 32 ]; then
    AJ_EXPECT_TAGGED=0
    AJ_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the chest to read untagged)"
fi
[ "$aj0_TAGGED" = "$AJ_EXPECT_TAGGED" ] \
    || fail "the chest reads tagged=$aj0_TAGGED, expected $AJ_EXPECT_TAGGED$AJ_VERDICT ($aj0_LINE)"
[ "$aj0_KIND" = none ] || fail "the chest reads kind=$aj0_KIND, expected none: its block entity is outside the families ($aj0_LINE)"
[ "$aj0_RATE" = -1 ] || fail "the chest carries an accelerator before any click ($aj0_LINE)"
[ "$ajb0_TAGGED" = 0 ] || fail "the barrel reads tagged=$ajb0_TAGGED, expected 0: only the tag's two members are tagged ($ajb0_LINE)"
[ "$ajb0_KIND" = none ] || fail "the barrel reads kind=$ajb0_KIND, expected none ($ajb0_LINE)"
[ "$ajb0_RATE" = -1 ] || fail "the barrel carries an accelerator before any click ($ajb0_LINE)"
[ "$ajd0_TAGGED" = 0 ] || fail "the control dirt reads tagged=$ajd0_TAGGED, expected 0 ($ajd0_LINE)"
# One frame of each container for the visual record: tag membership is not a
# pixel property, but the block the line names must be what is on screen.
ctl look-at-block "$AX" 101 -9 up >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
ctl screenshot "$SHOT_DIR/phaseaj-chest-s${SELFTEST}.png" >/dev/null
ctl look-at-block "$AX" 101 -5 west >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
ctl screenshot "$SHOT_DIR/phaseaj-barrel-s${SELFTEST}.png" >/dev/null
# Click each container: the tag vetoes the chest and the barrel's block entity is
# outside the families, so neither starts an accelerator. Neither click is
# claimed, so the block's own use opens its menu: close it before the next one.
use_on "$AX" 101 -9 up
ctl close >/dev/null 2>&1 || true
info "$AX" 101 -9 aj1
[ "$aj1_RATE" = -1 ] || fail "the tagged chest started an accelerator ($aj1_LINE), expected none: it is in #tiab:un_acceleratable"
use_on "$AX" 101 -5 west
ctl close >/dev/null 2>&1 || true
info "$AX" 101 -5 ajb1
[ "$ajb1_RATE" = -1 ] || fail "the untagged barrel started an accelerator ($ajb1_LINE), expected none: its block entity is outside the families"
use_on "$AX" 101 -4 west
info "$AX" 101 -4 ajd1
[ "$ajd1_RATE" -gt 0 ] || fail "the untagged dirt control started no accelerator ($ajd1_LINE)"
echo "  chest: tagged=$aj0_TAGGED kind=$aj0_KIND acc=none; barrel: tagged=$ajb0_TAGGED kind=$ajb0_KIND acc=none; untagged dirt control: acc=${ajd1_RATE}x${ajd1_REM}"

echo "== AK: a config reload does not retune a running accelerator =="
# §Deviations 4's other half: "a change applies to the next use, not to an
# accelerator already running". The Accelerator carries its own rate and
# remaining (runtime::Accelerator), and level_tick_post never reads the
# settings for them - but no phase has ever read a running accelerator across
# a config write. This phase starts a rate-1 accelerator on a fresh furnace,
# reloads each_use_duration = 10 and max_rate_multi = 7, and asserts the
# running one kept its rate and its budget: remaining fell by exactly the
# elapsed game ticks (no re-rate, no re-budget) and its cook still advanced by
# the delivered ticks against an untouched control furnace. A fresh use then
# starts at the reloaded 200-tick budget and costs exactly 200.
# SELFTEST=33 expects the running accelerator to be re-rated to 2x (must FAIL).
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
say "tiab time add @s 60"
place_furnace "$AX" 101 2
place_furnace "$AX" 101 3
ctl wait 6 >/dev/null
info "$AX" 101 2 ak0
info "$AX" 101 3 akc0
[ "$ak0_CFG_USE" = 600 ] || fail "the pre-reload use budget is $ak0_CFG_USE, expected 600 ($ak0_LINE)"
[ "$ak0_CT" = 200 ] || fail "the target furnace's cooking time is $ak0_CT, expected 200 ($ak0_LINE)"
[ "$akc0_CT" = 200 ] || fail "the control furnace's cooking time is $akc0_CT, expected 200 ($akc0_LINE)"
[ "$ak0_RATE" = -1 ] || fail "the target furnace already carries an accelerator ($ak0_LINE)"
use_on "$AX" 101 2
[ "$(ctl state | jq -r '.screen')" = playing ] || fail "the furnace menu opened on the config-reload use"
info "$AX" 101 2 ak1
[ "$ak1_RATE" = 1 ] || fail "the pre-reload use started at rate $ak1_RATE, expected 1 ($ak1_LINE)"
[ "$ak1_REM" -gt 0 ] || fail "no accelerator after the pre-reload use ($ak1_LINE)"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 10
max_rate_multi = 7
CONF
ctl wait 60 >/dev/null
info "$AX" 101 2 ak2
[ "$ak2_CFG_USE" = 200 ] || fail "the reloaded use budget is $ak2_CFG_USE, expected 200 (did the config reload fire?) ($ak2_LINE)"
[ "$ak2_CFG_MAXRATE" = 64 ] || fail "the reloaded rate ceiling is $ak2_CFG_MAXRATE, expected 64 ($ak2_LINE)"
AK_EXPECT_RATE=1
AK_VERDICT=""
if [ "$SELFTEST" = 33 ]; then
    AK_EXPECT_RATE=2
    AK_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the running accelerator to be re-rated to $AK_EXPECT_RATE""x)"
fi
[ "$ak2_RATE" = "$AK_EXPECT_RATE" ] \
    || fail "the running accelerator is ${ak2_RATE}x${ak2_REM} after the reload, expected rate $AK_EXPECT_RATE$AK_VERDICT ($ak2_LINE)"
AK_DT=$((ak2_T - ak1_T))
AK_DROPPED=$((ak1_REM - ak2_REM))
[ "$AK_DROPPED" -ge $((AK_DT - 1)) ] && [ "$AK_DROPPED" -le $((AK_DT + 1)) ] \
    || fail "the running accelerator's remaining fell $AK_DROPPED over $AK_DT game ticks, expected the elapsed ticks only (no re-rate, no re-budget) ($ak1_REM -> $ak2_REM)"
info "$AX" 101 3 akc2
AK_ACC=$(( (ak2_OUT - ak1_OUT) * ak0_CT + ak2_COOK - ak1_COOK ))
AK_COOKS=$((ak2_OUT - ak1_OUT))
AK_LOSS=$((AK_COOKS + 1))
[ "$AK_DROPPED" -gt 0 ] || fail "the running accelerator delivered no block ticks across the reload"
[ "$AK_ACC" -le $((AK_DT + AK_DROPPED)) ] \
    || fail "the running accelerator's cook advanced $AK_ACC, more than the $AK_DT game ticks plus $AK_DROPPED delivered"
[ "$AK_ACC" -ge $((AK_DT + AK_DROPPED - AK_LOSS)) ] \
    || fail "the running accelerator's cook advanced $AK_ACC, expected $((AK_DT + AK_DROPPED)) less at most $AK_LOSS lost over $AK_COOKS cooks"
AK_CTRL=$(( (akc2_OUT - akc0_OUT) * akc0_CT + akc2_COOK - akc0_COOK ))
AK_CTRL_DT=$((akc2_T - akc0_T))
[ "$AK_CTRL" -eq "$AK_CTRL_DT" ] \
    || fail "the control furnace advanced $AK_CTRL cooked ticks over $AK_CTRL_DT game ticks"
place_furnace "$AX" 101 1
info "$AX" 101 1 akf0
use_on "$AX" 101 1
info "$AX" 101 1 akf1
[ "$akf1_RATE" = 1 ] || fail "the fresh use under the reloaded config started at rate $akf1_RATE, expected 1 ($akf1_LINE)"
[ "$akf1_REM" -gt 150 ] && [ "$akf1_REM" -le 200 ] \
    || fail "the fresh use under the reloaded config started a $akf1_REM-tick budget, expected the 200 one ($akf1_LINE)"
AKF_SPENT=$(spent_between "$akf0_STORED" "$akf0_T" "$akf1_STORED" "$akf1_T")
[ "$AKF_SPENT" -eq 200 ] || fail "the fresh use under the reloaded config cost $AKF_SPENT stored ticks, expected 200"
ctl screenshot "$SHOT_DIR/phaseak-config-reload-s${SELFTEST}.png" >/dev/null
echo "  the config reloaded use 600 -> $ak2_CFG_USE (ceiling 128 -> $ak2_CFG_MAXRATE) under a running accelerator: it stayed ${ak2_RATE}x${ak2_REM}, remaining $ak1_REM -> $ak2_REM over $AK_DT ticks (fell $AK_DROPPED), its cook advancing $AK_ACC against the $((AK_DT + AK_DROPPED)) expected less cook-boundary loss; the fresh use cost $AKF_SPENT and started a $akf1_REM-tick budget"
cat > "$CFG" <<'CONF'
max_stored_time = 622080000
ticks_const = 20
each_use_duration = 30
max_rate_multi = 8
CONF
ctl wait 60 >/dev/null
info "$AX" 101 2 ak3
[ "$ak3_CFG_USE" = 600 ] || fail "after restoring the defaults the use budget is $ak3_CFG_USE, expected 600 ($ak3_LINE)"

echo "== AL: the tag veto removes a running accelerator, an untagged control keeps ticking =="
# `tagged_target` has two call sites in src/lib.rs: the click (proven by phases
# M and AJ) and level_tick_post, which "already removes an accelerator whose
# block joins the tag" - never asserted in game. This phase starts accelerators
# on three untagged dirt blocks, then replaces one with the tag's chest (its
# block entity is outside the families too, so like phase M's grass block the
# readout is the only observable) and another with the tag's grass_block (no
# block entity: the same random-tick family as the dirt it replaces, so only
# the tag can drop it). Both must read acc=none with no floating text while the
# third block's accelerator keeps running in the same window, and the veto
# must hold over a second window.
# SELFTEST=34 expects the chest's accelerator to survive the tag change (must FAIL).
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -3 minecraft:dirt" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -6 minecraft:dirt" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -9 minecraft:dirt" >/dev/null
ctl wait 4 >/dev/null
[ "$(block_name "$AX" 101 -3)" = "minecraft:dirt" ] || fail "no dirt at $AX,101,-3"
[ "$(block_name "$AX" 101 -6)" = "minecraft:dirt" ] || fail "no dirt at $AX,101,-6"
[ "$(block_name "$AX" 101 -9)" = "minecraft:dirt" ] || fail "no dirt at $AX,101,-9"
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 -5.5" >/dev/null
ctl wait 3 >/dev/null
use_on "$AX" 101 -3
info "$AX" 101 -3 al0
[ "$al0_RATE" = 1 ] || fail "the dirt at -3 did not start a rate-1 accelerator ($al0_LINE)"
[ "$al0_REM" -gt 0 ] || fail "the dirt at -3's accelerator has no budget ($al0_LINE)"
use_on "$AX" 101 -6
info "$AX" 101 -6 alc0
[ "$alc0_RATE" = 1 ] || fail "the control dirt at -6 did not start a rate-1 accelerator ($alc0_LINE)"
use_on "$AX" 101 -9
info "$AX" 101 -9 alg0
[ "$alg0_RATE" = 1 ] || fail "the dirt at -9 did not start a rate-1 accelerator ($alg0_LINE)"
# The tag's two members land on running accelerators.
ctl command "execute in minecraft:the_end run setblock $AX 101 -3 minecraft:chest" >/dev/null
ctl command "execute in minecraft:the_end run setblock $AX 101 -9 minecraft:grass_block" >/dev/null
ctl wait 40 >/dev/null
[ "$(block_name "$AX" 101 -3)" = "minecraft:chest" ] || fail "no chest at $AX,101,-3"
[ "$(block_name "$AX" 101 -9)" = "minecraft:grass_block" ] || fail "no grass block at $AX,101,-9"
info "$AX" 101 -3 al1
info "$AX" 101 -6 alc1
info "$AX" 101 -9 alg1
AL_EXPECT_RATE=-1
AL_VERDICT=""
if [ "$SELFTEST" = 34 ]; then
    AL_EXPECT_RATE=1
    AL_VERDICT=" (selftest: must fail)"
    echo "  (selftest: expecting the chest's accelerator to survive the tag change at rate $AL_EXPECT_RATE)"
fi
[ "$al1_TAGGED" = 1 ] || fail "the chest reads tagged=$al1_TAGGED, expected 1 ($al1_LINE)"
[ "$al1_KIND" = none ] || fail "the chest reads kind=$al1_KIND, expected none ($al1_LINE)"
[ "$al1_RATE" = "$AL_EXPECT_RATE" ] \
    || fail "the running accelerator on the chest reads ${al1_RATE}x${al1_REM}, expected rate $AL_EXPECT_RATE$AL_VERDICT ($al1_LINE)"
[ "$al1_FAKES" = 0 ] || fail "floating text is still shown over the vetoed chest (fakes=$al1_FAKES: $al1_LINE)"
[ "$alg1_TAGGED" = 1 ] || fail "the grass block reads tagged=$alg1_TAGGED, expected 1 ($alg1_LINE)"
[ "$alg1_RATE" = -1 ] \
    || fail "the tag veto did not remove the accelerator on the grass block: ${alg1_RATE}x${alg1_REM} ($alg1_LINE): it replaced dirt, the same random-tick family, so only the tag can drop it"
[ "$alg1_FAKES" = 0 ] || fail "floating text is still shown over the vetoed grass block (fakes=$alg1_FAKES: $alg1_LINE)"
[ "$alc1_RATE" = 1 ] || fail "the untagged control's accelerator stopped ($alc1_LINE)"
ALC_DT=$((alc1_T - alc0_T))
ALC_DROPPED=$((alc0_REM - alc1_REM))
[ "$ALC_DROPPED" -ge $((ALC_DT - 1)) ] && [ "$ALC_DROPPED" -le $((ALC_DT + 1)) ] \
    || fail "the control accelerator's remaining fell $ALC_DROPPED over $ALC_DT game ticks, expected the elapsed ticks (it must keep running)"
ctl wait 20 >/dev/null
info "$AX" 101 -3 al2
[ "$al2_RATE" = -1 ] || fail "the chest's accelerator came back ($al2_LINE)"
info "$AX" 101 -6 alc2
[ "$alc2_RATE" = 1 ] || fail "the control accelerator stopped after the second window ($alc2_LINE)"
ctl look-at-block "$AX" 101 -3 up >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
ctl screenshot "$SHOT_DIR/phaseal-tag-veto-running-s${SELFTEST}.png" >/dev/null
echo "  the tag's chest and grass_block landed on running accelerators (${al0_RATE}x${al0_REM} and ${alg0_RATE}x${alg0_REM}): both read acc=none with no floating text after 40 ticks, while the untagged dirt control stayed ${alc1_RATE}x${alc1_REM} (remaining fell $ALC_DROPPED over $ALC_DT ticks)"

echo "== AM: the off-hand click pays from the off-hand bottle =="
# `right_click_block` reads the clicked hand's stack and builds
# ItemPlace::PlayerHand { hand: event.click.hand }. Phase O proved the off-hand
# bottle is the account, but every use so far was clicked from the main hand.
# Here the main hand holds a stick and the bottle the off hand. Sneaking with
# both hands full makes the main hand's block use a no-op (vanilla's
# isSecondaryUseActive gate in use_hand), so the off-hand pass of
# startUseItem reaches the hook: the click must start the furnace's
# accelerator and pay exactly 600 from the off-hand bottle, leaving the stick
# untouched (it carries no stored-time component at all).
# SELFTEST=35 expects the click to have paid from the main hand (must FAIL).
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:stick 1 >/dev/null
ctl command "item replace entity @s weapon.offhand with tiab:time_in_a_bottle" >/dev/null
say "tiab time add @s 60"
place_furnace "$AX" 101 5
ctl wait 6 >/dev/null
hold minecraft:stick
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 5.5" >/dev/null
ctl wait 3 >/dev/null
info "$AX" 101 5 am0
[ "$am0_RATE" = -1 ] || fail "the furnace already carries an accelerator before the off-hand click ($am0_LINE)"
ctl status | jq -e '.held.item == "minecraft:stick" and .offhand.item == "tiab:time_in_a_bottle"' >/dev/null \
    || fail "the hands are not (main: stick, off: bottle): $(ctl status | jq -c '{held, offhand}')"
# --sneak holds the sneak key around the click: with both hands full the block's
# own use is skipped for the main hand, so its pass ends and the off hand's turn
# starts with the bottle.
ctl interact "$AX" 101 5 west --sneak >/dev/null || true
ctl key shift up >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
[ "$(ctl state | jq -r '.screen')" = playing ] || fail "the furnace menu opened: the off-hand click was not claimed"
info "$AX" 101 5 am1
[ "$am1_RATE" = 1 ] || fail "the off-hand click started rate $am1_RATE, expected 1 ($am1_LINE)"
[ "$am1_REM" -gt 0 ] || fail "no accelerator on the furnace after the off-hand click ($am1_LINE)"
AM_SPENT=$(spent_between "$am0_STORED" "$am0_T" "$am1_STORED" "$am1_T")
if [ "$SELFTEST" = 35 ]; then
    echo "  (selftest: expecting the click to have paid from the main hand, i.e. 0)"
    [ "$AM_SPENT" -eq 0 ] \
        || fail "the off-hand click paid $AM_SPENT stored ticks, expected the main hand to have paid (selftest: must fail)"
else
    [ "$AM_SPENT" -eq 600 ] || fail "the off-hand click paid $AM_SPENT stored ticks, expected exactly 600 (the rate-1 use cost)"
fi
ctl status | jq -e '.held.item == "minecraft:stick" and .held.count == 1' >/dev/null \
    || fail "the main-hand stack changed: $(ctl status | jq -c '{held, offhand}')"
ctl status | jq -e '.offhand.item == "tiab:time_in_a_bottle"' >/dev/null \
    || fail "the off-hand bottle vanished: $(ctl status | jq -c '{held, offhand}')"
ctl look-at-block "$AX" 101 5 west >/dev/null || true
ctl wait 5 >/dev/null
ctl screenshot "$SHOT_DIR/phaseam-offhand-click-s${SELFTEST}.png" >/dev/null
echo "  main hand stick, off hand bottle: a sneaking click on the furnace started acc=${am1_RATE}x${am1_REM} and paid $AM_SPENT stored ticks from the off-hand bottle; the main-hand stack is untouched"

echo "== AN: an accelerator waits out a chunk unload and resumes =="
# §Deviations 1's residue: "a chunk unload still pauses it while its level is
# closed and resumes it on reopen, as an upstream entity in an unloaded chunk
# does not tick either" - never asserted in game. The accelerator table is
# ticked per level, not per chunk, so this phase walks the player far enough
# that the target's chunk unloads (ctl block answers loaded=false), waits 100
# ticks there, walks back (loaded=true) and reads /tiab info: the accelerator
# must still be 1x, with its remaining fallen only by the ticks it lived while
# the chunk was loaded. The unloaded span is measured from the game clock on
# both sides of the wait, so the bound is exact: remaining may fall by at most
# (whole span - unloaded span) plus a read boundary, and by at least that
# minus one (it must resume). Its cook advances by the delivered ticks. A
# second loaded window proves it resumed at one tick a tick.
# SELFTEST=36 expects the unloaded window to have spent its ticks too (must FAIL).

# AM's accelerator on this furnace runs out first: this phase starts a fresh
# paid one.
for _ in $(seq 1 40); do
    info "$AX" 101 5 anw
    [ "$anw_RATE" = -1 ] && break
    ctl wait 20 >/dev/null
done
[ "$anw_RATE" = -1 ] || fail "AM's accelerator never ran out (${anw_RATE}x${anw_REM})"
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
say "tiab time add @s 60"
# The furnace at $AX,101,5 is AM's, already fuelled and lit: re-placing it would
# call place_furnace on a live block entity (setblock furnace over furnace keeps
# the block entity, so the container writes overflow it - the first hosted run
# of this phase died there). Every AN assertion is a delta on this furnace.
ctl wait 6 >/dev/null
# The clock the unloaded span is measured with advances one a tick.
AN_C0=$(ctl status | jq -r '.day_time')
ctl wait 10 >/dev/null
AN_C1=$(ctl status | jq -r '.day_time')
# A status round trip itself costs a tick or two, so the delta is the 10-tick
# wait plus the two reads' latency (run 51024224322 measured 12); a clock
# running faster than real time would show ~20.
[ $((AN_C1 - AN_C0)) -ge 9 ] && [ $((AN_C1 - AN_C0)) -le 16 ] \
    || fail "the status clock advanced $((AN_C1 - AN_C0)) over 10 ticks, expected one a tick"
use_on "$AX" 101 5
[ "$(ctl state | jq -r '.screen')" = playing ] || fail "the furnace menu opened on the chunk-unload use"
info "$AX" 101 5 an1
[ "$an1_RATE" = 1 ] || fail "the unload phase's use started at rate $an1_RATE, expected 1 ($an1_LINE)"
[ "$an1_REM" -gt 0 ] || fail "no accelerator after the unload phase's use ($an1_LINE)"
# Creative keeps the player alive wherever the tp lands it; the accelerator
# does not read the game mode.
ctl command "gamemode creative" >/dev/null
# Far enough for the target's chunk to leave the view: the player falls in the
# End's void at y=1000 for the window (about 4 blocks a tick at terminal
# velocity, nowhere near the world's bottom).
ctl command "execute in minecraft:the_end run tp @s 1000.5 1000 1000.5" >/dev/null
AN_UNLOADED=false
for _ in $(seq 1 20); do
    ctl wait 5 >/dev/null
    if [ "$(ctl block "$AX" 101 5 | jq -r '.loaded // false')" = false ]; then AN_UNLOADED=true; break; fi
done
[ "$AN_UNLOADED" = true ] || fail "the furnace's chunk never unloaded after the tp ($(ctl block "$AX" 101 5))"
AN_GA=$(ctl status | jq -r '.day_time')
ctl wait 100 >/dev/null
AN_GB=$(ctl status | jq -r '.day_time')
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 5.5" >/dev/null
AN_LOADED=false
for _ in $(seq 1 20); do
    ctl wait 5 >/dev/null
    if [ "$(ctl block "$AX" 101 5 | jq -r '.loaded // false')" = true ]; then AN_LOADED=true; break; fi
done
[ "$AN_LOADED" = true ] || fail "the furnace's chunk never loaded again after the tp back"
info "$AX" 101 5 an2
[ "$an2_RATE" = 1 ] \
    || fail "the accelerator did not survive the chunk unload: read ${an2_RATE}x${an2_REM} after the reload, expected the 1x$an1_REM it was ($an1_LINE -> $an2_LINE)"
AN_ELAPSED=$((an2_T - an1_T))
AN_UNLOADED_TICKS=$((AN_GB - AN_GA))
AN_DROPPED=$((an1_REM - an2_REM))
AN_LOADED_TICKS=$((AN_ELAPSED - AN_UNLOADED_TICKS))
[ "$AN_UNLOADED_TICKS" -ge 99 ] \
    || fail "the unloaded span is $AN_UNLOADED_TICKS ticks, expected at least the 100-tick wait (clock $AN_GA..$AN_GB, info t $an1_T..$an2_T)"
if [ "$SELFTEST" = 36 ]; then
    echo "  (selftest: expecting the unloaded window to have spent its ticks too)"
    [ "$AN_DROPPED" -ge $((AN_ELAPSED - 1)) ] \
        || fail "the accelerator spent $AN_DROPPED of the $AN_ELAPSED ticks it lived through ($AN_UNLOADED_TICKS of them unloaded), expected the whole span (selftest: must fail)"
else
    [ "$AN_DROPPED" -le $((AN_LOADED_TICKS + 1)) ] \
        || fail "the accelerator spent $AN_DROPPED ticks over the window, more than the $AN_LOADED_TICKS it lived loaded: the $AN_UNLOADED_TICKS unloaded ticks must not count ($an1_LINE -> $an2_LINE)"
    # No lower bound against AN_LOADED_TICKS here: the chunk's exact unload and
    # reload instants sit inside the 5-tick poll windows outside AN_GA..AN_GB,
    # so that span undercounts the unloaded ticks. The exact resume is the
    # fully-loaded second window below (remaining falls exactly one a tick).
fi
[ "$AN_DROPPED" -gt 0 ] || fail "the accelerator delivered no block ticks across the unload window"
AN_ACC=$(( (an2_OUT - an1_OUT) * an1_CT + an2_COOK - an1_COOK ))
AN_COOKS=$((an2_OUT - an1_OUT))
AN_LOSS=$((AN_COOKS + 1))
[ "$AN_ACC" -le $((AN_LOADED_TICKS + AN_DROPPED)) ] \
    || fail "the furnace advanced $AN_ACC cooked ticks, more than the $AN_LOADED_TICKS loaded game ticks plus $AN_DROPPED delivered"
[ "$AN_ACC" -ge $((AN_DROPPED - AN_LOSS)) ] \
    || fail "the furnace advanced $AN_ACC cooked ticks, less than the $AN_DROPPED delivered less $AN_LOSS at cook boundaries"
ctl wait 10 >/dev/null
info "$AX" 101 5 an3
AN2_DT=$((an3_T - an2_T))
AN2_DROPPED=$((an2_REM - an3_REM))
[ "$AN2_DROPPED" -ge $((AN2_DT - 1)) ] && [ "$AN2_DROPPED" -le $((AN2_DT + 1)) ] \
    || fail "after the reload the accelerator's remaining fell $AN2_DROPPED over $AN2_DT game ticks, expected one a tick"
AN2_ACC=$(( (an3_OUT - an2_OUT) * an2_CT + an3_COOK - an2_COOK ))
AN2_LOSS=$((an3_OUT - an2_OUT + 1))
[ "$AN2_ACC" -le $((AN2_DT + AN2_DROPPED)) ] \
    || fail "after the reload the furnace advanced $AN2_ACC cooked ticks, more than $AN2_DT game ticks plus $AN2_DROPPED delivered"
[ "$AN2_ACC" -ge $((AN2_DT + AN2_DROPPED - AN2_LOSS)) ] \
    || fail "after the reload the furnace advanced $AN2_ACC cooked ticks, expected $((AN2_DT + AN2_DROPPED)) less at most $AN2_LOSS at cook boundaries"
ctl look-at-block "$AX" 101 5 west >/dev/null || true
ctl wait 5 >/dev/null
ctl screenshot "$SHOT_DIR/phasean-chunk-unload-s${SELFTEST}.png" >/dev/null
echo "  the furnace's chunk unloaded (block loaded=false) with the accelerator at 1x$an1_REM: the $AN_UNLOADED_TICKS-tick unloaded span ($AN_GA..$AN_GB) left it at 1x$an2_REM - $AN_DROPPED spent over $AN_ELAPSED ticks, at most the $AN_LOADED_TICKS not unloaded - and over a further $AN2_DT loaded ticks it fell exactly $AN2_DROPPED; the cook advanced $AN_ACC (delivered $AN_DROPPED, bounded by $AN_LOADED_TICKS + $AN_DROPPED)"

echo "== AO: two saved accelerators resume their own rates after a restart =="
# Slice 41's Next slice: the level attachment is a list and snapshot/restore
# round-trip every record (unit-tested), but only one saved accelerator had
# ever been read back in game (phase J). Two records at different rates with
# different budgets, a quit and the same world's relaunch: each must come back
# at its own rate with its own remaining, the untouched control without one,
# and each remaining must fall exactly one a tick over the next 60 ticks.
# SELFTEST=37 expects the second furnace to come back at rate 1 (reset) (must FAIL).
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give tiab:time_in_a_bottle 1 >/dev/null
ctl wait 4 >/dev/null
say "tiab time add @s 120"
# A stone pad for the three furnaces, in the same chunk as the player (the
# containers are written through ctl, which needs the chunk loaded).
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 17.5" >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 100 15 $((X0 + 4)) 100 25 minecraft:stone" >/dev/null
ctl wait 4 >/dev/null
# z=19/21/23: past phase T's furnaces at z=16/17 (a setblock over an existing
# furnace answers "Could not set the block", run 51018586023) and inside the
# same loaded chunk 1 as the player.
place_furnace "$AX" 101 19
place_furnace "$AX" 101 21
place_furnace "$AX" 101 23
# The first target: one click, rate 1. Then 100 ticks so the two budgets differ.
use_on "$AX" 101 19
info "$AX" 101 19 ao0
[ "$ao0_RATE" = 1 ] || fail "the first multi-record use started at rate $ao0_RATE, expected 1 ($ao0_LINE)"
ctl wait 100 >/dev/null
# The second target: two clicks, rate 2 (the upgrade doubles it).
use_on "$AX" 101 21
use_on "$AX" 101 21
info "$AX" 101 21 bo0
[ "$bo0_RATE" = 2 ] || fail "the second multi-record use is at rate $bo0_RATE after two clicks, expected 2 ($bo0_LINE)"
info "$AX" 101 19 ao1
info "$AX" 101 21 bo1
info "$AX" 101 23 co0
[ "$co0_RATE" = -1 ] || fail "the control furnace has an accelerator before the restart ($co0_LINE)"
[ "$ao1_REM" -gt 0 ] && [ "$bo1_REM" -gt 0 ] || fail "a budget was empty before the quit (ao1=$ao1_REM bo1=$bo1_REM)"
echo "  before quit: 1x target $ao1_REM at t=$ao1_T, 2x target $bo1_REM at t=$bo1_T"
ctl quit >/dev/null 2>&1 || true
sleep 2
echo "== relaunch the same world (two records) =="
launch
ctl command "execute in minecraft:the_end run tp @s $(($AX - 1)).5 101 17.5" >/dev/null
ctl wait 10 >/dev/null
info "$AX" 101 19 ao2
info "$AX" 101 21 bo2
info "$AX" 101 23 co1
[ "$co1_RATE" = -1 ] || fail "the control furnace gained an accelerator across the restart ($co1_LINE)"
if [ "$SELFTEST" = 37 ]; then
    echo "  (selftest: expecting the second furnace to come back at rate 1 (reset))"
    [ "$bo2_RATE" = 1 ] \
        || fail "after the restart the second furnace is at rate $bo2_RATE, expected 1 (reset) (selftest: must fail)"
else
    [ "$ao2_RATE" = 1 ] || fail "after the restart the first furnace is at rate $ao2_RATE, expected its own 1 ($ao2_LINE)"
    [ "$bo2_RATE" = 2 ] || fail "after the restart the second furnace is at rate $bo2_RATE, expected its own 2 ($bo2_LINE)"
    AO_DT=$((ao2_T - ao1_T)); AO_DROP=$((ao1_REM - ao2_REM))
    BO_DT=$((bo2_T - bo1_T)); BO_DROP=$((bo1_REM - bo2_REM))
    [ "$AO_DROP" -ge 0 ] && [ "$AO_DROP" -le "$AO_DT" ] \
        || fail "the 1x record's remaining moved $AO_DROP over $AO_DT ticks across the restart, expected 0..$AO_DT"
    [ "$BO_DROP" -ge 0 ] && [ "$BO_DROP" -le "$BO_DT" ] \
        || fail "the 2x record's remaining moved $BO_DROP over $BO_DT ticks across the restart, expected 0..$BO_DT"
    # Each record resumed its own budget: the second target was started 100+
    # ticks after the first, so its remaining is far larger - a shared or
    # swapped record would read them equal.
    [ "$bo2_REM" -gt $((ao2_REM + 50)) ] \
        || fail "the resumed budgets are $ao2_REM and $bo2_REM: the later-started 2x record lost its own larger remaining (a shared or swapped record)"
fi
ctl wait 60 >/dev/null
info "$AX" 101 19 ao3
info "$AX" 101 21 bo3
AO2_DT=$((ao3_T - ao2_T)); AO2_DROP=$((ao2_REM - ao3_REM))
BO2_DT=$((bo3_T - bo2_T)); BO2_DROP=$((bo2_REM - bo3_REM))
[ "$AO2_DROP" -ge $((AO2_DT - 3)) ] && [ "$AO2_DROP" -le $((AO2_DT + 1)) ] \
    || fail "the 1x record's remaining fell $AO2_DROP over $AO2_DT ticks, expected one a tick"
[ "$BO2_DROP" -ge $((BO2_DT - 3)) ] && [ "$BO2_DROP" -le $((BO2_DT + 1)) ] \
    || fail "the 2x record's remaining fell $BO2_DROP over $BO2_DT ticks, expected one a tick (rate 2 delivers two block ticks, its remaining still falls one)"
ctl look-at-block "$AX" 101 19 west >/dev/null || true
ctl wait 5 >/dev/null
ctl screenshot "$SHOT_DIR/phaseao-multirecord-s${SELFTEST}.png" >/dev/null
echo "  two records across the restart: 1x $ao1_REM -> $ao2_REM (t $ao1_T -> $ao2_T) and 2x $bo1_REM -> $bo2_REM (t $bo1_T -> $bo2_T), control acc=none; over the next window the 1x remaining fell $AO2_DROP of $AO2_DT ticks and the 2x $BO2_DROP of $BO2_DT"

echo "PASS: the bottle registers (an unknown id is refused) and stores exactly one tick a game tick while carried, creative mode pays nothing and an unfilled bottle pays nothing in survival, 620 carried ticks pay exactly 600 for a use that runs its 600-tick budget, 1,200 stored ticks buy two uses whose third cannot reach rate 4, a paid use makes a campfire's potato cook at exactly the accelerator's rate and finish while the control is still raw, the jar's shaped recipe crafts exactly one bottle from its five ingredients, a paid use makes detached leaves roll their random tick at 1/1365 until they decay away while the control leaves stay put with vanilla random ticks off, an accelerator quit mid-budget resumes its remaining ticks after a world restart while the control furnace never gains one, accelerated blocks carry floating remaining-time text that is gone once the budget is spent, and #tiab:un_acceleratable refuses the click on a tagged block while its untagged control starts an accelerator, and a use plays upstream's note-block harp at the clicked block with the new rate's pitch while a refused click plays none, and an off-hand-only bottle stores ticks and takes /tiab time add while a main-inventory bottle still wins, and a smoker and a blast furnace read as the furnace family with their own 100-tick cooking time and their cook advances by the delivered accelerated ticks on top of the game ticks while their controls advance by theirs alone, and an accelerated smoker's fuel falls one lit tick per accelerated tick (the same one the engine's own tick takes) while its control falls by its own ticks and a smoker's fresh coal buys half the lit ticks of a furnace's (the fast-cooking 2x burn), and a soul campfire reads as the campfire family with its 600-tick cooking time and its timer advances by the game ticks plus the delivered accelerated ticks while its control advances by its own, and an unlit campfire's timer falls by exactly twice the game ticks plus the delivered accelerated ticks (its own cooldown and the accelerator each take two a tick) while its untouched unlit control falls by twice its own ticks, and a fuel boundary inside one accelerated step drops the rest of that step's accelerated ticks while the fuelled control keeps cooking its own, and /tiab time remove takes exactly five seconds from the account (its reply and the stored fall, with total untouched) while a bottle-less inventory is refused, and a remove larger than the balance clamps the account at zero (its reply answered, total moved by the accrual alone, the residual exactly the ticks re-stored), and a non-acting target, a non-integer second and a level-0 player's /tiab time add each answer their own refusal line while the bottle's account moves by its accrual alone, and a level-0 player's /tiab info from 10 blocks answers the denial line with no readout while the same block reads once they step within reach and an operator reads it from the same distance, and a malformed /tiab info (a non-integer coordinate or sequence number) answers the needs line with no readout while a well-formed read of the same block still prints one, and the carried es_es lang file renders the tooltip's two keys in Spanish in game while en_us renders them in English, with the bottle's hovered tooltip captured in both languages, and the creative search tab finds the bottle by its English name while an empty box shows the whole first page again and a non-matching query shows none, and a LAN guest's own /tiab time add lands exactly 100 ticks plus its accrual while the host's add on the guest's name is refused and the guest's client copy carries the write, and a LAN guest's own bottle use starts one accelerator both sockets read and spends exactly 600 of the guest's account while the host's bottle is untouched, and a LAN guest's upgrade of the host's accelerator doubles it to rate 2 on both sockets and spends exactly the rate-2 cost of the guest's account while the host's bottle is untouched, and eight clicks walk the rate to the 128x ceiling where a ninth click answers SUCCESS without charging: the rate stays 128x, its remaining falls by the elapsed ticks only, the account moves by its accrual alone and no use sound plays, and a sneaking off-hand click on the furnace starts the accelerator and pays exactly 600 from the off-hand bottle while the non-bottle main-hand stack is untouched, and an accelerator on a furnace survives its chunk unloading (the block reads loaded=false over a 100-tick span) without spending that span - its remaining falls only by the ticks it lived loaded, its cook advances by the delivered ticks - and resumes one tick a tick after the chunk reloads, and two saved accelerators at different rates (1x and 2x) each resume their own rate and remaining after a world restart while an untouched furnace never gains one, each remaining falling exactly one a tick over a 60-tick window (rate 2 delivers two block ticks a game tick but its remaining still falls one)"
