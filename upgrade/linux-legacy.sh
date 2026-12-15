# linux-legacy.sh: the parts of maia-upgrade.sh for a Linux install of Maia
# from before 1.05 (1.0.x, 1.04x). maia-upgrade.sh reads it when it finds
# one; see docs/upgrade.txt.
#
# No package made these installs, and they were laid out by hand, following
# the documentation of their time, for instance:
#
#   /usr/local/sbin/amavisd-maia  the daemon (or maiad)
#   /etc/amavisd.conf             its configuration (or /etc/maiad.conf)
#   /etc/maia.conf                the scripts' configuration
#   /var/amavisd/maia/scripts     the scripts
#   /var/amavisd/maia/templates   the mail templates
#   /etc/init.d/amavisd           its init script, or a systemd unit
#
# So the upgrade finds each of these where it can (the service that starts
# the daemon, the settings in maia.conf, the usual places) and shows what it
# found; each one is confirmed or corrected before anything happens. An
# unattended upgrade takes them from installer.tmpl instead, and guesses
# nothing:
#
#   LEGACY_MAIAD=        LEGACY_MAIAD_CONF=   LEGACY_MAIA_CONF=
#   LEGACY_SCRIPTS=      LEGACY_TEMPLATES=    LEGACY_SERVICE=
#   LEGACY_WEB=
#
# They move to the 1.05 places (/usr/local/sbin/maiad, /etc/maia/maiad.conf,
# /etc/maia/maia.conf, /var/lib/maia/scripts and templates), and a link is
# left at each old place. maiad.service takes over from the old service.
# The daemon account and its home stay what the configuration says.
#
# A web interface from before 1.05 is not upgraded: its config.php connects
# to the database in a way the 1.05 web interface no longer does. One in use
# is left as it is; an unused one is left, or moved to the backup folder.

# the paths: lg_maiad lg_maiad_conf lg_maia_conf lg_scripts lg_templates
# lg_service lg_web, each empty for none
lg_labels="maiad|the daemon (program)
maiad_conf|the daemon's configuration
maia_conf|the scripts' configuration (maia.conf)
scripts|the scripts' folder
templates|the mail templates' folder
service|the service that starts the daemon (systemd unit)
web|the web interface's folder (not upgraded)"

# Maia's daemon: a program that says so
is_maia_program() { [ -f "$1" ] && grep -q -i -m 1 'maia' "$1" 2>/dev/null; }
# a daemon configuration of Maia's (amavisd-new's own can have SQL lookups
# too, so it has to name Maia: its database, its comments)
is_maia_daemon_conf() { [ -f "$1" ] && grep -q -i 'maia' "$1" 2>/dev/null; }

# legacy_present: whether this host has an install from before 1.05 (used
# before anything else is known, so it only looks at the usual places)
legacy_present() {
    [ -f /etc/maia.conf ] && return 0
    [ -f /usr/local/sbin/amavisd-maia ] || [ -f /usr/sbin/amavisd-maia ] && return 0
    for f in /etc/maiad.conf /etc/amavisd.conf /etc/amavis/amavisd.conf; do
        is_maia_daemon_conf "$f" && return 0
    done
    for d in /var/www/html/maia /var/www/maia /srv/www/htdocs/maia; do
        legacy_web_config "$d/config.php" && return 0
    done
    return 1
}

# legacy_find: the best guess for each path
legacy_find() {
    lg_maiad=; lg_maiad_conf=; lg_maia_conf=; lg_scripts=; lg_templates=; lg_service=; lg_web=
    # the service that starts it, and the program and configuration it names
    for unit in maiad amavisd amavisd-maia amavis; do
        text=$(systemctl cat "$unit.service" 2>/dev/null) || continue
        start=$(echo "$text" | sed -n 's/^[[:space:]]*ExecStart[[:space:]]*=[[:space:]]*-\{0,1\}//p' | head -n 1)
        # an init script: what it starts is in the script
        script=$(echo "$start" | awk '{ print $1 }')
        case "$script" in /etc/init.d/*|/etc/rc.d/*) start=$(grep -v '^[[:space:]]*#' "$script" 2>/dev/null) ;; esac
        for word in $(echo "$start" | tr '="'"'"';' '    '); do
            case "$word" in
            /*.conf) [ -z "$lg_maiad_conf" ] && is_maia_daemon_conf "$word" && lg_maiad_conf=$word ;;
            /*) [ -z "$lg_maiad" ] && is_maia_program "$word" && lg_maiad=$word ;;
            esac
        done
        if [ -n "$lg_maiad" ]; then
            lg_service=$unit.service
            break
        fi
    done
    if [ -z "$lg_maiad" ]; then
        for f in /usr/local/sbin/amavisd-maia /usr/sbin/amavisd-maia /usr/local/sbin/maiad \
                /var/lib/maia/maiad /usr/local/sbin/amavisd /usr/sbin/amavisd; do
            is_maia_program "$f" && { lg_maiad=$f; break; }
        done
    fi
    if [ -z "$lg_maiad_conf" ]; then
        for f in /etc/maiad.conf /etc/amavisd.conf /etc/amavis/amavisd.conf; do
            is_maia_daemon_conf "$f" && { lg_maiad_conf=$f; break; }
        done
    fi
    [ -f /etc/maia.conf ] && lg_maia_conf=/etc/maia.conf
    if [ -n "$lg_maia_conf" ]; then
        lg_scripts=$(setting "$lg_maia_conf" script_dir)
        lg_templates=$(setting "$lg_maia_conf" template_dir)
    fi
    [ -z "$lg_scripts" ] && [ -d /var/amavisd/maia/scripts ] && lg_scripts=/var/amavisd/maia/scripts
    [ -z "$lg_templates" ] && [ -n "$lg_scripts" ] && lg_templates=$(dirname "$lg_scripts")/templates
    lg_scripts=${lg_scripts%/}; lg_templates=${lg_templates%/}
    [ -d "$lg_scripts" ] || lg_scripts=
    [ -d "$lg_templates" ] || lg_templates=
    for d in /var/www/html/maia /var/www/maia /srv/www/htdocs/maia; do
        legacy_web_config "$d/config.php" && { lg_web=$d; break; }
    done
    return 0
}

# legacy_get KEY / legacy_set KEY VALUE: one of the paths
legacy_get() { eval "echo \"\${lg_$1}\""; }
legacy_set() { eval "lg_$1=\$2"; }

# legacy_confirm: each path shown and confirmed, or corrected; unattended,
# each taken from installer.tmpl
legacy_confirm() {
    stage "Where this install's files are"
    if [ "$UNATTENDED" = 1 ]; then
        echo "From installer.tmpl:"
    else
        echo "Each path below is what the upgrade found. Press Enter to keep it, or type"
        echo "the right one; type - for none."
    fi
    # (the list on its own descriptor: the answers come on the standard input)
    echo "$lg_labels" >"$tmp/legacy-labels"
    while IFS='|' read -r key label <&3; do
        tkey=LEGACY_$(echo "$key" | tr '[:lower:]' '[:upper:]')
        if [ "$UNATTENDED" = 1 ]; then
            value=$(sed -n "s/^$tkey=//p" installer.tmpl 2>/dev/null | tail -n 1)
        else
            value=$(legacy_get "$key")
            while :; do
                ask "$label: ${value:-(none found)} ->"
                read -r answer || answer=
                case "$answer" in
                "") break ;;
                -) value=; break ;;
                /*) if [ -e "$answer" ] || [ "$key" = service ]; then value=$answer; break; fi
                    warn "$answer is not there" ;;
                *) if [ "$key" = service ]; then value=$answer; break; fi
                    warn "a full path, please" ;;
                esac
            done
        fi
        legacy_set "$key" "$value"
    done 3<"$tmp/legacy-labels"
    case "$lg_service" in ''|*.service) ;; *) lg_service=$lg_service.service ;; esac
    echo
    echo "$lg_labels" | while IFS='|' read -r key label; do
        printf '  %-52s %s\n' "$label:" "$(legacy_get "$key")"
    done
    # what has to be there
    for key in maiad maiad_conf maia_conf scripts templates web; do
        value=$(legacy_get "$key")
        if [ -n "$value" ] && [ ! -e "$value" ]; then
            fail "$value is not there: nothing was changed"
            exit 1
        fi
    done
    if [ -n "$lg_service" ] && ! systemctl cat "$lg_service" >/dev/null 2>&1; then
        fail "there is no service $lg_service: nothing was changed"
        exit 1
    fi
    has_scanner=0; has_scripts=0; has_web=0
    [ -n "$lg_maiad" ] && [ -n "$lg_maiad_conf" ] && has_scanner=1
    [ -n "$lg_maia_conf" ] && [ -n "$lg_scripts" ] && has_scripts=1
    if [ $((has_scanner + has_scripts)) = 0 ]; then
        fail "neither the daemon with its configuration nor the scripts with maia.conf"
        fail "were given, so there is nothing to upgrade: nothing was changed"
        exit 1
    fi
    return 0
}

# legacy_check_modules: the Perl modules this version needs, checked with its
# configtest.pl before anything changes
legacy_check_modules() {
    stage "Checking the Perl modules this version needs"
    conf=$lg_maia_conf
    if [ -z "$conf" ]; then
        echo '1;' >"$tmp/maia.conf"
        conf=$tmp/maia.conf
    fi
    sed "s|/etc/maia/maia.conf|$conf|g" "$scripts_src/configtest.pl" >"$tmp/configtest.pl"
    perl "$tmp/configtest.pl" >"$tmp/configtest-before" 2>&1
    if grep -e 'NOT INSTALLED (required' -e 'UPGRADE REQUIRED' "$tmp/configtest-before" >"$tmp/missing"; then
        sed 's/^/  /' "$tmp/missing"
        fail "this version needs what is listed above. Install it first (the installer for"
        fail "this system names the packages), then run the upgrade again: nothing was changed."
        exit 1
    fi
    ok "everything this version requires is installed"
}

# legacy_daemon_settings: what maiad.conf says of the account and pid file
legacy_daemon_settings() {
    lg_user=$(setting "$lg_maiad_conf" daemon_user)
    lg_group=$(setting "$lg_maiad_conf" daemon_group)
    [ -z "$lg_group" ] && lg_group=$lg_user
    home=$(setting "$lg_maiad_conf" MYHOME)
    lg_pid=$(setting "$lg_maiad_conf" pid_file | sed -e "s|\\\$MYHOME|$home|g" -e 's|\$daemon_chroot_dir||g')
    return 0
}

# legacy_announce: what moves, for the announcement
legacy_announce() {
    warn "This is a big change: Maia here is laid out as before 1.05, and moves to"
    warn "where 1.05 keeps it. A link is left at each old place, so that paths in the"
    warn "configuration, cron jobs and your own scripts keep working:"
    [ -n "$lg_maiad" ] && echo "  - the daemon: $lg_maiad -> $maiad_bin (this version's)"
    [ -n "$lg_maiad_conf" ] && echo "  - its configuration, as it is: $lg_maiad_conf -> $conf_dir/maiad.conf"
    [ -n "$lg_maia_conf" ] && echo "  - maia.conf, as it is: $lg_maia_conf -> $conf_dir/maia.conf"
    [ -n "$lg_scripts" ] && echo "  - the scripts: $lg_scripts -> $scripts_dir (this version's)"
    [ -n "$lg_templates" ] && echo "  - the mail templates: $lg_templates -> $templates_dir"
    if [ "$has_scanner" = 1 ]; then
        [ -n "$lg_running_pid" ] && echo "  - the daemon running now (pid $lg_running_pid) is stopped"
        if [ -n "$lg_service" ] && [ "$role_scan" = 1 ]; then
            echo "  - $lg_service is stopped and disabled; maiad.service starts maiad instead"
        elif [ -n "$lg_service" ]; then
            echo "  - $lg_service is stopped and disabled; maiad.service is installed, but not"
            echo "    enabled, as this host does not scan mail"
        elif [ "$role_scan" = 1 ]; then
            echo "  - maiad.service is installed and enabled to start maiad"
        else
            echo "  - maiad.service is installed, but not enabled, as this host does not scan mail"
        fi
        if [ -n "$lg_user" ] && [ "$lg_user" != maia ] || [ -n "$lg_pid" ]; then
            echo "    (with $service_file.d/$lg_dropin_name for what the configuration"
            echo "    says: maiad runs as ${lg_user:-maia}$( [ -n "$lg_pid" ] && echo ", its pid file is $lg_pid"))"
        fi
    fi
    [ "$role_scan" = 1 ] && echo "  - if the new maiad does not answer, the upgrade offers to put the old one back"
    return 0
}
lg_dropin_name=from-earlier-maia.conf

# legacy_move: the old files to the 1.05 places, with links left behind,
# before this version's files are installed over them
legacy_move() {
    make_backup
    stage "Moving the files to the 1.05 places"
    for p in "$lg_maiad" "$lg_maiad_conf" "$lg_maia_conf" "$lg_scripts" "$lg_templates"; do
        [ -n "$p" ] || continue
        mkdir -p "$backup/files$(dirname "$p")"
        cp -Rp "$p" "$backup/files$p"
    done
    # each moves; the old place becomes a link
    move_to() {
        [ -n "$1" ] || return 0
        [ "$1" = "$2" ] && return 0
        make_dirs "$(dirname "$2")"
        if [ -d "$1" ]; then
            make_dirs "$2"
        elif [ ! -e "$2" ]; then
            cp -p "$1" "$2" && echo "$2" >>"$backup/new.txt"
        fi
        rm -rf "$1"
        ln -s "$2" "$1" && echo "$1" >>"$backup/new.txt"
        ok "$1 is now $2, and a link to it"
    }
    move_to "$lg_maiad_conf" "$conf_dir/maiad.conf"
    move_to "$lg_maia_conf" "$conf_dir/maia.conf"
    # the templates as they were go to the new folder, so that one changed
    # on this host is kept, with this version's beside it as .pkgnew
    if [ -n "$lg_templates" ]; then
        make_dirs "$templates_dir"
        for f in "$backup/files$lg_templates"/*.tpl; do
            [ -f "$f" ] || continue
            t=$templates_dir/$(basename "$f")
            [ -e "$t" ] || { cp -p "$f" "$t" && echo "$t" >>"$backup/new.txt"; }
        done
        move_to "$lg_templates" "$templates_dir"
    fi
    move_to "$lg_scripts" "$scripts_dir"
    return 0
}

# legacy_service: the old service gives way to maiad.service (installed by
# then), with a drop-in for the account and pid file the configuration has;
# maiad.service is enabled if this host scans mail
legacy_service() {
    [ "$has_scanner" = 1 ] || return 0
    # the old program's place: a link to this version's
    if [ -n "$lg_maiad" ] && [ "$lg_maiad" != "$maiad_bin" ] && [ ! -L "$lg_maiad" ]; then
        rm -f "$lg_maiad" && ln -s "$maiad_bin" "$lg_maiad" && echo "$lg_maiad" >>"$backup/new.txt"
        ok "$lg_maiad is a link to $maiad_bin"
    fi
    if [ ! -e "$maiad_old" ]; then
        make_dirs "$(dirname "$maiad_old")"
        ln -s "$maiad_bin" "$maiad_old" && echo "$maiad_old" >>"$backup/new.txt"
    fi
    if [ -n "$lg_user" ] && [ "$lg_user" != maia ] || [ -n "$lg_pid" ]; then
        make_dirs "$service_file.d"
        {
            echo "# Made by upgrade/maia-upgrade.sh for what $conf_dir/maiad.conf says,"
            echo "# which came from an install of Maia from before 1.05."
            echo "[Service]"
            [ -n "$lg_pid" ] && echo "PIDFile=$lg_pid"
            if [ -n "$lg_user" ] && [ "$lg_user" != maia ]; then
                echo "ExecStartPre="
                echo "ExecStartPre=-/usr/bin/mkdir -p /var/run/maia"
                echo "ExecStartPre=-/usr/bin/mkdir -p /var/lock/maia"
                echo "ExecStartPre=-/usr/bin/chown -R $lg_user:$lg_group /var/run/maia"
                echo "ExecStartPre=-/usr/bin/chown -R $lg_user:$lg_group /var/lock/maia"
            fi
        } >"$service_file.d/$lg_dropin_name"
        echo "$service_file.d/$lg_dropin_name" >>"$backup/new.txt"
        ok "$service_file.d/$lg_dropin_name: maiad runs as ${lg_user:-maia}$( [ -n "$lg_pid" ] && echo ", pid file $lg_pid")"
    fi
    systemctl daemon-reload
    if [ -n "$lg_service" ] && [ "$lg_service" != maiad.service ]; then
        systemctl disable "$lg_service" 2>/dev/null
        ok "$lg_service is disabled"
    fi
    if [ "$role_scan" = 1 ]; then
        systemctl enable maiad.service 2>/dev/null && ok "maiad.service is enabled"
    else
        systemctl disable maiad.service 2>/dev/null
    fi
    return 0
}
