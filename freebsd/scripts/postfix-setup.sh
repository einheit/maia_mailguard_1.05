echo
echo "setting up postfix for maia spam/virus filtering"
echo

cp /usr/local/etc/postfix/main.cf /usr/local/etc/postfix/main.cf-save-$$
cp /usr/local/etc/postfix/master.cf /usr/local/etc/postfix/master.cf-save-$$

# master.cf gets its maia entries from the installer, after this script

# Postfix looks local recipients up in the aliases database, which a
# fresh system does not have yet; without it mail for local addresses is
# deferred with "Temporary lookup failure"
[ -f /etc/aliases.db ] || postalias /etc/aliases

postconf -e inet_interfaces=all
postconf -e content_filter=maia:[127.0.0.1]:10024
# messages of up to 25 MB, as maiad takes (installer-lib.sh)
if [ -f ./freebsd/scripts/installer-lib.sh ]; then
  . ./freebsd/scripts/installer-lib.sh
  pf_message_size postconf
fi

# need to add headers to the emails from maia
# due to failure of pear mail to add message-id
postconf -e always_add_missing_headers=yes


hostname=`grep FQDN installer.tmpl | awk -F\= '{ print $2 }'`
domain=`grep DOMAIN installer.tmpl | awk -F\= '{ print $2 }'`
postconf -e myhostname=${hostname}
postconf -e mydomain=${domain}

# do we need to add a relayhost?
relayhost=`grep RELAY installer.tmpl | awk -F\= '{ print $2 }'`
addrelay=`echo $relayhost | wc -l`
[ $addrelay ] && postconf -e relayhost=$relayhost

# the calling script needs to restart postfix after this returns
