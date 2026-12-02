package t::TestCore::Mockeagain;

use strict;
use warnings;

sub import {
    my $preload = join ' ', grep { defined }
        @ENV{qw(TEST_NGINX_LD_PRELOAD LD_PRELOAD)};
    if ($preload !~ /\bmockeagain\.so\b/) {
        $ENV{TEST_NGINX_LD_PRELOAD} = join ' ', grep { defined && length }
            $ENV{TEST_NGINX_LD_PRELOAD}, 'mockeagain.so';
    }

    $ENV{MOCKEAGAIN} = ($ENV{MOCKEAGAIN} || '') eq 'r' ? 'rw' : 'w';
    $ENV{TEST_NGINX_EVENT_TYPE} = 'poll';
    $ENV{TEST_NGINX_POSTPONE_OUTPUT} = 1;
}

1;
