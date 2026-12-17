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
# docs/README-openbsd.txt and docs/README-netbsd.txt).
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

# The size of message a new install takes: maiad's limit
# (maia_config.size_limit, in the database's layout, files/maia-*.sql) and
# Postfix's (pf_message_size), 25 MB. Postfix's own default, 10 MB, is below
# what most mail servers take now.
maia_message_size=26214400

# pf_message_size POSTCONF...: Postfix takes messages of up to 25 MB, as
# maiad does, where main.cf sets no message_size_limit of its own. POSTCONF
# is the postconf to run (NetBSD: pkgsrc's, for /usr/pkg/etc/postfix). Not
# where main.cf limits mailbox_size_limit or virtual_mailbox_limit below
# that: Postfix's delivery agents do not start with a message size limit
# above theirs.
pf_message_size() {
  _set=$("$@" -n message_size_limit 2>/dev/null)
  if [ -n "$_set" ]; then
    ok "Postfix keeps the message size limit main.cf sets: ${_set#*= } bytes"
    return 0
  fi
  for _p in mailbox_size_limit virtual_mailbox_limit; do
    _v=$("$@" -h "$_p" 2>/dev/null)
    case "$_v" in ''|*[!0-9]*) continue ;; esac
    if [ "$_v" -ne 0 ] && [ "$_v" -lt "$maia_message_size" ]; then
      warn "Postfix keeps its message size limit, $("$@" -h message_size_limit) bytes: $_p is $_v, below the $maia_message_size bytes maiad takes"
      return 0
    fi
  done
  if "$@" -e "message_size_limit=$maia_message_size"; then
    ok "Postfix takes messages of up to 25 MB (message_size_limit $maia_message_size), as maiad does"
  else
    warn "Postfix's message_size_limit could not be set to $maia_message_size"
  fi
}

# db_packet_conf FILE: max_allowed_packet = 64M for the MariaDB or MySQL
# server the installer installs here, before it starts or is restarted.
# maiad keeps a quarantined message whole, in one row, and takes no message
# larger than the server's max_allowed_packet, less 1024 bytes: MariaDB's
# default, 16 MB, would cut the 25 MB it takes down to that. 64 MB is MySQL
# 8's own default. FILE is a file of Maia's own in the folder the server
# reads its settings from, or, where it has none, the server's settings
# file, at whose end the block goes: what is read last counts.
db_packet_conf() {
  grep -q '^# begin_maia_config' "$1" 2>/dev/null && return 0
  [ -f "$1" ] && cp -p "$1" "$1-save-$$"
  {
    [ -s "$1" ] && echo
    echo "# begin_maia_config"
    echo "# maiad keeps a quarantined message whole, in one row, and takes none"
    echo "# larger than max_allowed_packet (less 1024 bytes); it takes 25 MB"
    echo "[mysqld]"
    echo "max_allowed_packet = 64M"
    echo "# end_maia_config"
  } >>"$1"
}

# db_packet_check CLIENT...: says whether the database server installed here
# takes rows as large as the messages maiad takes; CLIENT is its client, run
# as root
db_packet_check() {
  _b=$("$@" -N -e 'SELECT @@max_allowed_packet' 2>/dev/null | tr -d '[:space:]')
  case "$_b" in
  ''|*[!0-9]*) warn "the database server's max_allowed_packet could not be read" ;;
  *)
    if [ "$_b" -ge $((maia_message_size + 1024)) ]; then
      ok "the database server takes rows of up to $((_b / 1048576)) MB (max_allowed_packet), room for the 25 MB maiad takes"
    else
      warn "the database server takes rows of up to $_b bytes (max_allowed_packet): maiad takes no message larger than $((_b - 1024)) bytes"
      warn "set max_allowed_packet = 64M in its settings, under [mysqld], and restart it"
    fi
    ;;
  esac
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

# pear_shipped [-c PEAR] MODULE...: installs PEAR modules from the copies
# in files/pear, without the network. PEAR is discontinued, and since
# December 2026 pear.php.net is a static archive whose package lists and
# uncompressed downloads fail; it is to close after 2027. A module given
# with a version (Log-1.13.3) is the one shipped there. Modules installed
# already are left as they are; those a module needs (Mail_mimeDecode
# needs Mail_Mime, Numbers_Words Math_BigInteger, Net_SMTP and Net_POP3
# Net_Socket) are added. The files are unpacked here first, so that PEAR
# needs no zlib in PHP (pkgsrc's PHP has none unless php83-zlib is added).
# PEAR is the pear command, or the one -c names.
pear_shipped() {
  _pear=pear
  if [ "$1" = -c ]; then _pear=$2; shift 2; fi
  _want=
  for _m in "$@"; do
    _m=${_m%%-[0-9]*}
    case "$_m" in
    Mail_mimeDecode) _want="$_want Mail_Mime" ;;
    Numbers_Words) _want="$_want Math_BigInteger" ;;
    Net_SMTP|Net_POP3) _want="$_want Net_Socket" ;;
    esac
    _want="$_want $_m"
  done
  _tmp=$(mktemp -d /tmp/maia-pear.XXXXXX) || return 1
  _files= _done= _rc=0
  for _m in $_want; do
    case " $_done " in *" $_m "*) continue ;; esac
    _done="$_done $_m"
    "$_pear" shell-test "$_m" >/dev/null 2>&1 && continue
    _f=$(ls files/pear/"$_m"-[0-9]*.tgz 2>/dev/null | tail -n 1)
    if [ -z "$_f" ]; then
      warn "the PEAR module $_m is not in files/pear"
      _rc=1
      continue
    fi
    _t="$_tmp/$(basename "$_f" .tgz).tar"
    gzip -dc "$_f" >"$_t" && _files="$_files $_t"
  done
  if [ -n "$_files" ]; then
    "$_pear" install --offline $_files || _rc=1
  fi
  rm -rf "$_tmp"
  return $_rc
}

# maia_vendor: where Composer puts the PEAR modules the web interface loads,
# outside the web interface's folder; php/autoload.php looks for them in the
# same places. OpenBSD's is inside the chroot httpd and php-fpm run in,
# where it is /maia-php/vendor.
case $(uname -s) in
FreeBSD) maia_vendor=/usr/local/share/maia-mailguard/vendor ;;
OpenBSD) maia_vendor=/var/www/maia-php/vendor ;;
NetBSD)  maia_vendor=/var/lib/maia/vendor ;;
*)       maia_vendor=/usr/share/maia/vendor ;;
esac

# Composer, which installs them from files/composer/composer.lock: this
# release, fetched from GitHub, and its SHA-256 (the same on GitHub and on
# getcomposer.org)
composer_version=2.11.4
composer_sha256=564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de

# fetch_url URL FILE: downloads URL into FILE, with curl, wget, fetch
# (FreeBSD) or ftp (OpenBSD, NetBSD), whichever is here
fetch_url() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$2" "$1"
  elif command -v fetch >/dev/null 2>&1; then
    fetch -q -o "$2" "$1"
  else
    ftp -V -o "$2" "$1"
  fi
}

# composer_tools_here: whether what Composer needs besides PHP's command line
# is here: git, which it clones the PEAR modules with, and PHP's phar and
# filter extensions (packages of their own on FreeBSD, php83-phar and
# php83-filter; the other systems' PHP has them)
composer_tools_here() {
  command -v git >/dev/null 2>&1 || return 1
  [ "$(uname -s)" = FreeBSD ] && command -v php >/dev/null 2>&1 || return 0
  [ -z "$(composer_php_missing)" ]
}

# composer_php_missing: the FreeBSD packages of PHP's extensions Composer
# needs that are not installed
composer_php_missing() {
  _have=$(php -m 2>/dev/null | tr 'A-Z' 'a-z')
  _pv=$(php -r 'echo PHP_MAJOR_VERSION, PHP_MINOR_VERSION;' 2>/dev/null)
  for _e in phar filter; do
    echo "$_have" | grep -q -x "$_e" || echo "php$_pv-$_e"
  done
}

# composer_tools: installs what composer_tools_here looks for with this
# system's packages, when it is not here
composer_tools() {
  composer_tools_here && return 0
  if ! command -v git >/dev/null 2>&1; then
    case $(uname -s) in
    FreeBSD) pkg install -y git-lite ;;
    OpenBSD) pkg_add -I git ;;
    NetBSD)  pkgin -y install git-base ;;
    *)
      if command -v apt-get >/dev/null 2>&1; then
        apt-get install -y git
      elif command -v dnf >/dev/null 2>&1; then
        dnf install -y git
      elif command -v pacman >/dev/null 2>&1; then
        pacman -S --noconfirm --needed git
      fi ;;
    esac >/dev/null 2>&1
  fi
  if [ "$(uname -s)" = FreeBSD ] && command -v php >/dev/null 2>&1; then
    _missing=$(composer_php_missing)
    # shellcheck disable=SC2086
    [ -z "$_missing" ] || pkg install -y $_missing >/dev/null 2>&1
  fi
  composer_tools_here
}

# composer_current: whether $maia_vendor has the PEAR modules as
# files/composer/composer.lock names them (composer_modules leaves a copy of
# the lock file it installed from beside $maia_vendor)
composer_current() {
  [ -f "$maia_vendor/autoload.php" ] \
    && cmp -s files/composer/composer.lock "$(dirname "$maia_vendor")/composer.lock"
}

# composer_modules [PHP]: installs the PEAR modules the web interface loads
# with Composer, from files/composer/composer.lock, into $maia_vendor, with
# PHP's command line (PHP, or else the first of php, php-8.3 and php83 that
# is here). Each module is the Git commit the lock file names, cloned from
# GitHub with git (installed when it is missing, composer_tools): github.com
# is the one site it needs, not Packagist, nor pear.php.net. Composer, the
# release above, comes from GitHub too, checked against its SHA-256. The
# modules are put together in a folder of their own, and replace what is in
# $maia_vendor only once they are complete. When it can not be done, it says
# why and returns non-zero, and $maia_vendor is as it was. When they are
# there as the lock file names them already (composer_current), nothing is
# done.
composer_modules() {
  if composer_current; then
    ok "the PEAR modules in $maia_vendor are as files/composer/composer.lock names them"
    composer_done=1
    return 0
  fi
  if ! composer_tools; then
    warn "Composer needs git, and PHP's phar and filter extensions, which could not be installed"
    return 1
  fi
  _php=${1:-}
  if [ -z "$_php" ]; then
    for _p in php php-8.3 php83; do
      if command -v "$_p" >/dev/null 2>&1; then _php=$_p; break; fi
    done
  fi
  if [ -z "$_php" ] || ! command -v "$_php" >/dev/null 2>&1; then
    warn "Composer needs PHP's command line, which is not installed"
    return 1
  fi
  _work=$(mktemp -d /tmp/maia-composer.XXXXXX) || return 1
  if ! fetch_url "https://github.com/composer/composer/releases/download/$composer_version/composer.phar" \
      "$_work/composer.phar"; then
    warn "Composer $composer_version could not be fetched from github.com"
    rm -rf "$_work"
    return 1
  fi
  _sum=$("$_php" -r 'echo hash_file("sha256", $argv[1]);' "$_work/composer.phar" 2>/dev/null)
  if [ "$_sum" != "$composer_sha256" ]; then
    warn "what was fetched from github.com is not Composer $composer_version (its SHA-256 is ${_sum:-unknown})"
    rm -rf "$_work"
    return 1
  fi
  cp -R files/composer "$_work/project"
  # no questions, no plugins or scripts of the packages, nothing asked of
  # Packagist: its lists of packages to block are for making the lock file
  # (policy, in Composer's own settings, here only); by Git (--prefer-source),
  # as GitHub limits the archives an address may download through its API in
  # an hour
  mkdir "$_work/home"
  echo '{"config": {"policy": false}}' >"$_work/home/config.json"
  if ! ( cd "$_work/project" && COMPOSER_ALLOW_SUPERUSER=1 COMPOSER_NO_INTERACTION=1 \
           COMPOSER_NO_AUDIT=1 COMPOSER_HOME="$_work/home" COMPOSER_CACHE_DIR="$_work/cache" \
           "$_php" ../composer.phar --no-plugins install --no-dev --prefer-source \
             --no-scripts --no-progress ) >"$_work/log" 2>&1; then
    tail -n 15 "$_work/log" >&2
    warn "Composer could not install the PEAR modules (above)"
    rm -rf "$_work"
    return 1
  fi
  if grep -q 'lock file is not up to date' "$_work/log"; then
    warn "files/composer/composer.lock is not up to date with composer.json: what it names is installed"
  fi
  _v=$_work/project/vendor
  # Git's own data, and what no page loads
  find "$_v" -name .git -prune -exec rm -rf {} +
  rm -rf "$_v"/pear/*/tests "$_v"/pear/*/docs "$_v"/pear/*/examples
  # each file Maia loads from them is found there
  if ! "$_php" -r '
      require $argv[1] . "/autoload.php";
      $v = realpath($argv[1]) . "/";
      foreach (array("PEAR.php", "Log.php", "Mail/mimeDecode.php", "Pager/Pager.php",
               "Net/Socket.php", "Net/SMTP.php", "Auth/SASL.php", "Net/POP3.php",
               "Net/IMAP.php") as $f) {
          $p = stream_resolve_include_path($f);
          if ($p === false || strpos(realpath($p), $v) !== 0) {
              echo "$f ";
          }
      }' "$_v" >"$_work/check" 2>&1 || [ -s "$_work/check" ]; then
    warn "Composer's modules do not have: $(cat "$_work/check")"
    rm -rf "$_work"
    return 1
  fi
  _dir=$(dirname "$maia_vendor")
  rm -rf "$maia_vendor.new" "$maia_vendor.old"
  if ! mkdir -p "$_dir" || ! cp -R "$_v" "$maia_vendor.new"; then
    warn "the PEAR modules could not be copied to $maia_vendor"
    rm -rf "$maia_vendor.new" "$_work"
    return 1
  fi
  chmod -R u=rwX,go=rX "$maia_vendor.new"
  if [ -d "$maia_vendor" ]; then mv "$maia_vendor" "$maia_vendor.old"; fi
  mv "$maia_vendor.new" "$maia_vendor"
  rm -rf "$maia_vendor.old"
  cp "$_work/project/composer.json" "$_work/project/composer.lock" "$_dir/"
  rm -rf "$_work"
  ok "the PEAR modules are installed with Composer, in $maia_vendor"
  composer_done=1
}

# composer_fallback TEXT: after composer_modules could not install the PEAR
# modules, says (TEXT) what is done instead. With MAIA_COMPOSER_REQUIRED=1,
# for tests that show where Composer does not work, that is a failure: it
# returns non-zero, and nothing is done instead.
composer_fallback() {
  if [ "${MAIA_COMPOSER_REQUIRED:-0}" = 1 ]; then
    fail "Composer did not install the PEAR modules, and MAIA_COMPOSER_REQUIRED=1"
    return 1
  fi
  warn "$1"
}

# maia_copies DIR: Maia's own copies of two modules, in the folder DIR of
# the PEAR modules: Mail_mimeDecode as PHP 8 needs it
# (files/composer/mail-mimedecode), which replaces the file PEAR's installer
# or the system's package put there (kept as Mail/mimeDecode.php-orig), and
# Maia's IMAP client (files/composer/net-imap), as Net/IMAP.php, in place of
# PEAR's Net_IMAP (one there is kept as Net/IMAP.php-orig)
maia_copies() {
  if [ -z "$1" ] || [ ! -d "$1" ]; then
    warn "PEAR's folder ${1:-(none)} is not there: Maia's copies of Mail_mimeDecode and Net_IMAP are not installed"
    return 1
  fi
  _rc=0
  _m=$1/Mail/mimeDecode.php
  if [ -f "$_m" ]; then
    [ -f "$_m-orig" ] || cp -p "$_m" "$_m-orig"
    cp files/composer/mail-mimedecode/Mail/mimeDecode.php "$_m" \
      && ok "Mail_mimeDecode has its fix for PHP 8, in $1" || _rc=1
  else
    warn "Mail_mimeDecode is not installed: $_m is not there"
    _rc=1
  fi
  _m=$1/Net/IMAP.php
  if [ -f "$_m" ] && [ ! -f "$_m-orig" ] && ! grep -q 'Maia Mailguard' "$_m"; then
    cp -p "$_m" "$_m-orig"
  fi
  if mkdir -p "$1/Net" && cp files/composer/net-imap/Net/IMAP.php "$_m"; then
    ok "Maia's IMAP client is in $1, as Net/IMAP.php"
  else
    _rc=1
  fi
  return $_rc
}

# pear_modules [-c PEAR] MODULE...: the PEAR modules the web interface loads,
# with Composer (composer_modules); when that can not be done, from
# files/pear with PEAR's installer instead (pear_shipped, which takes the
# same arguments), with Maia's copies of Mail_mimeDecode and Net_IMAP
# (maia_copies)
pear_modules() {
  composer_modules && return 0
  composer_fallback "the PEAR modules are installed from files/pear instead, with PEAR's installer" \
    || return 1
  _pear=pear
  if [ "$1" = -c ]; then _pear=$2; fi
  pear_shipped "$@"
  _prc=$?
  "$_pear" list
  maia_copies "$("$_pear" config-get php_dir 2>/dev/null)" || _prc=1
  return $_prc
}
