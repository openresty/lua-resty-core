# vim:set ft= ts=4 sw=4 et fdm=marker:

use Test::Nginx::Socket::Lua 'no_plan';
use lib '.';
use t::TestCore;
use t::TestCore::DNS qw(set_dns_fixture);

repeat_each(1);

my $dns_port = get_unused_port(20000);

add_block_preprocessor(sub {
    set_dns_fixture(shift, 'http_config', $HttpConfig, $dns_port);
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
            ngx.say(resolver.resolve("::ffff:192.0.2.1"))
            ngx.say(resolver.resolve("::ffff:255.255.255.255"))
            ngx.say(resolver.resolve("2001:db8:1:2:3:4:5::"))
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
255.255.255.255
2001:db8::1
::ffff:192.0.2.1
::ffff:255.255.255.255
2001:db8:1:2:3:4:5::
--- no_error_log
[error]



=== TEST 6: invalid names and no configured resolver
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local hosts = {
                "", "example\0.test", "no-dns.example",
                "192.0..1", ".192.0.2", "192.0.2.",
                "192.0000.2.1", "192.00.2.1", "::ffff:192.0..1",
                "::ffff:192.0000.2.1", ":1:2:3:4:5:6:7:8", "2001:db8::1:",
                "2001:db8::1::", "2001:db8:1:2:3:4:5:::",
                "2001:db8:1:2:3:4:5:6::",
            }
            for _, host in ipairs(hosts) do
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
nil: no resolver defined to resolve "192.0..1"
nil: no resolver defined to resolve ".192.0.2"
nil: no resolver defined to resolve "192.0.2."
nil: no resolver defined to resolve "192.0000.2.1"
nil: no resolver defined to resolve "192.00.2.1"
nil: no resolver defined to resolve "::ffff:192.0..1"
nil: no resolver defined to resolve "::ffff:192.0000.2.1"
nil: no resolver defined to resolve ":1:2:3:4:5:6:7:8"
nil: no resolver defined to resolve "2001:db8::1:"
nil: no resolver defined to resolve "2001:db8::1::"
nil: no resolver defined to resolve "2001:db8:1:2:3:4:5:::"
nil: no resolver defined to resolve "2001:db8:1:2:3:4:5:6::"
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



=== TEST 13: cancel another waiter while processing the DNS response
--- dns: A
--- config
    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local a = ngx.thread.spawn(resolver.resolve, "same.example")
            local b = ngx.thread.spawn(resolver.resolve, "same.example")

            local ok, address = ngx.thread.wait(b)
            ngx.say(ok, ": ", address)
            ngx.say(ngx.thread.kill(a))
            ngx.sleep(0.01)
        }
    }
--- request
GET /t
--- response_body
true: 192.0.2.1
1
--- no_error_log
[error]
[alert]



=== TEST 14: release a canceled query even with resolver_timeout disabled
--- dns: DROP
--- config
    resolver_timeout 0ms;

    location = /t {
        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local co = ngx.thread.spawn(resolver.resolve, "silent.example")
            ngx.say(ngx.thread.kill(co))
            -- Let the posted cancellation run before sending the response.
            ngx.sleep(0.01)
        }
    }
--- request
GET /t
--- response_body
1
--- error_log
lua resolver canceled lookup
--- no_error_log
[error]
[alert]



=== TEST 15: return one of multiple DNS addresses
--- dns: MULTIPLE_A
--- config
    location = /t {
        content_by_lua_block {
            local resolve = require("ngx.resolver").resolve
            ngx.say(resolve("multi.example"))

            for _ = 1, 3 do
                local addr, err = resolve("multi.example")
                assert(addr == "192.0.2.1" or addr == "192.0.2.2", err or addr)
            end

            ngx.say("cache returned a DNS answer")
        }
    }
--- request
GET /t
--- response_body
192.0.2.1
cache returned a DNS answer
--- no_error_log
[error]
