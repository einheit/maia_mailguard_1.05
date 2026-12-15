#!/bin/sh
# Points config.php at the Smarty 3 that the Arch installer puts in
# /usr/share/php/Smarty, by taking the comment off config.php's own
# $smarty_path line for it. It looks for the line, not a line number, so it
# works whatever is above it in config.php.
#
# arch-fix-smarty-path.sh [config.php]   (default: the installed one)

FILE=${1:-/srv/http/maia/config.php}
set_line='^[[:space:]]*\$smarty_path = "/usr/share/php/Smarty";'

grep -q "$set_line" "$FILE" && exit 0
sed -i 's|^\([[:space:]]*\)//[[:space:]]*\(\$smarty_path = "/usr/share/php/Smarty";\)|\1\2|' "$FILE"
grep -q "$set_line" "$FILE" && exit 0

echo "$FILE has no \$smarty_path line for /usr/share/php/Smarty: add this one" >&2
echo '  $smarty_path = "/usr/share/php/Smarty";' >&2
exit 1
