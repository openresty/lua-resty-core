Name
====

`ngx.resolver` - Lua API for Nginx core's dynamic resolver.

Table of Contents
=================

* [Name](#name)
* [Status](#status)
* [Synopsis](#synopsis)
* [Methods](#methods)
    * [resolve](#resolve)
* [Community](#community)
    * [English Mailing List](#english-mailing-list)
    * [Chinese Mailing List](#chinese-mailing-list)
* [Bugs and Patches](#bugs-and-patches)
* [Author](#author)
* [Copyright and License](#copyright-and-license)
* [See Also](#see-also)

Status
======

TBD

Synopsis
========

```nginx
 http {
     resolver 127.0.0.1;

     upstream backend {
         server 0.0.0.0;

         balancer_by_lua_block {
             local balancer = require 'ngx.balancer'

             local ctx = ngx.ctx
             local ok, err = balancer.set_current_peer(ctx.peer_addr, ctx.peer_port)
             if not ok then
                 ngx.log(ngx.ERR, "failed to set the peer: ", err)
                 ngx.exit(500)
             end
         }
     }

     server {
         listen 8080;

         access_by_lua_block {
             local resolver = require 'ngx.resolver'

             local ctx = ngx.ctx
             local addr, err = resolver.resolve('google.com', true, false)
             if not addr then
                 ngx.log(ngx.ERR, "failed to resolve the peer: ", err)
                 return ngx.exit(502)
             end

             ctx.peer_addr = addr
             ctx.peer_port = 80
         }

         location / {
             proxy_pass http://backend;
         }
     }
 }
```

In a stream server, use the same API with the stream `resolver` directive.

```nginx
stream {
    resolver 127.0.0.1;

    server {
        listen 9000;

        content_by_lua_block {
            local resolver = require "ngx.resolver"
            local addr, err = resolver.resolve("backend.example")
            if not addr then
                ngx.log(ngx.ERR, "failed to resolve the backend: ", err)
                return
            end

            ngx.say(addr)
        }
    }
}
```

[Back to TOC](#table-of-contents)

## Methods

resolve
-----------------
**syntax:** *address, err = resolver.resolve(hostname, ipv4, ipv6)*

**context:** HTTP and stream phases that allow yielding. These include HTTP
`rewrite_by_lua*` and `access_by_lua*`, stream `preread_by_lua*`, and
`content_by_lua*`, `ngx.timer.*`, and yieldable SSL phases in both subsystems.

Resolves the string `hostname` with the Nginx core resolver configured for the
current HTTP request or stream session. Returns one IP address as a string,
or `nil, err` when the lookup fails. A lookup can yield while waiting for DNS.
Passing an IP literal returns that string directly without a DNS lookup.

The `ipv4` and `ipv6` flags filter the DNS answers returned by Nginx. They
default to `true` and `false`, respectively. The first matching address in
Nginx's result order is returned. That order can vary between cache hits.
The `resolver` directive controls which record types Nginx queries and how
it caches the answers.

Configure the [resolver](https://nginx.org/en/docs/http/ngx_http_core_module.html#resolver)
directive before resolving hostnames. In stream, use the
[stream resolver](https://nginx.org/en/docs/stream/ngx_stream_core_module.html#resolver)
directive.

[Back to TOC](#table-of-contents)

Community
=========

[Back to TOC](#table-of-contents)

English Mailing List
--------------------

The [openresty-en](https://groups.google.com/group/openresty-en) mailing list is for English speakers.

[Back to TOC](#table-of-contents)

Chinese Mailing List
--------------------

The [openresty](https://groups.google.com/group/openresty) mailing list is for Chinese speakers.

[Back to TOC](#table-of-contents)

Bugs and Patches
================

Please report bugs or submit patches by

1. creating a ticket on the [GitHub Issue Tracker](https://github.com/openresty/lua-resty-core/issues),
1. or posting to the [OpenResty community](#community).

[Back to TOC](#table-of-contents)

Author
======

TBD

Copyright and License
=====================

TBD

[Back to TOC](#table-of-contents)

See Also
========
* library [lua-resty-core](https://github.com/openresty/lua-resty-core)
* the ngx_lua module: https://github.com/openresty/lua-nginx-module
* OpenResty: http://openresty.org

[Back to TOC](#table-of-contents)
