#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

unset GOOGLE_API_KEY GOOGLE_DEFAULT_CLIENT_ID GOOGLE_DEFAULT_CLIENT_SECRET
root=$(mktemp -d /tmp/chromium-sync.XXXXXXXX)
pid=
stop_browser() {
    if [[ $pid ]]; then
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
        rm -f "$root/proc/$pid"
        pid=
    fi
}
cleanup() {
    stop_browser
    rm -rf -- "$root"
}
trap cleanup EXIT
trap 'echo "Failed at line $LINENO" >&2' ERR

export HOME="$root/home with space" XDG_DATA_DIRS="$root/share"
export XDG_CONFIG_HOME="$HOME/config" XDG_DATA_HOME="$HOME/data"
export TEST_ROOT="$root"
mkdir -p "$HOME" "$root"/{bin,proc,share/applications} "$HOME/.local/bin"
# Only the test doubles and these utilities can be resolved inside the fixture.
for tool in bash cat chmod cp expr grep head install ln mkdir mktemp mv realpath rm rmdir sed sh sleep stat touch wc; do
    ln -s "$(PATH=/usr/bin:/bin type -P "$tool")" "$root/bin/$tool"
done

export PATH="$HOME/.local/bin:$root/bin"
script=$root/setup-chromium-sync.sh
sed -e "s|^debian=.*|debian=$root/chromium.d|" \
    -e "s|^snap=.*|snap=$root/snap/bin/chromium|" \
    -e "s|^snap_entry=.*|snap_entry=$root/snap/applications/chromium_chromium.desktop|" \
    -e "s|/var/lib/flatpak/|$root/flatpak/|g" \
    -e "/PPID/!s|/proc/|$root/proc/|g" \
    -e "s|/dev/tty|$root/tty|g" setup-chromium-sync.sh > "$script"
cat > "$root/bin/sudo" <<'SH'
#!/bin/bash
set -eu
[[ ${!#} == "$TEST_ROOT/chromium.d/chromium-google-sync" ]]
[[ ! -v GOOGLE_DEFAULT_CLIENT_SECRET ]]
[[ ! -e $TEST_ROOT/deny ]] || exit 1
echo "$1" >> "$TEST_ROOT/sudo.log"
exec "$@"
SH
chmod +x "$root/bin/sudo"

count=0
pass() {
    (( ++count ))
    printf 'ok %d - %s\n' "$count" "$1"
}
reject() {
    if "$@" > "$root/output" 2>&1; then
        echo "Expected failure at line ${BASH_LINENO[0]}" >&2
        exit 1
    fi
}
api='  "demo key"  '
client=demo.apps.googleusercontent.com
secret=$'demo \047 " $HOME $(touch "$TEST_ROOT/executed") ; `false` \\ % = *'
inline() {
    GOOGLE_API_KEY=$api GOOGLE_DEFAULT_CLIENT_ID=$client GOOGLE_DEFAULT_CLIENT_SECRET=$secret \
        bash "$script" "$@"
}
keys=$XDG_CONFIG_HOME/chromium-google-sync/keys
apps=$XDG_DATA_HOME/applications
entry=$apps/chromium.desktop
wrapper=$HOME/.local/bin/chromium
old=$HOME/.config/environment.d/50-chrome-sync.conf
header='# Chromium <-> Google account sync credentials (auto-generated; keep private).'
mkdir -p "${old%/*}" "$HOME/.config/chromium/Default"
touch "$HOME/.config/chromium/Default/Bookmarks"
reject bash "$script"
[[ $(<"$root/output") == "I can't find Chromium here. Install it first, then run this again." && ! -e $keys ]]
mkdir -p "$XDG_DATA_HOME/flatpak/app/org.chromium.Chromium"
reject bash "$script"
[[ $(<"$root/output") == "Your Chromium comes from Flatpak, and this script doesn't know how to give it the keys." && ! -e $keys ]]
pass 'No Chromium and Flatpak only both stop before prompting'

cat > "$root/bin/chromium" <<'SH'
#!/bin/bash
case ${1-} in
    --version) echo "Chromium 162.0.8247.0 test build" ;;
    --wait)
        shift
        exec -a chromium sleep 30 "$@"
        ;;
    *)
        [[ $1 == 'two words' && $2 == '%U' && $# == 2 ]] || exit 1
        [[ $GOOGLE_DEFAULT_CLIENT_ID == demo.apps.googleusercontent.com ]] || exit 2
        [[ $GOOGLE_API_KEY == 'demo key' ]] || exit 3
        ;;
esac
SH
chmod +x "$root/bin/chromium"
src=$root/share/applications/chromium.desktop
cat > "$src" <<'ENTRY'
[Desktop Entry]
Name=Chromium
Exec=/usr/bin/chromium %U
TryExec=chromium
[Desktop Action new-window]
Exec=chromium --new-window
[Desktop Action private]
Exec="/usr/bin/chromium" --incognito "two words" %F
ENTRY

reject bash "$script" unknown
[[ $(<"$root/output") == "I know three words: setup, check and remove." ]]
reject bash "$script" </dev/null
[[ $(<"$root/output") == "There's no terminal to ask you in. Pass the three values as environment variables, like the README shows." ]]
reject bash "$script" check
[[ $(<"$root/output") == "There are no saved keys yet. Run this first: bash setup-chromium-sync.sh" ]]
pass 'Unknown command, missing terminal and missing keys give the expected instructions'

printf '\n' > "$root/tty"
bash "$script" </dev/null > "$root/output"
[[ ! -e $keys && $(<"$root/output") == *'Keep going with Chromium? [y/N]'* ]]
[[ $(<"$root/output") == *"Good choice. Nothing was changed." ]]
pass 'The default answer declines setup'

# Start one terminal shell with the old login environment, and keep it alive
# across setup calls so /proc/$PPID/environ is the kernel's original snapshot.
cat > "$old" <<'CONF'
# Chromium <-> Google account sync credentials (auto-generated; keep private).
GOOGLE_API_KEY=previous
GOOGLE_DEFAULT_CLIENT_ID=previous.apps.googleusercontent.com
GOOGLE_DEFAULT_CLIENT_SECRET=previous-secret
CONF
GOOGLE_API_KEY=previous GOOGLE_DEFAULT_CLIENT_ID=previous.apps.googleusercontent.com \
    GOOGLE_DEFAULT_CLIENT_SECRET=previous-secret bash -seu -- "$script" "$keys" "$old" <<'SESSION'
script=$1 keys=$2 old=$3
tty=$TEST_ROOT/tty
output=$TEST_ROOT/output
ask() {
    printf '%s' "$1" > "$tty"
    bash "$script" </dev/null > "$output"
    [[ $(<"$output") == *'Before you start:'*'Keep going with Chromium? [y/N]'* ]]
}
prompts() {
    [[ $(<"$output") == *'API key: '*'Client ID: '*'Client secret (hidden while you type): '* ]]
    grep -Fxq "Found the keys from the old version of this script. Press Enter to keep a value, or paste a new one." "$output"
    [[ $(<"$output") != *previous-secret* && $(<"$output") != *new-secret* ]]
}
ask $'y\n\n\nreplacement\n'
prompts
grep -Fxq "Removed the old file. Every program you opened could read your secret there. Log out once and it's gone from the ones still running." "$output"
[[ ! -e $old ]]
( . "$keys"; [[ $GOOGLE_API_KEY == previous && $GOOGLE_DEFAULT_CLIENT_SECRET == replacement ]] )
saved=$(<"$keys")
ask $'n\n'
[[ $(<"$output") == *"Good choice. Nothing was changed." && $(<"$keys") == "$saved" ]]
sed '/PPID/s|/proc/|/missing-proc/|' "$script" > "$TEST_ROOT/restricted.sh"
printf 'n\n' > "$tty"
bash "$TEST_ROOT/restricted.sh" </dev/null > "$output"
[[ $(<"$keys") == "$saved" && $(<"$output") == *'Keep going with Chromium?'* ]]
ask $'y\nnew-key\n\nnew-secret\n'
prompts
[[ $(<"$output") != *'Removed the old file.'* ]]
( . "$keys"; [[ $GOOGLE_API_KEY == new-key && $GOOGLE_DEFAULT_CLIENT_ID == previous.apps.googleusercontent.com &&
               $GOOGLE_DEFAULT_CLIENT_SECRET == new-secret ]] )

bash "$script" remove > "$output"
ask $'y\n\n\n\n'
prompts
( . "$keys"; [[ $GOOGLE_API_KEY == previous && $GOOGLE_DEFAULT_CLIENT_SECRET == previous-secret ]] )

printf 'n\n' > "$tty"
GOOGLE_API_KEY=explicit GOOGLE_DEFAULT_CLIENT_ID=explicit.apps.googleusercontent.com \
    GOOGLE_DEFAULT_CLIENT_SECRET=explicit-secret bash <(cat "$script") </dev/null > "$output"
[[ $(<"$output") != *'Keep going'* ]]
( . "$keys"; [[ $GOOGLE_API_KEY == explicit && $GOOGLE_DEFAULT_CLIENT_SECRET == explicit-secret ]] )
export GOOGLE_API_KEY=later GOOGLE_DEFAULT_CLIENT_ID=later.apps.googleusercontent.com GOOGLE_DEFAULT_CLIENT_SECRET=later-secret
bash "$script" </dev/null > "$output"
[[ $(<"$output") != *'Keep going'* ]]
( . "$keys"; [[ $GOOGLE_API_KEY == later && $GOOGLE_DEFAULT_CLIENT_SECRET == later-secret ]] )
bash "$script" remove > "$output"
SESSION
pass 'Inherited defaults, second run before logout, inline overrides and later exports'

client=invalid reject inline
[[ $(<"$root/output") == "A client ID ends in .apps.googleusercontent.com. Try again." ]]
api='   ' reject inline
[[ $(<"$root/output") == "That was empty. Try again." ]]
secret=$'line\nbreak' reject inline
[[ $(<"$root/output") == "Something invisible came along when you copied that. Try again." ]]
secret=$'tab\tcharacter' reject inline
[[ ! -e $keys && ! -e $wrapper ]]
pass 'Bad suffix, empty input and control characters fail without installing'

echo 'foreign wrapper' > "$wrapper"
reject inline
[[ $(<"$root/output") == "$wrapper is already there and I didn't make it, so I'm leaving it alone. Move it somewhere else and run this again." ]]
[[ $(<"$wrapper") == 'foreign wrapper' && ! -e $keys ]]
rm "$wrapper"
mkdir -p "$apps"
echo 'foreign launcher' > "$entry"
reject inline
[[ $(<"$entry") == 'foreign launcher' && ! -e $wrapper && ! -e $keys ]]
rm "$entry"
ln -s "$root/missing" "$entry"
reject inline
[[ -L $entry && ! -e $root/missing ]]
rm "$entry"
pass 'Foreign launchers, wrappers and dangling symlinks survive setup'

GOOGLE_API_KEY=$api GOOGLE_DEFAULT_CLIENT_ID=$client GOOGLE_DEFAULT_CLIENT_SECRET=$secret \
    bash <(cat "$script") </dev/null > "$root/output"
[[ $(<"$root/output") != *"$secret"* && $(<"$root/output") != *'API key:'* ]]
[[ $(stat -c %a "$keys") == 600 && $(stat -c %a "${keys%/*}") == 700 ]]
[[ $(wc -l < "$keys") == 3 && -x $wrapper && ! -e $old ]]
(
    . "$keys"
    [[ $GOOGLE_API_KEY == 'demo key' && $GOOGLE_DEFAULT_CLIENT_ID == "$client" ]]
    [[ $GOOGLE_DEFAULT_CLIENT_SECRET == "$secret" ]]
)
sh -c '. "$1"; printf "%s" "$GOOGLE_DEFAULT_CLIENT_SECRET"' sh "$keys" > "$root/received"
[[ $(<"$root/received") == "$secret" && ! -e $root/executed ]]
"$wrapper" "two words" '%U'
[[ $(<"$wrapper") != *"$secret"* && $(<"$entry") != *"$secret"* ]]
pass 'Process substitution, inline input, POSIX quoting, modes and wrapper arguments'

grep -Fxq "Exec=\"$wrapper\" %U" "$entry"
grep -Fxq "Exec=\"$wrapper\" --new-window" "$entry"
grep -Fxq "Exec=\"$wrapper\" --incognito \"two words\" %F" "$entry"
grep -Fxq 'TryExec=chromium' "$entry"
grep -Fxq 'Exec=/usr/bin/chromium %U' "$src"
chmod 755 "${keys%/*}"
ln "$keys" "$root/previous"
inline setup > "$root/output"
[[ ! $keys -ef $root/previous && $(stat -c %a "${keys%/*}") == 700 ]]
"$wrapper" "two words" '%U'
pass 'Every Exec line, idempotent setup, atomic replacement and mode repair'

chmod 000 "$keys"
reject bash "$script" check
[[ $(<"$root/output") == "I can't read $keys. Run setup again to write a new one." ]]
inline > "$root/output"
[[ $(stat -c %a "$keys") == 600 ]]
"$wrapper" "two words" '%U'
pass 'Check distinguishes unreadable keys and setup replaces them atomically'

start_browser() {
    "$@" &
    pid=$!
    ln -s "/proc/$pid" "$root/proc/$pid"
    for ((j=0; j<100; j++)); do
        if [[ $(<"/proc/$pid/comm") == sleep ]]; then return; fi
        sleep 0.01
    done
    return 1
}
check_fails() {
    reject bash "$script" check
    [[ $(<"$root/output") == "$1" ]]
}
check_fails 'Open Chromium first, then run this again.'
start_browser "$root/bin/chromium" --wait
check_fails 'Chromium is running without any keys. Close every window and open it again.'
stop_browser
GOOGLE_API_KEY=wrong start_browser "$root/bin/chromium" --wait
check_fails "Chromium is running, but with somebody else's keys."
stop_browser
start_browser "$wrapper" --wait
[[ $(bash "$script" check) == 'Chromium 162.0.8247.0 is running with your keys.' ]]
secret=rotated inline > "$root/output"
check_fails "Chromium is running, but with somebody else's keys."
stop_browser
mkdir "$root/proc/9999"
printf 'chromium\0--type=renderer\0' > "$root/proc/9999/cmdline"
cp /dev/null "$root/proc/9999/environ"
check_fails 'Open Chromium first, then run this again.'
pass 'Real process environments: absent, empty, mismatched, matching, rotated and renderer excluded'

# Chromium rewrites its NUL-delimited argv as one title and clears environ.
proc=$root/proc
mkdir -p "$proc"/{10,11,12,13}
ln -s "$root/bin/chromium" "$proc/10/exe"
ln -s "$root/bin/chromium" "$proc/11/exe"
printf '/usr/lib/chromium/chromium\0' > "$proc/10/cmdline"
printf '\0\0\0' > "$proc/10/environ"
printf 'PPid:\t10\n' > "$proc/11/status"
printf '/usr/lib/chromium/chromium --type=zygote --crashpad-handler-pid=12\0' > "$proc/11/cmdline"
printf '/usr/lib/chromium/chrome_crashpad_handler\0--annotation=ver=161.0.1.0\0' > "$proc/12/cmdline"
cp "$proc/12/cmdline" "$proc/13/cmdline"
(
    . "$keys"
    printf 'PATH=/bin\0GOOGLE_API_KEY=%s\0GOOGLE_DEFAULT_CLIENT_ID=%s\0GOOGLE_DEFAULT_CLIENT_SECRET=%s\0' \
        "$GOOGLE_API_KEY" "$GOOGLE_DEFAULT_CLIENT_ID" "$GOOGLE_DEFAULT_CLIENT_SECRET"
) > "$proc/13/environ"
cp "$proc/13/environ" "$proc/11/environ"
printf 'HOME=/tmp\0' > "$proc/12/environ"
check_fails 'Chromium is running without any keys. Close every window and open it again.'
printf 'GOOGLE_API_KEY=other\0' > "$proc/12/environ"
check_fails "Chromium is running, but with somebody else's keys."
cp "$proc/13/environ" "$proc/12/environ"
[[ $(bash "$script" check) == 'Chromium 161.0.1.0 is running with your keys.' ]]
printf '/usr/lib/chromium/chromium --some-option\0' > "$proc/10/cmdline"
printf 'PATH=/bin\0' > "$proc/10/environ"
check_fails 'Chromium is running without any keys. Close every window and open it again.'
printf '\0\0' > "$proc/10/environ"
printf 'PPid:\t14\n' > "$proc/11/status"
hidden="Chromium is running, but it won't show me its keys. If you can see Sign in to Chromium in Settings, it has them."
check_fails "$hidden"
rm "$proc/10/environ"
check_fails "$hidden"
rm -r "$proc"/{10,11,12,13}
pass 'Cleared browser environment uses only the linked Crashpad handler, with its running version'

printf 'y\n\n   "demo key"  \ninvalid\n%s\nfake secret\n' "$client" > "$root/tty"
bash "$script" </dev/null > "$root/output" 2>&1
[[ $(<"$root/output") == *'.apps.googleusercontent.com'* && $(<"$root/output") != *'fake secret'* ]]
"$wrapper" "two words" '%U'
pass 'Piped stdin uses the terminal, retries bad input and keeps the secret off screen'

cat > "$old" <<'CONF'
# Chromium <-> Google account sync credentials (auto-generated; keep private).
GOOGLE_API_KEY=demo key
GOOGLE_DEFAULT_CLIENT_ID=demo.apps.googleusercontent.com
GOOGLE_DEFAULT_CLIENT_SECRET=demo $(touch "$TEST_ROOT/executed")
CONF
cp "$old" "$root/old"
printf 'y\n\n\n\n' > "$root/tty"
bash "$script" </dev/null > "$root/output"
[[ ! -e $old && ! -e $root/executed ]]
"$wrapper" "two words" '%U'
[[ ! -e $root/executed && $(<"$keys") == *'$(touch'* ]]
cp "$root/old" "$old"
printf '# Keep\nOTHER=mine\n' >> "$old"
inline > "$root/output"
[[ $(<"$root/output") != *'Removed the old file.'* ]]
[[ $(<"$old") == "$header"$'\n# Keep\nOTHER=mine' ]]
echo 'GOOGLE_API_KEY=foreign' > "$old"
inline > "$root/output"
[[ $(<"$old") == 'GOOGLE_API_KEY=foreign' ]]
pass 'Old defaults migrate without evaluation, preserving additions and unmarked files'

echo 'foreign' > "$apps/chromium-browser.desktop"
echo 'foreign' > "$HOME/.local/bin/chromium-browser"
bash "$script" remove > "$root/output"
bash "$script" remove > "$root/output"
[[ ! -e $entry && ! -e $keys && ! -e $wrapper && -e $old ]]
[[ $(<"$apps/chromium-browser.desktop") == foreign && $(<"$HOME/.local/bin/chromium-browser") == foreign ]]
[[ -f $HOME/.config/chromium/Default/Bookmarks ]]
rm "$apps/chromium-browser.desktop" "$HOME/.local/bin/chromium-browser"
pass 'Remove twice preserves the profile and every foreign file'

mv "$root/bin/chromium" "$root/bin/chromium-browser"
mv "$src" "$root/share/applications/chromium-browser.desktop"
inline > "$root/output"
"$HOME/.local/bin/chromium-browser" "two words" '%U'
[[ -e $apps/chromium-browser.desktop ]]
bash "$script" remove > "$root/output"
pass 'chromium-browser with its own desktop filename'

mkdir -p "$root/snap"/{bin,applications}
mv "$root/bin/chromium-browser" "$root/snap/bin/chromium"
printf 'Exec=env BAMF_DESKTOP_FILE_HINT=/var/lib/snapd/desktop/applications/chromium_chromium.desktop /snap/bin/chromium %%U\n' \
    > "$root/snap/applications/chromium_chromium.desktop"
inline > "$root/output"
[[ $(<"$apps/chromium_chromium.desktop") == *"env BAMF_DESKTOP_FILE_HINT="*"\"$wrapper\" %U" ]]
"$wrapper" "two words" '%U'
bash "$script" remove > "$root/output"
pass 'Snap absolute command and desktop environment prefix'

printf '#!/bin/sh\nexec "%s" "$@"\n' "$root/snap/bin/chromium" > "$root/bin/chromium-browser"
chmod +x "$root/bin/chromium-browser"
inline > "$root/output"
[[ ! -e $wrapper && $(<"$HOME/.local/bin/chromium-browser") == *"$root/snap/bin/chromium"* ]]
chromium-browser "two words" '%U'
bash "$script" remove > "$root/output"
rm "$root/bin/chromium-browser"
pass 'The Ubuntu chromium-browser shim keeps its command name'

mkdir "$root/chromium.d"
dropin=$root/chromium.d/chromium-google-sync
cat > "$root/chromium.d/apikeys" <<'SH'
export GOOGLE_API_KEY=debian
export GOOGLE_DEFAULT_CLIENT_ID=debian
export GOOGLE_DEFAULT_CLIENT_SECRET=debian
SH
sed "s|/etc/chromium.d|$root/chromium.d|g" > "$root/bin/chromium" <<'SH'
#!/bin/sh
for file in /etc/chromium.d/*; do
  test $file = /etc/chromium.d/README || expr $file : .*\.dpkg > /dev/null || . $file
done
test "$GOOGLE_API_KEY" = "$1" && test "$GOOGLE_DEFAULT_CLIENT_ID" = "$2" &&
case "$GOOGLE_API_KEY" in
    debian) test "$GOOGLE_DEFAULT_CLIENT_SECRET" = debian ;;
    *) test "$GOOGLE_DEFAULT_CLIENT_SECRET" = demo ;;
esac
SH
chmod +x "$root/bin/chromium"
cp "$root/old" "$old"
echo foreign > "$dropin"
reject inline
[[ $(<"$dropin") == foreign && -e $old && ! -e $keys ]]
rm "$dropin"
touch "$root/deny"
reject inline
grep -Fxq "Without that file Debian's Chromium keeps using its own keys, so nothing was saved." "$root/output"
[[ $(<"$root/output") != *'Saved.'* ]]
[[ -e $old && ! -e $keys && ! -e $dropin ]]
rm "$root/deny"
secret=demo inline > "$root/output"
[[ $(<"$root/output") == *'needs your password.'* && ! -e $old && ! -e $wrapper ]]
[[ $(stat -c %a "$dropin") == 644 && $(<"$dropin") != *demo* ]]
chromium 'demo key' "$client"
XDG_CONFIG_HOME=$root/another chromium debian debian
other=$root/other.sh
sed 's/\$UID/87654/g' "$script" > "$other"
(
    export XDG_CONFIG_HOME=$root/config2
    GOOGLE_API_KEY=$api GOOGLE_DEFAULT_CLIENT_ID=$client GOOGLE_DEFAULT_CLIENT_SECRET=demo \
        bash "$other" > "$root/output"
)
rm "$keys"
remove_reason="The small file in /etc/chromium.d belongs to the system, so taking it out needs your password too."
touch "$root/deny"
reject bash "$script" remove
[[ -e $dropin && $(<"$root/output") != *'Gone.'* ]]
rm "$root/deny"
bash "$script" remove > "$root/output"
grep -Fxq "$remove_reason" "$root/output"
[[ $(<"$root/output") != *"Debian's Chromium overwrites"* ]]
[[ -e $dropin && ! -e $keys ]]
chromium debian debian
bash "$script" remove > "$root/output"
[[ -e $dropin && $(<"$root/output") != *"$remove_reason"* ]]
XDG_CONFIG_HOME=$root/config2 chromium 'demo key' "$client"
rm "$root/config2/chromium-google-sync/keys"
XDG_CONFIG_HOME=$root/config2 bash "$other" remove > "$root/output"
grep -Fxq "$remove_reason" "$root/output"
[[ ! -e $dropin ]]
pass 'Removing one Debian account leaves the hook installed for the other'

cp "$root/old" "$old"
bash "$script" remove > "$root/output"
grep -Fxq "Removed the old file. Every program you opened could read your secret there. Log out once and it's gone from the ones still running." "$root/output"
[[ ! -e $old && ! -e $dropin && $(<"$root/sudo.log") == $'install\ninstall\ninstall\nrm' ]]
pass 'Debian sourcing order, other users, failed sudo, legacy cleanup and drop-in removal'

# Older hooks carry the marker but no account list.
secret=demo inline > "$root/output"
rm "$keys"
sed -i '/^# UID /d' "$dropin"
bash "$script" remove > "$root/output"
grep -Fxq "$remove_reason" "$root/output"
[[ ! -e $dropin && $(<"$root/output") != *'Removed the old file.'* ]]
pass 'An older marked Debian hook with no UID list is removed even without keys'

printf '%d tests passed\n' "$count"
