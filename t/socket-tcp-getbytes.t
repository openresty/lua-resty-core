# vim:set ft= ts=4 sw=4 et fdm=marker:

use lib '.';
use t::TestCore;

repeat_each(1);
plan tests => repeat_each() * blocks() * 3;
run_tests();

__DATA__

=== TEST 1: the method follows the outgoing socket and is optional on older backends
--- config
    location = /t {
        content_by_lua_block {
            local s = ngx.socket.tcp()
            if not debug.getregistry().__tcp_upstream_userdata_mt then
                assert(s.getbytes == nil)
            else
                local function check(a, b)
                    local sent, received = s:getbytes()
                    assert(sent == a and received == b)
                end
                check(0, 0)
                assert(s:connect("127.0.0.1", $TEST_NGINX_RAND_PORT_1))
                assert(s:send("ping"))
                assert(s:receive(4) == "pong")
                check(4, 4)
                s:close()
                check(4, 4)
            end
            ngx.say("ok")
        }
    }
--- request
GET /t
--- response_body
ok
--- tcp_listen: $TEST_NGINX_RAND_PORT_1
--- tcp_reply: pong
--- no_error_log
[error]
