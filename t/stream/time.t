# vim:set ft= ts=4 sw=4 et fdm=marker:
use lib '.';
use t::TestCore::Stream;

repeat_each(2);

plan tests => repeat_each() * (blocks() * 6);

no_long_string();
check_accum_error_log();
run_tests();

__DATA__

=== TEST 1: ngx.now()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.now()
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



=== TEST 2: ngx.time()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.time()
        end
        ngx.say(t > 1400960598)
        local diff = os.time() - t
        ngx.say("<= 1: ", diff <= 1)
    }
--- stream_response
true
<= 1: true

--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 3: ngx.update_time()
--- stream_server_config
    content_by_lua_block {
        local start = ngx.now()
        for _ = 1, 1e5 do
            ngx.update_time()
        end
        ngx.say(ngx.now() - start > 0)
    }
--- stream_response
true
--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 4: ngx.today()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.today()
        end
        ngx.say(t)
    }
--- stream_response_like: ^\d{4}-\d{2}-\d{2}
--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 5: ngx.localtime()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.localtime()
        end
        ngx.say(t)
    }
--- stream_response_like: ^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$
--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 6: ngx.utctime()
--- stream_server_config
    content_by_lua_block {
        local t
        for i = 1, 500 do
            t = ngx.utctime()
        end
        ngx.say(t)
    }
--- stream_response_like: ^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$
--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):3 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 7: "resty.core.time".monotonic_msec
--- stream_server_config
    content_by_lua_block {
        local cur_msec = require "resty.core.time".monotonic_msec
        local ffi = require "ffi"
        ffi.cdef[[extern volatile uintptr_t ngx_current_msec;]]
        ngx.update_time()

        local t
        for i = 1, 500 do
            t = cur_msec()
        end
        ngx.say("matches nginx cached milliseconds: ",
                t == tonumber(ffi.C.ngx_current_msec))
    }
--- stream_response
matches nginx cached milliseconds: true

--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):8 loop\]/
--- no_error_log
[error]
bad argument type
stitch



=== TEST 8: "resty.core.time".monotonic_time
--- stream_server_config
    content_by_lua_block {
        local cur_time = require "resty.core.time".monotonic_time
        local ffi = require "ffi"
        ffi.cdef[[extern volatile uintptr_t ngx_current_msec;]]
        ngx.update_time()

        local t
        for i = 1, 500 do
            t = cur_time()
        end
        ngx.say("matches nginx cached seconds: ",
                t == tonumber(ffi.C.ngx_current_msec) / 1000)
    }
--- stream_response
matches nginx cached seconds: true

--- error_log eval
qr/\[TRACE\s+\d+ content_by_lua\(nginx\.conf:\d+\):8 loop\]/
--- no_error_log
[error]
bad argument type
stitch
