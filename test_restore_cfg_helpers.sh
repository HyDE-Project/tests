#!/usr/bin/env bash
# A standalone restore must not delete the helpers the dots deploy downloads.
#
# app2unit and grimblast live in ~/.local/lib/hyde but are not in Configs:
# the dots deploy downloads them after the sync (Scripts/dots/hyde.toml).
# The restore list carried the overwrite flag for that directory, which
# moves the whole directory to the backup and copies Configs in its place,
# so the documented ./restore_cfg.sh update left a session that could not
# launch apps or take screenshots (#2205). The entry must sync instead:
# shipped files are overwritten, files that are not from Configs stay.

# shellcheck source=/dev/null
. "$(dirname -- "$0")/lib/common.sh"

# The shipped entry depends on the hyprland package; without it the restore
# skips the entry and this case would only prove the skip.
if ! pacman -Q hyprland >/dev/null 2>&1; then
    skip "hyprland is not installed, so the restore would skip the entry under test"
    finish
fi

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

home_dir="$work_dir/home"
stubs_dir="$work_dir/stubs"
mkdir -p "$home_dir/.local/lib/hyde/screenshot" "$stubs_dir"
printf 'OLD shipped app.sh\n' >"$home_dir/.local/lib/hyde/app.sh"
printf 'downloaded app2unit\n' >"$home_dir/.local/lib/hyde/app2unit"
printf 'downloaded grimblast\n' >"$home_dir/.local/lib/hyde/screenshot/grimblast"

# The restore hands off to these afterwards; stub them out so the case only
# exercises the deploy and nothing reaches the machine running the suite.
for stub in hyq uv hyde-shell; do
    printf '#!/usr/bin/env sh\nexit 0\n' >"$stubs_dir/$stub"
    chmod +x "$stubs_dir/$stub"
done

# Deploy only the ~/.local/lib entry, taken as shipped. The single quotes
# are load-bearing: the entry carries a literal ${HOME} for the restore.
# shellcheck disable=SC2016
grep -F '|${HOME}/.local/lib|hyde|' "$REPO_ROOT/Scripts/restore_cfg.psv" >"$work_dir/test.psv"
[ -s "$work_dir/test.psv" ] || fail "no ~/.local/lib/hyde entry found in Scripts/restore_cfg.psv"

(
    cd "$REPO_ROOT" || exit 1
    env HOME="$home_dir" \
        PATH="$stubs_dir:$PATH" \
        CLONE_DIR="$REPO_ROOT" \
        XDG_STATE_HOME="$home_dir/.local/state" \
        XDG_CONFIG_HOME="$home_dir/.config" \
        bash "$REPO_ROOT/Scripts/restore_cfg.sh" "$work_dir/test.psv" "$REPO_ROOT/Configs"
) >"$work_dir/out.log" 2>&1

[ -f "$home_dir/.local/lib/hyde/app2unit" ] ||
    fail "the restore removed the downloaded app2unit helper"
[ -f "$home_dir/.local/lib/hyde/screenshot/grimblast" ] ||
    fail "the restore removed the downloaded grimblast helper"
cmp -s "$home_dir/.local/lib/hyde/app.sh" "$REPO_ROOT/Configs/.local/lib/hyde/app.sh" ||
    fail "the restore did not overwrite the shipped app.sh"
find "$home_dir/.config/cfg_backups" -name app2unit -print -quit 2>/dev/null | grep -q . ||
    fail "the restore did not back up the previous ~/.local/lib/hyde"

finish
