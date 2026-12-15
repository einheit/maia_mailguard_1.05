#!/bin/sh
# make-shipped-checksums.sh: writes upgrade/shipped-checksums.txt, the
# SHA-256 of every version of the files an upgrade replaces only when they
# are as shipped: the mail templates, the web interface's themes, maiad's
# systemd unit and FreeBSD, OpenBSD and NetBSD rc scripts, and the SpamAssassin files
# Maia brings.
#
# maia-upgrade.sh compares each of these files on a host with the list. A
# file whose checksum is listed for it is one Maia shipped, unchanged, so the
# new version replaces it; any other was changed on that host, and is kept.
#
# The versions are taken from the git history of the branch checked out, so
# the script needs the whole history (a clone, not a shallow one). Run it from
# the top of the source tree after changing any of these files, and commit
# the list with the change:
#
#   sh upgrade/make-shipped-checksums.sh
#
# With --check it changes nothing, and fails if the list is not current.
set -u

cd "$(dirname "$0")/.." || exit 2
list=upgrade/shipped-checksums.txt

# The files, as paths in the source tree. A folder stands for every file in it.
paths="maia_templates php/themes linux/extras/maiad.service freebsd/etc/maiad.rc
openbsd/etc/maiad.rc netbsd/etc/maiad.rc files/clamav.cf files/sanesecurity.cf"

if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ]; then
    echo "the history is shallow: fetch all of it first (git fetch --unshallow)" >&2
    exit 2
fi

sha256_of_blob() {
    if command -v sha256sum >/dev/null 2>&1; then
        git cat-file blob "$1" | sha256sum | cut -d ' ' -f 1
    else
        git cat-file blob "$1" | sha256 -q
    fi
}

tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT

# Every commit that changed one of the files, merges included, and the
# version of each file in each of them.
# shellcheck disable=SC2086
{ git rev-parse HEAD; git rev-list --full-history HEAD -- $paths; } | sort -u |
    while read -r commit; do
        # shellcheck disable=SC2086
        git ls-tree -r "$commit" -- $paths
    done | awk '$2 == "blob" { print $3 "\t" $4 }' | sort -u >"$tmp/blobs"

{
    echo "# The SHA-256 of every version Maia has shipped of the files an upgrade"
    echo "# replaces only when they are unchanged. Made by"
    echo "# upgrade/make-shipped-checksums.sh from the git history: do not edit."
    while IFS="$(printf '\t')" read -r blob path; do
        echo "$(sha256_of_blob "$blob") $path"
    done <"$tmp/blobs" | sort -k 2 -k 1
} >"$tmp/list"

if [ "${1:-}" = --check ]; then
    if cmp -s "$tmp/list" "$list"; then
        echo "$list is current ($(grep -c -v '^#' "$list") versions)"
        exit 0
    fi
    echo "$list is not current: run sh upgrade/make-shipped-checksums.sh and commit the list" >&2
    diff "$list" "$tmp/list" | head -n 40 >&2
    exit 1
fi
cp "$tmp/list" "$list"
echo "wrote $list ($(grep -c -v '^#' "$list") versions)"
