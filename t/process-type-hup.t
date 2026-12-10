# vim:set ft= ts=4 sw=4 et fdm=marker:

our $SkipReason;

BEGIN {
    if ($ENV{TEST_NGINX_CHECK_LEAK}) {
        $SkipReason = "unavailable for the hup tests";

    } else {
        $ENV{TEST_NGINX_USE_HUP} = 1;
        undef $ENV{TEST_NGINX_USE_STAP};
    }
}

use lib '.';
use t::TestCore $SkipReason ? (skip_all => $SkipReason) : ();
use Cwd qw(cwd);

#worker_connections(1014);
master_process_enabled(1);
log_level('warn');

repeat_each(2);

plan tests => repeat_each() * (blocks() * 3);

my $pwd = cwd();

our $HttpConfig = <<_EOC_;
    lua_package_path '$t::TestCore::lua_package_path';
    lua_shared_dict agent_state 64k;

    init_by_lua_block {
        $t::TestCore::init_by_lua_block

        local process = require "ngx.process"
        local ok, err = process.enable_privileged_agent()
        if not ok then
            ngx.log(ngx.ERR, "enable_privileged_agent failed: ", err)
        end
    }

    init_worker_by_lua_block {
        local typ = require "ngx.process".type()

        if typ == "privileged agent" then
            -- The shared dictionary survives a reload.
            assert(ngx.shared.agent_state:set("pid", ngx.worker.pid()))
        end
    }
_EOC_

#no_diff();
no_long_string();
check_accum_error_log();
run_tests();

__DATA__

=== TEST 1: HUP starts a new privileged agent
--- http_config eval: $::HttpConfig
--- config
    # The graceful reload can drain the QUIC connection during this request.
    location = /t {
        content_by_lua_block {
            local typ = require "ngx.process".type
            local agent_state = ngx.shared.agent_state

            local function wait_for_agent(previous_pid)
                local deadline = ngx.now() + 3
                repeat
                    local pid = agent_state:get("pid")
                    if pid and pid ~= previous_pid then
                        return pid
                    end

                    ngx.sleep(0.01)
                until ngx.now() >= deadline
            end

            local f, err = io.open(ngx.config.prefix() .. "/logs/nginx.pid", "r")
            if not f then
                ngx.say("failed to open nginx.pid: ", err)
                return
            end

            local pid = f:read()
            f:close()

            local previous_pid = wait_for_agent()
            if not previous_pid then
                ngx.say("initial privileged agent did not start")
                return
            end

            ngx.say("type: ", typ())
            os.execute("kill -HUP " .. pid)

            if not wait_for_agent(previous_pid) then
                ngx.say("privileged agent did not restart")
                return
            end

            ngx.say("privileged agent restarted")
        }
    }
--- request
GET /t
--- response_body
type: worker
privileged agent restarted
--- no_error_log
[error]
--- skip_nginx: 3: < 1.11.2
--- no_http3
--- timeout: 8
