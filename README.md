Maia Mailguard is a sophisticated system designed not only to deliver and route your e-mail, but to scan it for viruses and filter out unwanted UBE (Unsolicited Bulk E-mail), coloquially known as "spam". 

Maia Mailguard allows you to control the way the mail server processes your mail. A per-user web portal allows review of cached messages, and setting of protection levels, whitelisting and other parameters.

That said, users are not required to use the web interface, and many choose not to, as all messages can be confirmed or reported in daily message digest emails (which are also optional BTW).

Maia Mailguard 1.0.5 has been confirmed working on the following platforms:

<<<<<<< Updated upstream
* Alma Linux 9,10 ([notes](docs/README-rhel-family.txt))
* Arch 2025.12.01 ([notes](docs/README-arch.txt))
* Centos 10 ([notes](docs/README-rhel-family.txt))
* Debian 11,12,13 ([notes](docs/README-debian.txt))
* Fedora 42 ([notes](docs/README-fedora.txt))
* FreeBSD 14.3 and 15.0-RELEASE ([notes](docs/README-freebsd.txt))
* NetBSD 10.2 and 11.1 ([notes](docs/README-netbsd.txt))
* OpenBSD 7.9 and 8.0 ([notes](docs/README-openbsd.txt))
* RHEL 9,10 ([notes](docs/README-rhel-family.txt))
* Rocky Linux 9,10 ([notes](docs/README-rhel-family.txt))
* Ubuntu 24.04 ([notes](docs/README-ubuntu.txt))

Each platform's notes say where Maia's files go on that system, which accounts and services it uses, how the web interface is served, and what is particular to it.
=======
* Alma Linux 9,10
* Arch 2025.12.01
* Centos 10
* Debian 11,12,13
* Fedora 42
* FreeBSD 14 and 15
* OpenBSD 7.9 and 8.0
* NetBSD 10 and 11
* RHEL 9,10
* Rocky Linux 9,10
* Ubuntu 24.04
>>>>>>> Stashed changes

To install Maia as superuser:
 
 $ git clone https://github.com/einheit/maia_mailguard_1.05.git

 $ cd maia_mailguard_1.05

 $ ./install

 ...and follow the prompts. ./install finds the installer for your system in installers/ and runs it; what it shows is kept in install.log too. ./install -n only says which installer that is.

To upgrade a host that has Maia 1.05 already, Maia 1.0.4 from the FreeBSD package, or a Linux install from before 1.05, run ./install from the newer source tree in the same way: its installer finds the install and upgrades it, keeping configuration files and the templates and themes changed on the host. See docs/upgrade.txt.

![maia login page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_login.png "maia login page")

![maia welcome page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_welcome.png "maia welcome page")

![maia help page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_help.png "maia help page")

![maia stats page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_stats.png "maia stats page")

![maia wblist page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_wblist.png "maia wblist page")

![maia settings page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_settings.png "maia settings page")

![maia languages page](https://github.com/einheit/maia-screenshots/blob/master/maia_105_languages.png "maia languages page")

---

This repo was forked from the the technion/maia_mailguard repo

The branch retains the goals of maia_mailguard_1.04a but adds compatibility with php 8.

Compatibility with php 7 was tested and confirmed working with Debian 11.

Maia is flexible and scalable. It can be deployed in a number of configurations - everything in a single container, VM or physical machine, or dividing it up into MTAs, maiad/spamassasin servers, clamav servers, database servers, and web servers.

To get started, run "./install" and the script will try to detect the OS and run the installer for your system. 

The install scripts are simple-minded sequences of shell commands which save time and effort, and they work fairly well. The installer could fail to detect a supported OS, which, in and of itself is not a show stopper, as the install scripts are merely a convenience. It's safe to say that some or all maia components should be able to run on any Unix-like OS.

Contributed scripts for additional distros/platforms are welcome.

POP3 and IMAP authentication ("pop3" and "imap" in config.php) have been tested and work in this fork under PHP 8. This replaces the remark in the older README below that authentication mechanisms other than "internal" are probably broken. IMAP authentication needs PEAR Net_IMAP 1.1.4 or later, which configtest.php checks for. The other methods (ldap, exchange, sql) have not been retested.


-- 

The README from the original technion fork is below:

The original license has been replaced with a GPL license with the blessing of the project's original creator. See license.txt for further information.

This fork brings the project in line with current deployments and technology, such as newer versions of PHP.

Some features are known to be untested and probably broken, such as authentication mechanisms other than "internal".

There are some new requirements on PHP modules, these are easiest identified by running the standard configtest.php.

I would greatly appreciate an updated installation guide for this fork, if anyone wanted to contribute.

# maia_mailguard_1.05
