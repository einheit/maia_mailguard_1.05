# web-packages.sh: what the web interface needs on NetBSD: Apache, PHP 8.3
# with PHP-FPM and its extensions, PEAR and its modules, Smarty, HTML
# Purifier, and phpseclib's mcrypt_compat. Read by installers/netbsd.sh,
# and by upgrade/maia-upgrade.sh when something the web interface needs is
# missing, after installer-lib.sh:
#
#   . ./netbsd/scripts/web-packages.sh
#   install_web_packages
#
# pkgsrc's PHP extensions turn themselves on, each with a file in
# /usr/pkg/etc/php/8.3/php.d. pkgsrc has no mcrypt extension; the web
# interface uses phpseclib's mcrypt_compat in its place (encrypt.php),
# which goes with the PEAR modules, on PHP's include path, as does Smarty
# 3, from files/. HTML Purifier, from files/, is in /var/htmlpurifier,
# where mime.php loads it from. Run again, it leaves what is there.

. ./netbsd/scripts/packages-lib.sh

php_version=8.3

# x11_libraries: the X libraries of the release's xbase set, which
# pkgsrc's gd library is built against (/usr/X11R7/lib/libfreetype.so,
# libfontconfig.so). PHP's gd extension, which the statistics charts need,
# can not load without them, and a server installed without the X sets has
# none. The set is fetched from the NetBSD CDN (netbsd_mirror, in
# packages-lib.sh) for this release and machine
# (fetch_url, in installer-lib.sh), checked against the release's SHA512
# list, and unpacked into /. It holds the X libraries and programs, not an
# X server, and changes nothing else.
x11_libraries() {
  if [ -e /usr/X11R7/lib/libfreetype.so ] && [ -e /usr/X11R7/lib/libfontconfig.so ]; then
    return 0
  fi
  stage "Installing the X libraries (the xbase set), which PHP's gd needs"
  _rel=$(uname -r)
  _mach=$(uname -m)
  case "$_rel" in
  *[!0-9.]*|'')
    warn "NetBSD $_rel is not a release: its xbase set is not fetched; install it with"
    warn "sysinst for PHP's gd extension (the statistics charts)"
    return 1
    ;;
  esac
  _url=$netbsd_mirror/pub/NetBSD/NetBSD-$_rel/$_mach/binary/sets
  _dir=$(mktemp -d /tmp/xbase.XXXXXX) || return 1
  if ! fetch_url "$_url/SHA512" "$_dir/SHA512"; then
    warn "$_url/SHA512 could not be fetched: the xbase set is not installed, and"
    warn "PHP's gd extension (the statistics charts) does not load"
    rm -rf "$_dir"
    return 1
  fi
  # xbase.tar.xz since NetBSD 10, xbase.tgz before
  _set=
  for _f in xbase.tar.xz xbase.tgz; do
    if grep -q "($_f)" "$_dir/SHA512" && fetch_url "$_url/$_f" "$_dir/$_f"; then
      _set=$_f
      break
    fi
  done
  if [ -z "$_set" ]; then
    warn "the xbase set could not be fetched from $_url: PHP's gd"
    warn "extension (the statistics charts) does not load"
    rm -rf "$_dir"
    return 1
  fi
  _sum=$(cd "$_dir" && cksum -a sha512 "$_set")
  if [ -z "$_sum" ] || ! grep -q -x -F "$_sum" "$_dir/SHA512"; then
    fail "$_set does not match the release's SHA512 list: it is not installed"
    rm -rf "$_dir"
    return 1
  fi
  case "$_set" in
  *.xz) xz -dc "$_dir/$_set" | tar -xpf - -C / ;;
  *) tar -xzpf "$_dir/$_set" -C / ;;
  esac
  _status=$?
  rm -rf "$_dir"
  if [ "$_status" = 0 ] && [ -e /usr/X11R7/lib/libfreetype.so ]; then
    ok "the xbase set of NetBSD $_rel is installed: the X libraries are in /usr/X11R7"
  else
    fail "the xbase set could not be unpacked"
    return 1
  fi
}

install_web_packages() {
  x11_libraries
  stage "Installing Apache, PHP $php_version, PHP-FPM and its extensions"
  pkgin_all apache php83 php83-fpm php83-bcmath php83-gd php83-iconv \
    php83-imap php83-mbstring php83-mysqli php83-pdo php83-pdo_mysql \
    php83-pdo_pgsql php83-pgsql php83-pear \
    || warn "configtest.php lists what the web interface misses"

  stage "Installing the PEAR modules"
  pear_cmd=$(command -v pear83 || command -v pear)
  if [ -z "$pear_cmd" ]; then
    fail "PEAR's pear command is not here: the PEAR modules are not installed"
    return 1
  fi
  # with Composer, from files/composer/composer.lock, into
  # /var/lib/maia/vendor; when that can not be done, from files/pear,
  # without the network (pear_modules, in installer-lib.sh)
  pear_modules -c "$pear_cmd" Mail Mail_Mime Mail_mimeDecode Pager Net_Socket \
    Net_SMTP Auth_SASL Log-1.13.3 Net_POP3 Numbers_Roman \
    Numbers_Words-0.18.2 Math_BigInteger
  pear_dir=$("$pear_cmd" config-get php_dir 2>/dev/null)
  [ -d "$pear_dir" ] || pear_dir=/usr/pkg/lib/php/$php_version

  stage "Installing Smarty, HTML Purifier and mcrypt_compat"
  # Smarty 3, from files/, where PHP's include path finds it
  if [ ! -f "$pear_dir/Smarty/Smarty.class.php" ]; then
    rm -rf "$pear_dir/Smarty" /tmp/smarty-3.1.34
    tar -C /tmp -xzf files/smarty-3.1.34.tar.gz
    mv /tmp/smarty-3.1.34/libs "$pear_dir/Smarty"
    rm -rf /tmp/smarty-3.1.34
    chown -R root:wheel "$pear_dir/Smarty"
  fi
  ok "Smarty is in $pear_dir/Smarty"
  tar -C /var -xzf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier
  chown -R root:wheel /var/htmlpurifier-4.18.0
  ok "HTML Purifier is in /var/htmlpurifier"
  # phpseclib's mcrypt_compat, in place of the mcrypt extension (as
  # linux/scripts/supply-mcrypt.sh)
  if [ -f "$pear_dir/phpseclib/mcrypt_compat/mcrypt.php" ]; then
    ok "mcrypt_compat is in $pear_dir/phpseclib already"
  elif ftp -V -o /tmp/phpseclib.tar.gz \
        https://github.com/phpseclib/phpseclib/archive/refs/tags/3.0.47.tar.gz \
      && ftp -V -o /tmp/mcrypt_compat.tar.gz \
        https://github.com/phpseclib/mcrypt_compat/archive/refs/tags/2.0.6.tar.gz \
      && tar -C /tmp -xzf /tmp/phpseclib.tar.gz \
      && tar -C /tmp -xzf /tmp/mcrypt_compat.tar.gz; then
    rm -rf "$pear_dir/phpseclib"
    cp -Rp /tmp/phpseclib-3.0.47/phpseclib "$pear_dir/phpseclib"
    [ -e "$pear_dir/phpseclib3" ] || ln -s phpseclib "$pear_dir/phpseclib3"
    mkdir -p "$pear_dir/phpseclib/mcrypt_compat"
    cp /tmp/mcrypt_compat-2.0.6/lib/mcrypt.php "$pear_dir/phpseclib/mcrypt_compat/"
    chown -R root:wheel "$pear_dir/phpseclib"
    ok "mcrypt_compat is in $pear_dir/phpseclib"
  else
    warn "phpseclib's mcrypt_compat could not be fetched: mail stored encrypted"
    warn "can not be shown until it, or the mcrypt extension, is installed"
  fi
  rm -rf /tmp/phpseclib.tar.gz /tmp/mcrypt_compat.tar.gz /tmp/phpseclib-3.0.47 /tmp/mcrypt_compat-2.0.6
}
