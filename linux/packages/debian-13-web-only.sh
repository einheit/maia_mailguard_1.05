# debian-13-web-only.sh: the packages installers/debian-13-web-only.sh installs, moved here from
# it so that upgrade/maia-upgrade.sh can install them too, when something
# this version needs is missing on a host it upgrades. A link that is
# there already is left as it is.
#
#   install_web_packages       PHP, its modules, Smarty, the PEAR modules and
#                              HTML Purifier, for the web interface
#
# Read from the top of the source tree, after installer-lib.sh, with
# linux/scripts in PATH.

install_web_packages() {
  stage "Installing the PHP modules"
  apt install -y libapache2-mod-php
  apt install -y php-mysql
  apt install -y php-pgsql
  apt install -y php-mbstring
  apt install -y php-bcmath
  apt install -y php-gd
  apt install -y php-xml
  apt install -y php-pear
  # mcrypt: the web interface decrypts quarantined mail that maiad stored
  # encrypted ($key_file) with it
  apt install -y php-mcrypt

  apt install -y smarty3
  [ -e /usr/share/php/Smarty ] || ln -s /usr/share/php/smarty3/ /usr/share/php/Smarty

  stage "Installing the PEAR modules"

  pear channel-update pear.php.net

  pear install Mail_mimeDecode
  pear install Pager
  pear install Net_Socket
  pear install Net_SMTP
  pear install Auth_SASL
  pear install Log-1.13.3
  #pear install Image_Color
  #pear install Image_Canvas-0.3.5
  #pear install Image_Graph-0.8.0
  pear install Numbers_Roman
  pear install Numbers_Words-0.18.2
  pear list

  # install html purifier separately -
  tar -C /var -xvf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier
  chown -R root:root /var/htmlpurifier*

  stage "Fixing up Mail_mimeDecode"
  fixup-Mail_mimeDecode.sh
}
