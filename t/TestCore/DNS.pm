package t::TestCore::DNS;

use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw(set_dns_fixture);


sub set_dns_fixture {
    my ($block, $section, $default_config, $port) = @_;
    my $dns = $block->dns;
    return unless defined $dns;

    my $family = $dns eq 'AAAA' ? 'ipv4=off' : 'ipv6=off';
    my $config = $block->$section // $default_config;
    $block->set_value($section, $config . qq{
        resolver 127.0.0.1:$port $family valid=30s;
        resolver_timeout 1s;
    });

    $block->set_value('udp_listen', $port);
    $block->set_value('udp_reply', sub {
        my ($query) = @_;
        return [] if $dns eq 'DROP';

        my $id = substr($query, 0, 2);
        my $question = substr($query, 12);
        if ($dns eq 'NXDOMAIN') {
            return $id . pack('n5', 0x8183, 1, 0, 0, 0) . $question;
        }

        my ($type, @records) = $dns eq 'AAAA'
            ? (28, pack('n8', 0x2001, 0xdb8, 0, 0, 0, 0, 0, 1))
            : (1, pack('C4', 192, 0, 2, 1));

        push @records, pack('C4', 192, 0, 2, 2) if $dns eq 'MULTIPLE_A';
        my $answers = join '', map {
            pack('nnnNn', 0xc00c, $type, 1, 30, length($_)) . $_
        } @records;

        return $id . pack('n5', 0x8180, 1, scalar(@records), 0, 0) . $question
            . $answers;
    });
}


1;
