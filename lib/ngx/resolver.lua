local ffi = require "ffi"
local base = require "resty.core.base"

local ffi_str = ffi.string
local get_request = base.get_request
local get_string_buf = base.get_string_buf
local get_size_ptr = base.get_size_ptr
local co_yield = coroutine._yield
local error = error
local type = type

local FFI_OK = base.FFI_OK
local FFI_AGAIN = base.FFI_AGAIN
local FFI_BAD_CONTEXT = base.FFI_BAD_CONTEXT
local FFI_NO_REQ_CTX = base.FFI_NO_REQ_CTX
local BUF_SIZE = 512


base.allows_subsystem("http", "stream")

local ngx_lua_ffi_resolver_resolve

if ngx.config.subsystem == "http" then
    ffi.cdef[[
    int ngx_http_lua_ffi_resolver_resolve(ngx_http_request_t *r,
        const unsigned char *hostname, size_t hostname_len, int ipv4, int ipv6,
        unsigned char *buf, size_t *len);
    ]]

    ngx_lua_ffi_resolver_resolve = ffi.C.ngx_http_lua_ffi_resolver_resolve

else
    ffi.cdef[[
    int ngx_stream_lua_ffi_resolver_resolve(ngx_stream_lua_request_t *r,
        const unsigned char *hostname, size_t hostname_len, int ipv4, int ipv6,
        unsigned char *buf, size_t *len);
    ]]

    ngx_lua_ffi_resolver_resolve = ffi.C.ngx_stream_lua_ffi_resolver_resolve
end

local _M = { version = base.version }


local function resolve(hostname, ipv4, ipv6)
    if type(hostname) ~= "string" then
        error("hostname must be a string", 2)
    end

    local r = get_request()
    if not r then
        error("no request found", 2)
    end

    local buf = get_string_buf(BUF_SIZE)
    local len = get_size_ptr()
    len[0] = BUF_SIZE

    local rc = ngx_lua_ffi_resolver_resolve(r, hostname, #hostname,
                                           ipv4 == false and 0 or 1,
                                           ipv6 and 1 or 0, buf, len)
    if rc == FFI_AGAIN then
        return co_yield()
    end

    if rc == FFI_OK then
        return ffi_str(buf, len[0])
    end

    if rc == FFI_NO_REQ_CTX then
        error("no request ctx found", 2)
    end

    local err = ffi_str(buf, len[0])
    if rc == FFI_BAD_CONTEXT then
        error(err, 2)
    end

    return nil, err
end


_M.resolve = resolve

return _M
