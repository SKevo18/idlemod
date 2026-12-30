#include "hooks.h"

#include "MinHook.h"
#include "runtime.h"

#define MAX_HOOKS 128

static struct {
    const void *target;
    void *original;
} hooks[MAX_HOOKS];
static volatile LONG hook_count;

void *original_of(const void *target) {
    for (LONG i = 0; i < hook_count; i++)
        if (hooks[i].target == target) return hooks[i].original;
    return NULL;
}

BOOL hook_function(void *target, void *replacement) {
    if (!target) return FALSE;
    if (original_of(target)) return TRUE;
    if (hook_count == MAX_HOOKS) return FALSE;

    void *original;
    MH_STATUS status = MH_CreateHook(target, replacement, &original);
    if (status == MH_OK) {
        hooks[hook_count].target = target;
        hooks[hook_count].original = original;
        InterlockedIncrement(&hook_count);
        status = MH_EnableHook(target);
    }
    if (status != MH_OK) log_line("cannot hook %p: %s", target, MH_StatusToString(status));
    return status == MH_OK;
}

BOOL hook_export(const wchar_t *module, const char *name, void *replacement) {
    HMODULE handle = GetModuleHandleW(module);
    return handle && hook_function((void *)GetProcAddress(handle, name), replacement);
}
