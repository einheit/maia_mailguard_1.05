#!/bin/sh
# pkgsrc-perl.sh FILE...: points each Perl program at pkgsrc's Perl. maiad
# and Maia's scripts are the Linux copies, which start with #!/usr/bin/perl
# (or #!/usr/bin/env perl); NetBSD has no Perl of its own, and pkgsrc's is
# /usr/pkg/bin/perl. The first line is rewritten in place, its options
# kept (maiad's -T, the -w of some scripts); other files are left alone.
# installers/netbsd.sh runs it on what it installs, and
# upgrade/maia-upgrade.sh on the copies it installs from.

for f in "$@"; do
  [ -f "$f" ] || continue
  case "$(head -n 1 "$f")" in
  '#!/usr/bin/perl'|'#!/usr/bin/perl '*|'#!/usr/bin/env perl'|'#!/usr/bin/env perl '*)
    sed -e '1s|^#!/usr/bin/env perl|#!/usr/pkg/bin/perl|' \
        -e '1s|^#!/usr/bin/perl|#!/usr/pkg/bin/perl|' "$f" >"$f.pkgsrc-perl" \
      && cat "$f.pkgsrc-perl" >"$f"
    rm -f "$f.pkgsrc-perl"
    ;;
  esac
done
exit 0
