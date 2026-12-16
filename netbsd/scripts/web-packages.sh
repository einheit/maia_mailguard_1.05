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

install_web_packages() {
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
  # from files/pear, without the network: PEAR is discontinued and
  # pear.php.net is a static archive (pear_shipped, in installer-lib.sh)
  pear_shipped -c "$pear_cmd" Mail Mail_Mime Mail_mimeDecode Pager Net_Socket \
    Net_SMTP Auth_SASL Log-1.13.3 Net_POP3 Net_IMAP Numbers_Roman \
    Numbers_Words-0.18.2 Math_BigInteger
  "$pear_cmd" list
  pear_dir=$("$pear_cmd" config-get php_dir 2>/dev/null)
  [ -d "$pear_dir" ] || pear_dir=/usr/pkg/lib/php/$php_version
  # Mail_mimeDecode as PHP 8 needs it (as linux/scripts/fixup-Mail_mimeDecode.sh)
  if ftp -V -o /tmp/mimeDecode-fix.tar.gz \
        https://github.com/jdimeglio/mimeDecode-fix-PHP8/archive/HEAD.tar.gz \
      && tar -C /tmp -xzf /tmp/mimeDecode-fix.tar.gz; then
    [ -f "$pear_dir/Mail/mimeDecode.php-orig" ] \
      || cp -p "$pear_dir/Mail/mimeDecode.php" "$pear_dir/Mail/mimeDecode.php-orig"
    cp /tmp/mimeDecode-fix-PHP8-*/mimeDecode.php "$pear_dir/Mail/"
    ok "Mail_mimeDecode has its fix for PHP 8"
  else
    warn "Mail_mimeDecode's fix for PHP 8 could not be fetched"
  fi
  rm -rf /tmp/mimeDecode-fix.tar.gz /tmp/mimeDecode-fix-PHP8-*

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
