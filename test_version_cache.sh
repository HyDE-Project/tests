#!/usr/bin/env bash
# version.sh --cache writes ~/.local/state/hyde/version, which hyde-shell
# sources. Whatever the last commit message or the clone path contains, the
# file has to source cleanly, give every value back as it was, and run
# nothing (HyDE-Project/HyDE#2255).

. "$(dirname -- "$0")/lib/common.sh"

if ! command -v git >/dev/null 2>&1; then
    skip "git is not installed"
    finish
fi

work_dir=$(mktemp -d) || exit 1
trap 'rm -rf "$work_dir"' EXIT

script="$(cd "$REPO_ROOT/Scripts" && pwd)/version.sh"
version_file="$work_dir/state/hyde/version"

# Leave the machine's own git settings (signing, hooks) out of it.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

read_back() { # <variable>
    bash -c '. "$1" && printf %s "${!2}"' _ "$version_file" "$1" 2>&1
}

check() { # <case> <clone directory name> <commit message>
    local name=$1 message=$3 expected_path expected_hash got

    git -C "$work_dir" init -q "$2"
    cd "$work_dir/$2" || exit 1
    git -c user.name=test -c user.email=test@example.com \
        commit -q --allow-empty -m "$message"
    expected_path=$(git rev-parse --show-toplevel)
    expected_hash=$(git rev-parse HEAD)

    XDG_STATE_HOME="$work_dir/state" bash "$script" --cache >/dev/null 2>&1

    got=$(read_back HYDE_VERSION_COMMIT_MSG)
    [ "$got" = "$message" ] || fail "$name: the commit message reads back as: $got"
    got=$(read_back HYDE_CLONE_PATH)
    [ "$got" = "$expected_path" ] || fail "$name: the clone path reads back as: $got"
    # The last line of the file, so everything before it was read as well.
    got=$(read_back HYDE_COMMIT_HASH)
    [ "$got" = "$expected_hash" ] || fail "$name: the commit hash reads back as: $got"

    [ -e "$work_dir/ran" ] && fail "$name: sourcing the file ran a line of the commit message"
    rm -f "$work_dir/ran"
}

check "plain message" "plain" "fix: a plain message"

check "apostrophe" "apostrophe" "fix: follow the user's locale

touch $work_dir/ran
See also #2222"

check "two apostrophes" "two" "chore: release

Merge branch 'dev' into rc (#2222)"

check "expansions" "expansions" "docs: explain \$HOME, \$(touch $work_dir/ran), \`touch $work_dir/ran\` and a \\ \"quoted\" word"

check "clone path" "it's here" "fix: a plain message"

finish
