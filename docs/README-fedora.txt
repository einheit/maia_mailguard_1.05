Maia Mailguard on Fedora
========================

How Maia is installed on Fedora, and what is particular to it. AlmaLinux,
Rocky Linux, RHEL and CentOS Stream have their own notes,
docs/README-rhel-family.txt.

  Releases     Fedora 44 and 45, the ones Fedora supports
  Installer    installers/fedora.sh, one for every release, which ./install
               runs on any Fedora
  Unattended   docs/linux-unattended-install.txt
  Upgrading    run ./install again: docs/upgrade.txt

  ./install

or, from the top of the source tree, as root:

  bash installers/fedora.sh

The installer puts everything on one machine: Postfix, ClamAV,
SpamAssassin, maiad and Maia's scripts, the web interface with Apache, and,
when asked to, MariaDB with Maia's database.

A Fedora release is supported for about 13 months, so the installer is
not named for one: it is made for the releases supported when it was
last changed, Fedora 44 and 45. On an earlier release it warns that the
release no longer gets updates, and goes on. Earlier versions of Maia had
installers/fedora-42.sh instead.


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
  /etc/systemd/system/maiad.service
                                    maiad's systemd unit
  /var/run/maia, /var/lock/maia     maiad's pid and lock files; the unit
                                    makes both folders at each start
  /usr/local/bin/check-maia-ports.sh  lists what listens on the mail,
                                    maiad, clamd and database ports
  /var/www/html/maia                the web interface, with config.php
  /var/www/cache                    HTML Purifier's cache
  /var/htmlpurifier                 HTML Purifier (a link to
                                    /var/htmlpurifier-4.18.0)
  /usr/share/maia/vendor            the PEAR modules, installed with
                                    Composer (composer.lock beside it)
  /usr/share/pear                   PEAR's folder, and phpseclib with
                                    its mcrypt_compat
  /usr/share/php/Smarty             Smarty 3, Fedora's php-Smarty package
  /etc/mail/spamassassin            SpamAssassin's configuration, with
                                    Maia's clamav.cf and sanesecurity.cf
  /etc/clamd.d/scan.conf            clamd's configuration, replaced by the
                                    installer (see below)

maia.conf, maiad.conf and config.php hold the database password, so they
are root's, mode 640, and no other account can read them but the group
that needs them: maia for maia.conf and maiad.conf, and apache, which
PHP-FPM runs as, for config.php. An upgrade sets them so on a host
installed earlier (docs/upgrade.txt).


Accounts
--------

  maia        maiad and the scripts run as it; home /var/lib/maia. Run a
              command as it with su -s /bin/sh maia -c COMMAND
  clamscan    clamd runs as it. /var/lib/maia/tmp, where maiad unpacks
              mail, belongs to ClamAV's group, virusgroup (mode 2775), so
              that clamd can read it.
  apache      Apache's, and PHP-FPM's. The themes' compiled folders and
              the cache folder are apache:maia, 775.


Packages
--------

Nearly everything comes from Fedora's own repositories with dnf: no other
repository is added, and more of the Perl modules are packaged than on the
Red Hat Enterprise Linux family. The rest:

- From CPAN, with cpanm (in /usr/local/share/perl5 and
  /usr/local/lib64/perl5): IP::Country::Fast, IO::Socket::INET6 and
  Crypt::Blowfish. make and gcc are installed for building them.
- DBD::mysql 4.052, from CPAN, built against MariaDB Connector/C
  (mariadb-connector-c-devel), in place of Fedora's perl-DBD-MySQL. That
  one is built against MySQL's client library, which from Fedora 45 is
  MySQL 9.7's, and MySQL 9 can not log in to MariaDB as Maia's accounts
  do (mysql_native_password): "Authentication plugin
  'mysql_native_password' cannot be loaded". DBD::mysql 5.x builds only
  against MySQL's library, so it is the last 4.x. Perl reads
  /usr/local/lib64/perl5 before Fedora's own modules.

  A host installed earlier has Fedora's perl-DBD-MySQL. Upgraded to
  Fedora 45 (dnf system-upgrade), it loses its database connection in
  the same way: build DBD::mysql as the installer does, then restart
  maiad:

    dnf install -y gcc make perl-devel mariadb-connector-c-devel
    cpanm --notest --configure-args="--mysql_config=$(command -v mariadb_config)" \
      DVEEDEN/DBD-mysql-4.052.tar.gz
    systemctl restart maiad
- The PEAR modules the web interface loads, with Composer, from
  files/composer/composer.lock (files/composer/README.txt), in
  /usr/share/maia/vendor: Mail_mimeDecode (Maia's own copy, fixed for PHP
  8), Pager, Net_Socket, Net_SMTP, Auth_SASL, Log, Net_POP3, Maia's own IMAP
  client in place of PEAR's Net_IMAP, and what these need. Composer and the
  modules come from github.com, and git is installed for it. Should that
  fail, they come from the copies shipped in files/pear instead
  (pear.php.net is only an archive now; files/pear/README.txt), with pear
  install --offline: Auth_SASL, Log, Mail_Mime, Mail_mimeDecode, Net_Socket,
  Net_SMTP, Pager, Net_POP3, Numbers_Roman, Numbers_Words, and what these
  need, with Maia's copies of Mail_mimeDecode and of its IMAP client.
- HTML Purifier 4.18.0, from files/ in the source tree.
- mcrypt: there is no PHP mcrypt extension. phpseclib and its
  mcrypt_compat, fetched from GitHub (linux/scripts/supply-mcrypt.sh), go
  in /usr/share/pear and take its place. The web interface needs it only
  to show mail that maiad stored encrypted.

The programs maiad unpacks mail with: arc, arj, cpio, lzop, pax and 7-Zip
(7zip). configtest.pl lists the unpackers it does not find; maiad does
without them.


SELinux
-------

Maia has no SELinux policy. The installer says so and runs "setenforce 0",
which makes SELinux permissive: it logs what it would refuse, and refuses
nothing.

That lasts until the next boot. /etc/selinux/config is not changed, so a
system set to enforcing there enforces again after a restart, and may then
keep maiad, clamd or the web interface from working. Either set
SELINUX=permissive in /etc/selinux/config, or write local policy for what
is refused. linux/extras/fix-selinux-alerts.pl, in the source tree, helps
with the second: it goes through the sealert entries in /var/log/messages
and builds and installs the local policy module each one suggests
(ausearch, audit2allow, semodule). Run it again after each try, until
nothing is left. It needs sealert, from the setroubleshoot-server package.


The firewall
------------

The installer installs and enables firewalld, and opens the smtp, smtps
and http services, permanently. HTTPS is not opened, and not set up:
that is yours to add.


The services
------------

  maiad              systemctl status maiad
  postfix
  clamd@scan         clamd, with /etc/clamd.d/scan.conf
  clamav-freshclam   keeps ClamAV's signatures up to date
  httpd              the web interface
  php-fpm            runs its PHP pages; systemd starts it with httpd
  mariadb            when the database was installed here
  firewalld

All are enabled at boot.

- Postfix hands mail to maiad on 127.0.0.1:10024 and takes it back on
  127.0.0.1:10025: content_filter in /etc/postfix/main.cf, and the lines
  between begin_maia_config and end_maia_config in /etc/postfix/master.cf.
  The installer keeps main.cf and master.cf as they were beside them, as
  main.cf-save-<number> and master.cf-save-<number>.
- clamd: the installer replaces /etc/clamd.d/scan.conf with its own
  (linux/extras/scan.conf-rocky-9), keeping the old one beside it as
  scan.conf-<date>. clamd runs as clamscan and listens on
  /run/clamav/clamd.ctl, which maiad.conf names. Nothing else makes
  /run/clamav, and /run is emptied at every boot: the installer's
  /etc/tmpfiles.d/clamd-maia.conf has systemd make it each time.
- MariaDB, when installed here (mariadb-server): the database maia,
  utf8mb4, and the account maia, with the tables from
  files/maia-mysql-linux.sql. The client, mariadb, is installed either
  way.
- Message size: Postfix takes messages of up to 25 MB (message_size_limit
  in /etc/postfix/main.cf, where main.cf sets none of its own), as maiad
  does (maia_config.size_limit, on the web interface's System
  Configuration page; oversize_policy says what becomes of larger ones).
  maiad keeps a quarantined message whole, in one row, and takes none
  larger than the database server's max_allowed_packet, less 1024 bytes.
  MariaDB installed here has it at 64 MB, in /etc/my.cnf.d/maia.cnf
  (MariaDB's own default is 16 MB). A database server elsewhere needs
  max_allowed_packet = 64M, under [mysqld]; configtest.pl says when it is
  below maiad's limit. While maiad scans a large message, its process
  takes many times the message's size in memory: some 225 MB for 16 MB.


The web interface
-----------------

Apache serves it from /var/www/html/maia, at http://HOST/maia/. PHP is
Fedora's own, run by PHP-FPM as Fedora sets it up with Apache, with
php-pdo, php-gd, php-process, php-xml, php-mbstring, php-mysqlnd,
php-pgsql, php-bcmath, php-pear and php-Smarty.

The installer does not load SpamAssassin's rules into Maia's database: run
load-sa-rules.pl once, and from cron afterwards (docs/cronjob.txt).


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
