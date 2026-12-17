#!/bin/sh
#
# FreeBSD fixer script
#

echo
echo "This script is meant to fix outliers in FreeBSD"
echo "that will allow Maia-Mailguard to work properly"
echo

# Install packages
echo "Updating the package catalogue"
pkg update

# PEAR fixes
echo "Downgrading pear-Log"
pkg delete -y -f "php*-pear-Log"
# from files/pear in Maia's source, without the network: PEAR is
# discontinued and pear.php.net is a static archive
gzip -dc "$(dirname "$0")/../../files/pear/Log-1.13.3.tgz" >/tmp/Log-1.13.3.tar
pear install --offline /tmp/Log-1.13.3.tar
rm -f /tmp/Log-1.13.3.tar

# Maia's own copies, from files/composer in Maia's source, without the
# network: Mail_mimeDecode as PHP 8 needs it, and Maia's IMAP client in place
# of PEAR's Net_IMAP (maia_copies, in freebsd/scripts/installer-lib.sh; the
# files they replace are kept as Mail/mimeDecode.php-orig and
# Net/IMAP.php-orig)
echo "Installing Maia's Mail_mimeDecode and IMAP client"
( cd "$(dirname "$0")/../.." && . ./freebsd/scripts/installer-lib.sh \
    && maia_copies /usr/local/share/pear )

# HTMLPurifier install
echo "Installing HTMLPurifier (side-loading)"
HTMLPF=`mktemp -d /tmp/htmlpf-XXXX`
fetch https://github.com/einheit/maia_mailguard_1.05/raw/refs/heads/master/files/htmlpurifier-4.18.0.tar.gz -o ${HTMLPF}/
tar -C /var -xzf ${HTMLPF}/htmlpurifier-4.18.0.tar.gz
if [ -e /var/htmlpurifier ]; then
	rm -rf /var/htmlpurifier
fi
mv /var/htmlpurifier-4.18.0 /var/htmlpurifier
chown -R root:wheel /var/htmlpurifier
rm -rf ${HTMLPF}
