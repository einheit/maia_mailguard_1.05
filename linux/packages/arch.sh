# arch.sh: the packages installers/arch.sh installs, moved here from
# it so that upgrade/maia-upgrade.sh can install them too, when something
# this version needs is missing on a host it upgrades. A link that is
# there already is left as it is.
#
#   install_scanner_packages   the Perl modules maiad and the scripts need
#   install_web_packages       PHP, its modules, Smarty, the PEAR modules and
#                              HTML Purifier, for the web interface
#
# Read from the top of the source tree, after installer-lib.sh, with
# linux/scripts in PATH.

install_scanner_packages() {
  stage "Installing packages"

  pacman -S --noconfirm perl-archive-zip \
  perl-berkeleydb \
  perl-convert-tnef \
  perl-convert-uulib \
  perl-crypt-openssl-rsa \
  perl-data-uuid \
  perl-dbi \
  perl-dbd-mariadb \
  perl-dbd-mysql \
  perl-dbd-pg \
  perl-digest-sha1 \
  perl-mail-dkim \
  perl-net-cidr-lite \
  perl-net-server \
  perl-text-csv \
  perl-unix-syslog \
  perl-net-dns \
  perl-template-toolkit \
  spamassassin \
  cpanminus

  # are these  equivalent to Debian's libnet-ldap-perl?
  # perl-ldap
  # perl-net-ldap-server

  stage "Installing Perl modules from CPAN"
  #
  # non-interactive cpan installs
  #

  cpanm LWP
  cpanm forks
  cpanm IP::Country::Fast
  cpanm Net::LDAP::LDIF
  cpanm Crypt::Blowfish
  cpanm Crypt/CBC.pm 
  cpanm Razor2::Client::Agent
  cpanm Encode::Detect
}

install_web_packages() {
  stage "Installing the PHP modules"

  # add extras 
  pacman -S --noconfirm base-devel
  pacman -S --noconfirm php php-fpm php-gd
  pacman -S --noconfirm  php-pgsql

  arch-pear-install.sh

  # Smarty 3 is only in the AUR, which needed yay and a session as another
  # user. The copy in files/ is used instead, as on the EL 10 systems; it is
  # where arch-fix-smarty-path.sh points config.php.
  tar -C /tmp -xzf files/smarty-3.1.34.tar.gz
  mkdir -p /usr/share/php
  rm -rf /usr/share/php/Smarty
  mv /tmp/smarty-3.1.34/libs /usr/share/php/Smarty
  rm -rf /tmp/smarty-3.1.34

  pacman -S --noconfirm libmcrypt
  pecl install mcrypt </dev/null

  stage "Installing the PEAR modules"

  pear channel-update pear.php.net

  pear install Mail_mimeDecode
  pear install Pager
  pear install Net_Socket
  pear install Net_SMTP
  pear install Auth_SASL
  pear install Log-1.13.3
  pear install Net_POP3
  pear install Net_IMAP
  pear list

  # install html purifier separately -
  tar -C /var -xvf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier
  chown -R root:root /var/htmlpurifier*

  stage "Fixing up Mail_mimeDecode"
  fixup-Mail_mimeDecode.sh /usr/lib/php/pear/Mail
}
