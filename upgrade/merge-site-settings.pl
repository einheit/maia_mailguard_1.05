#!/usr/bin/perl
# merge-site-settings.pl TEMPLATE CURRENT
#
# Prints TEMPLATE, one of the configuration templates in linux/cfg_tpl or
# freebsd/cfg_template, with the settings the installer fills in for a site
# (the database, the host and domain names, the web interface's address)
# taken from CURRENT, the configuration file in use on this host. The result
# is this version's configuration file as the installer would have written it
# for this host: maia-upgrade.sh puts it beside the file in use as .pkgnew,
# so that the two differ only where this version's defaults do.
#
# A template line is a site setting when it assigns a value with a
# placeholder in it (__DBHOST__ and the like, or example.com in the web
# interface's address). It is replaced by the line in CURRENT that assigns
# the same variable, when CURRENT has exactly one such line that is not a
# comment; otherwise it is left as it is.
use strict;
use warnings;

@ARGV == 2 or die "usage: $0 TEMPLATE CURRENT\n";
my ($template, $current) = @ARGV;

sub read_lines {
    my ($file) = @_;
    open(my $fh, '<', $file) or die "$file: $!\n";
    my @lines = <$fh>;
    close($fh);
    return @lines;
}

sub is_comment { return $_[0] =~ m{^\s*(?:#|//)}; }

# The variable a line assigns, as written: '$dsn', '@lookup_sql_dsn', ...
sub assigned {
    my ($line) = @_;
    return undef if is_comment($line);
    return $1 if $line =~ /^\s*([\$\@%][A-Za-z_][A-Za-z0-9_]*)\s*=/;
    return undef;
}

my %site;
foreach my $line (read_lines($current)) {
    my $var = assigned($line);
    next unless defined $var;
    push(@{ $site{$var} }, $line);
}

foreach my $line (read_lines($template)) {
    my $var = assigned($line);
    if (defined $var && ($line =~ /__[A-Z]+__/ || $line =~ /example\.com/)
            && $site{$var} && @{ $site{$var} } == 1) {
        print $site{$var}[0];
    } else {
        print $line;
    }
}
