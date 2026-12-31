#!/bin/bash

# Rebuilds real windows in a hidden nested Hyprland. test/all runs every part;
# to run one, go through test/headless in a checkout of omacom/omarchy:
#
#   ~/path/to/omarchy/test/headless test/respec-test.sh rebuild|switch|tidy|defaults|reboot|monitors|monitors_changed|safety|login|plugin

set -o pipefail

if [[ ${OMARCHY_TEST_HEADLESS_ACTIVE:-0} != "1" ]]; then
  echo "Run this through Omarchy's test/headless, never on a live desktop" >&2
  exit 1
fi

ROOT=$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")
TMP=$(mktemp -d)
FAILED=0

mkdir -p "$TMP"/{bin,config,state,data/applications,project}
export XDG_CONFIG_HOME="$TMP/config" XDG_STATE_HOME="$TMP/state" XDG_DATA_HOME="$TMP/data"
export PATH="$ROOT/bin:$TMP/bin:$PATH" SHELL=/bin/bash LOG="$TMP/log"
echo foot.desktop >"$TMP/config/xdg-terminals.list"
# Omarchy's entry, which says how to give foot an app id.
cp "$OMARCHY_PATH/applications/foot.desktop" "$TMP/data/applications/"

# The real uwsm-app starts apps in the user's session, not in this compositor.
cat >"$TMP/bin/uwsm-app" <<'STUB'
#!/bin/bash
while [[ $1 == -* ]]; do
  case $1 in
  --) shift; break ;;
  -p) shift 2 ;;
  *) shift ;;
  esac
done
echo "$*" >>"$LOG"
if [[ $1 == *.desktop ]]; then set -- "${1%.desktop}"; fi
exec "$@"
STUB
printf '#!/bin/bash\necho "$@" >>"$LOG.notify"\n' >"$TMP/bin/omarchy-notification-send"
printf '#!/bin/bash\necho "$@" >>"$LOG.journal"\n' >"$TMP/bin/logger"
# Windows of a program that is not a terminal, as far as its name tells.
cp "$(command -v foot)" "$TMP/bin/fakebrowser"
printf '#!/bin/bash\nexec fakebrowser -a testbrowser sleep 300\n' >"$TMP/bin/testbrowser"
printf '[Desktop Entry]\nName=Test\nExec=testbrowser %%U\nCategories=Network;WebBrowser;\n' >"$TMP/data/applications/testbrowser.desktop"
# An app that only ever has one window.
cp "$(command -v foot)" "$TMP/bin/fakesingle"
cat >"$TMP/bin/single" <<'STUB'
#!/bin/bash
hyprctl clients -j | jq -e 'any(.[]; .class == "single")' >/dev/null || exec fakesingle -a single sleep 300
STUB
printf '[Desktop Entry]\nName=Single\nExec=single\n' >"$TMP/data/applications/single.desktop"
chmod +x "$TMP"/bin/*

cleanup() {
  hyprctl clients -j | jq -r '.[].pid' | xargs -r kill 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

dsp() { hyprctl dispatch "hl.dsp.$1" >/dev/null; }

open_new() {
  local before address
  before=$(hyprctl clients -j | jq -c 'map(.address)')
  setsid "$@" &>/dev/null &
  for _ in {1..50}; do
    sleep 0.1
    address=$(hyprctl clients -j | jq -r --argjson before "$before" '.[] | select(.address | IN($before[]) | not) | .address')
    [[ -n $address ]] && break
  done
  sleep 0.3
  NEW=$address
}

close_all() {
  hyprctl clients -j | jq -r '.[].pid' | sort -u | xargs -r kill
  sleep 0.7
}

# Everything visible: which program is where, and how big.
picture() {
  hyprctl clients -j | jq -cS '[.[] | select(.workspace.name | startswith("special:") | not) |
    { class, workspace: .workspace.name, at, size, floating, pinned, fullscreen }] | sort_by(.workspace, .at, .class)'
}
addresses() { hyprctl clients -j | jq -c '[.[] | select(.workspace.name | startswith("special:") | not) | .address] | sort'; }
focused() { hyprctl activeworkspace -j | jq -r .name; }
hidden() { hyprctl clients -j | jq '[.[] | select(.workspace.name == "special:loadouts")] | length'; }

check() {
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    printf '  wanted %s\n  got    %s\n' "$3" "$2"
    FAILED=1
  fi
}

hyprctl eval 'hl.config({ dwindle = { preserve_split = true, force_split = 2 } })' >/dev/null
close_all

# Workspace 1: a tall terminal beside a browser over two terminals, uneven.
dsp 'focus({ workspace = "1" })'
open_new foot -D "$TMP/project"; A=$NEW
dsp 'layout("preselect r")'; open_new testbrowser; B=$NEW
dsp 'layout("preselect d")'; open_new foot -D "$TMP/project" bash -ic 'top; exec bash'; C=$NEW
dsp 'layout("preselect r")'; open_new foot -a org.omarchy.top top
dsp "window.resize({ window = \"address:$A\", x = 300, y = 498 })"
dsp "window.resize({ window = \"address:$B\", x = 606, y = 330 })"
dsp "window.resize({ window = \"address:$C\", x = 200, y = 156 })"
# Workspace 2: a maximized tile beside another, and a pinned floating window.
dsp 'focus({ workspace = "2" })'
open_new foot -D /usr; D=$NEW
open_new single
open_new testbrowser; E=$NEW
dsp "window.float({ window = \"address:$E\", action = \"on\" })"
dsp "window.resize({ window = \"address:$E\", x = 320, y = 200 })"
dsp "window.move({ window = \"address:$E\", x = 500, y = 90 })"
dsp "window.pin({ window = \"address:$E\", action = \"on\" })"
dsp "window.fullscreen_state({ internal = 1, client = 1, window = \"address:$D\" })"
sleep 0.3

wanted=$(picture)
# Launching ends on workspace 1, and a pinned window follows to whichever is shown.
landed=$(jq -cS 'map(if .pinned then .workspace = "1" else . end) | sort_by(.workspace, .at, .class)' <<<"$wanted")
respec save coding >/dev/null </dev/null
file="$XDG_CONFIG_HOME/omarchy/loadouts/coding.json"

test_rebuild() {
  check "saving leaves the desktop as it was" "$(picture)" "$wanted"
  check "a shell is saved as its folder" "$(jq -c '.windows[0] | [.dir, .command]' "$file")" "[\"$TMP/project\",\"\"]"
  check "a program in a shell is saved" "$(jq -c '.windows[2] | [.dir, .command, .keep_shell]' "$file")" "[\"$TMP/project\",\"top\",true]"
  check "a terminal opened on a program is saved" "$(jq -c '.windows[3] | [.command, .keep_shell]' "$file")" '["top",false]'
  check "a browser is recognized" "$(jq -c '.windows[1] | [.kind, .command]' "$file")" '["browser","testbrowser --new-window"]'
  check "an app is saved by its launcher" "$(jq -r '.windows[5].command' "$file")" "single.desktop"
  check "no window addresses are saved" "$(jq '[.windows[] | has("address")] | any' "$file")" "false"

  jq '.windows[1].urls = ["https://a.test/?x=1&y=2", "https://b.test"]' "$file" >"$TMP/edited" && cp "$TMP/edited" "$file"
  respec save coding >/dev/null </dev/null
  check "saving again keeps the pages" "$(jq -c '.windows[1].urls' "$file")" '["https://a.test/?x=1&y=2","https://b.test"]'

  # A reboot: no windows, and nothing known about any.
  close_all
  rm -rf "$XDG_RUNTIME_DIR/omarchy-loadout"
  dsp 'focus({ workspace = "1" })'
  respec launch coding </dev/null; status=$?
  sleep 0.5
  check "launching succeeds" "$status" "0"
  check "the desktop is rebuilt exactly" "$(picture)" "$landed"
  check "it lands on workspace 1, not the one it was saved on" "$(jq -r '.visible[-1]' "$file") $(focused)" "2 1"
  check "the browser is given its pages" "$(grep -c 'https://a.test/?x=1&y=2 https://b.test' "$LOG")" "1"
  check "programs run in their folder" "$(respec save again </dev/null >/dev/null; jq -c '[.windows[] | [.dir, .command]] | sort' "$XDG_CONFIG_HOME/omarchy/loadouts/again.json")" "$(jq -c '[.windows[] | [.dir, .command]] | sort' "$file")"
}

test_switch() {
  # Windows that are open but in no loadout.
  close_all
  rm -rf "$XDG_RUNTIME_DIR/omarchy-loadout"
  dsp 'focus({ workspace = "4" })'
  open_new foot -D /tmp; open_new testbrowser
  loose=$(picture); loose_addresses=$(addresses)
  respec launch coding </dev/null; sleep 0.5
  check "open windows are moved out of the way" "$(picture)" "$landed"
  check "one it needs is used, the other still runs" "$(hidden) $(jq -n --argjson a "$loose_addresses" --argjson b "$(addresses)" '$a - $b | length')" "1 1"
  coding_addresses=$(addresses)

  respec launch unsaved </dev/null; sleep 0.5
  check "unsaved brings them back in place" "$(picture)" "$loose"
  check "and lands on workspace 1, even if empty" "$(focused)" "1"
  check "as the same windows" "$(addresses)" "$loose_addresses"

  respec launch coding </dev/null; sleep 0.5
  check "switching back is exact" "$(picture)" "$landed"
  check "and starts nothing again" "$(addresses)" "$coding_addresses"
}

test_tidy() {
  # Launching the active loadout tidies it up.
  hyprctl clients -j | jq -r 'first(.[] | select(.workspace.name == "1" and .class == "testbrowser")) | .pid' | xargs kill
  dsp 'focus({ workspace = "1" })'
  open_new foot -a stray sleep 300
  respec launch coding </dev/null; sleep 0.5
  check "relaunching replaces what was closed" "$(picture)" "$landed"
  check "and puts what was added in unsaved" "$(hidden)" "1"

  # Everything a loadout shares with a hidden one moves over, and back again.
  local folder="$XDG_CONFIG_HOME/omarchy/loadouts" before
  before=$(addresses)
  jq '.windows |= (map(select(.command == "top" or .kind == "browser")) | map(.workspace = "3" | .floating = false | .pinned = false))' "$file" >"$folder/shared.json"
  respec launch shared </dev/null; sleep 0.3
  check "shared windows move over" "$(jq -nc --argjson a "$before" --argjson b "$(addresses)" '[($b | length), ($b - $a | length)]')" "[4,0]"
  check "to their new workspace" "$(picture | jq -c 'map(.workspace) | unique')" '["3"]'
  respec launch coding </dev/null; sleep 0.5
  check "and return to their old place" "$(picture)" "$landed"
  check "with nothing opened again" "$(addresses)" "$before"

  # A browser asked for pages opens on them once, and is found again after.
  jq '.windows |= [first(.[] | select(.kind == "browser")) | .urls = ["https://pages.test"]]' "$file" >"$folder/pages.json"
  jq '.visible = ["7"] | .windows[].workspace = "7"' "$folder/pages.json" >"$folder/pages2.json"
  respec launch pages </dev/null; sleep 0.3
  before=$(addresses)
  respec launch pages2 </dev/null; sleep 0.3
  check "a window with the same pages is reused" "$(addresses) $(grep -c 'https://pages.test' "$LOG")" "$before 1"
  respec launch coding </dev/null; sleep 0.3
  respec delete pages </dev/null; respec delete pages2 </dev/null
  hyprctl clients -j | jq -r --argjson a "$before" '.[] | select(.address | IN($a[])) | .pid' | xargs kill; sleep 0.3

  # A single-window app that is hidden in another loadout is brought along.
  respec launch unsaved </dev/null; sleep 0.3
  dsp 'focus({ workspace = "6" })'
  jq '.windows |= map(select(.class == "single"))' "$file" >"$XDG_CONFIG_HOME/omarchy/loadouts/music.json"
  respec launch music </dev/null; sleep 0.3
  check "a single-window app follows" "$(picture | jq -c 'map(.class)')" '["single"]'

  # The same, when a launcher's guess at the class was wrong.
  local guess started
  for guess in Single WrongGuess; do
    respec launch unsaved </dev/null; sleep 0.3
    jq --arg guess "$guess" '.windows[0].class = $guess' "$XDG_CONFIG_HOME/omarchy/loadouts/music.json" >"$XDG_CONFIG_HOME/omarchy/loadouts/$guess.json"
    started=${EPOCHREALTIME/[.,]/}
    respec launch "$guess" </dev/null; status=$?
    started=$(( (${EPOCHREALTIME/[.,]/} - started) / 1000 ))
    check "it follows when saved as $guess" "$status $(picture | jq -c 'map(.class)')" '0 ["single"]'
    check "without a long wait ($started ms)" "$(( started < 4500 ))" "1"
    check "and its class is learned" "$(jq -r '.windows[0].class' "$XDG_CONFIG_HOME/omarchy/loadouts/$guess.json")" "single"
  done

  respec delete coding </dev/null
  respec launch unsaved </dev/null; sleep 0.5
  check "deleting a loadout strands no window" "$(hidden) hidden, $(addresses | jq length) shown" "0 hidden, 8 shown"
  check "nothing is left in staging" "$(hyprctl clients -j | jq '[.[] | select(.workspace.name | test("staging"))] | length')" "0"
  check "names cannot leave the folder" "$(respec launch ../x </dev/null 2>/dev/null; echo $?)" "1"
}

test_defaults() {
  local folder="$XDG_CONFIG_HOME/omarchy/loadouts"
  close_all
  rm -rf "$XDG_RUNTIME_DIR/omarchy-loadout"
  # The test's own copies of what the defaults ask for.
  printf '[Desktop Entry]\nName=Music\nExec=music\nStartupWMClass=wrong-guess\n' >"$XDG_DATA_HOME/applications/spotify.desktop"
  printf '#!/bin/bash\nexec fakebrowser -a music sleep 300\n' >"$TMP/bin/spotify"
  printf '#!/bin/bash\necho testbrowser.desktop\n' >"$TMP/bin/omarchy-cmd-default-browser"
  printf '#!/bin/bash\necho nvim\n' >"$TMP/bin/omarchy-default-editor"
  printf '#!/bin/bash\necho top\n' >"$TMP/bin/omarchy-default-agent"
  chmod +x "$TMP"/bin/*

  cp "$file" "$TMP/mine"
  respec defaults
  check "defaults never replace a loadout" "$(cmp "$file" "$TMP/mine" && echo same)" "same"
  respec delete coding </dev/null
  respec defaults
  check "defaults use the default apps" "$(jq -c '[.windows[].command]' "$file")" '["nvim","top","spotify.desktop","testbrowser --new-window"]'

  respec launch coding </dev/null; sleep 0.5
  check "a default opens on its workspaces" "$(picture | jq -c 'map([.workspace, .class])')" '[["1","foot"],["1","foot"],["2","music"],["3","testbrowser"]]'
  check "and splits in half" "$(picture | jq '(.[0].size[0] - .[1].size[0]) | fabs <= 2')" "true"
  check "the real class is learned" "$(jq -r '.windows[2].class' "$file")" "music"
  coding_addresses=$(addresses)
  respec launch coding </dev/null; sleep 0.5
  check "so resetting it opens nothing twice" "$(addresses)" "$coding_addresses"
}

# Only what is on disk is left after a reboot.
reboot() {
  close_all
  rm -rf "$XDG_RUNTIME_DIR/omarchy-loadout"
  rm -f "$LOG.notify"
  dsp 'focus({ workspace = "1" })'
}
offered() { rm -f "$XDG_RUNTIME_DIR"/omarchy-loadout/*/login-done; respec offer-restore; cat "$LOG.notify" 2>/dev/null; rm -f "$LOG.notify"; }
classes() { picture | jq -c 'map(.class) | sort'; }

test_reboot() {
  local folder="$XDG_CONFIG_HOME/omarchy/loadouts" saved="$XDG_STATE_HOME/omarchy/loadouts/unsaved.json"
  jq '.windows |= map(select(.class == "single"))' "$file" >"$folder/music.json"

  check "one window is not called windows" "$(respec list | grep -P '\tmusic\t' | cut -f3)" "1 window on workspace 2"
  check "nothing is offered while a loadout is active" "$(offered)" ""
  reboot
  check "the last loadout is offered after a reboot" "$(offered | grep -c -- "--action Restore $ROOT/bin/respec launch --with coding$")" "1"
  respec rename coding work </dev/null
  check "under its new name when renamed" "$(offered | grep -c -- '--with work$')" "1"
  respec launch music </dev/null
  reboot
  check "launching one makes it the last" "$(offered | grep -c -- '--with music$')" "1"
  respec delete music </dev/null
  check "a deleted one is not offered" "$(offered)" ""
  jq '.windows |= map(select(.class == "single"))' "$folder/work.json" >"$folder/music.json"

  # Two loose windows, left behind for a loadout.
  open_new foot -a org.omarchy.loose sleep 300; open_new testbrowser
  respec launch music </dev/null
  reboot
  respec launch unsaved </dev/null; status=$?; sleep 0.3
  check "unsaved windows are reopened after a reboot" "$status $(classes)" '0 ["org.omarchy.loose","testbrowser"]'
  check "and unsaved is not offered as a loadout" "$(offered)" ""
  hyprctl clients -j | jq -r '.[] | select(.class == "org.omarchy.loose") | .pid' | xargs kill; sleep 0.3
  respec launch music </dev/null; respec launch unsaved </dev/null; sleep 0.3
  check "one closed since stays closed" "$(classes)" '["testbrowser"]'
  respec launch music </dev/null

  # An app that starts at login, before the loadout is restored.
  reboot
  open_new testbrowser; open_new foot -a org.omarchy.another sleep 300
  respec launch music </dev/null
  check "windows from before are kept with new ones, once" "$(jq -c '[.windows[].class] | sort' "$saved")" '["org.omarchy.another","testbrowser"]'
  reboot
  open_new foot -a org.omarchy.third sleep 300; third=$NEW
  respec launch unsaved </dev/null; sleep 0.3
  check "asking for unsaved adds them to what is open" "$(classes)" '["org.omarchy.another","org.omarchy.third","testbrowser"]'
  check "without reopening what is open" "$(addresses | jq --arg a "$third" 'index($a) != null')" "true"
  check "and strands nothing" "$(hidden)" "0"
}

# Which monitor each window is on, by class.
screens() {
  hyprctl clients -j | jq -c --argjson monitors "$(hyprctl monitors -j)" '($monitors | map({ key: (.id | tostring), value: .name }) | from_entries) as $names |
    [.[] | select(.workspace.name | startswith("special:") | not) | "\(.class) \(.workspace.name) \($names[.monitor | tostring])"] | sort'
}
showing() { hyprctl monitors -j | jq -c 'map("\(.name) \(.activeWorkspace.name)") | sort'; }
second_monitor() {
  hyprctl eval 'hl.monitor({ output = "HEADLESS-1", mode = "1920x1080@60", position = "0x0", scale = 1 })' >/dev/null
  hyprctl eval 'hl.monitor({ output = "HEADLESS-2", mode = "1280x720@60", position = "1920x0", scale = 1 })' >/dev/null
  hyprctl output create headless HEADLESS-2 >/dev/null
  sleep 0.5
}

# Two monitors numbered as Omarchy does it: 1-10 on the first, 11-20 on the second.
two_monitors() {
  folder="$XDG_CONFIG_HOME/omarchy/loadouts" state="$XDG_STATE_HOME/omarchy/monitors"
  reboot
  second_monitor
  # Hyprland starts a new monitor on the first number that is free.
  dsp 'focus({ monitor = "HEADLESS-2" })'; dsp 'focus({ workspace = "11" })'
  dsp 'focus({ monitor = "HEADLESS-1" })'; dsp 'focus({ workspace = "2" })'
  open_new foot -a org.omarchy.two sleep 300
  dsp 'focus({ workspace = "1" })'
  open_new foot -a org.omarchy.one sleep 300; one=$NEW
  dsp 'focus({ monitor = "HEADLESS-2" })'; dsp 'focus({ workspace = "11" })'
  open_new foot -a org.omarchy.eleven sleep 300
  open_new foot -a org.omarchy.eleven sleep 300
  placed='["org.omarchy.eleven 11 HEADLESS-2","org.omarchy.eleven 11 HEADLESS-2","org.omarchy.one 1 HEADLESS-1","org.omarchy.two 2 HEADLESS-1"]'
  check "two monitors are set up" "$(screens)" "$placed"
  respec save desk >/dev/null </dev/null
  picture=$(picture)
}

test_monitors() {
  local folder state placed picture one
  two_monitors
  check "each workspace is saved with its monitor" "$(jq -c '.monitors | [(.["1"] == .["2"]), (.["1"] == .["11"])]' "$folder/desk.json")" "[true,false]"

  # A window dragged to the other monitor, with its own workspace out of view.
  dsp 'focus({ workspace = "2" })'
  dsp "window.move({ workspace = \"11\", follow = false, window = \"address:$one\" })"
  dsp 'focus({ monitor = "HEADLESS-2" })'; sleep 0.3
  check "its workspace is gone" "$(hyprctl workspaces -j | jq 'any(.[]; .id == 1)')" "false"
  respec launch desk </dev/null; sleep 0.5
  check "a dragged window returns to its monitor" "$(screens)" "$placed"
  check "at the same size" "$(picture)" "$picture"
  check "both monitors show what they did" "$(showing) $(focused)" '["HEADLESS-1 1","HEADLESS-2 11"] 1'

  # Starting from the other monitor, with nothing open.
  reboot
  dsp 'focus({ workspace = "5" })'
  dsp 'focus({ monitor = "HEADLESS-2" })'; dsp 'focus({ workspace = "15" })'
  respec launch desk </dev/null; sleep 0.5
  check "it is rebuilt on the right monitors after a reboot" "$(screens)" "$placed"
  check "at the same size there too" "$(picture)" "$picture"

  # Its workspace is on the wrong monitor.
  reboot
  dsp 'focus({ monitor = "HEADLESS-2" })'; dsp 'focus({ workspace = "15" })'
  dsp 'workspace.move({ workspace = "1", monitor = "HEADLESS-2" })'; sleep 0.3
  respec launch desk </dev/null; sleep 0.5
  check "a workspace on the wrong monitor is moved" "$(screens)" "$placed"

}

test_monitors_changed() {
  local folder state placed picture one
  two_monitors
  # Saved before monitors were: Omarchy knows whose workspaces are whose.
  jq 'del(.monitors)' "$folder/desk.json" >"$folder/old.json"
  mkdir -p "$state"
  printf '0\tHEADLESS-1\tFirst\n1\tHEADLESS-2\tSecond\n' >"$state/workspaces"
  reboot
  dsp 'focus({ workspace = "5" })'
  dsp 'focus({ monitor = "HEADLESS-2" })'; dsp 'focus({ workspace = "15" })'
  respec launch old </dev/null; sleep 0.5
  check "an older loadout goes by Omarchy's numbering" "$(screens)" "$placed"
  rm "$state/workspaces"
  reboot
  respec launch old </dev/null; status=$?; sleep 0.5
  check "and still launches without it" "$status $(classes)" '0 ["org.omarchy.eleven","org.omarchy.eleven","org.omarchy.one","org.omarchy.two"]'

  # Unplugged: everything on the one screen, and nothing off its edges.
  reboot
  hyprctl output remove HEADLESS-2 >/dev/null; sleep 0.5
  respec launch desk </dev/null; status=$?; sleep 0.5
  check "with the monitor unplugged all windows open on the other" "$status $(screens | jq -c 'map(split(" ")[2]) | unique + [length]')" '0 ["HEADLESS-1",4]'
  check "scaled to fit" "$(hyprctl clients -j | jq 'all(.[]; .at[0] >= 0 and .at[1] >= 0 and .at[0] + .size[0] <= 1920 and .at[1] + .size[1] <= 1080)')" "true"
}

# What an app says about itself is never run, and state stays out of shared folders.
test_safety() {
  local folder="$XDG_CONFIG_HOME/omarchy/loadouts" class page status shared old
  cat >"$TMP/bin/omarchy-launch-webapp" <<'STUB'
#!/bin/bash
printf 'webapp <%s>\n' "$@" >>"$LOG"
exec fakebrowser -a "$(cat "$LOG.class")" sleep 300
STUB
  chmod +x "$TMP/bin/omarchy-launch-webapp"

  # A window class that is also a shell command.
  reboot
  class='chrome-a.test__x;touch$IFS$PWNED;-Default'
  export PWNED="$TMP/pwned"
  echo "$class" >"$LOG.class"
  open_new fakebrowser -a "$class" sleep 300
  respec save web >/dev/null </dev/null
  check "a web app's address is kept apart from its command" "$(jq -c '.windows[0] | [.command, .url]' "$folder/web.json")" '["omarchy-launch-webapp","https://a.test/x;touch$IFS$PWNED;"]'
  reboot
  respec launch web </dev/null; status=$?
  check "it is opened as an address, not run" "$status $(grep -cF 'webapp <https://a.test/x;touch$IFS$PWNED;>' "$LOG") $(ls "$PWNED" 2>/dev/null)" "0 1 "

  # The same from a loadout saved before the two were kept apart.
  rm -f "$PWNED"
  jq '.windows[0] |= (.command += " " + .url | del(.url))' "$folder/web.json" >"$folder/older.json"
  reboot; : >"$LOG"
  respec launch older </dev/null; status=$?
  check "nor from an older loadout" "$status $(grep -cF 'webapp <https://a.test/x;touch$IFS$PWNED;>' "$LOG") $(ls "$PWNED" 2>/dev/null)" "0 1 "

  # Two web apps share a launcher, but are not the same app.
  rm -f "$PWNED"; reboot
  open_new fakebrowser -a chrome-one.test__-Default sleep 300
  respec save one >/dev/null </dev/null
  jq '.windows[0] |= (.url = "https://two.test/" | .class = "chrome-two.test__-Default")' "$folder/one.json" >"$folder/two.json"
  echo chrome-two.test__-Default >"$LOG.class"
  respec launch two </dev/null
  check "one web app is not taken for another" "$(classes)" '["chrome-two.test__-Default"]'

  # An address that is not one falls back to the program that is running.
  reboot
  open_new fakebrowser -a 'chrome-a.test__$(touch ${PWNED})-Default' sleep 300
  respec save odd >/dev/null </dev/null
  check "what is not an address is not taken for one" "$(jq -c '.windows[0] | has("url")' "$folder/odd.json")" "false"
  reboot
  respec launch odd </dev/null
  check "and is not run either" "$(classes | jq length) $(ls "$PWNED" 2>/dev/null)" "1 "

  # Live state needs a folder of our own.
  check "it does not fall back to a shared folder" "$(env -u XDG_RUNTIME_DIR UID= bash -c 'unset XDG_RUNTIME_DIR; "$0" list' "$ROOT/bin/respec" >/dev/null 2>&1; ls -d /tmp/omarchy-loadout 2>/dev/null)" ""
  shared="$TMP/shared"; mkdir -m 777 "$shared"; chmod 777 "$shared"
  check "nor use one that others can write to" "$(XDG_RUNTIME_DIR="$shared" respec list >/dev/null 2>&1; echo $?) $(ls "$shared")" "1 "
  mkdir -m 700 "$TMP/private" "$TMP/elsewhere"; ln -s "$TMP/elsewhere" "$TMP/private/omarchy-loadout"
  check "nor follow a link out of it" "$(XDG_RUNTIME_DIR="$TMP/private" respec list >/dev/null 2>&1; echo $?) $(ls "$TMP/elsewhere")" "1 "

  # A file waiting under the name a temporary one used to get.
  echo mine >"$TMP/victim"; ln -s "$TMP/victim" "$folder/again.json.tmp"
  respec save again >/dev/null </dev/null
  check "temporary files have names of their own" "$(cat "$TMP/victim") $(jq '.windows | length' "$folder/again.json")" "mine 1"
  check "and none are left behind" "$(find "$folder" "$XDG_STATE_HOME" -name '*.json.*' ! -name again.json.tmp)" ""
}

# Installed as a plugin, the picker is opened by its path, not found on the PATH.
# How often the last loadout was offered since this was last asked.
offers() { cat "$LOG.notify" 2>/dev/null | grep -c -- "--action Restore"; rm -f "$LOG.notify"; }

test_login() {
  local state="$XDG_STATE_HOME/omarchy/loadouts" first
  jq '.windows |= map(select(.class == "single"))' "$file" >"$XDG_CONFIG_HOME/omarchy/loadouts/music.json"
  check "it asks unless told otherwise" "$(respec at-login)" "ask: a notification offers to reopen the last loadout"

  reboot
  respec offer-restore & first=$!; respec offer-restore; wait "$first"
  check "the plugin and an old hook together ask once" "$(offers)" "1"
  respec offer-restore
  check "restarting the shell does not ask again" "$(offers)" "0"

  reboot; mv "$state/last-active" "$TMP/last-active"
  respec offer-restore; mv "$TMP/last-active" "$state/last-active"; respec offer-restore
  check "a login with nothing to offer stays quiet" "$(offers)" "0"

  reboot; mv "$TMP/bin/omarchy-notification-send" "$TMP/send"
  printf '#!/bin/bash\nmv "$TMP_SEND" "$0"; exit 1\n' >"$TMP/bin/omarchy-notification-send"; chmod +x "$TMP/bin/omarchy-notification-send"
  TMP_SEND="$TMP/send" respec offer-restore
  check "a shell that is still starting is tried again" "$(offers)" "1"

  reboot; mkdir -p "$TMP/home/.local/state/omarchy/notifications"
  jq -n '[{summary: "Restore old?", execArgv: (["/x/bin/respec", "launch", "--with", "old"] | tojson)},
    {summary: "Mail", execArgv: ""}, {summary: "Other", execArgv: (["/x/other", "launch", "--with", "a"] | tojson)}]' \
    >"$TMP/home/.local/state/omarchy/notifications/live.json"
  # The first call comes before the shell has brought the old card back.
  printf '#!/bin/bash\necho "$@" >>"$LOG.shell"\n(( $(wc -l <"$LOG.shell") > 1 )) && echo ok || echo none\n' >"$TMP/bin/omarchy-shell"
  chmod +x "$TMP/bin/omarchy-shell"; rm -f "$LOG.shell"
  HOME="$TMP/home" respec offer-restore
  check "an offer left from before is closed, and nothing else" "$(sort -u "$LOG.shell") $(wc -l <"$LOG.shell")" "notifications dismiss Restore old? 2"
  check "the new one stays until it is answered" "$(grep -c -- --sticky "$LOG.notify") $(grep -c -- --transient "$LOG.notify") $(offers)" "1 0 1"
  rm "$TMP/bin/omarchy-shell"

  respec at-login off >/dev/null; reboot
  respec offer-restore
  check "off does nothing" "$(offers) $(addresses)" "0 []"

  respec at-login sometimes </dev/null &>/dev/null
  check "a setting that does not exist is refused" "$? $(respec at-login)" "1 off: nothing happens at login"

  respec at-login restore >/dev/null; reboot
  respec offer-restore </dev/null; sleep 0.3
  check "restore reopens the loadout" "$(picture)" "$landed"
  check "without asking, and says so in the journal" "$(offers) $(tail -1 "$LOG.journal")" "0 -t respec -- Restoring coding"
  check "and leaves nothing locked" "$(flock -n "$(echo "$XDG_RUNTIME_DIR"/omarchy-loadout/*/login-lock)" echo free)" "free"
  close_all; respec offer-restore </dev/null; sleep 0.3
  check "only once a session" "$(addresses)" "[]"

  reboot
  respec offer-restore </dev/null & first=$!; sleep 1; respec launch music </dev/null; wait "$first"
  check "a loadout picked meanwhile is left alone" "$(cat "$XDG_RUNTIME_DIR"/omarchy-loadout/*/active)" "music"
}

test_plugin() {
  local plugin="$TMP/plugin folder" command before
  mkdir "$plugin"
  cp -r "$ROOT"/{bin,i18n,manifest.json,BarWidget.qml,Service.qml} "$plugin/"
  check "it is a valid plugin" "$(omarchy-plugin-validate "$plugin" 2>&1)" ""
  check "the button and manifest agree on the id" "$(sed -n 's/.*moduleName: "\(.*\)"/\1/p' "$plugin/BarWidget.qml")" "$(jq -r .id "$plugin/manifest.json")"

  command=$(sed -n 's/.*bar\.run("\(.*\) " + .*/\1/p' "$plugin/BarWidget.qml")
  before=$(jq '.windows | length' "$file")
  open_new bash -c "$command '$plugin/bin/respec'"
  check "the button opens the picker" "$(hyprctl clients -j | jq -r --arg a "$NEW" '.[] | select(.address == $a) | "\(.class) \(.title)"')" "TUI.float respec"
  "$plugin/bin/respec" save again </dev/null >/dev/null
  check "which is not saved in a loadout" "$(jq '.windows | length' "$XDG_CONFIG_HOME/omarchy/loadouts/again.json")" "$before"
}

"test_$1"
exit "$FAILED"
