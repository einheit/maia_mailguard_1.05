# requirements.sh: the part of maia-upgrade.sh that finds what this version
# needs that is missing here, and installs it the way this system's
# installer does. See docs/upgrade.txt.
#
# What maiad and the scripts need is what this version's configtest.pl
# reports as required and not installed, or too old. What the web
# interface needs is what this version's admin/configtest.php reports as
# failed, run with PHP's command line on the config.php the web interface
# will have.
#
# The installer's package lines are in linux/packages/<installer>.sh
# (install_scanner_packages, install_web_packages), or on FreeBSD in
# freebsd/scripts/scanner-packages.sh and web-packages.sh. Run by an
# installer, the upgrade uses that installer's (MAIA_INSTALLER, from
# installer-lib.sh); run by itself, the one /etc/os-release names. A system
# without one gets the list of what is missing.

# packages_find: which installer's package lines this system has. Sets
# pk_name (debian-12, freebsd-15, ...), pk_scan and pk_web (1 when its
# install_scanner_packages and install_web_packages are there), and
# pk_why_not (why they are not).
packages_find() {
    pk_name=; pk_scan=0; pk_web=0; pk_why_not=
    PATH=$(pwd)/$OS/scripts:$PATH
    export PATH
    if [ "$OS" = freebsd ]; then
        pk_name=freebsd-$(freebsd-version -u 2>/dev/null | cut -d . -f 1)
        . "./freebsd/scripts/scanner-packages.sh"
        . "./freebsd/scripts/web-packages.sh"
        pk_scan=1; pk_web=1
        # The web packages are PHP 8.3's: on a host with another PHP, pkg
        # would replace it, and what else uses it with it
        _php=$(pkg query -x '%n' '^php[0-9]+$' 2>/dev/null | grep -v -x php83 | head -n 1)
        if [ -n "$_php" ]; then
            pk_web=0
            pk_why_not="PHP here is $_php, and the installer's packages are PHP 8.3's (php83)"
        fi
        return 0
    fi
    if [ "$OS" = openbsd ] || [ "$OS" = netbsd ]; then
        pk_name=$OS
        . "./$OS/scripts/scanner-packages.sh"
        . "./$OS/scripts/web-packages.sh"
        pk_scan=1; pk_web=1
        return 0
    fi
    pk_name=${MAIA_INSTALLER:-}
    if [ -z "$pk_name" ] && [ -f /etc/os-release ]; then
        # (no case inside $( ): OpenBSD's ksh takes a pattern's ")" for the
        # end of the command substitution)
        _id=$( . /etc/os-release; echo "$ID" )
        _ver=$( . /etc/os-release; echo "$VERSION_ID" )
        # as ./install looks: an installer for every release (arch.sh,
        # fedora.sh), else one for this release (debian-13.sh)
        if [ -f "linux/packages/$_id.sh" ]; then pk_name=$_id; else pk_name="$_id-${_ver%%.*}"; fi
    fi
    if [ -n "$pk_name" ] && [ -f "linux/packages/$pk_name.sh" ]; then
        . "./linux/packages/$pk_name.sh"
        command -v install_scanner_packages >/dev/null 2>&1 && pk_scan=1
        command -v install_web_packages >/dev/null 2>&1 && pk_web=1
    else
        pk_why_not="this source tree has no installer for this system (${pk_name:-unknown})"
        pk_name=
    fi
    return 0
}

# packages_refresh: before the first package is installed, the package
# lists are brought up to date where the installer does that first (apt
# update, on Debian and Ubuntu), once
pk_refreshed=0
packages_refresh() {
    [ "$pk_refreshed" = 1 ] && return 0
    pk_refreshed=1
    if [ "$OS" = linux ] && command -v apt >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive
        export DEBIAN_FRONTEND
        stage "Updating the package lists"
        apt update
    fi
    return 0
}

# scan_missing CONF: what maiad and the scripts need that is missing, by
# this version's configtest.pl reading CONF (a maia.conf); in
# $tmp/scan-missing
scan_missing() {
    _conf=$1
    if [ -z "$_conf" ] || [ ! -f "$_conf" ]; then
        echo '1;' >"$tmp/empty-maia.conf"
        _conf=$tmp/empty-maia.conf
    fi
    sed "s|$conf_dir/maia.conf|$_conf|g" "$scripts_src/configtest.pl" >"$tmp/configtest.pl"
    # (stopped after 45 seconds, as at the end of the upgrade)
    _ct=0
    timeout 45 perl "$tmp/configtest.pl" </dev/null >"$tmp/configtest-before" 2>&1 || _ct=$?
    if [ "$_ct" = 124 ]; then
        warn "configtest.pl did not finish in 45 seconds, so it was stopped: what it"
        warn "had not checked yet is not listed below"
    fi
    # (the driver for the database this host does not use is not needed)
    _other=nothing-else
    case "$(perl -e 'our $dsn; do $ARGV[0]; print $dsn =~ /^dbi:(\w+):/i ? lc($1) : ""' "$_conf" 2>/dev/null)" in
    mysql|mariadb) _other='required if you use PostgreSQL' ;;
    pg) _other='required if you use MySQL' ;;
    esac
    grep -e 'NOT INSTALLED (required' -e 'UPGRADE REQUIRED' "$tmp/configtest-before" \
        | grep -v -F "$_other" >"$tmp/scan-missing"
    # NetBSD: Razor, which configtest.pl calls optional, is built from CPAN
    # (netbsd/scripts/scanner-packages.sh, install_razor), which installers
    # before this version did not do: listed, so that the upgrade builds it.
    # Only before the packages are installed (scan_razor=0 after): Razor
    # still missing then does not stop the upgrade.
    if [ "$OS" = netbsd ] && [ "${scan_razor:-1}" = 1 ] \
            && grep -q '^Razor2::Client::Agent .*NOT INSTALLED' "$tmp/configtest-before"; then
        echo "Razor2::Client::Agent: NOT INSTALLED (SpamAssassin's Razor checks need it; built from CPAN)" >>"$tmp/scan-missing"
    fi
    return 0
}

# php_cli: whether PHP's command line is here; sets php_bin (OpenBSD names
# it after its branch, php-8.3, and pkgsrc after its version, php83)
php_bin=php
php_cli() {
    for php_bin in php php-8.3 php83; do
        command -v "$php_bin" >/dev/null 2>&1 && return 0
    done
    php_bin=php
    return 1
}

# web_missing CONFIG: what the web interface needs that is missing, by this
# version's admin/configtest.php run with PHP's command line on CONFIG; in
# $tmp/web-missing, one line each. The rows about the web interface's own
# folders are left out: the upgrade makes those.
web_missing() {
    rm -rf "$tmp/web-check"
    mkdir -p "$tmp/web-check/admin"
    cp php/admin/configtest.php "$tmp/web-check/admin/"
    cp php/encrypt.php php/autoload.php "$tmp/web-check/"
    cp "$1" "$tmp/web-check/config.php"
    # On OpenBSD the web interface runs chrooted in /var/www, where its
    # include path names the copies of the PEAR modules and Smarty
    # (openbsd/scripts/web-packages.sh): PHP's command line is given the
    # same copies, by their paths outside the chroot.
    _ip=
    if [ "$OS" = openbsd ]; then
        _pd=$(pear config-get php_dir 2>/dev/null)
        [ -d "$_pd" ] || _pd=/usr/local/share/pear
        _ip="-d include_path=.:/var/www$_pd:/var/www/maia-php"
    fi
    # shellcheck disable=SC2086
    ( cd "$tmp/web-check/admin" && "$php_bin" $_ip configtest.php ) >"$tmp/web-check.html" 2>&1
    {
        # a PHP error stops it: that is missing too
        grep -i -e 'Fatal error' -e 'Uncaught' "$tmp/web-check.html" | head -n 1 | sed 's/<[^>]*>//g'
        # (one row a line: awk's "\n", as OpenBSD's sed has none in a
        # replacement)
        tr -d '\n' <"$tmp/web-check.html" | awk '{ gsub(/<\/tr>/, "\n"); print }' | grep '<b>FAILED</b>' \
            | sed -e 's#<td bgcolor="\#CCCCCC">\([^<]*\)</td>#\1: #' -e 's/<[^>]*>//g' -e 's/FAILED: *//' \
                  -e 's/  */ /g' -e 's/\. .*/./' \
            | grep -v -e '^File Permissions:' -e '^HTMLPurifier cache:'
    } | grep . >"$tmp/web-missing"
    # NetBSD: pkgsrc's gd is built against the X libraries of the xbase
    # set. Without them PHP can not load its gd extension, which the
    # installer installs, and configtest.php only skips it: installing the
    # web interface's packages adds the set (netbsd/scripts/web-packages.sh)
    if [ "$OS" = netbsd ] && pkg_info -e 'php*-gd' >/dev/null 2>&1 \
            && ! "$php_bin" -r 'exit(extension_loaded("gd") ? 0 : 1);' >/dev/null 2>&1; then
        echo "gd: PHP can not load it, without the X libraries of NetBSD's xbase set" >>"$tmp/web-missing"
    fi
    return 0
}

# web_restart: the web servers that run here, and PHP-FPM, start again with
# the PHP modules just installed, as the installers restart them
web_restart() {
    stage "Restarting the web server, for the PHP modules installed"
    web_servers | cut -d '|' -f 1 >"$tmp/web-servers-running"
    if [ "$OS" = freebsd ]; then
        echo php-fpm >>"$tmp/web-servers-running"
        while read -r _s; do
            service "$_s" status >/dev/null 2>&1 && { service "$_s" restart || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    elif [ "$OS" = openbsd ]; then
        echo php83_fpm >>"$tmp/web-servers-running"
        while read -r _s; do
            rcctl check "$_s" >/dev/null 2>&1 && { rcctl restart "$_s" || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    elif [ "$OS" = netbsd ]; then
        echo php_fpm83 >>"$tmp/web-servers-running"
        while read -r _s; do
            [ -f "/etc/rc.d/$_s" ] && "/etc/rc.d/$_s" status >/dev/null 2>&1 \
                && { "/etc/rc.d/$_s" restart || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    else
        systemctl list-units --type=service --state=running --no-legend 'php*-fpm*' 2>/dev/null \
            | awk '{ print $1 }' >>"$tmp/web-servers-running"
        while read -r _s; do
            systemctl -q is-active "$_s" 2>/dev/null && { systemctl restart "$_s" || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    fi
    return 0
}

# pkg_plan FUNCTION...: what the package lines in these functions would have
# pkg do, without doing it. Each "pkg install" in them is run as "pkg install
# -n" (pkg's dry run); nothing else in them runs, as PATH has only that pkg
# in it. Sets pkg_removes, the packages pkg would remove, and
# pkg_plan_locked, the locked packages it would have to change (names, one a
# line).
pkg_plan() {
    _real=$(command -v pkg)
    mkdir -p "$tmp/dry"
    cat >"$tmp/dry/pkg" <<PKG
#!/bin/sh
[ "\$1" = install ] || exit 0
shift
_a=
for _x in "\$@"; do [ "\$_x" = -y ] || _a="\$_a \$_x"; done
$_real install -n \$_a >>"$tmp/pkg-plan" 2>&1 </dev/null
exit 0
PKG
    chmod 755 "$tmp/dry/pkg"
    : >"$tmp/pkg-plan"
    for _f in "$@"; do
        ( PATH=$tmp/dry; "$_f" ) >/dev/null 2>&1
    done
    pkg_removes=$(awk '/to be REMOVED:/ { r = 1; next }
                       r && /^[ \t]+[^ \t]/ { sub(/^[ \t]+/, ""); sub(/:.*/, ""); print; next }
                       { r = 0 }' "$tmp/pkg-plan" | sort -u)
    pkg_plan_locked=$(sed -n 's/^\(pkg: \)\{0,1\}\([^ ]*\) is locked and may not be modified.*/\2/p' "$tmp/pkg-plan" \
        | sed 's/-[^-]*$//' | sort -u)
    return 0
}

# pkg_verdict STOP: what the plan means. Packages pkg would remove stop the
# upgrade (maia aside, in package mode: the upgrade removes it anyway, and
# has saved it). So do locked packages that make pkg install refuse the
# line (it asks for them by name, or would have to change them), unless they
# may be unlocked for the install and locked again afterwards
# (pkg_unlock_ok): asked, or, unattended, a line UPGRADE_UNLOCK in
# installer.tmpl. Left locked, they would make pkg install refuse the whole
# package line. STOP is what the upgrade says when it stops.
pkg_unlock_ok=0
pkg_verdict() {
    _removes=$pkg_removes; _locked=$pkg_plan_locked
    if [ "${from_package:-0}" = 1 ]; then
        _removes=$(echo "$pkg_removes" | grep -v -x maia)
        _locked=$(echo "$pkg_plan_locked" | grep -v -x maia)
    fi
    if [ -n "$_removes" ]; then
        fail "pkg install would remove these packages, which the upgrade does not mean to remove:"
        echo "$_removes" | sed 's/^/  /' >&2
        fail "pkg install -n with the lists in freebsd/scripts/scanner-packages.sh and"
        fail "web-packages.sh shows why. $1."
        exit 1
    fi
    if [ -n "$_locked" ] && [ "$pkg_unlock_ok" = 0 ]; then
        warn "These packages are locked (pkg lock), and pkg install would not go on with them locked:"
        echo "$_locked" | sed 's/^/  /'
        echo "pkg install would refuse the whole package line (it asks for them, or would"
        echo "have to change them). The upgrade can unlock them for the install and lock"
        echo "them again right after, at the versions they have then."
        if [ "$UNATTENDED" = 1 ]; then
            if in_tmpl UPGRADE_UNLOCK; then
                pkg_unlock_ok=1
            else
                fail "unattended install, and installer.tmpl has no line UPGRADE_UNLOCK: $1."
                fail "add a line UPGRADE_UNLOCK to installer.tmpl to have them unlocked and"
                fail "locked again (see docs/upgrade.txt), or unlock them yourself"
                exit 1
            fi
        else
            ask "Unlock them for the install and lock them again afterwards (Enter), or stop here (s)?"
            read -r answer || answer=
            case "$answer" in
            [sS]*) fail "stopped: $1."; exit 1 ;;
            *) pkg_unlock_ok=1 ;;
            esac
        fi
    fi
    if [ -n "$_locked" ]; then
        ok "they will be unlocked for the install, and locked again right after"
    elif [ -z "$_removes" ]; then
        ok "pkg would remove nothing, and change no locked package"
    fi
    return 0
}

# pkg_guard FUNCTION: on FreeBSD, what pkg would do is checked again just
# before the package lines run, and the locked packages it would have to
# change are unlocked (pkg_relock locks them again); the packages installed
# are listed, for pkg_after. In package mode the maia package is locked
# then (package_save), so that pkg leaves it alone: should pkg have to
# change it all the same, it is unlocked instead, and pkg may remove it (it
# is saved).
pkg_guard() {
    [ "$OS" = freebsd ] || return 0
    pkg_plan "$1"
    if [ "${from_package:-0}" = 1 ] && echo "$pkg_plan_locked" | grep -q -x maia; then
        warn "pkg install would have to change the maia package, which is locked: it is"
        warn "unlocked, and pkg may remove it (it is saved in $backup)"
        pkg unlock -y maia >/dev/null
        pkg_plan "$1"
    fi
    pkg_verdict "$nothing"
    for _p in $(echo "$pkg_plan_locked" | grep -v -x maia); do
        if pkg unlock -y "$_p" >/dev/null; then
            echo "$_p" >>"$tmp/pkg-unlocked"
            [ "${backup_made:-0}" = 1 ] && echo "$_p" >>"$backup/packages-unlocked.txt"
            ok "$_p is unlocked for the install"
        fi
    done
    pkg query '%n' | sort >"$tmp/pkg-before"
}

# pkg_relock: the packages pkg_guard unlocked are locked again, at the
# versions they have now. Run after each package line, and when the upgrade
# stops.
pkg_relock() {
    [ -f "$tmp/pkg-unlocked" ] || return 0
    while read -r _p; do
        if pkg info -e "$_p" && pkg lock -y "$_p" >/dev/null; then
            ok "$_p is locked again ($(pkg query '%v' "$_p"))"
        else
            warn "$_p could not be locked again"
        fi
    done <"$tmp/pkg-unlocked"
    rm -f "$tmp/pkg-unlocked"
}

# pkg_after: once the package lines have run, the packages pkg_guard
# unlocked are locked again, and what pkg removed is said. pkg's dry run can
# not see every removal: only once it has downloaded the packages does pkg
# compare their files with those installed. When two clash it plans again,
# and may then remove an installed package that is not in the repository,
# with no question asked under -y. That happened to an unlocked maia
# package on a host where it still depended on postgresql15-client, which
# clashed with the postgresql18-client installed; the upgrade keeps the
# package locked now. Each package removed other than maia is named, and
# listed in packages-removed.txt in the backup folder.
pkg_after() {
    [ "$OS" = freebsd ] || return 0
    pkg_relock
    [ -f "$tmp/pkg-before" ] || return 0
    pkg query '%n' | sort >"$tmp/pkg-now"
    _gone=$(comm -23 "$tmp/pkg-before" "$tmp/pkg-now")
    rm -f "$tmp/pkg-before"
    [ -n "$_gone" ] || return 0
    if [ "${from_package:-0}" = 1 ] && echo "$_gone" | grep -q -x maia; then
        warn "pkg install removed the maia package: it could not install what the package"
        warn "depends on${pkg_deps_missing:+ ($pkg_deps_missing)} next to what is installed. It is saved in"
        warn "$backup; the upgrade carries on."
        _gone=$(echo "$_gone" | grep -v -x maia)
    fi
    [ -n "$_gone" ] || return 0
    warn "pkg install removed these packages, which its dry run had not shown:"
    echo "$_gone" | sed 's/^/  /'
    warn "pkg's output above says why (look for \"conflicts with\")"
    [ "${backup_made:-0}" = 1 ] && echo "$_gone" >>"$backup/packages-removed.txt"
    return 0
}
