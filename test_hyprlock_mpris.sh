#!/usr/bin/env bash
# The lock screen labels run `hyprlock.sh --mpris` every other second for as long
# as the screen is locked. Every run used to load hyde-shell twice and create a
# systemd scope, so a locked screen kept about a third of a CPU core busy.
# --mpris has to work without hyde-shell, and the shipped config has to call it
# directly.
#
# Covers: a playing and a paused player, a single metadata field, one download
# and one refresh per cover, the default picture once no player is left,
# surviving the SIGUSR2 that refreshes hyprlock (it also reaches the script), the
# commands in the shipped lock screen config, and which player the media buttons of
# the shipped layouts control.

. "$(dirname -- "$0")/lib/common.sh"

script="$REPO_ROOT/Configs/.local/lib/hyde/hyprlock.sh"
config="$REPO_ROOT/Configs/.local/share/hypr/hyprlock.conf"
layouts="$REPO_ROOT/Configs/.config/hypr/hyprlock"
for path in "$script" "$config" "$layouts"; do
    [ -e "$path" ] || {
        fail "not found: $path"
        finish
    }
done

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
stubs="$work_dir/bin"
log="$work_dir/calls.log"
landing="$work_dir/.cache/hyde/landing"
icons="$work_dir/.local/share/icons/Wallbash-Icon"
mkdir -p "$stubs" "$landing" "$icons"
echo logo >"$icons/hyde.png"

stub() {
    printf '#!/bin/sh\n%s\n' "$2" >"$stubs/$1"
    chmod +x "$stubs/$1"
}
stub hyde-shell "echo hyde-shell >>'$log'"
stub curl "echo curl >>'$log'; echo cover >\"\$2\""
stub magick "echo magick >>'$log'; cp \"\$1\" \"\$4\""
stub pkill "echo refresh >>'$log'"
# The script runs in the scope that gets the signal, so it is hit as well.
stub systemctl "case \"\$*\" in *kill*) echo refresh >>'$log'; kill -USR2 \"\$PPID\" ;; esac"
# Two players. Without -p, playerctl goes on to the next one when the first does not
# support the command, which is the case here.
stub playerctl '
[ -n "$STATUS" ] || exit 1
player=spotify
[ "$1" = -p ] && { player=$2; shift 2; }
[ "$player" = firefox ] || TITLE="Other player"
case "$*" in
-l | --list-all) printf "firefox\\nspotify\\n" ;;
next | previous | play-pause) echo "control $player" >>'"'$log'"' ;;
status) echo "$STATUS" ;;
*artUrl*) echo "https://example.org/$TITLE.jpg" ;;
*) for format in "$@"; do :; done
    echo "$format" | sed "s/{{xesam:title}}/$TITLE/; s/{{xesam:artist}}/Artist/" ;;
esac'

# STATUS and TITLE describe the player; an empty STATUS means there is none.
run() {
    : >"$log"
    out=$(env -i HOME="$work_dir" PATH="$stubs:/usr/bin:/bin" STATUS="$STATUS" TITLE="$TITLE" \
        bash "$script" --mpris "$@" 2>"$work_dir/stderr")
    rc=$?
}
calls() { grep -c "^$1\$" "$log"; }

# The shipped config: every media command calls the script directly.
media=$(grep -E '^\$[A-Za-z_]+ *=.*hyprlock\.sh +--mpris' "$config")
[ -n "$media" ] || fail "no media command found in hyprlock.conf, so there is nothing to check"
wrapped=$(printf '%s\n' "$media" | grep 'hyde-shell')
[ -z "$wrapped" ] || fail "hyprlock.conf starts hyde-shell for every refresh: $wrapped"

# The title belongs to the first player, so the buttons have to control that one.
# Prints a layout's media button commands with its own variables filled in.
media_buttons() {
    awk '
        /^\$[A-Za-z_]+ *=/ {
            name = $0
            sub(/ *=.*/, "", name)
            sub(/^[^=]*= */, "")
            value[name] = $0
        }
        /^ *onclick *=.*playerctl/ {
            sub(/^[^=]*= */, "")
            for (name in value)
                while (at = index($0, name))
                    $0 = substr($0, 1, at - 1) value[name] substr($0, at + length(name))
            print
        }' "$1"
}
buttons=0
for layout in "$layouts"/*.conf; do
    while IFS= read -r button; do
        buttons=$((buttons + 1))
        : >"$log"
        env -i HOME="$work_dir" PATH="$stubs:/usr/bin:/bin" STATUS=Playing \
            sh -c "$button" </dev/null >/dev/null 2>&1
        [ "$(grep '^control' "$log")" = "control firefox" ] ||
            fail "${layout##*/}: '$button' does not control the player whose title is shown: $(tr '\n' ' ' <"$log")"
    done < <(media_buttons "$layout")
done
[ "$buttons" -gt 0 ] || fail "no media button found in the shipped layouts, so there is nothing to check"

STATUS=Playing TITLE=First
run
[ "$(calls hyde-shell)" -eq 0 ] || {
    fail "--mpris loads hyde-shell, which the lock screen would repeat every other second"
    finish
}
[ "$rc" -eq 0 ] || fail "a playing player: exit status $rc instead of 0 (killed by its own refresh?): $(cat "$work_dir/stderr")"
case "$out" in
First*Artist) ;;
*) fail "a playing player: printed '$out' instead of the title and artist" ;;
esac
[ "$(calls curl) $(calls refresh)" = "1 1" ] || fail "a new cover: $(calls curl) downloads and $(calls refresh) refreshes instead of one each"
[ "$(cat "$landing/mpris.png" 2>/dev/null)" = cover ] || fail "a new cover was not written to mpris.png"

run
[ -s "$log" ] && fail "the same track again still ran: $(sort "$log" | uniq -c | tr '\n' ' ')"

run title
[ "$out" = First ] || fail "--mpris title printed '$out' instead of 'First'"

STATUS=Paused TITLE=Second
run
[ "$rc" -eq 0 ] || fail "a paused player: exit status $rc instead of 0"
case "$out" in
Second*) ;;
*) fail "a paused player: printed '$out' instead of the title" ;;
esac

STATUS=
run
[ "$rc" -ne 0 ] || fail "no player: exit status 0, so the lock screen would not fall back to the splash text"
[ -z "$out" ] || fail "no player: printed '$out'"
[ "$(cat "$landing/mpris.png")" = logo ] || fail "no player: the cover was not replaced by the default picture"
[ "$(calls refresh)" -eq 1 ] || fail "no player: $(calls refresh) refreshes instead of one"
run
[ -s "$log" ] && fail "no player, second run: still ran $(tr '\n' ' ' <"$log")"

finish
