# vim:set ft= ts=4 sw=4 et fdm=marker:
use lib '.';
use t::TestCore::Stream;

repeat_each(2);

plan tests => repeat_each() * (blocks() * 6);

no_long_string();
check_accum_error_log();
run_tests();

__DATA__

=== TEST 1: ngx.req.start_time()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.req.start_time()
        end
        ngx.sleep(0.10)
        local elapsed_ms = math.floor((ngx.now() - t) * 1000 + 0.5)
        ngx.say(t > 1399867351)
        ngx.say(">= 99 ms: ", elapsed_ms >= 99)
        ngx.say("< 110 ms: ", elapsed_ms < 110)
        -- ngx.say(t, " ", elapsed_ms)
    }
--- stream_response
true
>= 99 ms: true
< 110 ms: true

--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 2: get dst address
SO_ORIGINAL_DST is only enable when the flow is redirect by iptables
--- stream_server_config
    content_by_lua_block {
        local dst_addr = ngx.req.get_original_addr()
        ngx.say("origin addr: ", dst_addr)
    }
--- stream_response eval
qr/127.0.0.1:\d+/
--- no_error_log
[error]
[alert]
[crit]
[crit2]
--- SKIP
