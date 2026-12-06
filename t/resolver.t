# vim:set ft= ts=4 sw=4 et fdm=marker:

use Test::Nginx::Socket::Lua 'no_plan';
use lib '.';
use t::TestCore;

repeat_each(1);

$ENV{TEST_NGINX_DNS_PORT} = get_unused_port(20000);

add_block_preprocessor(sub {
    my $block = shift;
    my $dns = $block->dns;
    return unless defined $dns;

    my $family = $dns eq 'AAAA' ? 'ipv4=off' : 'ipv6=off';
    my $http_config = $block->http_config // $HttpConfig;
    $block->set_value('http_config', $http_config . qq{
        resolver 127.0.0.1:$ENV{TEST_NGINX_DNS_PORT} $family valid=30s;
        resolver_timeout 1s;
    });

    $block->set_value('udp_listen', $ENV{TEST_NGINX_DNS_PORT});
    $block->set_value('udp_reply', sub {
        my ($query) = @_;
        return [] if $dns eq 'DROP';

        my $id = substr($query, 0, 2);
        my $question = substr($query, 12);
        if ($dns eq 'NXDOMAIN') {
            return $id . pack('n5', 0x8183, 1, 0, 0, 0) . $question;
        }

        my ($type, $data) = $dns eq 'AAAA'
            ? (28, pack('n8', 0x2001, 0xdb8, 0, 0, 0, 0, 0, 1))
            : (1, pack('C4', 192, 0, 2, 1));

        return $id . pack('n5', 0x8180, 1, 1, 0, 0) . $question
            . pack('nnnNn', 0xc00c, $type, 1, 30, length($data)) . $data;
    });
});

run_tests();

__DATA__

=== TEST 1: resolve in rewrite phase and reuse the cached answer
--- dns: A
--- config
    rewrite_by_lua_block {
        local resolver = require "ngx.resolver"
        local host = "Rewrite.Example"
        ngx.ctx.addr = assert(resolver.resolve(host))
        ngx.ctx.host = host
    }

    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local ctx = ngx.ctx
            ngx.say(ctx.addr)
            ngx.say(ctx.host)
            ngx.say(resolver.resolve("rewrite.example"))
            ngx.say(resolver.resolve("rewrite.example"))
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
Rewrite.Example
192.0.2.1
192.0.2.1
--- grep_error_log: resolve cached
--- grep_error_log_out
resolve cached
resolve cached
--- no_error_log
[error]



=== TEST 2: resolve in access phase
--- dns: A
--- config
    access_by_lua_block {
        local resolver = require "ngx.resolver"
        ngx.ctx.addr = assert(resolver.resolve("access.example"))
    }

    location = /t {
        content_by_lua_block {
            ngx.say(ngx.ctx.addr)
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
--- no_error_log
[error]



=== TEST 3: resolve on a timer
--- dns: A
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local semaphore = require "ngx.semaphore"
            local sem = assert(semaphore.new())
            local addr, err
            assert(ngx.timer.at(0, function(premature)
                if not premature then
                    addr, err = resolver.resolve("timer.example")
                    sem:post()
                end
            end))
            assert(sem:wait(2))
            ngx.say(addr or err)
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
--- no_error_log
[error]



=== TEST 4: request an IPv6 answer
--- dns: AAAA
--- skip_eval: 3: $ENV{TEST_NGINX_VERSION_NUM} < 1023001
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            ngx.say(resolver.resolve("ipv6.example", false, true))
        }
    }
--- request
GET /t
--- response_body
2001:db8::1
--- no_error_log
[error]



=== TEST 5: IP literals without a resolver
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            ngx.say(resolver.resolve("192.0.2.1"))
            ngx.say(resolver.resolve("255.255.255.255"))
            ngx.say(resolver.resolve("2001:db8::1"))
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
255.255.255.255
2001:db8::1
--- no_error_log
[error]



=== TEST 6: invalid names and no configured resolver
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            for _, host in ipairs({ "", "example\0.test", "no-dns.example" }) do
                local addr, err = resolver.resolve(host)
                ngx.say(addr, ": ", err)
            end
        }
    }
--- request
GET /t
--- response_body
nil: invalid hostname
nil: invalid hostname
nil: no resolver defined to resolve "no-dns.example"
--- no_error_log
[error]



=== TEST 7: receive an NXDOMAIN answer
--- dns: NXDOMAIN
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local addr, err = resolver.resolve("missing.example")
            ngx.say(addr, ": ", err)
        }
    }
--- request
GET /t
--- response_body
nil: missing.example could not be resolved (3: Host not found)
--- no_error_log
[error]



=== TEST 8: pending requests and a synchronous literal lookup
--- dns: A
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local a = ngx.thread.spawn(resolver.resolve, "shared.example")
            local b = ngx.thread.spawn(resolver.resolve, "shared.example")
            ngx.say(resolver.resolve("::1"))
            local ok, addr = ngx.thread.wait(a)
            ngx.say(ok, ": ", addr)
            ok, addr = ngx.thread.wait(b)
            ngx.say(ok, ": ", addr)
        }
    }
--- request
GET /t
--- response_body
::1
true: 192.0.2.1
true: 192.0.2.1
--- no_error_log
[error]



=== TEST 9: cancel one of two pending queries for the same name
--- dns: A
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local a = ngx.thread.spawn(resolver.resolve, "shared.example")
            local b = ngx.thread.spawn(resolver.resolve, "shared.example")
            ngx.say(ngx.thread.kill(a))
            local ok, addr = ngx.thread.wait(b)
            ngx.say(ok, ": ", addr)
        }
    }
--- request
GET /t
--- response_body
1
true: 192.0.2.1
--- no_error_log
[error]



=== TEST 10: reject calls in header filter phase
--- config
    location = /t {
        header_filter_by_lua_block {
            local resolver = require "ngx.resolver"
            local ok, err = pcall(resolver.resolve, "example.test")
            ngx.header["X-Resolver-Context"] = not ok
                and string.find(err, "API disabled in the context of "
                                     .. "header_filter_by_lua*", 1, true)
                and "disabled" or "unexpected"
        }

        content_by_lua_block {
            ngx.say("ok")
        }
    }
--- request
GET /t
--- response_headers
X-Resolver-Context: disabled
--- response_body
ok
--- no_error_log
[error]



=== TEST 11: no answer matches the requested address family
--- dns: A
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local addr, err = resolver.resolve("ipv4-only.example", false, true)
            ngx.say(addr, ": ", err)
        }
    }
--- request
GET /t
--- response_body
nil: no suitable address found for ipv4-only.example out of 1 received
--- no_error_log
[error]



=== TEST 12: time out a query with no DNS response
--- dns: DROP
--- config
    resolver_timeout 50ms;

    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local addr, err = resolver.resolve("timeout.example")
            ngx.say(addr, ": ", err)
        }
    }
--- request
GET /t
--- response_body_like: ^nil: timeout\.example could not be resolved \(\d+: Operation timed out\)\n$
--- no_error_log
[error]
