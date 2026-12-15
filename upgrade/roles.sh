# roles.sh: the part of maia-upgrade.sh that finds what this host does for
# Maia, shows it before anything happens, and takes corrections. See
# docs/upgrade.txt.
#
#   scan  maiad scans mail here: it is set to start at boot, or runs
#   web   a web server here serves the web interface's folder
#   cron  cron runs Maia's scripts here
#   mx    Postfix here hands mail to maiad; shown, but Postfix is never
#         changed
#
# A part of Maia that is here but not in use is dormant: a maiad that is not
# set to start and does not run, scripts cron does not run, a web folder no
# web server serves. It is upgraded, but not started.
#
# Each role can be corrected; unattended, with a line ROLES= in
# installer.tmpl. scan decides whether maiad is set to start at boot and
# started afterwards; web decides what is done with a web interface from
# before 1.05; cron changes nothing the upgrade does (cron jobs are never
# added or removed). For the FreeBSD package, a package that has no role
# here is left alone.
#
# maia-upgrade.sh sets, before roles_find: has_scanner and has_scripts
# (whether maiad and the scripts are here), scan_conf (maiad's
# configuration), scripts_here (the scripts' folder), web_here (the web
# interface's folder, or empty), web_left (the same, when its config.php is
# from before 1.05), db_file (the file that names the database).

# real_dir DIR: DIR with every link in it followed
real_dir() { (cd "$1" 2>/dev/null && pwd -P); }

# web_servers: each web server set to start at boot or running here, with
# the files of its configuration that are in use: NAME|FILES
web_servers() {
    if [ "$OS" = openbsd ]; then
        for s in httpd nginx apache2; do
            rcctl ls on 2>/dev/null | grep -q -x "$s" || rcctl check "$s" >/dev/null 2>&1 || continue
            case "$s" in
            httpd) echo "$s|/etc/httpd.conf" ;;
            nginx) echo "$s|/etc/nginx" ;;
            apache2) echo "$s|/etc/apache2" ;;
            esac
        done
    elif [ "$OS" = netbsd ]; then
        # pkgsrc's servers, set to start in rc.conf or running
        for s in apache nginx lighttpd; do
            [ -f "/etc/rc.d/$s" ] || continue
            ( . /etc/rc.subr; load_rc_config "$s"; checkyesno "$s" ) >/dev/null 2>&1 \
                || "/etc/rc.d/$s" forcestatus >/dev/null 2>&1 || continue
            case "$s" in
            apache) echo "$s|/usr/pkg/etc/httpd" ;;
            *) echo "$s|/usr/pkg/etc/$s" ;;
            esac
        done
    elif [ "$OS" = freebsd ]; then
        for s in apache24 nginx lighttpd; do
            service "$s" enabled >/dev/null 2>&1 || service "$s" onestatus >/dev/null 2>&1 || continue
            echo "$s|/usr/local/etc/$s"
        done
    else
        for s in apache2 httpd nginx lighttpd; do
            systemctl -q is-enabled "$s" 2>/dev/null || systemctl -q is-active "$s" 2>/dev/null || continue
            case "$s" in
            apache2) echo "$s|/etc/apache2/apache2.conf /etc/apache2/sites-enabled /etc/apache2/conf-enabled" ;;
            httpd) echo "$s|/etc/httpd/conf /etc/httpd/conf.d" ;;
            nginx) echo "$s|/etc/nginx/nginx.conf /etc/nginx/conf.d /etc/nginx/sites-enabled" ;;
            lighttpd) echo "$s|/etc/lighttpd" ;;
            esac
        done
    fi
}

# web_roots FILE...: the folders the configuration in these files (and in
# the files of these folders) serves, from DocumentRoot, Alias, root,
# alias and their lighttpd forms: FOLDER|FILE
web_roots() {
    find -L "$@" -type f 2>/dev/null | while read -r f; do
        # each statement (nginx and lighttpd have several on a line, between
        # braces and semicolons), up to a comment
        awk -v file="$f" '
            {
                line = $0
                gsub(/[{}]/, ";", line)
                ns = split(line, st, ";")
                for (k = 1; k <= ns; k++) {
                    s = st[k]
                    gsub(/["\047(),]/, " ", s)
                    sub(/^[ \t]+/, "", s)
                    if (s ~ /^#/) break
                    n = split(s, w, /[ \t]+/)
                    d = tolower(w[1])
                    if (d == "documentroot" || d == "root" || d == "server.document-root") {
                        for (i = 2; i <= n; i++) if (w[i] ~ /^\//) { print w[i] "|" file; break }
                    } else if (d == "alias" || d == "aliasmatch" || d == "scriptalias") {
                        for (i = n; i >= 2; i--) if (w[i] ~ /^\//) { print w[i] "|" file; break }
                    } else if (d == "alias.url") {
                        for (i = 2; i < n; i++) if (w[i] == "=>" && w[i + 1] ~ /^\//) print w[i + 1] "|" file
                    }
                }
            }' "$f"
    done
}

# web_served DIR: whether a web server here serves DIR, which is in a folder
# its configuration serves, or has a link to it there; prints which, and why
web_served() {
    _dir=$(real_dir "$1") || return 1
    web_servers >"$tmp/web-servers"
    while IFS='|' read -r _name _files; do
        # (the files: words)
        # shellcheck disable=SC2086
        web_roots $_files >"$tmp/web-roots"
        while IFS='|' read -r _root _file; do
            # (OpenBSD's httpd runs chrooted in /var/www: its roots are in it)
            [ "$OS" = openbsd ] && [ "$_name" = httpd ] && _root=/var/www${_root%/}
            _r=$(real_dir "$_root") || continue
            case "$_dir/" in
            "${_r%/}/"*) echo "$_name serves it ($_file)"; return 0 ;;
            esac
            find "$_r" -maxdepth 2 -type l 2>/dev/null >"$tmp/web-links"
            while read -r _l; do
                if [ "$(real_dir "$_l")" = "$_dir" ]; then
                    echo "$_name serves it, through the link $_l"
                    return 0
                fi
            done <"$tmp/web-links"
        done <"$tmp/web-roots"
    done <"$tmp/web-servers"
    return 1
}

# cron_runs DIR: whether cron runs a program in DIR (through a link, too):
# in /etc/crontab, the cron.d folders, the users' crontabs or the scripts
# in /etc/cron.hourly, daily and weekly; prints the file that says so
cron_runs() {
    # (a folder that is gone, where pkg removed the package, by its name)
    _dir=$(real_dir "$1") || _dir=$1
    for _f in /etc/crontab /etc/cron.d/* /usr/local/etc/cron.d/* /var/spool/cron/crontabs/* \
            /var/spool/cron/* /var/cron/tabs/* /etc/cron.hourly/* /etc/cron.daily/* /etc/cron.weekly/*; do
        [ -f "$_f" ] || continue
        awk '!/^[ \t]*#/ { n = split($0, w, /[ \t;|&<>"\047=()]+/); for (i = 1; i <= n; i++) if (w[i] ~ /^\//) print w[i] }' \
            "$_f" 2>/dev/null >"$tmp/cron-words"
        while read -r _w; do
            # a program in the folder, or the folder itself (cd DIR && ...)
            if [ "$(real_dir "$(dirname "$_w")")" = "$_dir" ] || [ "$(real_dir "$_w")" = "$_dir" ] \
                    || [ "$(dirname "$_w")" = "$_dir" ] || [ "$_w" = "$_dir" ]; then
                echo "$_f"
                return 0
            fi
        done <"$tmp/cron-words"
    done
    return 1
}

# local_host HOST: whether HOST is this host
local_host() {
    case "$1" in 127.*|localhost|::1|'') return 0 ;; esac
    [ "$1" = "$(hostname)" ] && return 0
    { ifconfig -a 2>/dev/null; ip -o addr 2>/dev/null; } | grep -q -w -F -e "$1"
}

# mx_find: whether Postfix here hands mail to maiad (its content_filter, in
# main.cf or as an -o in master.cf). Sets role_mx, mx_local (to a maiad on
# this host), why_mx.
mx_find() {
    role_mx=0; mx_local=0; why_mx=
    if ! command -v postconf >/dev/null 2>&1; then
        why_mx="Postfix is not installed here"
        return 0
    fi
    _port=
    [ -n "$scan_conf" ] && [ -f "$scan_conf" ] && _port=$(setting "$scan_conf" inet_socket_port)
    case "$_port" in *[!0-9]*|'') _port=10024 ;; esac
    {
        _v=$(postconf -h content_filter 2>/dev/null)
        [ -n "$_v" ] && echo "$_v|content_filter in main.cf"
        postconf -P 2>/dev/null | sed -n 's#^\(.*\)/[a-z]*/content_filter = \(..*\)$#\2|content_filter of \1 in master.cf#p'
    } >"$tmp/filters"
    while IFS='|' read -r _v _where; do
        _dest=${_v#*:}
        case "$_dest" in
        \[*\]:*) _host=${_dest%%]*}; _host=${_host#?}; _p=${_dest##*]:} ;;
        \[*\]) _host=${_dest%]}; _host=${_host#?}; _p= ;;
        *:*) _host=${_dest%:*}; _p=${_dest##*:} ;;
        *) _host=$_dest; _p= ;;
        esac
        _at=$_host; case "$_host" in *:*) _at="[$_host]" ;; esac
        _at=$_at${_p:+:$_p}
        if ! local_host "$_host"; then
            role_mx=1
            why_mx="Postfix hands mail to $_at, on another host ($_where)"
            break
        elif [ "$_p" = "$_port" ]; then
            role_mx=1; mx_local=1
            if [ "$has_scanner" = 1 ]; then
                why_mx="Postfix hands mail to maiad at $_at ($_where)"
            else
                why_mx="Postfix hands mail to $_at ($_where), but there is no maiad here"
            fi
            break
        else
            why_mx="Postfix hands mail to $_at ($_where), not to maiad's port $_port"
        fi
    done <"$tmp/filters"
    [ -z "$why_mx" ] && why_mx="Postfix here does not hand mail to a content filter"
    if [ "$role_mx" = 1 ] && ! postfix status >/dev/null 2>&1; then
        why_mx="$why_mx; Postfix is not running now"
    fi
    return 0
}

# db_describe FILE: the database FILE names (maia.conf, maiad.conf or
# config.php): its kind and host
db_describe() {
    perl -e '
        local $/; my $t = <>;
        my ($driver, $rest, $host);
        if ($t =~ /^\s*\$dsn\s*=\s*["\x27]dbi:(\w+):([^"\x27]*)/mi
                || $t =~ /^[^#\n]*["\x27]dbi:(\w+):([^"\x27]*)/mi) {
            ($driver, $rest) = ($1, $2);
        } elsif ($t =~ /^\s*\$maia_sql_dsn\s*=\s*["\x27](\w+):\/\/[^@"\x27]*@(?:\w+\()?([^:\/)"\x27]*)/m) {
            ($driver, $host) = ($1, $2);
        } elsif ($t =~ /^\s*\$maia_sql_dsn\s*=\s*["\x27](\w+):([^"\x27]*)/m) {
            ($driver, $rest) = ($1, $2);
        } else {
            exit 1;
        }
        if (defined $rest) {
            if ($rest =~ /=/) {
                ($host) = $rest =~ /(?:^|;)\s*host\s*=\s*([^;]*)/i;
            } else {
                $host = (split /:/, $rest)[1];
            }
        }
        my %kind = (mysql => "MySQL or MariaDB", mysqli => "MySQL or MariaDB", mariadb => "MariaDB",
                    pg => "PostgreSQL", pgsql => "PostgreSQL");
        printf "%s on %s", $kind{lc $driver} // $driver, ($host // "") eq "" ? "localhost" : $host;
    ' "$1" 2>/dev/null
}

# roles_find: what this host does; sets role_scan role_web role_cron
# role_mx, here_scan here_web here_cron, found_scan found_web found_cron
# (before any correction), scan_enabled scan_running, and why_* for each
roles_find() {
    here_scan=$has_scanner; here_cron=$has_scripts
    here_web=0; [ -n "$web_here" ] && here_web=1

    scan_enabled=0; scan_running=0; why_scan="maiad is not installed here"
    if [ "$has_scanner" = 1 ]; then
        _name=maiad
        if [ "${from_legacy:-0}" = 1 ]; then
            _name=$(basename "$lg_maiad")
            if [ -n "$lg_service" ]; then
                systemctl -q is-enabled "$lg_service" 2>/dev/null && scan_enabled=1
                systemctl -q is-active "$lg_service" 2>/dev/null && scan_running=1
                _name="$_name ($lg_service)"
            else
                # no service: its pid file, if it says
                _pid=$lg_pid
                [ -z "$_pid" ] && _pid=$(setting "$lg_maiad_conf" MYHOME)/amavisd.pid
                if [ -f "$_pid" ] && kill -0 "$(cat "$_pid")" 2>/dev/null; then
                    scan_running=1; lg_running_pid=$(cat "$_pid")
                fi
                _name="$_name (no service starts it)"
            fi
        else
            maiad_enabled && scan_enabled=1
            maiad_running && scan_running=1
        fi
        case "$scan_enabled$scan_running" in
        11) _how="set to start at boot, and running" ;;
        10) _how="set to start at boot, not running now" ;;
        01) _how="running, not set to start at boot" ;;
        *)  _how="not set to start at boot, and not running" ;;
        esac
        why_scan="$_name, $scan_conf: $_how"
    fi
    role_scan=0; [ "$scan_enabled$scan_running" != 00 ] && role_scan=1

    role_cron=0; why_cron="the Maia scripts are not here"
    if [ "$has_scripts" = 1 ]; then
        if _by=$(cron_runs "$scripts_here"); then
            role_cron=1; why_cron="the scripts, $scripts_here: cron runs them ($_by)"
        else
            why_cron="the scripts, $scripts_here: cron does not run them"
        fi
    fi

    role_web=0; why_web="the web interface is not here"
    if [ "$here_web" = 1 ]; then
        _what=$web_here
        [ -n "$web_left" ] && _what="$web_here (from before 1.05)"
        if _by=$(web_served "$web_here"); then
            role_web=1; why_web="$_what: $_by"
        else
            why_web="$_what: no web server here serves it"
        fi
    fi

    mx_find
    found_scan=$role_scan; found_web=$role_web; found_cron=$role_cron
    roles_by=
    return 0
}

roles_row() { printf '  %-5s %-10s %s\n' "$1" "$2" "$3"; }
# role_state ROLE: in use, dormant or not here; * where it was corrected
role_state() {
    eval "_r=\$role_$1; _f=\$found_$1; _h=\$here_$1"
    if [ "$_h" = 0 ]; then _s="not here"; elif [ "$_r" = 1 ]; then _s="in use"; else _s=dormant; fi
    [ "$_r" != "$_f" ] && _s="$_s*"
    echo "$_s"
}

# roles_show: the roles, the database, and what the upgrade does not touch
roles_show() {
    roles_row scan "$(role_state scan)" "$why_scan"
    roles_row web "$(role_state web)" "$why_web"
    roles_row cron "$(role_state cron)" "$why_cron"
    roles_row mx "$( [ "$role_mx" = 1 ] && echo yes || echo no)" "$why_mx"
    [ -n "$roles_by" ] && roles_changed && echo "  * as $roles_by; what is beside it is what was found"
    if [ -n "$db_file" ] && _db=$(db_describe "$db_file"); then
        echo "The database is $_db, as $db_file says."
    fi
    echo "The upgrade never installs, upgrades or removes a database server, and never"
    echo "changes Postfix. A dormant part is upgraded, but not started."
    if [ "$mx_local" = 1 ] && [ "$role_scan" != 1 ]; then
        warn "Postfix hands mail to maiad on this host, which will not run: mail waits in Postfix's queue"
    fi
}

roles_changed() {
    [ "$role_scan$role_web$role_cron" != "$found_scan$found_web$found_cron" ]
}

# roles_set WORDS: the roles named (scan web cron; mx is taken and changes
# nothing; none for none). Sets roles_error when they can not be.
roles_set() {
    _words=$(echo "$1" | tr ',' ' ')
    _scan=0; _web=0; _cron=0; _any=0
    for _w in $_words; do
        _any=1
        case "$_w" in
        scan) [ "$here_scan" = 1 ] || { roles_error="there is no maiad here: scan can not be a role of this host"; return 1; }; _scan=1 ;;
        web) [ "$here_web" = 1 ] || { roles_error="there is no web interface here: web can not be a role of this host"; return 1; }; _web=1 ;;
        cron) [ "$here_cron" = 1 ] || { roles_error="the Maia scripts are not here: cron can not be a role of this host"; return 1; }; _cron=1 ;;
        mx|none) ;;
        *) roles_error="$_w is not a role: scan, web, cron or mx (none, for none)"; return 1 ;;
        esac
    done
    [ "$_any" = 1 ] || { roles_error="no role named (none, for none)"; return 1; }
    role_scan=$_scan; role_web=$_web; role_cron=$_cron
    return 0
}

# roles_confirm: the roles shown, and corrected if they are not right;
# unattended, by installer.tmpl's ROLES line, if it has one
roles_confirm() {
    stage "What this host does for Maia"
    roles_show
    if [ "$UNATTENDED" = 1 ]; then
        grep -q '^ROLES=' installer.tmpl 2>/dev/null || return 0
        _line=$(sed -n 's/^ROLES=//p' installer.tmpl | tail -n 1)
        if ! roles_set "$_line"; then
            fail "installer.tmpl has ROLES=$_line: $roles_error. Nothing was changed."
            exit 1
        fi
        roles_by="installer.tmpl's ROLES line says"
        if roles_changed; then
            echo
            echo "installer.tmpl has ROLES=$_line:"
            roles_show
        fi
        return 0
    fi
    while :; do
        ask "Press Enter if this is right, or type this host's roles (scan web cron, or none):"
        read -r answer || answer=
        [ -z "$answer" ] && break
        if roles_set "$answer"; then
            roles_by="you said"
            echo
            roles_show
        else
            warn "$roles_error"
        fi
    done
    return 0
}
