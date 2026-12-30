#pragma once

#include <windows.h>

// Hooks for functions that the runtime itself replaces. Methods of COM objects can have several implementations, so the
// original is looked up by the address of the one that was called.

// Replaces a function once. Later calls for the same function do nothing.
BOOL hook_function(void *target, void *replacement);

// Replaces an exported function, if the module is loaded and has it.
BOOL hook_export(const wchar_t *module, const char *name, void *replacement);

void *original_of(const void *target);

// The original of a method, called as ORIGINAL(device, Present)(device, ...).
#define ORIGINAL(object, method) ((__typeof__((object)->lpVtbl->method))original_of((object)->lpVtbl->method))
#define HOOK_METHOD(object, method, replacement) hook_function((void *)(object)->lpVtbl->method, (void *)(replacement))
