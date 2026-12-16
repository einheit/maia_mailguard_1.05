Maia Mailguard is a sophisticated system designed not only to deliver and route your e-mail, but to scan it for viruses and filter out unwanted UBE (Unsolicited Bulk E-mail), coloquially known as "spam". 

Maia Mailguard allows you to control the way the mail server processes your mail. A per-user web portal allows review of cached messages, and setting of protection levels, whitelisting and other parameters.

That said, users are not required to use the web interface, and many choose not to, as all messages can be confirmed or reported in daily message digest emails (which are also optional BTW).

Maia Mailguard 1.0.5 has been confirmed working on the following platforms:

* Alma Linux 9,10 ([notes](docs/README-rhel-family.txt))
* Arch 2025.12.01 ([notes](docs/README-arch.txt))
* Centos 10 ([notes](docs/README-rhel-family.txt))
* Debian 11,12,13 ([notes](docs/README-debian.txt))
* Fedora 44,45 ([notes](docs/README-fedora.txt))
* FreeBSD 14 and 15 ([notes](docs/README-freebsd.txt))
* NetBSD 10 and 11 ([notes](docs/README-netbsd.txt))
* OpenBSD 7.9 and 8.0 ([notes](docs/README-openbsd.txt))
* RHEL 9,10 ([notes](docs/README-rhel-family.txt))
* Rocky Linux 9,10 ([notes](docs/README-rhel-family.txt))
* Ubuntu 24.04 ([notes](docs/README-ubuntu.txt))

Each platform's notes say where Maia's files go on that system, which accounts and services it uses, how the web interface is served, and what is particular to it.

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

Maia is flexible and scalable. It can be deployed in a number of configurations - everything in a single container, VM or physical machine, or dividing it up into MTAs, maiad/spamassasin servers, clamav servers, database servers, and web servers.

-- 

The README from the original technion fork is below:

The original license has been replaced with a GPL license with the blessing of the project's original creator. See license.txt for further information.

This fork brings the project in line with current deployments and technology, such as newer versions of PHP.

Some features are known to be untested and probably broken, such as authentication mechanisms other than "internal".

There are some new requirements on PHP modules, these are easiest identified by running the standard configtest.php.

I would greatly appreciate an updated installation guide for this fork, if anyone wanted to contribute.

# maia_mailguard_1.05
