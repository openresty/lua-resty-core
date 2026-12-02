package t::TestCore::SSL;

use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw($nginx_build $boringssl $unexpected_ssl_crit);

my $nginx = $ENV{TEST_NGINX_BINARY} || 'nginx';
our $nginx_build = `$nginx -V 2>&1`;
die "failed to run nginx -V: $nginx_build" if $?;
our $boringssl = $nginx_build =~ /\bBoringSSL\b/;

# BoringSSL logs the failed handshake at crit when a test clears the certificate.
our $unexpected_ssl_crit = $boringssl
    ? qr/\[crit\](?! .*?SSL_do_handshake\(\) failed .*?OPENSSL_internal:(?:NO_CERTIFICATE_SET|SSLV3_ALERT_HANDSHAKE_FAILURE))/
    : '[crit]';

1;
