#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077

values=("${GOOGLE_API_KEY-}" "${GOOGLE_DEFAULT_CLIENT_ID-}" "${GOOGLE_DEFAULT_CLIENT_SECRET-}")
interactive=yes
if [[ -v GOOGLE_API_KEY && -v GOOGLE_DEFAULT_CLIENT_ID && -v GOOGLE_DEFAULT_CLIENT_SECRET ]]; then
    interactive=
fi
unset GOOGLE_API_KEY GOOGLE_DEFAULT_CLIENT_ID GOOGLE_DEFAULT_CLIENT_SECRET

config=${XDG_CONFIG_HOME:-$HOME/.config}
data=${XDG_DATA_HOME:-$HOME/.local/share}
state=$config/chromium-google-sync
keys=$state/keys
bin=$HOME/.local/bin
apps=$data/applications
debian=/etc/chromium.d
dropin=$debian/chromium-google-sync
snap=/snap/bin/chromium
snap_entry=/var/lib/snapd/desktop/applications/chromium_chromium.desktop
marker='# Managed by chromium-google-sync'
old_header='# Chromium <-> Google account sync credentials (auto-generated; keep private).'
old_files=("$HOME/.config/environment.d/50-chrome-sync.conf")
if [[ $config != "$HOME/.config" ]]; then
    old_files+=("$config/environment.d/50-chrome-sync.conf")
fi
names=(GOOGLE_API_KEY GOOGLE_DEFAULT_CLIENT_ID GOOGLE_DEFAULT_CLIENT_SECRET)

accent= success= reset=
if [[ -t 1 && ! -v NO_COLOR ]]; then
    accent=$'\033[1;96m'
    success=$'\033[1;92m'
    reset=$'\033[0m'
fi

die() {
    printf '%s\n' "$1" >&2
    exit 1
}

conflict() {
    die "$1 is already there and I didn't make it, so I'm leaving it alone. Move it somewhere else and run this again."
}

marked() {
    [[ -f $1 && ! -L $1 ]] && head -n 2 -- "$1" | grep -Fxq -- "$marker"
}

require_available() {
    [[ ! -e $1 && ! -L $1 ]] || marked "$1" || conflict "$1"
}

find_browser() {
    local command path
    browser=
    command_name=chromium
    for command in chromium chromium-browser; do
        while IFS= read -r path; do
            if [[ $path -ef $bin/$command ]] && marked "$bin/$command"; then
                continue
            fi
            command_name=$command
            browser=$(realpath -s -- "$path")
            break 2
        done < <(type -aP "$command" || :)
    done
    if [[ -x $snap ]] && { [[ -z $browser || $browser -ef $snap ]] ||
        grep -IqF "$snap" "$browser"; }; then
        browser=$snap
    fi
    if [[ -z $browser ]]; then
        if [[ -d $data/flatpak/app/org.chromium.Chromium ||
              -d /var/lib/flatpak/app/org.chromium.Chromium ]] ||
            { type -P flatpak >/dev/null && flatpak info org.chromium.Chromium &>/dev/null; }; then
            die "Your chromium comes from flatpak, and this script doesn't know how to give it the keys."
        fi
        die "I can't find chromium here. Install it first, then run this again."
    fi
}

find_desktop() {
    local dir name
    local -a dirs
    desktop=
    if [[ $browser == "$snap" ]]; then
        if [[ -f $snap_entry ]]; then desktop=$snap_entry; fi
        return
    fi
    IFS=: read -r -a dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for dir in "${dirs[@]}"; do
        for name in "$command_name" chromium chromium-browser; do
            if [[ -f $dir/applications/$name.desktop && $dir/applications != "$apps" ]]; then
                desktop=$dir/applications/$name.desktop
                return
            fi
        done
    done
}

plan_install() {
    [[ ! -L $state ]] || conflict "$state"
    if [[ -e $keys || -L $keys ]]; then
        our_keys || [[ -f $keys && -O $keys && ! -L $keys && ! -r $keys ]] || conflict "$keys"
    fi
    desktop=
    if [[ -d $debian ]] && grep -IqE "^[[:blank:]]*for[[:blank:]]+[^ ]+[[:blank:]]+in[[:blank:]]+$debian/\\*" "$browser"; then
        require_available "$dropin"
        return
    fi
    wrapper=$bin/$command_name
    require_available "$wrapper"
    find_desktop
    if [[ $desktop ]]; then require_available "$apps/${desktop##*/}"; fi
}

old_install() {
    local header
    [[ -f $1 && ! -L $1 ]] && IFS= read -r header < "$1" && [[ $header == "$old_header" ]]
}

read_defaults() {
    local file line i
    defaults=('' '' '')
    for file in "${old_files[@]}"; do
        old_install "$file" || continue
        while IFS= read -r line || [[ $line ]]; do
            for i in 0 1 2; do
                if [[ $line == "${names[i]}="* ]]; then
                    defaults[i]=${line#*=}
                fi
            done
        done < "$file"
    done

    # /proc records what the shell inherited at startup. A different complete
    # set came from a later export or from assignments on the command line.
    [[ ${values[0]}${values[1]}${values[2]} ]] || return 0
    local cleared
    local -a parent
    if ! read_environment "/proc/$PPID" parent || [[ $cleared ]]; then
        # A restricted /proc must not let a stale login replace an existing setup silently.
        if [[ -f $keys ]]; then
            parent=("${values[@]}")
        else
            parent=("${defaults[@]}")
        fi
    fi
    if [[ ! $interactive ]]; then
        for i in 0 1 2; do
            [[ ${values[i]} == "${parent[i]}" ]] || return 0
        done
    fi
    for i in 0 1 2; do
        if [[ ${values[i]} && ${values[i]} == "${parent[i]}" ]]; then
            defaults[i]=${values[i]}
            values[i]=
            interactive=yes
        fi
    done
}

clean_old() {
    local file removed= assignments='^GOOGLE_(API_KEY|DEFAULT_CLIENT_ID|DEFAULT_CLIENT_SECRET)='
    for file in "${old_files[@]}"; do
        old_install "$file" || continue
        grep -Eq "$assignments" "$file" || continue
        tmp=$(mktemp "$file.XXXXXX")
        sed -E "/$assignments/d" "$file" > "$tmp"
        if grep -Fvxq "$old_header" "$tmp"; then
            mv -fT -- "$tmp" "$file"
        else
            rm -- "$file" "$tmp"
            removed=yes
        fi
        tmp=
    done
    if [[ $removed ]]; then
        printf '%s\n' "Removed the old file. Every program you opened could read your secret there. Log out once and it's gone from the ones still running."
    fi
}

validate() {
    local i=$1 value=${values[$1]}
    value=${value#"${value%%[! ]*}"}
    value=${value%"${value##*[! ]}"}
    if [[ $value == \"*\" || $value == \'*\' ]]; then
        value=${value:1:-1}
        value=${value#"${value%%[! ]*}"}
        value=${value%"${value##*[! ]}"}
    fi
    if [[ ! $value ]]; then
        printf '%s\n' "That was empty. Try again." >&2
    elif [[ $value == *[[:cntrl:]]* ]]; then
        printf '%s\n' "Something invisible came along when you copied that. Try again." >&2
    elif [[ $i == 1 && $value != ?*.apps.googleusercontent.com ]]; then
        printf '%s\n' "A client ID ends in .apps.googleusercontent.com. Try again." >&2
    else
        values[i]=$value
        return 0
    fi
    return 1
}

get_values() {
    local i reply answer
    local -a defaults
    local -a prompts=('API key: ' 'Client ID: ' 'Client secret (hidden while you type): ')
    read_defaults
    if [[ $interactive ]]; then
        if [[ -t 0 ]]; then
            exec 3<&0
        else
            { exec 3</dev/tty; } 2>/dev/null || die "There's no terminal to ask you in. Pass the three values as environment variables, like the README shows."
        fi
        printf '\n%schromium with google sync%s\n\n' "$accent" "$reset"
        printf '%s\n' \
            "Before you start: google chrome syncs by itself, and since 21 July 2026 it runs on arm64 linux too." \
            "If you only wanted your bookmarks back, install chrome and close this window:" \
            "https://www.google.com/chrome/"
        printf '\n%sKeep going with chromium? [y/N]%s ' "$accent" "$reset"
        IFS= read -r -u 3 answer || exit 1
        if [[ $answer != [yY] && $answer != [yY][eE][sS] ]]; then
            printf '%s\n' "Good choice. Nothing was changed."
            exit 0
        fi
        printf '\n%s\n\n' "Fair enough. You need three values from google. The README shows where to find them."
        if [[ ${defaults[0]}${defaults[1]}${defaults[2]} ]]; then
            printf '%s\n' "Found the keys from the old version of this script. Press Enter to keep a value, or paste a new one."
        fi
    fi
    for i in 0 1 2; do
        if [[ ! $interactive || ${values[i]} ]]; then
            if validate "$i"; then continue; fi
            [[ $interactive ]] || exit 1
        fi
        while :; do
            printf '%s%s%s' "$accent" "${prompts[i]}" "$reset"
            if [[ $i == 2 ]]; then
                IFS= read -rs -u 3 reply || exit 1
                printf '\n'
            else
                IFS= read -r -u 3 reply || exit 1
            fi
            values[i]=${reply:-${defaults[i]}}
            validate "$i" && break
        done
    done
    exec 3<&-
}

# The same encoding lets check compare the file without executing any of it.
encode_keys() {
    local i quoted
    encoded=()
    for i in 0 1 2; do
        quoted=${values[i]//\'/\'\\\'\'}
        encoded[i]="export ${names[i]}='$quoted'"
    done
}

our_keys() {
    local i
    [[ -f $keys && -r $keys && ! -L $keys ]] || return 1
    mapfile -t saved 2>/dev/null < "$keys" || return 1
    [[ ${#saved[@]} == 3 ]] || return 1
    for i in 0 1 2; do
        [[ ${saved[i]} == "export ${names[i]}='"*"'" ]] || return 1
    done
}

source_keys() {
    cat <<'SH'
sync_keys="${XDG_CONFIG_HOME:-$HOME/.config}/chromium-google-sync/keys"
if [ -r "$sync_keys" ]; then
    . "$sync_keys"
fi
unset sync_keys
SH
}

# Keep the system hook until the last account using it runs remove.
update_debian() {
    local action=$1 user registered=
    local failure="Without that file debian's chromium keeps using its own keys, so nothing was saved."
    local -a users=()
    require_available "$dropin"
    if [[ -f $dropin ]]; then
        while IFS= read -r user; do
            if [[ $user == "# UID $UID" ]]; then
                registered=yes
            elif [[ $user =~ ^'# UID '[0-9]+$ ]]; then
                users+=("$user")
            fi
        done < "$dropin"
    fi
    if [[ $action == setup ]]; then
        if [[ $registered ]]; then return; fi
        users+=("# UID $UID")
        printf '%s\n' "debian's chromium overwrites these keys every time it starts. One small file in /etc/chromium.d fixes that, and putting it there needs your password."
    else
        # Hooks installed before user tracking have no UID lines.
        if [[ ! $registered && ${#users[@]} -gt 0 ]]; then return; fi
        printf '%s\n' "The small file in /etc/chromium.d belongs to the system, so taking it out needs your password too."
    fi
    if (( ${#users[@]} )); then
        { printf '%s\n' "$marker" "${users[@]}"; source_keys; } |
            sudo install -m 644 -T /dev/stdin "$dropin" || die "$failure"
    else
        sudo rm -- "$dropin" || die "$failure"
        [[ ! -e $dropin ]] || die "$failure"
    fi
}

publish_launcher() {
    if marked "$1"; then
        mv -fT -- "$tmp" "$1"
    else
        ln -T -- "$tmp" "$1" 2>/dev/null || conflict "$1"
        rm -- "$tmp"
    fi
    tmp=
}

install_launcher() {
    if [[ ! $wrapper ]]; then
        update_debian setup
        return
    fi
    mkdir -p -- "$bin"
    tmp=$(mktemp "$wrapper.XXXXXX")
    {
        printf '%s\n' '#!/bin/sh' "$marker"
        source_keys
        printf "exec '%s' \"\$@\"\n" "${browser//\'/\'\\\'\'}"
    } > "$tmp"
    chmod 700 "$tmp"
    publish_launcher "$wrapper"
    if [[ $desktop ]]; then install_desktop; fi
}

install_desktop() {
    local dest=$apps/${desktop##*/} line path
    # Desktop entries unescape twice. snap's env prefix belongs before the executable.
    path=${wrapper//\\/\\\\\\\\}
    path=${path//\"/\\\\\"}
    path=${path//\$/\\\\\$}
    path=${path//\`/\\\\\`}
    path=${path//%/%%}
    local exec_re='^([[:blank:]]*Exec[[:blank:]]*=[[:blank:]]*((/usr/bin/)?env[[:blank:]]+([A-Za-z_][A-Za-z_0-9]*=[^[:blank:]]+[[:blank:]]+)+)?)("[^"]+"|[^[:blank:]]+)(.*)$'
    mkdir -p -- "$apps"
    tmp=$(mktemp "$dest.XXXXXX")
    {
        printf '%s\n' "$marker"
        while IFS= read -r line || [[ $line ]]; do
            if [[ $line =~ $exec_re ]]; then
                printf '%s"%s"%s\n' "${BASH_REMATCH[1]}" "$path" "${BASH_REMATCH[6]}"
            else
                printf '%s\n' "$line"
            fi
        done < "$desktop"
    } > "$tmp"
    publish_launcher "$dest"
}

setup() {
    local wrapper= desktop
    find_browser
    plan_install
    get_values
    mkdir -p -- "$state"
    chmod 700 "$state"
    encode_keys
    staged=$(mktemp "$state/.keys.XXXXXX")
    cat > "$staged" <<EOF
${encoded[0]}
${encoded[1]}
${encoded[2]}
EOF
    install_launcher
    mv -fT -- "$staged" "$keys"
    staged=
    clean_old
    printf '\n%sSaved. Only chromium gets to see these.%s\n' "$success" "$reset"
    printf '%s\n\n' "Close every chromium window, open it again, and look for Sign in to Chromium in Settings."
    printf '%s\n\n' "Then run this to make sure: bash setup-chromium-sync.sh check"
}

read_environment() {
    local entry
    local -n target=${2:-values}
    target=('' '' '')
    cleared=
    while IFS= read -r -d '' entry; do
        case $entry in
            GOOGLE_API_KEY=*) target[0]=${entry#*=} ;;
            GOOGLE_DEFAULT_CLIENT_ID=*) target[1]=${entry#*=} ;;
            GOOGLE_DEFAULT_CLIENT_SECRET=*) target[2]=${entry#*=} ;;
        esac
        if [[ ! $entry ]]; then cleared=yes; fi
    done 2>/dev/null < "$1/environ"
}

# chromium's setproctitle can zero the original environment. Its zygotes
# identify the crashpad handler that inherited it before that happened.
read_crashpad() {
    local child handler
    local -a args
    for child in /proc/[0-9]*; do
        [[ -O $child && $child/exe -ef $1/exe ]] || continue
        mapfile -d '' -t args 2>/dev/null < "$child/cmdline" || continue
        [[ " ${args[*]} " == *' --type=zygote '* ]] || continue
        grep -qsE "^PPid:[[:space:]]+${1##*/}$" "$child/status" || continue
        [[ " ${args[*]} " =~ ' --crashpad-handler-pid='([0-9]+)' ' ]] || continue
        handler=/proc/${BASH_REMATCH[1]}
        [[ -O $handler ]] || continue
        mapfile -d '' -t args 2>/dev/null < "$handler/cmdline" || continue
        [[ ${args[0]-} == */chrome_crashpad_handler ]] || continue
        if [[ " ${args[*]} " =~ ' --annotation=ver='([0-9.]+)' ' ]]; then
            version=${BASH_REMATCH[1]}
        fi
        if read_environment "$handler" && [[ ! $cleared ]]; then return 0; fi
    done
    return 1
}

check() {
    local proc version cleared status=absent
    local -a argv
    if [[ ! -e $keys && ! -L $keys && ( ! -d $state || -x $state ) ]]; then
        die "There are no saved keys yet. Run this first: bash setup-chromium-sync.sh"
    fi
    our_keys || die "I can't read $keys. Run setup again to write a new one."
    find_browser
    for proc in /proc/[0-9]*; do
        [[ -O $proc ]] || continue
        mapfile -d '' -t argv 2>/dev/null < "$proc/cmdline" || continue
        [[ ${argv[0]-} ]] || continue
        case ${argv[0]%% *} in
            chromium|chromium-browser|*/chromium|*/chromium-browser|*/chromium*/*chrome) ;;
            *) [[ $browser != "$snap" && $proc/exe -ef $browser ]] || continue ;;
        esac
        [[ " ${argv[*]}" != *' --type='* ]] || continue
        version=
        if ! read_environment "$proc"; then
            status=unknown
            continue
        fi
        if [[ $cleared && ! ${values[0]}${values[1]}${values[2]} ]]; then
            if ! read_crashpad "$proc"; then
                status=unknown
                continue
            fi
        fi
        if [[ ! ${values[0]}${values[1]}${values[2]} ]]; then
            if [[ $status == absent ]]; then status=empty; fi
            continue
        fi
        status=mismatch
        encode_keys
        if [[ ${values[0]} && ${values[1]} && ${values[2]} &&
              ${encoded[0]} == "${saved[0]}" && ${encoded[1]} == "${saved[1]}" &&
              ${encoded[2]} == "${saved[2]}" ]]; then
            if [[ ! $version ]]; then version=$("$browser" --version 2>/dev/null); fi
            [[ $version =~ [0-9]+(\.[0-9]+)+ ]] || exit 1
            printf '%schromium %s is running with your keys.%s\n' "$success" "${BASH_REMATCH[0]}" "$reset"
            return
        fi
    done
    case $status in
        absent) die "Open chromium first, then run this again." ;;
        empty) die "chromium is running without any keys. Close every window and open it again." ;;
        mismatch) die "chromium is running, but with somebody else's keys." ;;
        unknown) die "chromium is running, but it won't show me its keys. If you can see Sign in to Chromium in Settings, it has them." ;;
    esac
}

remove() {
    local file
    if marked "$dropin"; then update_debian remove; fi
    if [[ ! -L $state ]] && our_keys; then
        rm -- "$keys"
        rmdir --ignore-fail-on-non-empty -- "$state"
    fi
    for file in "$bin"/{chromium,chromium-browser} "$apps"/{chromium,chromium-browser,chromium_chromium}.desktop; do
        if marked "$file"; then rm -- "$file"; fi
    done
    clean_old
    printf '%sGone. Your bookmarks and your profile are still where they were.%s\n' "$success" "$reset"
}

tmp= staged=
cleanup() {
    if [[ $tmp ]]; then rm -f -- "$tmp"; fi
    if [[ $staged ]]; then rm -f -- "$staged"; fi
}
trap cleanup EXIT
(( EUID != 0 )) || die "Run this as yourself, without sudo. It asks for your password only if it needs it."
case ${1-setup} in
    setup) setup ;;
    check) check ;;
    remove) remove ;;
    *) die "I know three words: setup, check and remove." ;;
esac
