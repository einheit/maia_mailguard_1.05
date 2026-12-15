# installer-lib.sh: what the installers share. Each installer reads it first,
# from the top of the source tree:
#
#   . ./linux/scripts/installer-lib.sh        (FreeBSD: ./freebsd/scripts/,
#                                              OpenBSD: ./openbsd/scripts/,
#                                              NetBSD: ./netbsd/scripts/)
#
# The Linux, FreeBSD, OpenBSD and NetBSD copies are the same file: a change
# to one goes in the others. It is plain sh, for the /bin/sh of the BSD
# installers.
#
# Unattended install: with MAIA_INSTALL_UNATTENDED=1 in the environment and
# the parameters in installer.tmpl, nothing is asked, and a step that needs
# attention stops the install instead of waiting for Enter (see
# docs/linux-unattended-install.txt, docs/freebsd-unattended-install.txt,
# docs/openbsd-install.txt and docs/netbsd-install.txt).
UNATTENDED=${MAIA_INSTALL_UNATTENDED:-0}

# Colours, on a terminal only: not when the output goes to a file or a pipe,
# not in an unattended install, and not with NO_COLOR set (https://no-color.org)
# or TERM=dumb. ./install sets MAIA_COLOR=1 when it shows the output on a
# terminal while it also keeps it in install.log (with the colours taken out).
if { [ -t 1 ] || [ "${MAIA_COLOR:-}" = 1 ]; } && [ "$UNATTENDED" != "1" ] \
   && [ -z "${NO_COLOR:-}" ] && [ -n "${TERM:-}" ] && [ "${TERM:-}" != "dumb" ]; then
  c_bold=$(printf '\033[1m')
  c_stage=$(printf '\033[1;36m')
  c_ok=$(printf '\033[1;32m')
  c_warn=$(printf '\033[1;33m')
  c_fail=$(printf '\033[1;31m')
  c_off=$(printf '\033[0m')
else
  c_bold=''
  c_stage=''
  c_ok=''
  c_warn=''
  c_fail=''
  c_off=''
fi

# stage TEXT: a heading for the next part of the install
stage() {
  printf '\n%s==> %s%s\n' "$c_stage" "$*" "$c_off"
}

# ok TEXT: a part of the install that went as it should
ok() {
  printf '%sok:%s %s\n' "$c_ok" "$c_off" "$*"
}

# warn TEXT: something to look at afterwards; the install goes on
warn() {
  printf '%swarning:%s %s\n' "$c_warn" "$c_off" "$*" >&2
}

# fail TEXT: something that went wrong
fail() {
  printf '%serror:%s %s\n' "$c_fail" "$c_off" "$*" >&2
}

# ask TEXT: a question or a prompt, with the answer typed on the same line
ask() {
  printf '%s%s%s ' "$c_bold" "$*" "$c_off"
}

# pause: wait for Enter, unless the install is unattended
pause() {
  if [ "$UNATTENDED" = "1" ]; then
    echo
  else
    read junk
  fi
}

# needs_attention: a step failed. Someone at the terminal can look into it
# and press Enter to go on; an unattended install stops here.
needs_attention() {
  if [ "$UNATTENDED" = "1" ]; then
    fail "unattended install: stopping here"
    exit 1
  fi
  ask "Press Enter to go on anyway, or Ctrl-C to stop:"
  read junk
}

# upgrade_if_installed: when Maia is installed on this host already, it is
# upgraded instead of installed over (upgrade/maia-upgrade.sh, see
# docs/upgrade.txt), and the installer ends there. The upgrade installs what
# is missing with this installer's package lines (MAIA_INSTALLER).
upgrade_if_installed() {
  if sh ./upgrade/maia-upgrade.sh --installed; then
    MAIA_INSTALLER=$(basename "$0" .sh) sh ./upgrade/maia-upgrade.sh
    exit $?
  fi
}
