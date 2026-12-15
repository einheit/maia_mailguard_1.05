Maia Mailguard on Debian
========================

How Maia is installed on Debian, and what is particular to it. Ubuntu has
its own notes, docs/README-ubuntu.txt.

  Releases     Debian 12 and 13. Debian 11 has an installer too, but
               reached the end of its long-term support in August 2026:
               its mirrors no longer serve all of its packages, and the
               installer warns that it may fail.
  Installers   installers/debian-12.sh, debian-13.sh (and debian-11.sh);
               installers/debian-13-web-only.sh for a host that only has
               the web interface. ./install runs the one for the release.
  Unattended   docs/linux-unattended-install.txt
  Upgrading    run ./install again: docs/upgrade.txt

  ./install

or, from the top of the source tree, as root:

  bash installers/debian-13.sh

The installer puts everything on one machine: Postfix, ClamAV,
SpamAssassin, maiad and Maia's scripts, the web interface with Apache, and,
when asked to, MariaDB with Maia's database.


What goes where
---------------

  /etc/maia/maia.conf               the scripts' configuration
  /etc/maia/maiad.conf              maiad's configuration
  /usr/local/sbin/maiad             maiad, root's (docs/maiad-install-path.txt)
  /var/lib/maia                     the maia account's home:
    scripts/                        Maia's scripts (configtest.pl, ...)
    templates/                      the mail templates
    tmp/, db/                       maiad's working folders
    maiad                           a link to /usr/local/sbin/maiad
  /var/log/maia/maiad.log           maiad's log
  /etc/systemd/system/maiad.service maiad's systemd unit
  /var/run/maia, /var/lock/maia     maiad's pid and lock files; the unit
                                    makes both folders at each start
  /usr/local/bin/check-maia-ports.sh  lists what listens on the mail,
                                    maiad, clamd and database ports
  /var/www/html/maia                the web interface, with config.php
  /var/www/cache                    HTML Purifier's cache
  /var/htmlpurifier                 HTML Purifier (a link to
                                    /var/htmlpurifier-4.18.0)
  /usr/share/php                    the PEAR modules, and Smarty: a link
                                    Smarty to the smarty3 package's folder
  /etc/mail/spamassassin            SpamAssassin's configuration (Debian's
                                    link to /etc/spamassassin), with Maia's
                                    clamav.cf and sanesecurity.cf

maia.conf, maiad.conf and config.php hold the database password. The
installer copies them as root, with the mode root's umask gives (644 as a
rule). On a host other people log in to, tighten them:

  chown root:maia /etc/maia/maia.conf /etc/maia/maiad.conf
  chmod 640 /etc/maia/maia.conf /etc/maia/maiad.conf
  chown root:www-data /var/www/html/maia/config.php
  chmod 640 /var/www/html/maia/config.php


Accounts
--------

  maia       maiad and the scripts run as it; home /var/lib/maia. Run a
             command as it with su -s /bin/sh maia -c COMMAND
  clamav     ClamAV's. /var/lib/maia/tmp, where maiad unpacks mail,
             belongs to the clamav group (mode 2775) so that clamd can
             read it.
  www-data   Apache's. The themes' compiled folders are maia:www-data, the
             cache folder www-data:maia, both 775.


Packages
--------

Everything comes from Debian's own packages with apt, except:

- From CPAN, with cpanm (in /usr/local/share/perl): Digest::SHA1,
  IP::Country::Fast, LWP, Net::LDAP::LDIF, Crypt::Blowfish, and on Debian 13
  Crypt::CBC. make, gcc and patch are installed for building them.
- From PEAR, with pear: Mail_mimeDecode (with a fix for PHP 8, from
  linux/scripts/fixup-Mail_mimeDecode.sh), Pager, Net_Socket, Net_SMTP,
  Auth_SASL, Log, Net_POP3, Net_IMAP, Numbers_Roman, Numbers_Words.
- HTML Purifier 4.18.0, from files/ in the source tree.
- On Debian 13, a third-party repository: packages.sury.org, added by
  linux/scripts/add-php-extras.sh (/etc/apt/sources.list.d/php.list). It
  supplies php8.4-imap and php8.4-mcrypt, which Debian 13 does not have.
  apt may take later PHP 8.4 updates from it as well.

mcrypt, which the web interface needs only to show mail that maiad stored
encrypted, is the php-mcrypt package on Debian 12, php8.4-mcrypt from
packages.sury.org on Debian 13, and phpseclib's mcrypt_compat in
/usr/share/php on Debian 11.

The installer removes Exim (apt remove --purge exim4 and its packages), as
Postfix takes its place, and replaces /etc/locale.gen with one that has
en_US.UTF-8 alone, then runs locale-gen. Add your own locales back to it
if you need them.


The services
------------

  maiad              systemctl status maiad
  postfix
  clamav-daemon      clamd
  clamav-freshclam   keeps ClamAV's signatures up to date
  apache2            the web interface (PHP runs inside it, mod_php)
  mariadb            when the database was installed here

All are enabled at boot. spamd is stopped and disabled: maiad runs
SpamAssassin itself.

- Postfix hands mail to maiad on 127.0.0.1:10024 and takes it back on
  127.0.0.1:10025: content_filter in /etc/postfix/main.cf, and the lines
  between begin_maia_config and end_maia_config in /etc/postfix/master.cf.
  The installer keeps main.cf and master.cf as they were beside them, as
  main.cf-save-<number> and master.cf-save-<number>.
- clamd listens on /run/clamav/clamd.ctl, Debian's own setting, which
  maiad.conf names.
- AppArmor confines clamd on Debian. Its profile lets it read amavisd-new's
  folders but not Maia's, so the installer adds two lines for
  /var/lib/maia/tmp to /etc/apparmor.d/local/usr.sbin.clamd. If you move
  maiad's tmp folder, change them too, or clamd can not read the mail
  maiad asks it to scan.
- MariaDB, when installed here: the database maia, utf8mb4, and the
  account maia, with the tables from files/maia-mysql-linux.sql.


The web interface
-----------------

Apache serves it from /var/www/html/maia, inside its default site, at
http://HOST/maia/. PHP is the release's own (libapache2-mod-php), with
php-mysql, php-pgsql, php-mbstring, php-bcmath, php-gd, php-xml and
php-pear.

The installer does not load SpamAssassin's rules into Maia's database: run
load-sa-rules.pl once, and from cron afterwards (docs/cronjob.txt).


The web-only installer
----------------------

installers/debian-13-web-only.sh installs Apache, PHP and the web
interface, and no maiad, ClamAV or SpamAssassin, for a web server apart
from the mail scanner. The themes' compiled folders and the cache folder
are www-data's there, as the host has no maia account.

It sets Postfix up the same way as the full installer, content_filter
included. With no maiad on the host nothing listens on 127.0.0.1:10024, and
mail the web interface sends would wait in the queue. Take the filter out
there:

  postconf -X content_filter
  postfix reload


Afterwards
----------

configtest.pl checks what maiad and the scripts need:

  su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl

and admin/configtest.php what the web interface needs:

  http://HOST/maia/admin/configtest.php

Then set up the web interface at http://HOST/maia/internal-init.php, and
register its first administrator at
http://HOST/maia/login.php?super=register.

Cron jobs keep the quarantine, the rules and the statistics up to date:
docs/cronjob.txt has a crontab for the maia account (crontab -u maia -e).
