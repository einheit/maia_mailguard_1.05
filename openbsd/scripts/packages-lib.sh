# packages-lib.sh: pkg_add_all, for the OpenBSD package lists
# (scanner-packages.sh, web-packages.sh), read from the top of the source
# tree after installer-lib.sh.

# pkg_add_all NAME...: the packages installed, and each one checked
# afterwards: pkg_add -I says "Can't find NAME" for one it does not have,
# and still ends with status 0. A NAME may name a branch (php-gd%8.3). The
# missing ones are named; status 1 if there are any.
pkg_add_all() {
  pkg_add -I "$@"
  _installed=$(pkg_info -q)
  _missing=
  for _p in "$@"; do
    # NAME-VERSION, or for NAME%BRANCH, NAME-BRANCH...: checked against
    # the list of what is installed (pkg_info -e takes no such pattern)
    case "$_p" in
    *%*) _re="^${_p%%\%*}-${_p#*%}" ;;
    *) _re="^$_p-[0-9]" ;;
    esac
    echo "$_installed" | grep -q -e "$_re" || _missing="$_missing $_p"
  done
  if [ -n "$_missing" ]; then
    warn "not installed:$_missing"
    return 1
  fi
  return 0
}
