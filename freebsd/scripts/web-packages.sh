# web-packages.sh: the packages the web interface needs on FreeBSD: PHP 8.3
# and its modules, the PEAR modules (with Composer, and FreeBSD's packages of
# them), Smarty and HTML Purifier. Read by the
# FreeBSD installers, and by upgrade/maia-upgrade.sh when something the web
# interface needs is missing, after installer-lib.sh and with
# freebsd/scripts in PATH:
#
#   . ./freebsd/scripts/web-packages.sh
#   install_web_packages
#
# A link that is there already is left as it is.

install_web_packages() {
  stage "Installing the PHP modules"
  pkg install -y php83 php83-bcmath php83-ctype php83-filter php83-gd php83-iconv \
    php83-imap php83-mbstring php83-mysqli php83-pdo php83-pdo_mysql \
    php83-pdo_pgsql php83-pdo_sqlite php83-pear php83-pear-Auth_SASL \
    php83-pear-Mail php83-pear-Mail_Mime php83-pear-Mail_mimeDecode \
    php83-pear-Math_BigInteger php83-pear-Net_IMAP php83-pear-Net_POP3 \
    php83-pear-Net_SMTP php83-pear-Net_Socket php83-pear-Numbers_Roman \
    php83-pear-Numbers_Words php83-pear-Pager \
    php83-pgsql php83-phar php83-posix php83-session php83-simplexml php83-sockets \
    php83-sqlite3 php83-tokenizer php83-xml php83-zlib smarty3-php83

  # mcrypt, in a pkg call of its own: pkg installs nothing when one name of
  # a list is missing, and a missing mcrypt must not leave PHP uninstalled.
  # FreeBSD renamed the package from php83-pecl-mcrypt to php83-mcrypt in
  # November 2026; package sets from before that still have the old name.
  pkg install -y php83-mcrypt || pkg install -y php83-pecl-mcrypt || \
    warn "no mcrypt package found: Maia runs without it"

  # link Smarty
  [ -e /usr/local/share/php/Smarty ] || ln -s /usr/local/share/smarty3-php83/ /usr/local/share/php/Smarty

  # FreeBSD's packages of the PEAR modules, above, with Log 1.13.3 from
  # files/pear, without the network (pear_shipped, in installer-lib.sh), and
  # Mail_mimeDecode fixed for PHP 8 (mimedecode_fixed): what the web
  # interface uses when Composer's modules are not there
  pear_shipped Log-1.13.3
  mimedecode_fixed /usr/local/share/pear
  supply-mcrypt.sh /usr/local/share/pear

  # the PEAR modules the web interface loads, with Composer, from
  # files/composer/composer.lock (composer_modules, in installer-lib.sh)
  stage "Installing the PEAR modules with Composer"
  composer_modules \
    || composer_fallback "FreeBSD's packages of the PEAR modules are used instead"

  # htmlpurifier -
  tar -C /var -xf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier
  chown -R root:wheel /var/htmlpurifier*
}
