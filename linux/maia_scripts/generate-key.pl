#!/usr/bin/env perl
#
# generate-key.pl: makes a key for Maia's Blowfish encryption of stored mail.
#
#   generate-key.pl > /path/to/blowfish.key
#
# then set $key_file to that file in maiad.conf and maia.conf, and in the
# web interface's system settings, and let only Maia's users read it.
#
# The key is 56 bytes, the length maiad reads from the file and requires:
# 42 random bytes from /dev/urandom, base64-encoded, so that the file can
# be copied and checked by eye. Nothing follows it, not even a newline:
# maiad reads the first 56 bytes of the file and the web interface all of
# it, so anything more would give the two different keys. (A newline is
# printed when the output goes to a terminal, for readability only.)
use strict;
use warnings;

use MIME::Base64;

open(my $random, '<:raw', '/dev/urandom')
    or die "generate-key.pl: cannot read /dev/urandom: $!\n";
my $bytes = '';
while (length($bytes) < 42) {
    my $got = sysread($random, $bytes, 42 - length($bytes), length($bytes));
    die "generate-key.pl: cannot read /dev/urandom: " . (defined $got ? "end of file" : $!) . "\n"
        if !$got;
}
close($random);

my $key = encode_base64($bytes, '');
die "generate-key.pl: the key came out " . length($key) . " bytes long, not 56\n"
    if length($key) != 56;

print $key;
print "\n" if -t STDOUT;
