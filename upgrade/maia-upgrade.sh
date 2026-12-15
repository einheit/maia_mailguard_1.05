#!/bin/sh
# maia-upgrade.sh: upgrades the Maia Mailguard 1.05 install on this host to
# the version in this source tree. See docs/upgrade.txt.
#
# The installers run it when they find Maia installed already, instead of
# installing over it. It can also be run by itself, as root, from the top of
# the source tree:
#
#   sh upgrade/maia-upgrade.sh              upgrade, after asking
#   sh upgrade/maia-upgrade.sh --installed  only say whether Maia is installed
#                                           here: exit 0 if it is, 1 if not
#   sh upgrade/maia-upgrade.sh --find       only show where the files of a Linux
#                                           install from before 1.05 seem to be
#
# What it does, in this order:
#
#   1. finds what this host does for Maia, its roles: scan (maiad), web (a
#      web server serves the web interface), cron (cron runs the scripts),
#      and mx (Postfix hands mail to maiad; shown only). It shows them, with
#      the database, and each can be corrected (upgrade/roles.sh). A part
#      that is here but not in use is dormant: it is upgraded, not started;
#   2. asks maiadbtool.pl whether the database has the current layout, and
#      if it has not, stops and offers to upgrade it, with a dump first;
#   3. says what it will do, and asks;
#   4. copies everything it replaces to a dated folder in /var/backups, with
#      a rollback.sh that puts it back;
#   5. replaces maiad, the scripts and the web interface's code. The
#      configuration files are never changed: where this version's defaults
#      differ, its version goes beside them as <file>.pkgnew. The mail
#      templates, themes, maiad's service file and Maia's SpamAssassin files
#      are replaced only when they are as Maia shipped them
#      (upgrade/shipped-checksums.txt); one changed on this host is kept,
#      with this version beside it as .pkgnew and the difference saved;
#   6. starts maiad if this host scans mail, checks that it answers, runs
#      configtest.pl and sums up.
#
# Packages are not installed or updated; configtest.pl reports anything this
# version needs that is missing. The daemon account and its home stay as
# they are.
#
# Maia 1.0.4 from the FreeBSD package (security/maia) is upgraded too, with
# more to it: the package is saved and removed, the packages it depends on are
# kept, the packages 1.05 needs are installed, and its files move to the 1.05
# places, with links left at the old ones. See upgrade/freebsd-package.sh.
#
# So is a Linux install from before 1.05, laid out by hand: each of its paths
# is confirmed first (or given in installer.tmpl), the Perl modules this
# version needs are checked, and its files move to the 1.05 places, with
# links left at the old ones; maiad.service takes over from its service. See
# upgrade/linux-legacy.sh.
#
# Unattended (MAIA_INSTALL_UNATTENDED=1): nothing is asked. installer.tmpl
# has to have a line UPGRADE, a line UPGRADE_DB too when the database
# layout needs upgrading, and a line UPGRADE_PACKAGE too for the FreeBSD
# package; without them the upgrade stops having changed nothing. A line
# ROLES= corrects the roles found, and a line OLD_WEB=move moves an unused
# web interface from before 1.05 to the backup folder.
set -u

OS=$(uname | tr '[:upper:]' '[:lower:]')
if [ ! -f "${OS}/scripts/installer-lib.sh" ] || [ ! -f upgrade/shipped-checksums.txt ]; then
    echo "Run this from the top of the Maia source tree." >&2
    exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

# Where a 1.05 install has its files, and where they come from in the tree.
case "$OS" in
linux)
    conf_dir=/etc/maia
    scripts_dir=/var/lib/maia/scripts
    templates_dir=/var/lib/maia/templates
    web_dir=/var/www/html/maia
    service_src=linux/extras/maiad.service
    service_file=/etc/systemd/system/maiad.service
    sa_dir=/etc/mail/spamassassin
    maiad_src=linux/maiad
    # maiad's place before it moved to /usr/local/sbin; now a link there
    maiad_old=/var/lib/maia/maiad
    cfg_tpl=linux/cfg_tpl
    ;;
freebsd)
    conf_dir=/usr/local/etc/maia-mailguard
    scripts_dir=/usr/local/share/maia-mailguard/scripts
    templates_dir=/usr/local/etc/maia-mailguard/templates
    web_dir=/usr/local/www/maia-mailguard
    service_src=freebsd/etc/maiad.rc
    service_file=/usr/local/etc/rc.d/maiad
    sa_dir=/usr/local/etc/mail/spamassassin
    maiad_src=freebsd/sbin/maiad
    maiad_old=
    cfg_tpl=freebsd/cfg_template
    ;;
*)
    fail "no upgrade for $OS"
    exit 1
    ;;
esac
maiad_bin=/usr/local/sbin/maiad
scripts_src=${OS}/maia_scripts

# A web interface's config.php from before 1.05, which connects to the
# database with a PEAR DB string ("mysql://user:password@...") in
# $maia_sql_dsn, where 1.05's has a PDO one ("mysql:host=...")
legacy_web_config() {
    grep -E "^[[:space:]]*[\$]maia_sql_dsn[[:space:]]*=[[:space:]]*['\"][a-z0-9]+://" "$1" >/dev/null 2>&1
}

# What this host has.
has_scanner=0; has_web=0; has_scripts=0
if [ -f "$conf_dir/maiad.conf" ] && { [ -e "$maiad_bin" ] || { [ -n "$maiad_old" ] && [ -e "$maiad_old" ]; }; }; then
    has_scanner=1
fi
# (a config.php from before 1.05 is left as it is: the web interface's
# code would not work with it)
web_left=
if [ -f "$web_dir/config.php" ]; then
    if legacy_web_config "$web_dir/config.php"; then web_left=$web_dir; else has_web=1; fi
fi
[ -d "$scripts_dir" ] && [ -f "$conf_dir/maia.conf" ] && has_scripts=1

# Maia 1.0.4 from the FreeBSD package (security/maia) keeps its files
# elsewhere: upgrade/freebsd-package.sh. old_layout: its configuration
# folder is there (not the link an upgrade leaves).
old_package=0; old_layout=0
if [ "$OS" = freebsd ]; then
    # (pkg -N: without asking to install pkg itself on a system that lacks it)
    if pkg -N >/dev/null 2>&1 && pkg info -e maia; then
        old_package=1
    fi
    if [ -f /usr/local/etc/maia/maiad.conf ] && [ ! -L /usr/local/etc/maia ]; then
        old_layout=1
    fi
fi

# A Linux install from before 1.05: upgrade/linux-legacy.sh
legacy=0
if [ "$OS" = linux ]; then
    . ./upgrade/linux-legacy.sh
    if [ $((has_scanner + has_scripts)) = 0 ] && legacy_present; then
        legacy=1
    fi
fi

installed=0
[ $((has_scanner + has_web + has_scripts + old_package + old_layout + legacy)) -gt 0 ] && installed=1

if [ "${1:-}" = --installed ]; then
    [ "$installed" = 1 ]
    exit $?
fi

# ---------------------------------------------------------------- helpers

# A file's owner and mode, to give the file that replaces it.
if [ "$OS" = freebsd ]; then
    owner_of() { stat -f '%u:%g' "$1"; }
    mode_of()  { stat -f '%Lp' "$1"; }
    user_of()  { stat -f '%Su' "$1"; }
else
    owner_of() { stat -c '%u:%g' "$1"; }
    mode_of()  { stat -c '%a' "$1"; }
    user_of()  { stat -c '%U' "$1"; }
fi
sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d ' ' -f 1
    else
        sha256 -q "$1"
    fi
}
# confirm QUESTION: ask, and succeed on an answer starting with y or Y.
confirm() {
    ask "$1"
    read -r answer || answer=
    case "$answer" in [yY]*) return 0 ;; *) return 1 ;; esac
}
in_tmpl() { [ -f installer.tmpl ] && grep -q "^$1\$" installer.tmpl; }
# setting FILE NAME: a scalar setting in a Perl configuration file.
setting() {
    sed -n "s/^[[:space:]]*\\\$$2[[:space:]]*=[[:space:]]*['\"]\\{0,1\\}\\([^'\";]*\\)['\"]\\{0,1\\}[[:space:]]*;.*/\\1/p" "$1" | tail -n 1
}
# Is maiad running? Is it running now that it was started?
maiad_running() {
    if [ "$OS" = freebsd ]; then
        service maiad onestatus >/dev/null 2>&1
    else
        systemctl -q is-active maiad 2>/dev/null
    fi
}
maiad_stop() {
    if [ "$OS" = freebsd ]; then service maiad onestop; else systemctl stop maiad; fi
}
# Is maiad set to start at boot?
maiad_enabled() {
    if [ "$OS" = freebsd ]; then
        service maiad enabled >/dev/null 2>&1
    else
        systemctl -q is-enabled maiad 2>/dev/null
    fi
}
maiad_start() {
    if [ "$OS" = freebsd ]; then service maiad onestart; else systemctl start maiad; fi
}
# start_again: the daemon stopped for the upgrade starts again, when the
# upgrade stops before replacing it
start_again() {
    [ "$has_scanner" = 1 ] && [ "$scan_running" = 1 ] || return 0
    if [ "$from_legacy" = 1 ] && [ -n "$lg_service" ]; then
        systemctl start "$lg_service"
    elif [ "$from_legacy" = 1 ]; then
        "$lg_maiad" -c "$lg_maiad_conf"
    else
        maiad_start
    fi
}
# maiad_set_boot YES|NO: whether maiad starts at boot. On FreeBSD it is set
# in /etc/rc.conf, and what that said is kept for rollback.sh.
rc_conf_before=; enable_change=
maiad_set_boot() {
    make_backup
    if [ "$OS" = freebsd ]; then
        rc_conf_before=$(sysrc -f /etc/rc.conf -n maiad_enable 2>/dev/null)
        sysrc -f /etc/rc.conf maiad_enable="$1" >/dev/null
    elif [ "$1" = YES ]; then
        systemctl -q enable maiad
    else
        systemctl -q disable maiad
    fi
    if [ "$1" = YES ] && maiad_enabled; then
        ok "maiad is set to start at boot"
    elif [ "$1" = NO ] && ! maiad_enabled; then
        ok "maiad is no longer set to start at boot"
    else
        warn "maiad's start at boot could not be set to $1: another rc.conf file may set maiad_enable"
        return 1
    fi
}
# maiad_answers PORT: maiad greets on its port within 90 seconds.
maiad_answers() {
    perl -MIO::Socket::INET -e '
        my ($port) = @ARGV;
        for (1 .. 90) {
            my $s = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $port, Timeout => 5);
            if ($s) {
                my $greeting = <$s>;
                print $s "QUIT\r\n";
                exit 0 if defined $greeting && $greeting =~ /^220/;
            }
            sleep 1;
        }
        exit 1;' "$1"
}

# Everything an upgrade changes is recorded in the backup folder, made when
# the first change is: the files replaced (copied under files/), the files
# that are new, and the .pkgnew files and the differences saved for them.
backup=/var/backups/maia-upgrade-$(date +%Y%m%d-%H%M%S)
backup_made=0
make_backup() {
    [ "$backup_made" = 1 ] && return 0
    mkdir -p "$backup/files" "$backup/diffs" || { fail "could not make $backup"; exit 1; }
    chmod 700 "$backup"
    : >"$backup/replaced.txt"; : >"$backup/new.txt"; : >"$backup/kept.txt"
    backup_made=1
}
# keep_copy FILE: copy FILE, as it is, to the backup folder.
keep_copy() {
    make_backup
    mkdir -p "$backup/files$(dirname "$1")"
    cp -Pp "$1" "$backup/files$1"
}
# make_dirs DIR: makes DIR and any folder above it that is missing, each with
# the owner and mode of the one it is in, and records them as new.
make_dirs() {
    [ -d "$1" ] && return 0
    make_dirs "$(dirname "$1")"
    mkdir "$1" && chown "$(owner_of "$(dirname "$1")")" "$1" && chmod "$(mode_of "$(dirname "$1")")" "$1"
    echo "$1" >>"$backup/new.txt"
}
# put SOURCE TARGET: TARGET gets SOURCE's content. An existing TARGET keeps its
# owner and mode; a new one gets the owner of its folder and SOURCE's mode.
put() {
    if [ -e "$2" ] && [ ! -L "$2" ]; then
        _owner=$(owner_of "$2"); _mode=$(mode_of "$2")
    else
        _dir=$(dirname "$2")
        make_dirs "$_dir"
        _owner=$(owner_of "$_dir"); _mode=$(mode_of "$1")
    fi
    cp "$1" "$2.maia-upgrade.$$" && chown "$_owner" "$2.maia-upgrade.$$" \
        && chmod "$_mode" "$2.maia-upgrade.$$" && mv -f "$2.maia-upgrade.$$" "$2"
}
count_replaced=0; count_new=0; count_kept=0; count_pkgnew=0
# program SOURCE TARGET: code; replaced when it differs.
program() {
    if [ ! -e "$2" ]; then
        make_backup
        put "$1" "$2" && echo "$2" >>"$backup/new.txt"
        count_new=$((count_new + 1))
    elif ! cmp -s "$1" "$2"; then
        keep_copy "$2"
        put "$1" "$2" && echo "$2" >>"$backup/replaced.txt"
        count_replaced=$((count_replaced + 1))
    fi
}
# pkgnew SOURCE TARGET: TARGET is kept; SOURCE goes beside it as TARGET.pkgnew,
# unless that is there already, and the difference is saved.
pkgnew() {
    if [ -f "$2.pkgnew" ] && cmp -s "$1" "$2.pkgnew"; then
        echo "$2" >>"$tmp/pending"
        return 0
    fi
    make_backup
    [ -e "$2.pkgnew" ] && keep_copy "$2.pkgnew" && echo "$2.pkgnew" >>"$backup/replaced.txt"
    [ -e "$2.pkgnew" ] || echo "$2.pkgnew" >>"$backup/new.txt"
    _owner=$(owner_of "$2"); _mode=$(mode_of "$2")
    cp "$1" "$2.pkgnew" && chown "$_owner" "$2.pkgnew" && chmod "$_mode" "$2.pkgnew"
    mkdir -p "$backup/diffs$(dirname "$2")"
    diff -u "$2" "$2.pkgnew" >"$backup/diffs$2.diff"
    echo "$2" >>"$backup/kept.txt"
    count_pkgnew=$((count_pkgnew + 1))
}
# shipped SOURCE TARGET TREEPATH: replaced only when it is a version Maia
# shipped as TREEPATH; one changed on this host is kept, with a .pkgnew.
shipped() {
    if [ ! -e "$2" ] || cmp -s "$1" "$2"; then
        program "$1" "$2"
    elif grep -q "^$(sha256_of "$2") $3\$" upgrade/shipped-checksums.txt; then
        program "$1" "$2"
    else
        pkgnew "$1" "$2"
        count_kept=$((count_kept + 1))
    fi
}
# config TEMPLATE TARGET: this version of a configuration file, made for this
# host, goes beside it as .pkgnew where it differs.
config() {
    [ -f "$2" ] || return 0
    perl upgrade/merge-site-settings.pl "$1" "$2" >"$tmp/config" || return 1
    cmp -s "$tmp/config" "$2" || pkgnew "$tmp/config" "$2"
}

# rollback_start: how rollback.sh starts what ran before the upgrade, and
# sets it to start at boot as it was
rollback_start() {
    if [ "${from_legacy:-0}" = 1 ] && [ "$has_scanner" = 1 ]; then
        echo 'systemctl disable maiad.service 2>/dev/null'
        if [ -n "$lg_service" ] && [ "$lg_service" != maiad.service ]; then
            [ "$scan_enabled" = 1 ] && echo "systemctl enable $lg_service"
            [ "$was_running" = 1 ] && echo "systemctl start $lg_service"
        elif [ -n "$lg_service" ]; then
            [ "$scan_enabled" = 1 ] && echo 'systemctl enable maiad.service'
            [ "$was_running" = 1 ] && echo 'systemctl start maiad.service'
        elif [ "$scan_running" = 1 ]; then
            echo "$lg_maiad -c $lg_maiad_conf"
        fi
        return 0
    fi
    case "$enable_change$OS" in
    enablelinux)   echo 'systemctl disable maiad' ;;
    disablelinux)  echo 'systemctl enable maiad' ;;
    *freebsd)
        if [ -n "$enable_change" ] && [ -n "$rc_conf_before" ]; then
            echo "sysrc -f /etc/rc.conf maiad_enable=$rc_conf_before"
        elif [ -n "$enable_change" ]; then
            echo 'sysrc -f /etc/rc.conf -x maiad_enable'
        fi
        ;;
    esac
    if [ "$was_running" = 1 ]; then
        [ "$OS" = freebsd ] && echo 'service maiad onestart' || echo 'systemctl start maiad'
    fi
    return 0
}

# write_rollback: the backup folder's rollback.sh, which removes what the
# upgrade added, puts back what it replaced, and the maia package if it was
# removed, and restarts maiad.
write_rollback() {
    cat >"$backup/rollback.sh" <<ROLLBACK
#!/bin/sh
# Puts back what maia-upgrade.sh replaced on $(date '+%Y-%m-%d %H:%M'), and
# removes what it added. Run as root. The database is not touched: to undo a
# layout upgrade, restore the dump in this folder, if one was made.
cd "\$(dirname "\$0")" || exit 1
$( [ "$OS" = freebsd ] && echo 'service maiad onestop 2>/dev/null' || echo 'systemctl stop maiad 2>/dev/null' )
while read -r f; do
    if [ -d "\$f" ] && [ ! -L "\$f" ]; then rm -rf "\$f"; else rm -f "\$f"; fi
done <new.txt
[ -f moved.txt ] && while read -r f; do
    if [ -e "\$f" ]; then
        echo "\$f is there again: what the upgrade moved from it is left in moved\$f"
    else
        mkdir -p "\$(dirname "\$f")" && mv "moved\$f" "\$f"
    fi
done <moved.txt
( cd files && find . -type f -o -type l ) | sed 's|^\\./|/|' | while read -r f; do
    rm -f "\$f"
    mkdir -p "\$(dirname "\$f")"
    cp -Pp "files\$f" "\$f"
done
for p in maia-*.pkg; do
    [ -f "\$p" ] && pkg add -M "\$p"
done
$( [ "$OS" = linux ] && [ "$has_scanner" = 1 ] && echo 'systemctl daemon-reload' )
$( rollback_start )
echo "put back what the upgrade replaced"
ROLLBACK
    chmod 700 "$backup/rollback.sh"
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

# --find: what the upgrade would take a Linux install from before 1.05 to
# be, before asking
if [ "${1:-}" = --find ]; then
    [ "$legacy" = 1 ] || { echo "no Linux install from before 1.05 here" >&2; exit 1; }
    legacy_find
    for k in maiad maiad_conf maia_conf scripts templates service web; do
        echo "$k=$(legacy_get "$k")"
    done
    exit 0
fi

# ------------------------------------------------------------ 1. what is here

stage "Maia Mailguard is installed on this host already"
if [ "$(id -u)" != 0 ]; then
    fail "the upgrade has to run as root"
    exit 1
fi

# Maia 1.0.4 from the FreeBSD package
from_package=0
if [ "$old_package" = 1 ]; then
    if [ $((has_scanner + has_web + has_scripts)) -gt 0 ]; then
        fail "This host has both the maia package and Maia 1.05 ($conf_dir, $web_dir)."
        fail "Remove the one not in use by hand first: nothing was changed."
        exit 1
    fi
    . ./upgrade/freebsd-package.sh
    from_package=1
    package_find
    echo "This is $(pkg query '%n-%v (%o)' maia), from the FreeBSD package."
elif [ "$old_layout" = 1 ]; then
    fail "/usr/local/etc/maia has Maia 1.0.4's configuration, but the maia package is not"
    fail "installed: this upgrade only upgrades 1.0.4 from the package. Nothing was changed."
    exit 1
fi

# A Linux install from before 1.05: where its files are, confirmed
from_legacy=0
if [ "$legacy" = 1 ]; then
    from_legacy=1
    echo "Its files are laid out as before 1.05 (Maia 1.0.x or 1.04x)."
    if [ "$UNATTENDED" = 1 ] && ! in_tmpl UPGRADE; then
        fail "unattended install, and installer.tmpl has no line UPGRADE: nothing was changed"
        fail "add a line UPGRADE, and the LEGACY_ paths, to installer.tmpl (see docs/upgrade.txt)"
        exit 1
    fi
    legacy_find
    legacy_confirm
    [ -n "$lg_web" ] && web_left=$lg_web
    lg_user=; lg_group=; lg_pid=; lg_running_pid=
    [ -n "$lg_maiad_conf" ] && legacy_daemon_settings
fi

daemon_user=
if [ "$from_legacy" = 1 ]; then
    daemon_user=$lg_user
    [ -z "$daemon_user" ] && [ -n "$lg_scripts" ] && daemon_user=$(user_of "$lg_scripts")
elif [ "$from_package" = 1 ]; then
    daemon_user=$(setting "$pkg_old_conf/maiad.conf" daemon_user)
elif [ "$has_scanner" = 1 ]; then
    daemon_user=$(setting "$conf_dir/maiad.conf" daemon_user)
fi
if [ -z "$daemon_user" ] && [ "$has_scripts" = 1 ]; then
    daemon_user=$(user_of "$scripts_dir")
fi

# What this host does for Maia: upgrade/roles.sh
. ./upgrade/roles.sh
if [ "$from_package" = 1 ]; then
    scan_conf=$pkg_old_conf/maiad.conf; scripts_here=$pkg_old_share/scripts
    web_here=; [ -d "$pkg_old_web" ] && web_here=$pkg_old_web
    db_file=$pkg_old_conf/maia.conf
elif [ "$from_legacy" = 1 ]; then
    scan_conf=$lg_maiad_conf; scripts_here=$lg_scripts; web_here=$lg_web
    db_file=$lg_maia_conf
else
    scan_conf=$conf_dir/maiad.conf; scripts_here=$scripts_dir
    web_here=; [ "$has_web" = 1 ] && web_here=$web_dir
    [ -n "$web_left" ] && web_here=$web_left
    db_file=$conf_dir/maia.conf
fi
for f in "$db_file" "$scan_conf" "${web_here:+$web_here/config.php}"; do
    [ -n "$f" ] && [ -f "$f" ] && { db_file=$f; break; }
done
roles_find
roles_confirm

if [ "$UNATTENDED" = 1 ] && ! in_tmpl UPGRADE; then
    fail "unattended install, and installer.tmpl has no line UPGRADE: nothing was changed"
    fail "add a line UPGRADE to installer.tmpl to upgrade this install (see docs/upgrade.txt)"
    exit 1
fi
if [ "$UNATTENDED" = 1 ] && [ "$from_package" = 1 ] && ! in_tmpl UPGRADE_PACKAGE; then
    fail "unattended install, and installer.tmpl has no line UPGRADE_PACKAGE: nothing was changed"
    fail "upgrading Maia from the FreeBSD package removes the package: add a line"
    fail "UPGRADE_PACKAGE to installer.tmpl for that (see docs/upgrade.txt)"
    exit 1
fi

if [ "$from_package" = 1 ]; then
    if [ "$role_web" = 1 ]; then
        fail "Its web interface, $pkg_old_web, is in use here: upgrading the 1.0.4 web"
        fail "interface is not done by this upgrade (its config.php differs from 1.05's)."
        fail "Nothing was changed. See docs/upgrade.txt."
        exit 1
    fi
    if [ "$role_scan" = 0 ] && [ "$role_cron" = 0 ]; then
        fail "It is not in use here: maiad is not set to start, and cron does not run its"
        fail "scripts. Nothing was changed; remove the package with pkg delete maia if it"
        fail "is not wanted, or give this host its roles (see docs/upgrade.txt)."
        exit 1
    fi
fi

[ "$from_legacy" = 1 ] && legacy_check_modules

# A web interface from before 1.05: one in use is left as it is (its code
# would not work with 1.05's); an unused one is left, or moved to the backup
# folder
old_web=
if [ -n "$web_left" ]; then
    old_web=leave
    if [ "$role_web" = 0 ]; then
        echo
        warn "The web interface in $web_left is from before 1.05, and no web server here serves it."
        echo "It is old code, with the database password in its config.php, in a folder a"
        echo "web server could serve. It can be left where it is, or moved to the backup"
        echo "folder, where rollback.sh would put it back from."
        if [ "$UNATTENDED" = 1 ]; then
            in_tmpl OLD_WEB=move && old_web=move
        else
            ask "Leave it where it is (Enter), or move it to the backup folder (m)?"
            read -r answer || answer=
            case "$answer" in [mM]*) old_web=move ;; esac
        fi
    fi
fi

# ------------------------------------------------- 2. the database's layout

upgrade_db=0; dump=0; dump_tool=
# maiadbtool.pl of this version, and the maia.conf it reads; for the package,
# a copy reading the package's, which is where it is until the upgrade
db_conf=$conf_dir/maia.conf
dbtool=$scripts_src/maiadbtool.pl
if [ "$from_package" = 1 ]; then
    db_conf=$pkg_old_conf/maia.conf
elif [ "$from_legacy" = 1 ]; then
    db_conf=$lg_maia_conf
fi
if [ "$from_package" = 1 ] || [ "$from_legacy" = 1 ]; then
    dbtool=$tmp/maiadbtool.pl
    sed "s|$conf_dir/maia.conf|$db_conf|g" "$scripts_src/maiadbtool.pl" >"$dbtool"
fi
if [ -f "$db_conf" ] && [ -f "$dbtool" ]; then
    stage "Checking the database's layout"
    perl "$dbtool" --check-layout >"$tmp/layout" 2>&1
    layout=$?
    sed 's/^/  /' "$tmp/layout"
    # 2 is the answer "can be upgraded" only with the report of what that
    # takes: perl itself exits 2 when a module cannot be loaded
    if [ "$layout" = 2 ] && ! grep -q 'upgrade-layout would make these changes' "$tmp/layout"; then
        layout=1
    fi
    case "$layout" in
    0)
        ok "the database has the current layout"
        ;;
    2)
        warn "The database's layout has to be upgraded for this version: above is what that takes."
        echo "The layout upgrade (maiadbtool.pl --upgrade-layout) changes the database every"
        echo "host using it shares. Stop maiad, the web interface and the Maia scripts on the"
        echo "other hosts first, and upgrade them to this version too."
        if [ "$UNATTENDED" = 1 ]; then
            if ! in_tmpl UPGRADE_DB; then
                fail "unattended install, and installer.tmpl has no line UPGRADE_DB: nothing was changed"
                exit 1
            fi
        elif ! confirm "Upgrade the database's layout as part of this upgrade? (y/N)"; then
            fail "the database's layout is not upgraded, so neither is anything else: nothing was changed"
            exit 1
        fi
        upgrade_db=1
        # a dump first, if this host has the program for it
        driver=$(perl -e 'our $dsn; do $ARGV[0]; print $dsn =~ /^dbi:(\w+):/i ? lc($1) : ""' "$db_conf")
        case "$driver" in
        mysql|mariadb) for t in mariadb-dump mysqldump; do command -v "$t" >/dev/null 2>&1 && { dump_tool=$t; break; }; done ;;
        pg) command -v pg_dump >/dev/null 2>&1 && dump_tool=pg_dump ;;
        esac
        if [ -n "$dump_tool" ]; then
            dump=1
            if [ "$UNATTENDED" != 1 ]; then
                ask "Save a dump of the database, made with $dump_tool, in the backup folder first? (Y/n)"
                read -r answer || answer=
                case "$answer" in [nN]*) dump=0 ;; esac
            fi
        else
            warn "There is no ${driver:-database} dump program on this host: back the database up another way before going on."
        fi
        ;;
    *)
        if ! grep -q -i 'layout' "$tmp/layout" || grep -q 'FATAL ERROR' "$tmp/layout"; then
            fail "maiadbtool.pl could not check the database (above): nothing was changed."
        else
            fail "The database's layout can not be upgraded to this version's (above): nothing was changed."
        fi
        exit 1
        ;;
    esac
fi

# --------------------------------------------------- 3. what will be done

stage "What the upgrade does"
[ "$from_package" = 1 ] && package_announce && echo
[ "$from_legacy" = 1 ] && legacy_announce && echo
echo "Maia on this host is upgraded to the version in this source tree:"
if [ "$has_scanner" = 1 ]; then
    if [ "$role_scan" = 1 ]; then
        if [ "$scan_running" = 1 ]; then
            echo "  - maiad is stopped, replaced, and started again"
        else
            echo "  - maiad is replaced, and started (it is not running now)"
        fi
        [ "$scan_enabled" = 0 ] && echo "    It is set to start at boot, as this host scans mail."
    elif [ "$scan_enabled$scan_running" != 00 ]; then
        echo "  - maiad is stopped and replaced, and not started again: this host does"
        echo "    not scan mail.$( [ "$scan_enabled" = 1 ] && echo ' It is no longer set to start at boot.')"
    else
        echo "  - maiad is replaced, but not started: it is dormant"
    fi
fi
[ "$has_scripts" = 1 ] && echo "  - the scripts in $scripts_dir are replaced$( [ "$role_cron" = 0 ] && echo ' (dormant: cron does not run them)')"
[ "$has_web" = 1 ] && echo "  - the web interface's code in $web_dir is replaced$( [ "$role_web" = 0 ] && echo ' (dormant)')"
if [ "$old_web" = move ]; then
    echo "  - the web interface from before 1.05, $web_left, is moved to the backup folder"
elif [ -n "$old_web" ]; then
    echo "  - the web interface from before 1.05, $web_left, is left as it is"
fi
echo "  - configuration files are not changed: where this version's defaults differ,"
echo "    its version goes beside them as <file>.pkgnew"
echo "  - mail templates, themes, maiad's service file and Maia's SpamAssassin files are"
echo "    replaced only where they are as Maia shipped them; changed ones are kept, with"
echo "    this version beside them as .pkgnew"
if [ "$upgrade_db" = 1 ]; then
    [ "$dump" = 1 ] && echo "  - the database is dumped with $dump_tool, and its layout is upgraded" \
        || echo "  - the database's layout is upgraded"
fi
echo "  - whatever is replaced is copied first to $backup,"
echo "    where rollback.sh puts it back"
[ -n "$daemon_user" ] && echo "  - the daemon account $daemon_user and its home stay as they are"
if [ "$from_package" = 1 ]; then
    echo "configtest.pl, at the end, reports anything this version needs that is missing."
else
    echo "Packages are not installed or updated: configtest.pl, at the end, reports anything"
    echo "this version needs that is missing."
fi
if [ "$UNATTENDED" != 1 ] && ! confirm "Upgrade now? (y/N)"; then
    fail "nothing was changed"
    exit 1
fi

# ----------------------------------------------------------------- 4. do it

# the packages 1.05 needs, while the old maiad still runs
if [ "$from_package" = 1 ]; then
    . "./${OS}/scripts/scanner-packages.sh"
    install_scanner_packages
fi

# maiad is stopped while it is replaced. Afterwards it is started if this
# host scans mail (role_scan); was_running says whether it did before (it ran,
# or was set to start at boot), for rollback.sh.
was_running=$found_scan
if [ "$has_scanner" = 1 ] && [ "$scan_running" = 1 ]; then
    if [ "$from_legacy" = 1 ] && [ -n "$lg_service" ]; then
        stage "Stopping $lg_service"
        systemctl stop "$lg_service" || warn "$lg_service did not stop cleanly"
    elif [ "$from_legacy" = 1 ]; then
        stage "Stopping the daemon (pid $lg_running_pid)"
        kill "$lg_running_pid"
        for _ in $(seq 1 60); do kill -0 "$lg_running_pid" 2>/dev/null || break; sleep 1; done
        kill -0 "$lg_running_pid" 2>/dev/null && warn "the daemon (pid $lg_running_pid) did not stop"
    else
        stage "Stopping maiad"
        maiad_stop || warn "maiad did not stop cleanly"
    fi
fi

if [ "$upgrade_db" = 1 ]; then
    make_backup
    if [ "$dump" = 1 ]; then
        stage "Dumping the database"
        perl -e '
            our ($dsn, $username, $password); do $ARGV[0];
            my ($driver, $rest) = $dsn =~ /^dbi:(\w+):(.*)$/i;
            my %a;
            if ($rest =~ /=/) {
                %a = map { /^([^=]+)=(.*)$/ ? (lc($1), $2) : () } split(/;/, $rest);
                $a{database} //= $a{dbname} // $a{db};
            } else {
                @a{qw(database host port)} = split(/:/, $rest);
            }
            # the values for the dump program, for the shell to read
            for (["db", $a{database}], ["host", $a{host}], ["port", $a{port}],
                 ["user", $username], ["pass", $password]) {
                (my $v = $_->[1] // "") =~ s/\x27/\x27\\\x27\x27/g;
                print "db_$_->[0]=\x27$v\x27\n";
            }' "$db_conf" >"$tmp/db"
        . "$tmp/db"
        case "$dump_tool" in
        pg_dump)
            PGPASSWORD=$db_pass pg_dump -Fc ${db_host:+-h "$db_host"} ${db_port:+-p "$db_port"} \
                ${db_user:+-U "$db_user"} -f "$backup/database.pgdump" "$db_db"
            ;;
        *)
            MYSQL_PWD=$db_pass "$dump_tool" --single-transaction ${db_host:+-h "$db_host"} \
                ${db_port:+-P "$db_port"} ${db_user:+-u "$db_user"} "$db_db" >"$backup/database.sql"
            ;;
        esac
        status=$?
        chmod 600 "$backup"/database.* 2>/dev/null
        if [ "$status" != 0 ]; then
            fail "the dump failed (status $status): the database is left as it is"
            start_again
            exit 1
        fi
        ok "dumped the database to $(ls "$backup"/database.*)"
    fi
    stage "Upgrading the database's layout"
    if perl "$dbtool" --upgrade-layout; then
        ok "the database has the current layout"
    else
        fail "the layout upgrade stopped: see above. maiad, the scripts and the web interface were not changed."
        start_again
        exit 1
    fi
fi

[ "$from_legacy" = 1 ] && legacy_move

if [ "$old_web" = move ]; then
    make_backup
    stage "Moving the web interface from before 1.05 to the backup folder"
    mkdir -p "$backup/moved$(dirname "$web_left")"
    if mv "$web_left" "$backup/moved$web_left"; then
        echo "$web_left" >>"$backup/moved.txt"
        ok "$web_left is now $backup/moved$web_left"
    else
        warn "$web_left could not be moved: it is left where it is"
        old_web=leave
    fi
fi

if [ "$from_package" = 1 ] && ! package_remove; then
    if pkg info -e maia; then
        fail "the package is still installed, and Maia is as it was"
        start_again
    else
        fail "the upgrade stopped half way: sh $backup/rollback.sh puts $pkg_label back"
        write_rollback
    fi
    exit 1
fi

if [ "$has_scanner" = 1 ]; then
    stage "Upgrading maiad"
    program "$maiad_src" "$maiad_bin"
    # an install from before maiad moved to /usr/local/sbin has the program
    # itself there; it becomes a link, as on a new install
    if [ -n "$maiad_old" ] && [ -f "$maiad_old" ] && [ ! -L "$maiad_old" ]; then
        keep_copy "$maiad_old"
        rm -f "$maiad_old" && ln -s "$maiad_bin" "$maiad_old"
        echo "$maiad_old" >>"$backup/replaced.txt"
        count_replaced=$((count_replaced + 1))
        ok "maiad is now in $maiad_bin; $maiad_old is a link to it"
    fi
    shipped "$service_src" "$service_file" "$service_src"
    # Maia's SpamAssassin files, where the host has them
    for f in files/clamav.cf files/sanesecurity.cf; do
        [ -f "$sa_dir/$(basename "$f")" ] && shipped "$f" "$sa_dir/$(basename "$f")" "$f"
    done
    [ "$OS" = linux ] && [ -e /usr/local/bin/check-maia-ports.sh ] \
        && program linux/extras/check-maia-ports.sh /usr/local/bin/check-maia-ports.sh
    config "$cfg_tpl/maiad.conf.tmpl" "$conf_dir/maiad.conf"
fi

if [ "$has_scripts" = 1 ]; then
    stage "Upgrading the scripts and the mail templates"
    for f in "$scripts_src"/*; do
        [ -f "$f" ] && program "$f" "$scripts_dir/$(basename "$f")"
    done
    for f in maia_templates/*; do
        [ -f "$f" ] && shipped "$f" "$templates_dir/$(basename "$f")" "$f"
    done
    config "$cfg_tpl/maia.conf.tmpl" "$conf_dir/maia.conf"
fi

if [ "$has_web" = 1 ]; then
    stage "Upgrading the web interface"
    ( cd php && find . -type f ) | sed 's|^\./||' | sort >"$tmp/web"
    while read -r f; do
        case "$f" in
        themes/*) shipped "php/$f" "$web_dir/$f" "php/$f" ;;
        *)        program "php/$f" "$web_dir/$f" ;;
        esac
    done <"$tmp/web"
    # a theme new in this version gets the folder Smarty compiles it in,
    # like the others; what the others have compiled is cleared
    compiled=$(ls -d "$web_dir"/themes/*/compiled 2>/dev/null | head -n 1)
    for theme in "$web_dir"/themes/*/; do
        theme=${theme%/}
        if [ ! -d "$theme/compiled" ] && [ -n "$compiled" ]; then
            mkdir "$theme/compiled" && chown "$(owner_of "$compiled")" "$theme/compiled" \
                && chmod "$(mode_of "$compiled")" "$theme/compiled"
            make_backup; echo "$theme/compiled" >>"$backup/new.txt"
        fi
        [ -d "$theme/compiled" ] && find "$theme/compiled" -type f -delete
    done
    config "$cfg_tpl/config.php.tmpl" "$web_dir/config.php"
    # files of the web interface this version does not have
    ( cd "$web_dir" && find . -type f -name '*.php' ) | sed 's|^\./||' | sort >"$tmp/web-here"
    comm -23 "$tmp/web-here" "$tmp/web" | grep -v -x -e config.php -e '.*\.pkgnew' >"$tmp/web-extra"
fi

[ "$from_legacy" = 1 ] && legacy_service

if [ "$has_scanner" = 1 ] && [ "$OS" = linux ] \
        && grep -q -x "$service_file" "$backup/replaced.txt" "$backup/new.txt" 2>/dev/null; then
    systemctl daemon-reload
fi

# whether maiad starts at boot follows the scan role (legacy_service has
# done it for an install from before 1.05)
if [ "$has_scanner" = 1 ] && [ "$from_legacy" = 0 ]; then
    if [ "$role_scan" = 1 ] && [ "$scan_enabled" = 0 ]; then
        maiad_set_boot YES && enable_change=enable
    elif [ "$role_scan" = 0 ] && [ "$scan_enabled" = 1 ]; then
        maiad_set_boot NO && enable_change=disable
    fi
fi

# --------------------------------------------------- 5. start and check

if [ "$has_scanner" = 1 ] && [ "$role_scan" = 1 ]; then
    stage "Starting maiad"
    maiad_start || fail "maiad did not start"
fi

answers=
if [ "$has_scanner" = 1 ] && [ "$role_scan" = 1 ]; then
    port=$(setting "$conf_dir/maiad.conf" inet_socket_port)
    if maiad_answers "${port:-10024}"; then
        answers=ok
        ok "maiad answers on port ${port:-10024}"
    else
        answers=no
        fail "maiad does not answer on port ${port:-10024}"
    fi
fi

# From the package or a layout from before 1.05, a maiad that does not
# answer on the configuration it had is a reason to go back: unattended at
# once, otherwise if wanted.
if [ "$answers" = no ] && { [ "$from_package" = 1 ] || [ "$from_legacy" = 1 ]; }; then
    write_rollback
    what="the earlier install"
    [ "$from_package" = 1 ] && what=$pkg_label
    back=1
    if [ "$UNATTENDED" != 1 ]; then
        ask "Put $what back now? (Y/n)"
        read -r answer || answer=
        case "$answer" in [nN]*) back=0 ;; esac
    fi
    if [ "$back" = 1 ]; then
        stage "Putting $what back"
        sh "$backup/rollback.sh"
        fail "the upgrade is undone, and $what is back; maiad's log says why it did not answer"
        exit 1
    fi
fi

if [ "$has_scripts" = 1 ] && [ -n "$daemon_user" ]; then
    stage "configtest.pl"
    if [ "$OS" = freebsd ]; then
        su -m "$daemon_user" -c "$scripts_dir/configtest.pl" >"$tmp/configtest" 2>&1
    else
        su -s /bin/sh "$daemon_user" -c "$scripts_dir/configtest.pl" >"$tmp/configtest" 2>&1
    fi
    if grep -q -i -e 'FAILED' -e 'NOT INSTALLED' -e 'not found' "$tmp/configtest"; then
        grep -i -e 'FAILED' -e 'NOT INSTALLED' -e 'not found' -e 'WARN' "$tmp/configtest" | sed 's/^/  /'
        warn "configtest.pl reports the problems above; $scripts_dir/configtest.pl shows all it checks"
    else
        ok "configtest.pl has nothing to complain about"
    fi
fi

# -------------------------------------------------------------- 6. sum up

stage "The upgrade is done"
if [ "$backup_made" = 0 ]; then
    ok "nothing needed changing: this host already has this version"
    if [ -s "$tmp/pending" ]; then
        echo
        warn "These are still waiting for their .pkgnew to be merged in:"
        sed 's/^/  /' "$tmp/pending"
    fi
    [ "$answers" = no ] && exit 1
    exit 0
fi

write_rollback

if [ "$from_legacy" = 1 ]; then
    echo "Maia's files are in the 1.05 places now; links are left at the old ones."
    if [ -n "$lg_service" ] && [ "$lg_service" != maiad.service ] && [ "$has_scanner" = 1 ]; then
        [ "$role_scan" = 1 ] && echo "maiad.service starts maiad; $lg_service is disabled." \
            || echo "$lg_service is disabled, and maiad.service is not enabled."
    fi
fi
if [ "$old_web" = move ]; then
    echo "The web interface from before 1.05 is in $backup/moved$web_left now."
elif [ -n "$web_left" ]; then
    warn "The web interface in $web_left is from before 1.05, and was left as it is."
    echo "To have the 1.05 web interface, install it separately (docs/upgrade.txt)."
fi
[ "$enable_change" = enable ] && echo "maiad is set to start at boot now."
[ "$enable_change" = disable ] && echo "maiad is no longer set to start at boot."
if [ "$from_package" = 1 ]; then
    echo "$pkg_label was removed: it is saved as $(ls "$backup"/maia-*.pkg)."
    echo "The configuration is in $conf_dir; links are left at $pkg_old_conf and $pkg_old_share."
    echo "Maia is updated from now on by running the installer of a newer source tree."
fi
echo "Replaced: $count_replaced files; new: $count_new (listed in $backup)."
if [ -s "$backup/kept.txt" ]; then
    echo
    warn "Kept as they are, with this version beside them as .pkgnew:"
    sed 's/^/  /' "$backup/kept.txt"
    echo "The differences are in $backup/diffs. Merge what you want of the"
    echo ".pkgnew into each file, then delete the .pkgnew."
fi
if [ -s "$tmp/web-extra" ] 2>/dev/null; then
    echo
    warn "These files in $web_dir are not part of this version; they were left there:"
    sed 's/^/  /' "$tmp/web-extra"
fi
[ -f "$backup/database.sql" ] || [ -f "$backup/database.pgdump" ] && echo "The database dump: $(ls "$backup"/database.*)"
echo
echo "To undo the upgrade: sh $backup/rollback.sh"
[ "$answers" = no ] && exit 1
exit 0
