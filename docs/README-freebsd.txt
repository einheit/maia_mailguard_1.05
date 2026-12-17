Maia Mailguard on FreeBSD
=========================

How Maia is installed on FreeBSD, and what is particular to it.

  Releases     FreeBSD 14 and 15
  Installers   installers/freebsd-14.sh and freebsd-15.sh, which do the
               same thing. ./install runs the one for the release.
  Unattended   docs/freebsd-unattended-install.txt
  Upgrading    run ./install again: docs/upgrade.txt. That also upgrades
               Maia 1.0.4 from the old FreeBSD package (see below).

  ./install

or, from the top of the source tree, as root:

  sh installers/freebsd-15.sh

The installer puts everything on one machine, or in one jail: Postfix,
ClamAV, SpamAssassin, maiad and Maia's scripts, the web interface with
Apache and PHP 8.3, and, when asked to, MySQL with Maia's database.

There is no FreeBSD port or package of Maia any more: security/maia was
removed from the ports tree. Maia is installed and updated from its
source tree, with these installers.


What goes where
---------------

FreeBSD has its own layout, under /usr/local as its packages have, and
not the Linux one that the OpenBSD and NetBSD installs share:

  /usr/local/etc/maia-mailguard/maia.conf    the scripts' configuration
  /usr/local/etc/maia-mailguard/maiad.conf   maiad's configuration
  /usr/local/etc/maia-mailguard/templates    the mail templates
  /usr/local/sbin/maiad                      maiad, root's
  /usr/local/share/maia-mailguard/scripts    Maia's scripts (configtest.pl,
                                             ...)
  /usr/local/share/maia-mailguard/templates  a link to the templates
  /var/maiad                                 the vscan account's home:
    tmp/, db/                                maiad's working folders; tmp/
                                             is vscan:clamav (see below)
  /var/log/maia/maiad.log                    maiad's log
  /var/run/maia, /var/lock/maia              its pid and lock files; the rc
                                             script makes the folders
  /usr/local/etc/rc.d/maiad                  its rc script
  /usr/local/www/maia-mailguard              the web interface, with
                                             config.php
  /usr/local/www/apache24/data/maia-mailguard
                                             a link to it, in Apache's
                                             document root
  /var/www/cache                             HTML Purifier's cache, with a
                                             link to it, cache, in the web
                                             interface's folder
  /var/htmlpurifier                          HTML Purifier (a link to
                                             /var/htmlpurifier-4.18.0)
  /usr/local/share/maia-mailguard/vendor     the PEAR modules, installed
                                             with Composer (composer.lock
                                             beside it)
  /usr/local/share/pear                      FreeBSD's PEAR modules, and
                                             phpseclib with its
                                             mcrypt_compat
  /usr/local/share/php/Smarty                Smarty 3: a link to the
                                             smarty3-php83 package's folder
  /usr/local/etc/mail/spamassassin           SpamAssassin's configuration,
                                             with Maia's clamav.cf and
                                             sanesecurity.cf
  /var/db/spamassassin                       its rules, from sa-update

maiad, the scripts and the templates are root's (root:wheel). The scripts
and maiad are FreeBSD's own copies in the source tree (freebsd/sbin/maiad,
freebsd/maia_scripts), which start with #!/usr/local/bin/perl.

maia.conf, maiad.conf and config.php hold the database password, so they
are root's, mode 640, and no other account can read them but the group
that needs them: vscan for maia.conf and maiad.conf, and www, which
PHP-FPM runs as, for config.php. An upgrade sets them so on a host
installed earlier (docs/upgrade.txt).


Accounts
--------

  vscan   maiad and the scripts run as it ("Scanning Virus Account");
          home /var/maiad, shell /bin/sh. Run a command as it with
          su -m vscan -c COMMAND
  www     Apache's, and PHP-FPM's. The themes' compiled folders are
          vscan:www, the cache folder www:www, both 775.

The account is vscan, as it was in the FreeBSD port, and not maia as on
Linux.


Packages
--------

Nearly everything is a FreeBSD package, installed with pkg: the Perl
modules (p5-*), SpamAssassin, razor-agents, ClamAV, the unpackers (arc,
arj, lha, lzop, nomarch, rar, unrar, unarj, zoo, unzoo, cabextract,
ripole, rpm2cpio, 7-zip), Apache 2.4, PHP 8.3 with its extensions, most
PEAR modules (php83-pear-*) and Smarty (smarty3-php83). The rest:

- From CPAN, with cpanm: Net::LDAP::LDIF, which maiadbtool.pl needs.
- The PEAR modules the web interface loads, with Composer, from
  files/composer/composer.lock (files/composer/README.txt), in
  /usr/local/share/maia-mailguard/vendor: Mail_mimeDecode (Maia's own copy,
  fixed for PHP 8), Pager, Net_Socket, Net_SMTP, Auth_SASL, Log, Net_POP3,
  Maia's own IMAP client in place of PEAR's Net_IMAP, and what these need.
  Composer and the modules come from github.com, and git-lite, php83-phar
  and php83-filter are installed for it. FreeBSD's packages of the PEAR
  modules are there too, with Log from the copies shipped in files/pear
  (pear.php.net is only an archive now; files/pear/README.txt), installed
  with pear install --offline, and Maia's copies of Mail_mimeDecode and of
  its IMAP client: the web interface uses them should Composer fail.
- HTML Purifier 4.18.0, from files/ in the source tree.
- mcrypt: the php83-mcrypt or php83-pecl-mcrypt package where there is
  one, and phpseclib with its mcrypt_compat, fetched from GitHub
  (freebsd/scripts/supply-mcrypt.sh), in /usr/local/share/pear either way.
  The web interface needs one of them only to show mail that maiad stored
  encrypted.

PHP is 8.3 (the php83 packages). On a host that already has another PHP
version, pkg would put 8.3 in its place. The installer does that; the
upgrade does not, and leaves the web interface's packages alone there.


The services
------------

Each has a line in /etc/rc.conf, which the installer adds unless rc.conf
names it already; it keeps rc.conf as it was, as rc.conf-save-<number>:

  maiad_enable             service maiad start|stop|status
  postfix_enable
  clamav_clamd_enable      clamd
  clamav_freshclam_enable  keeps ClamAV's signatures up to date
  apache24_enable          the web interface
  php_fpm_enable           runs its PHP pages
  mysql_enable             when the database was installed here

- Postfix is the package, with its configuration in
  /usr/local/etc/postfix. It hands mail to maiad on 127.0.0.1:10024 and
  takes it back on 127.0.0.1:10025: content_filter in main.cf, and the
  lines between begin_maia_config and end_maia_config in master.cf. The
  installer keeps both files as they were beside them, as
  main.cf-save-<number> and master.cf-save-<number>.
- The installer does not make Postfix the system's mailer: the sendmail
  command still runs the base system's. The postfix package's message
  says how to change that, with its mailer.conf in
  /usr/local/etc/mail/mailer.conf. Where the base system's Sendmail is
  running, stop it and set sendmail_enable="NONE" in /etc/rc.conf, so
  that it does not hold port 25.
- clamd listens on /var/run/clamav/clamd.sock, the package's own setting,
  which maiad.conf names.
- clamd reads the mail maiad unpacks in /var/maiad/tmp through that
  folder's group, clamav: FreeBSD gives a new folder its parent's group,
  and maiad makes its folders readable by their group only. Before
  1.0.6 the folder was in vscan's group, clamd could not read the mail
  ("File path check failure: Permission denied" in maiad's log), and
  every message was scanned by the backup scanner, clamscan, which is
  much slower. The upgrade puts the folder in the clamav group.
- SpamAssassin's package comes without rules, and without them nothing
  is found to be spam. The installer runs sa-update, which keeps them in
  /var/db/spamassassin, and load-sa-rules.pl, which loads them into
  Maia's database; keep running both from cron.
- MySQL 8.4, when the database is installed here (mysql84-server), and
  not MariaDB as on the other platforms: the database maia, utf8mb4, and
  the account maia, with the tables from files/maia-mysql-freebsd.sql.
- Message size: Postfix takes messages of up to 25 MB (message_size_limit
  in /usr/local/etc/postfix/main.cf, where main.cf sets none of its own),
  as maiad does (maia_config.size_limit, on the web interface's System
  Configuration page; oversize_policy says what becomes of larger ones).
  maiad keeps a quarantined message whole, in one row, and takes none
  larger than the database server's max_allowed_packet, less 1024 bytes.
  MySQL 8.4 installed here has it at 64 MB, MySQL's own default. A
  database server elsewhere needs max_allowed_packet = 64M, under
  [mysqld]; configtest.pl says when it is below maiad's limit. While maiad
  scans a large message, its process takes many times the message's size
  in memory: some 225 MB for 16 MB.


The web interface
-----------------

Apache 2.4 serves it at http://HOST/maia-mailguard/ (not /maia/, as on
the other platforms), and PHP 8.3's PHP-FPM runs its pages, on
127.0.0.1:9000. The installer:

- puts freebsd/etc/php.conf in /usr/local/etc/apache24/Includes, which
  httpd.conf reads: it sends .php pages to PHP-FPM, loads mod_proxy and
  mod_proxy_fcgi unless httpd.conf loads them already, and makes index.php
  the index page of Maia's folder. httpd.conf itself is not changed;
- copies /usr/local/etc/php.ini-production to /usr/local/etc/php.ini when
  there is no php.ini. A php.ini that is there is kept.

A host installed earlier has four lines near the top of httpd.conf, marked
maia_config, that load the two modules, and index.php as the index page of
every site; the upgrade leaves them as they are.


Upgrading from the FreeBSD package
----------------------------------

A host that has Maia 1.0.4 from the old package (maia-1.0.4_*) is upgraded
by running ./install, like any other. The package is removed, and Maia
moves to the paths above:

  /usr/local/etc/maia    ->  /usr/local/etc/maia-mailguard
  /usr/local/share/maia  ->  /usr/local/share/maia-mailguard
  /usr/local/www/maia    ->  /usr/local/www/maia-mailguard

The vscan account and /var/maiad stay as they are. The upgrade says all
this before it asks, saves the package first (pkg create), and handles
locked packages; "From the FreeBSD package" in docs/upgrade.txt has the
whole of it.


Afterwards
----------

configtest.pl checks what maiad and the scripts need:

  su -m vscan -c /usr/local/share/maia-mailguard/scripts/configtest.pl

and admin/configtest.php what the web interface needs:

  http://HOST/maia-mailguard/admin/configtest.php

Then set up the web interface at
http://HOST/maia-mailguard/internal-init.php, and register its first
administrator at http://HOST/maia-mailguard/login.php?super=register.

Cron jobs keep the quarantine, the rules and the statistics up to date:
docs/cronjob.txt has a crontab. It is written for Linux: on FreeBSD the
scripts are in /usr/local/share/maia-mailguard/scripts, sa-update is
/usr/local/bin/sa-update, and the account is vscan (crontab -u vscan -e).
