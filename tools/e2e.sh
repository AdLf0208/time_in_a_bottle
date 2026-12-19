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
# SELFTEST=16 expects T's post-boundary cook to keep advancing at the rate (it must FAIL).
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
SELFTEST=${SELFTEST:-0}
KEEP=${KEEP:-0}
WORLD=TiabE2E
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
say() { ctl chat "/$1" >/dev/null; }
fail() {
    echo "FAIL: $*" >&2
    ctl logs --lines 60 >&2 || true
    # Repeat the verdict after the dump: check-slice.py reads a log's tail
    # for its PASS/FAIL line, and 60 dump lines would bury the first one.
    echo "FAIL: $*" >&2
    exit 1
}
on_error() { echo "FAIL: line $1: '$2' exited $?" >&2; ctl logs --lines 40 >&2 || true; }
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

cleanup() {
    local status=$?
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

launch() { # launch [WORLD]
    local world=${1:-$WORLD}
    rm -f "$SOCK"
    cd "$SCRATCH"
    # `--offscreen`, not `--headless`: `click-slot` (the recipe phase) answers
    # "no renderer yet" on a headless game, because it clicks the drawn screen.
    # An offscreen window draws without showing one.
    local args=(--game "$GAME" --world "$world" --seed 20261105 --creative --offscreen
                --wait --resources "$RES")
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
info() { # info X Y Z PREFIX
    local x=$1 y=$2 z=$3 prefix=$4 line t tries=0
    INFO_SEQ=$((INFO_SEQ + 1))
    while :; do
        # Every request carries its own sequence number, so a stale reply can
        # never be mistaken for this one; resend while it is missing.
        say "tiab info $x $y $z $INFO_SEQ"
        ctl wait 3 >/dev/null
        line=$(ctl messages 20 | jq -r '.chat[]' | grep "^tiab $x,$y,$z n=$INFO_SEQ " | tail -1 || true)
        if [ -z "$line" ]; then
            line=$(ctl logs --lines 200 2>/dev/null \
                | sed -n 's/.*\[CHAT\] \(tiab [0-9]*,[0-9]*,[0-9]* n=[0-9]* .*acc=[a-z0-9x]*\).*/\1/p' \
                | grep "^tiab $x,$y,$z n=$INFO_SEQ " | tail -1 || true)
        fi
        if [ -n "$line" ]; then
            t=$(sed -n 's/.* t=\(-\{0,1\}[0-9][0-9]*\) .*/\1/p' <<<"$line")
            if [ -n "$t" ] && [ "$t" -gt "$LAST_T" ]; then break; fi
        fi
        tries=$((tries + 1))
        [ "$tries" -lt 10 ] || fail "no /tiab info reply for $x,$y,$z (sequence $INFO_SEQ, last: ${line:-none})"
        ctl wait 3 >/dev/null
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

echo "PASS: the bottle registers (an unknown id is refused) and stores exactly one tick a game tick while carried, creative mode pays nothing and an unfilled bottle pays nothing in survival, 620 carried ticks pay exactly 600 for a use that runs its 600-tick budget, 1,200 stored ticks buy two uses whose third cannot reach rate 4, a paid use makes a campfire's potato cook at exactly the accelerator's rate and finish while the control is still raw, the jar's shaped recipe crafts exactly one bottle from its five ingredients, a paid use makes detached leaves roll their random tick at 1/1365 until they decay away while the control leaves stay put with vanilla random ticks off, an accelerator quit mid-budget resumes its remaining ticks after a world restart while the control furnace never gains one, accelerated blocks carry floating remaining-time text that is gone once the budget is spent, and #tiab:un_acceleratable refuses the click on a tagged block while its untagged control starts an accelerator, and a use plays upstream's note-block harp at the clicked block with the new rate's pitch while a refused click plays none, and an off-hand-only bottle stores ticks and takes /tiab time add while a main-inventory bottle still wins, and a smoker and a blast furnace read as the furnace family with their own 100-tick cooking time and their cook advances by the delivered accelerated ticks on top of the game ticks while their controls advance by theirs alone, and an accelerated smoker's fuel falls one lit tick per accelerated tick (the same one the engine's own tick takes) while its control falls by its own ticks and a smoker's fresh coal buys half the lit ticks of a furnace's (the fast-cooking 2x burn), and a soul campfire reads as the campfire family with its 600-tick cooking time and its timer advances by the game ticks plus the delivered accelerated ticks while its control advances by its own, and an unlit campfire's timer falls by exactly twice the game ticks plus the delivered accelerated ticks (its own cooldown and the accelerator each take two a tick) while its untouched unlit control falls by twice its own ticks"
