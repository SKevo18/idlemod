#include <winsock2.h>
#include <ws2tcpip.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lauxlib.h"
#include "net.h"
#include "runtime.h"

// Sockets for scripts. Looking up a name and connecting can take seconds, so a thread does that. Everything after that
// happens on the main thread and never waits.

enum { CONNECTING, OPEN, CLOSED };
enum { RECEIVE_SIZE = 1 << 16, MAX_UNSENT = 1 << 20 };

typedef struct {
    LONG users; // the script and the thread
    volatile LONG state;
    BOOL is_stream;
    SOCKET socket;
    char host[256], port[8], address[NI_MAXHOST], problem[128];
    char *unsent;
    size_t unsent_size;
} Connection;

static const char *const class_name = "restomod.connection";

static void release(Connection *c) {
    if (InterlockedDecrement(&c->users)) return;
    if (c->socket != INVALID_SOCKET) closesocket(c->socket);
    free(c->unsent);
    free(c);
}

static void fail(Connection *c, const char *what, int code) {
    snprintf(c->problem, sizeof c->problem, "%s (error %d)", what, code);
    InterlockedExchange(&c->state, CLOSED);
}

static DWORD WINAPI connect_thread(void *argument) {
    Connection *c = argument;
    struct addrinfo hints = {.ai_family = AF_UNSPEC, .ai_socktype = c->is_stream ? SOCK_STREAM : SOCK_DGRAM}, *list = NULL;
    int code = getaddrinfo(c->host, c->port, &hints, &list);
    if (code) {
        fail(c, "cannot find the server", code);
        release(c);
        return 0;
    }
    for (struct addrinfo *a = list; a && c->socket == INVALID_SOCKET; a = a->ai_next) {
        SOCKET s = socket(a->ai_family, a->ai_socktype, a->ai_protocol);
        if (s == INVALID_SOCKET) continue;
        if (connect(s, a->ai_addr, (int)a->ai_addrlen)) {
            code = WSAGetLastError();
            closesocket(s);
            continue;
        }
        getnameinfo(a->ai_addr, (socklen_t)a->ai_addrlen, c->address, sizeof c->address, NULL, 0, NI_NUMERICHOST);
        c->socket = s;
    }
    freeaddrinfo(list);
    if (c->socket == INVALID_SOCKET) fail(c, "cannot connect to the server", code);
    else {
        u_long on = 1;
        int now = 1;
        ioctlsocket(c->socket, FIONBIO, &on);
        if (c->is_stream) setsockopt(c->socket, IPPROTO_TCP, TCP_NODELAY, (char *)&now, sizeof now);
        InterlockedExchange(&c->state, OPEN);
    }
    release(c);
    return 0;
}

int l_connect(lua_State *L) {
    static BOOL started;
    static const char *const kinds[] = {"tcp", "udp", NULL};
    BOOL is_stream = luaL_checkoption(L, 1, NULL, kinds) == 0;
    const char *host = luaL_checkstring(L, 2);
    int port = luaL_checkint(L, 3);
    luaL_argcheck(L, strlen(host) < 256, 2, "the name is too long");
    luaL_argcheck(L, port > 0 && port < 65536, 3, "not a port");

    WSADATA data;
    if (!started && WSAStartup(MAKEWORD(2, 2), &data)) return luaL_error(L, "cannot start the network");
    started = TRUE;
    Connection **place = lua_newuserdata(L, sizeof *place);
    *place = NULL;
    luaL_getmetatable(L, class_name);
    lua_setmetatable(L, -2);
    Connection *c = calloc(1, sizeof *c);
    if (!c) return luaL_error(L, "out of memory");
    *place = c;
    c->users = 2;
    c->is_stream = is_stream;
    c->socket = INVALID_SOCKET;
    strcpy(c->host, host);
    snprintf(c->port, sizeof c->port, "%d", port);
    HANDLE thread = CreateThread(NULL, 0, connect_thread, c, 0, NULL);
    if (thread) CloseHandle(thread);
    else {
        fail(c, "cannot start a thread", GetLastError());
        release(c);
    }
    return 1;
}

static Connection *check(lua_State *L) {
    Connection *c = *(Connection **)luaL_checkudata(L, 1, class_name);
    if (!c) luaL_error(L, "the connection is closed");
    return c;
}

static void flush(Connection *c) {
    while (c->state == OPEN && c->unsent_size) {
        int sent = send(c->socket, c->unsent, (int)min(c->unsent_size, RECEIVE_SIZE), 0);
        if (sent == SOCKET_ERROR) {
            int code = WSAGetLastError();
            if (code != WSAEWOULDBLOCK) fail(c, "the connection broke", code);
            return;
        }
        c->unsent_size -= sent;
        memmove(c->unsent, c->unsent + sent, c->unsent_size);
    }
}

// connection:send(bytes) -> whether it is on its way. TCP keeps what the network does not take yet.
static int l_send(lua_State *L) {
    Connection *c = check(L);
    size_t size;
    const char *bytes = luaL_checklstring(L, 2, &size);
    if (c->state == OPEN && !c->is_stream) send(c->socket, bytes, (int)size, 0);
    else if (c->state == OPEN) {
        char *more = c->unsent_size + size <= MAX_UNSENT ? realloc(c->unsent, c->unsent_size + size + 1) : NULL;
        if (more) {
            memcpy(more + c->unsent_size, bytes, size);
            c->unsent = more;
            c->unsent_size += size;
            flush(c);
        } else fail(c, "the network is too slow", 0);
    }
    lua_pushboolean(L, c->state == OPEN);
    return 1;
}

// connection:receive() -> the bytes that arrived, for UDP one packet, or nil if there is nothing now
static int l_receive(lua_State *L) {
    static char buffer[RECEIVE_SIZE];
    Connection *c = check(L);
    if (c->state != OPEN) return 0;
    if (c->is_stream) flush(c);
    int size = recv(c->socket, buffer, sizeof buffer, 0);
    if (size > 0) {
        lua_pushlstring(L, buffer, size);
        return 1;
    }
    int code = size ? WSAGetLastError() : 0;
    // For UDP the other errors are about single packets that did not reach the server.
    if (c->is_stream && code != WSAEWOULDBLOCK) fail(c, "the server ended the connection", code);
    return 0;
}

// connection:status() -> "connecting", "open", or "closed" and the reason
static int l_status(lua_State *L) {
    static const char *const names[] = {"connecting", "open", "closed"};
    Connection *c = *(Connection **)luaL_checkudata(L, 1, class_name);
    LONG state = c ? c->state : CLOSED;
    lua_pushstring(L, names[state]);
    lua_pushstring(L, c && state == CLOSED ? c->problem : NULL);
    return 2;
}

// connection:address() -> the IP address of the other side, once it is open
static int l_address(lua_State *L) {
    Connection *c = check(L);
    lua_pushstring(L, c->state == OPEN ? c->address : NULL);
    return 1;
}

static int l_close(lua_State *L) {
    Connection **place = luaL_checkudata(L, 1, class_name);
    if (*place) release(*place);
    *place = NULL;
    return 0;
}

void net_register(lua_State *L) {
    static const luaL_Reg methods[] = {{"send", l_send},       {"receive", l_receive}, {"status", l_status},
                                       {"address", l_address}, {"close", l_close},     {"__gc", l_close},
                                       {NULL, NULL}};
    luaL_newmetatable(L, class_name);
    luaL_register(L, NULL, methods);
    lua_pushvalue(L, -1);
    lua_setfield(L, -2, "__index");
    lua_pop(L, 1);
}
