# vim:set ft= ts=4 sw=4 et fdm=marker:

use Test::Nginx::Socket::Lua::Stream 'no_plan';
use lib '.';
use t::TestCore::Stream;
use t::TestCore::DNS qw(set_dns_fixture);

repeat_each(1);

my $dns_port = get_unused_port(20000);

add_block_preprocessor(sub {
    set_dns_fixture(shift, 'stream_config', $StreamConfig, $dns_port);
});

run_tests();

__DATA__

=== TEST 1: resolve in preread and use the cached answer in content
--- dns: A
--- stream_server_config
    preread_by_lua_block {
        local resolver = require "ngx.resolver"
        local host = "Preread.Example"
        local ctx = ngx.ctx
        ctx.addr = assert(resolver.resolve(host))
        ctx.host = host
    }

    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local ctx = ngx.ctx
        ngx.say(ctx.addr)
        ngx.say(ctx.host)
        ngx.say(resolver.resolve("preread.example"))
    }
--- stream_response
192.0.2.1
Preread.Example
192.0.2.1
--- grep_error_log: resolve cached
--- grep_error_log_out
resolve cached
--- no_error_log
[error]



=== TEST 2: cancel a pending waiter without canceling a coalesced lookup
--- dns: A
--- stream_server_config
    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local a = ngx.thread.spawn(resolver.resolve, "shared.example")
        local b = ngx.thread.spawn(resolver.resolve, "shared.example")
        ngx.say(resolver.resolve("::1"))
        ngx.say(ngx.thread.kill(a))
        local ok, address = ngx.thread.wait(b)
        ngx.say(ok, ": ", address)
    }
--- stream_response
::1
1
true: 192.0.2.1
--- no_error_log
[error]
[alert]



=== TEST 3: resume from the DNS callback and cancel another waiter
--- dns: A
--- stream_server_config
    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local a = ngx.thread.spawn(resolver.resolve, "same.example")
        local b = ngx.thread.spawn(resolver.resolve, "same.example")

        local ok, address = ngx.thread.wait(b)
        ngx.say(ok, ": ", address)
        ngx.say(ngx.thread.kill(a))
        ngx.sleep(0.01)
    }
--- stream_response
true: 192.0.2.1
1
--- no_error_log
[error]
[alert]



=== TEST 4: resolve an IPv6 address on a timer
--- dns: AAAA
--- skip_eval: 3: $ENV{TEST_NGINX_VERSION_NUM} < 1023001
--- stream_server_config
    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local semaphore = require "ngx.semaphore"
        local sem = assert(semaphore.new())
        local addr, err
        assert(ngx.timer.at(0, function(premature)
            if not premature then
                addr, err = resolver.resolve("timer.example", false, true)
                sem:post()
            end
        end))
        assert(sem:wait(2))
        ngx.say(addr or err)
    }
--- stream_response
2001:db8::1
--- no_error_log
[error]



=== TEST 5: literal addresses and invalid hostnames without a resolver
--- stream_server_config
    content_by_lua_block {
        local resolver = require "ngx.resolver"
        ngx.say(resolver.resolve("255.255.255.255"))
        ngx.say(resolver.resolve("::ffff:192.0.2.1"))
        ngx.say(resolver.resolve("::ffff:255.255.255.255"))
        ngx.say(resolver.resolve("2001:db8:1:2:3:4:5::"))
        local hosts = {
            "", "example\0.test", "no-resolver.example",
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
--- stream_response
255.255.255.255
::ffff:192.0.2.1
::ffff:255.255.255.255
2001:db8:1:2:3:4:5::
nil: invalid hostname
nil: invalid hostname
nil: no resolver defined to resolve "no-resolver.example"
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



=== TEST 6: receive an NXDOMAIN answer
--- dns: NXDOMAIN
--- stream_server_config
    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local addr, err = resolver.resolve("missing.example")
        ngx.say(addr, ": ", err)
    }
--- stream_response
nil: missing.example could not be resolved (3: Host not found)
--- no_error_log
[error]



=== TEST 7: time out a query with no DNS response
--- dns: DROP
--- stream_server_config
    resolver_timeout 50ms;

    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local addr, err = resolver.resolve("timeout.example")
        ngx.say(addr, ": ", err)
    }
--- stream_response_like: ^nil: timeout\.example could not be resolved \(\d+: Operation timed out\)\n$
--- no_error_log
[error]



=== TEST 8: release a canceled query even with resolver_timeout disabled
--- dns: DROP
--- stream_server_config
    resolver_timeout 0ms;

    content_by_lua_block {
        local resolver = require "ngx.resolver"
        local co = ngx.thread.spawn(resolver.resolve, "silent.example")
        ngx.say(ngx.thread.kill(co))
        -- Let the posted cancellation run before closing the session.
        ngx.sleep(0.01)
    }
--- stream_response
1
--- error_log
stream lua resolver canceled lookup
--- no_error_log
[error]
[alert]



=== TEST 9: reject calls in log phase
--- stream_server_config
    content_by_lua_block {
        ngx.say("ok")
    }

    log_by_lua_block {
        local resolver = require "ngx.resolver"
        local ok, err = pcall(resolver.resolve, "example.test")
        ngx.log(ngx.INFO, "resolver call in log phase: ", ok, ": ", err)
    }
--- stream_response
ok
--- error_log
API disabled in the context of log_by_lua*
--- no_error_log
[error]



=== TEST 10: return one of multiple DNS addresses
--- dns: MULTIPLE_A
--- stream_server_config
    content_by_lua_block {
        local resolve = require("ngx.resolver").resolve
        ngx.say(resolve("multi.example"))

        for _ = 1, 3 do
            local addr, err = resolve("multi.example")
            assert(addr == "192.0.2.1" or addr == "192.0.2.2", err or addr)
        end

        ngx.say("cache returned a DNS answer")
    }
--- stream_response
192.0.2.1
cache returned a DNS answer
--- no_error_log
[error]
