#include <windows.h>
#include <winhttp.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lauxlib.h"
#include "net.h"
#include "runtime.h"

// HTTP requests for scripts. Each step can take seconds, so a thread does the whole request, and the script asks in
// later frames whether it is done. Windows checks the certificates.

enum { MAX_ANSWER = 1 << 20, CONNECT_TIMEOUT = 10000, ANSWER_TIMEOUT = 20000 };
enum { TLS_1_2 = 0x800, TLS_1_3 = 0x2000 };

typedef struct {
    LONG users; // the script and the thread
    volatile LONG is_done;
    wchar_t method[8], url[1024];
    char *body, *answer;
    DWORD body_size, answer_size, status;
    char problem[128]; // empty if the server answered
} Request;

static const char *const class_name = "restomod.request";

static void release(Request *r) {
    if (InterlockedDecrement(&r->users)) return;
    free(r->body);
    free(r->answer);
    free(r);
}

static void fail(Request *r, const char *what) {
    snprintf(r->problem, sizeof r->problem, "%s (error %lu)", what, GetLastError());
}

static void read_answer(Request *r, HINTERNET request) {
    DWORD size = sizeof r->status, ready, got;
    if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                             &r->status, &size, WINHTTP_NO_HEADER_INDEX)) {
        fail(r, "the server sent no status");
        return;
    }
    for (;;) {
        if (!WinHttpQueryDataAvailable(request, &ready)) {
            fail(r, "the answer broke off");
            return;
        }
        if (!ready) return;
        char *more = r->answer_size + ready <= MAX_ANSWER ? realloc(r->answer, r->answer_size + ready) : NULL;
        if (!more) {
            fail(r, "the answer is too large");
            return;
        }
        r->answer = more;
        if (!WinHttpReadData(request, r->answer + r->answer_size, ready, &got)) {
            fail(r, "the answer broke off");
            return;
        }
        r->answer_size += got;
    }
}

static void perform(Request *r) {
    wchar_t host[256];
    URL_COMPONENTS parts = {.dwStructSize = sizeof parts, .lpszHostName = host, .dwHostNameLength = 256,
                            .dwUrlPathLength = (DWORD)-1};
    if (!WinHttpCrackUrl(r->url, 0, 0, &parts)) {
        fail(r, "the address is wrong");
        return;
    }
    BOOL is_secure = parts.nScheme == INTERNET_SCHEME_HTTPS;
    HINTERNET connection = NULL, request = NULL;
    HINTERNET session = WinHttpOpen(L"restomod", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME,
                                    WINHTTP_NO_PROXY_BYPASS, 0);
    if (session) {
        // Older versions of Windows do not know TLS 1.3 and refuse the whole option.
        DWORD protocols = TLS_1_2 | TLS_1_3;
        if (!WinHttpSetOption(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &protocols, sizeof protocols)) {
            protocols = TLS_1_2;
            WinHttpSetOption(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &protocols, sizeof protocols);
        }
        WinHttpSetTimeouts(session, CONNECT_TIMEOUT, CONNECT_TIMEOUT, ANSWER_TIMEOUT, ANSWER_TIMEOUT);
        connection = WinHttpConnect(session, host, parts.nPort, 0);
    }
    if (connection)
        request = WinHttpOpenRequest(connection, r->method, parts.lpszUrlPath, NULL, WINHTTP_NO_REFERER,
                                     WINHTTP_DEFAULT_ACCEPT_TYPES, is_secure ? WINHTTP_FLAG_SECURE : 0);
    if (!request) fail(r, "cannot prepare the request");
    else if (!WinHttpSendRequest(request, r->body_size ? L"Content-Type: application/octet-stream" : WINHTTP_NO_ADDITIONAL_HEADERS,
                                 (DWORD)-1, r->body, r->body_size, r->body_size, 0) ||
             !WinHttpReceiveResponse(request, NULL))
        fail(r, "cannot reach the server");
    else read_answer(r, request);
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    if (session) WinHttpCloseHandle(session);
}

static DWORD WINAPI request_thread(void *argument) {
    Request *r = argument;
    perform(r);
    InterlockedExchange(&r->is_done, TRUE);
    release(r);
    return 0;
}

int l_request(lua_State *L) {
    static const char *const methods[] = {"GET", "POST", NULL};
    const char *method = methods[luaL_checkoption(L, 1, NULL, methods)];
    const char *url = luaL_checkstring(L, 2);
    size_t size = 0;
    const char *body = luaL_optlstring(L, 3, "", &size);
    luaL_argcheck(L, size <= MAX_ANSWER, 3, "too large");

    Request **place = lua_newuserdata(L, sizeof *place);
    *place = NULL;
    luaL_getmetatable(L, class_name);
    lua_setmetatable(L, -2);
    Request *r = calloc(1, sizeof *r);
    if (!r) return luaL_error(L, "out of memory");
    *place = r;
    r->users = 1;
    if (!MultiByteToWideChar(CP_UTF8, 0, url, -1, r->url, sizeof r->url / sizeof *r->url))
        return luaL_error(L, "the address is too long");
    MultiByteToWideChar(CP_UTF8, 0, method, -1, r->method, sizeof r->method / sizeof *r->method);
    if (size) {
        r->body = malloc(size);
        if (!r->body) return luaL_error(L, "out of memory");
        memcpy(r->body, body, size);
        r->body_size = (DWORD)size;
    }
    r->users = 2;
    HANDLE thread = CreateThread(NULL, 0, request_thread, r, 0, NULL);
    if (thread) CloseHandle(thread);
    else {
        fail(r, "cannot start a thread");
        r->is_done = TRUE;
        release(r);
    }
    return 1;
}

// request:result() -> nothing while it runs, then the status and the body, or nil and the problem
static int l_result(lua_State *L) {
    Request *r = *(Request **)luaL_checkudata(L, 1, class_name);
    if (!r || !r->is_done) return 0;
    if (*r->problem) {
        lua_pushnil(L);
        lua_pushstring(L, r->problem);
    } else {
        lua_pushinteger(L, (lua_Integer)r->status);
        lua_pushlstring(L, r->answer ? r->answer : "", r->answer_size);
    }
    return 2;
}

static int l_forget(lua_State *L) {
    Request **place = luaL_checkudata(L, 1, class_name);
    if (*place) release(*place);
    *place = NULL;
    return 0;
}

void http_register(lua_State *L) {
    static const luaL_Reg methods[] = {{"result", l_result}, {"__gc", l_forget}, {NULL, NULL}};
    luaL_newmetatable(L, class_name);
    luaL_register(L, NULL, methods);
    lua_pushvalue(L, -1);
    lua_setfield(L, -2, "__index");
    lua_pop(L, 1);
}
