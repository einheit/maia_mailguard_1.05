# web-packages.sh: what the web interface needs on OpenBSD: PHP 8.3 and its
# extensions, PEAR and its modules, Smarty and HTML Purifier. Read by
# installers/openbsd.sh, from the top of the source tree, after
# installer-lib.sh:
#
#   . ./openbsd/scripts/web-packages.sh
#   install_web_packages
#
# OpenBSD's httpd and php-fpm run chrooted in /var/www, so what PHP loads
# while it runs has to be in there. PHP's extensions are loaded before the
# chroot, from the packages. The rest gets copies inside it:
#
#   /var/www/maia-php/vendor     the PEAR modules, installed with Composer
#                                (/maia-php/vendor in the chroot)
#   /var/www/usr/local/share/pear  PEAR's own folder, a copy of
#                                /usr/local/share/pear: the PEAR modules
#                                when Composer could not install them, at
#                                the same path inside the chroot, where PEAR
#                                finds its registry too
#   /var/www/maia-php/Smarty     Smarty 3, from files/
#   /var/www/var/htmlpurifier    HTML Purifier, from files/: mime.php loads
#                                it from /var/htmlpurifier
#
# The web interface's .user.ini puts the PEAR modules and /maia-php on its
# include path (installers/openbsd.sh, with pear_dir from here). Run again,
# it refreshes the copies.

. ./openbsd/scripts/packages-lib.sh

php_version=8.3
# the extensions Maia's pages use; OpenBSD's PHP has the rest it needs
# (mbstring, bcmath, xml, ...) built in
php_extensions="gd imap mysqli pdo_mysql pdo_pgsql pgsql mcrypt"

install_web_packages() {
  stage "Installing PHP $php_version and its extensions"
  pkg_add_all "php%$php_version" "php-gd%$php_version" "php-imap%$php_version" \
    "php-mysqli%$php_version" "php-pdo_mysql%$php_version" \
    "php-pdo_pgsql%$php_version" "php-pgsql%$php_version" pecl83-mcrypt pear \
    || warn "configtest.php lists what the web interface misses"
  # an extension is turned on by a link in /etc/php-8.3 to its .ini
  for _e in $php_extensions; do
    if [ -f "/etc/php-$php_version.sample/$_e.ini" ]; then
      ln -sf "../php-$php_version.sample/$_e.ini" "/etc/php-$php_version/$_e.ini"
    fi
  done
  ok "the extensions are turned on: $php_extensions"

  stage "Installing the PEAR modules"
  # with Composer, from files/composer/composer.lock, into
  # /var/www/maia-php/vendor, inside the chroot; when that can not be done,
  # from files/pear, without the network (pear_modules, in installer-lib.sh)
  pear_modules Mail Mail_Mime Mail_mimeDecode Pager Net_Socket Net_SMTP \
    Auth_SASL Log-1.13.3 Net_POP3 Net_IMAP Numbers_Roman Numbers_Words-0.18.2 \
    Math_BigInteger
  pear_dir=$(pear config-get php_dir 2>/dev/null)
  [ -d "$pear_dir" ] || pear_dir=/usr/local/share/pear

  stage "Putting what PHP loads inside its chroot, /var/www"
  install -d -m 755 /var/www/maia-php /var/www/var "/var/www$(dirname "$pear_dir")"
  rm -rf "/var/www$pear_dir"
  cp -Rp "$pear_dir" "/var/www$pear_dir"
  [ -f /etc/pear.conf ] && install -d -m 755 /var/www/etc && cp -p /etc/pear.conf /var/www/etc/
  ok "the PEAR modules are copied to /var/www$pear_dir"
  rm -rf /var/www/maia-php/Smarty /tmp/smarty-3.1.34
  tar -C /tmp -xzf files/smarty-3.1.34.tar.gz
  mv /tmp/smarty-3.1.34/libs /var/www/maia-php/Smarty
  rm -rf /tmp/smarty-3.1.34
  ok "Smarty is in /var/www/maia-php/Smarty"
  tar -C /var/www/var -xzf files/htmlpurifier-4.18.0.tar.gz
  # a relative link, which holds inside the chroot
  [ -e /var/www/var/htmlpurifier ] || ln -s htmlpurifier-4.18.0 /var/www/var/htmlpurifier
  # and at /var/htmlpurifier outside the chroot, for PHP's command line
  # (the upgrade checks the web interface with it)
  [ -e /var/htmlpurifier ] || ln -s /var/www/var/htmlpurifier /var/htmlpurifier
  chown -R root:wheel /var/www/maia-php "/var/www$pear_dir" /var/www/var/htmlpurifier-4.18.0
  ok "HTML Purifier is in /var/www/var/htmlpurifier"
  # host names, for PHP's mail to localhost, and its sessions' folder
  install -d -m 755 /var/www/etc
  cp -p /etc/hosts /etc/resolv.conf /var/www/etc/ 2>/dev/null
  install -d -m 1777 /var/www/tmp
}
