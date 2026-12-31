#!/usr/bin/env bash
# Older deez-dots extracted single-file tarball entries into a directory named
# after the file, leaving /usr/local/share/icons/Bibata-Modern-Ice/index.theme
# (and cursor.theme, manifest.hl) as directories containing the real file
# inside them (HyDE-Project/HyDE#2254). Any program that opens index.theme as a
# regular file (such as hyprland-share-picker) crashes, and subsequent restores
# skip or fail to overwrite those directories.

. "$(dirname -- "$0")/lib/common.sh"

# shellcheck source=/dev/null
if ! . "$REPO_ROOT/Scripts/global_fn.sh" 2>/dev/null; then
    fail "unable to source global_fn.sh"
    finish
fi

work_dir=$(mktemp -d) || exit 1
trap 'rm -rf "$work_dir"' EXIT

migration_dir="$REPO_ROOT/Scripts/migrations"

seed_broken_theme() {
    rm -rf "$work_dir/case"
    home_dir="$work_dir/case/home"
    data_home="$home_dir/.local/share"
    cache_home="$home_dir/.cache"
    state_home="$home_dir/.local/state"
    theme_dir="$work_dir/case/usr/local/share/icons/Bibata-Modern-Ice"
    state_file="$state_home/hyde/migration/applied"

    mkdir -p \
        "$theme_dir/index.theme" \
        "$theme_dir/cursor.theme" \
        "$theme_dir/manifest.hl" \
        "$theme_dir/cursors" \
        "$theme_dir/hyprcursors" \
        "$data_home/deez/dots" \
        "$cache_home/deez/dots/build" \
        "$state_home/hyde/migration"

    printf '[Icon Theme]\nName=Bibata-Modern-Ice\n' >"$theme_dir/index.theme/index.theme"
    printf '[Icon Theme]\nInherits=Bibata-Modern-Ice\n' >"$theme_dir/cursor.theme/cursor.theme"
    printf 'name = Bibata-Modern-Ice\n' >"$theme_dir/manifest.hl/manifest.hl"
    printf 'cursor-data\n' >"$theme_dir/cursors/left_ptr"
    printf 'hyprcursor-data\n' >"$theme_dir/hyprcursors/left_ptr.hlc"

    printf 'name = "cursor-bibata-modern-ice"\n' >"$data_home/deez/dots/cursor-bibata-modern-ice.toml"
    printf 'name = "hyprcursor-bibata-modern-ice"\n' >"$data_home/deez/dots/hyprcursor-bibata-modern-ice.toml"
    printf 'name = "unrelated"\n' >"$data_home/deez/dots/unrelated.toml"
    : >"$cache_home/deez/dots/build/cursor-bibata-modern-ice-2.0.7+abc.tar.gz"
    : >"$cache_home/deez/dots/build/hyprcursor-bibata-modern-ice-1.0.0+def.tar.gz"
    : >"$cache_home/deez/dots/build/unrelated-1.0.0+ghi.tar.gz"

    # Mark all older migrations already applied so only the new migration runs.
    for f in "$migration_dir"/*.sh; do
        [ -f "$f" ] || continue
        base=$(basename "$f")
        case "$base" in
            v26.12.*) ;;
            *) printf '%s\n' "$base" >>"$state_file" ;;
        esac
    done
}

run_migration_pass() {
    (
        HOME="$home_dir" \
        XDG_DATA_HOME="$data_home" \
        XDG_CACHE_HOME="$cache_home" \
        XDG_STATE_HOME="$state_home" \
        HYDE_SYSTEM_CURSOR_DIR="$theme_dir" \
        run_pending_migrations "$migration_dir" "$state_file"
    ) >"$work_dir/out.log" 2>&1
}

# 1. Nested single-file directories are flattened into regular files and stale
#    deez records are cleared, while cursor data and unrelated dots survive.
seed_broken_theme
run_migration_pass

for name in index.theme cursor.theme manifest.hl; do
    path="$theme_dir/$name"
    [ ! -L "$path" ] && [ -f "$path" ] ||
        fail "$name was not repaired to a regular file"
done

grep -q '^Name=Bibata-Modern-Ice$' "$theme_dir/index.theme" 2>/dev/null ||
    fail "index.theme content was not preserved"
grep -q '^Inherits=Bibata-Modern-Ice$' "$theme_dir/cursor.theme" 2>/dev/null ||
    fail "cursor.theme content was not preserved"
grep -q '^name = Bibata-Modern-Ice$' "$theme_dir/manifest.hl" 2>/dev/null ||
    fail "manifest.hl content was not preserved"
[ -f "$theme_dir/cursors/left_ptr" ] ||
    fail "cursors directory content was lost"
[ -f "$theme_dir/hyprcursors/left_ptr.hlc" ] ||
    fail "hyprcursors directory content was lost"

[ ! -e "$data_home/deez/dots/cursor-bibata-modern-ice.toml" ] ||
    fail "stale cursor-bibata-modern-ice manifest was not cleared"
[ ! -e "$data_home/deez/dots/hyprcursor-bibata-modern-ice.toml" ] ||
    fail "stale hyprcursor-bibata-modern-ice manifest was not cleared"
[ ! -e "$cache_home/deez/dots/build/cursor-bibata-modern-ice-2.0.7+abc.tar.gz" ] ||
    fail "stale cursor-bibata-modern-ice cached bundle was not cleared"
[ ! -e "$cache_home/deez/dots/build/hyprcursor-bibata-modern-ice-1.0.0+def.tar.gz" ] ||
    fail "stale hyprcursor-bibata-modern-ice cached bundle was not cleared"
[ -f "$data_home/deez/dots/unrelated.toml" ] ||
    fail "unrelated dot manifest was removed"
[ -f "$cache_home/deez/dots/build/unrelated-1.0.0+ghi.tar.gz" ] ||
    fail "unrelated dot cached bundle was removed"

# 2. Empty broken directory is removed so deez can redeploy the regular file.
seed_broken_theme
rm -f "$theme_dir/index.theme/index.theme"
run_migration_pass

[ ! -e "$theme_dir/index.theme" ] ||
    fail "empty index.theme directory was not removed"
[ ! -e "$data_home/deez/dots/cursor-bibata-modern-ice.toml" ] ||
    fail "stale manifest was not cleared after removing empty index.theme directory"

# 3. Healthy install (regular files already in place) touches nothing.
seed_broken_theme
rm -rf "$theme_dir/index.theme" "$theme_dir/cursor.theme" "$theme_dir/manifest.hl"
printf 'healthy\n' >"$theme_dir/index.theme"
printf 'healthy\n' >"$theme_dir/cursor.theme"
printf 'healthy\n' >"$theme_dir/manifest.hl"
run_migration_pass

[ -f "$theme_dir/index.theme" ] && [ "$(cat "$theme_dir/index.theme")" = "healthy" ] ||
    fail "healthy index.theme was modified"
[ -f "$data_home/deez/dots/cursor-bibata-modern-ice.toml" ] ||
    fail "healthy cursor-bibata-modern-ice manifest was cleared unnecessarily"
[ -f "$data_home/deez/dots/hyprcursor-bibata-modern-ice.toml" ] ||
    fail "healthy hyprcursor-bibata-modern-ice manifest was cleared unnecessarily"

# 4. A directory holding unexpected extra files is left untouched and the
#    migration fails so it is not recorded as applied.
seed_broken_theme
printf 'extra\n' >"$theme_dir/index.theme/extra.txt"
run_migration_pass

[ -d "$theme_dir/index.theme" ] && [ -f "$theme_dir/index.theme/extra.txt" ] ||
    fail "directory with unexpected extra files was modified"
[ -f "$data_home/deez/dots/cursor-bibata-modern-ice.toml" ] ||
    fail "manifest was cleared even though index.theme repair failed"
grep -q '^v26\.12\.' "$state_file" &&
    fail "migration was recorded as applied despite failing on unexpected directory contents"

finish
