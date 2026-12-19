# packages-lib.sh: pkgin_all, for the NetBSD package lists
# (scanner-packages.sh, web-packages.sh), read from the top of the source
# tree after installer-lib.sh. The packages are pkgsrc's binary packages,
# installed with pkgin; pkgsrc keeps its programs in /usr/pkg/bin and
# /usr/pkg/sbin, which go first in PATH.

PATH=/usr/pkg/sbin:/usr/pkg/bin:$PATH
export PATH

# netbsd_mirror: where pkgsrc's binary packages and the release's sets come
# from, cdn.NetBSD.org, or MAIA_NETBSD_MIRROR (another NetBSD mirror, such
# as https://ftp.NetBSD.org, laid out as it is): pkgin's repositories.conf
# then names it too
netbsd_mirror=${MAIA_NETBSD_MIRROR:-https://cdn.NetBSD.org}

# pkgin_ready: pkgin is here, with its list of packages up to date (once).
# A system without it gets it with pkg_add, from the binary packages built
# for this release; pkgin's own repositories.conf names them.
pkgin_updated=0
pkgin_ready() {
  if ! command -v pkgin >/dev/null 2>&1; then
    _release=$(uname -r | sed 's/_.*//')
    _repo="$netbsd_mirror/pub/pkgsrc/packages/NetBSD/$(uname -m)/$_release/All"
    stage "Installing pkgin, pkgsrc's binary package manager"
    PKG_PATH=$_repo pkg_add pkgin || { fail "pkgin could not be installed from $_repo"; return 1; }
  fi
  _rc=/usr/pkg/etc/pkgin/repositories.conf
  if [ -n "${MAIA_NETBSD_MIRROR:-}" ] && [ -f "$_rc" ] && grep -q -i 'cdn\.NetBSD\.org' "$_rc"; then
    sed "s#https*://cdn\.[Nn]et[Bb][Ss][Dd]\.org#$MAIA_NETBSD_MIRROR#" "$_rc" >"$_rc.maia-new" \
      && cat "$_rc.maia-new" >"$_rc"
    rm -f "$_rc.maia-new"
    ok "pkgin gets its packages from $MAIA_NETBSD_MIRROR"
  fi
  if [ "$pkgin_updated" = 0 ]; then
    pkgin -y update >/dev/null 2>&1 || warn "pkgin could not update its list of packages"
    pkgin_updated=1
  fi
  return 0
}

# pkgin_all NAME...: the packages installed, and each one checked
# afterwards, as pkgin may leave one out and still end without an error.
# The missing ones are named; status 1 if there are any.
pkgin_all() {
  pkgin_ready || return 1
  pkgin -y install "$@"
  _missing=
  for _p in "$@"; do
    # (as NAME-VERSION: a name with a "-" in it, 7-zip, is not taken for one)
    pkg_info -q -e "$_p-[0-9]*" >/dev/null 2>&1 || _missing="$_missing $_p"
  done
  if [ -n "$_missing" ]; then
    # once more, by themselves: then what pkg_add said about them
    # shellcheck disable=SC2086
    pkgin -y install $_missing
    _still=
    for _p in $_missing; do
      pkg_info -q -e "$_p-[0-9]*" >/dev/null 2>&1 || _still="$_still $_p"
    done
    if [ -n "$_still" ]; then
      warn "not installed:$_still; pkg_add said:"
      tail -n 15 /var/db/pkgin/pkg_install-err.log 2>/dev/null
      return 1
    fi
  fi
  return 0
}
