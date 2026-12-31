#pragma once

#include "lua.h"

// core.connect("tcp" or "udp", host, port) -> a connection with the methods send, receive, status, address and close
int l_connect(lua_State *L);

// Prepares the class of the connections.
void net_register(lua_State *L);

// http.c
// core.request("GET" or "POST", url, body) -> a request with the method result
int l_request(lua_State *L);
void http_register(lua_State *L);
