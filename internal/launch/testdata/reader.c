// Stands in for a game. It copies its archive in every way in which a game could read it.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <windows.h>

#define ARCHIVE "data\\mhk2-00.dat"

static void check(int ok, const char *what) {
    if (ok) return;
    printf("failed: %s (error %lu)\n", what, GetLastError());
    exit(1);
}

static void save(const char *name, const void *data, size_t size) {
    FILE *f = fopen(name, "wb");
    check(f && fwrite(data, 1, size, f) == size && !fclose(f), name);
}

static HANDLE open_archive(DWORD flags) {
    HANDLE h = CreateFileA(ARCHIVE, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, flags, NULL);
    check(h != INVALID_HANDLE_VALUE, "CreateFileA");
    return h;
}

int main(void) {
    // the C library, forwards in odd steps
    FILE *f = fopen(ARCHIVE, "rb");
    check(f != NULL, "fopen");
    check(!fseek(f, 0, SEEK_END), "fseek");
    size_t size = ftell(f), done = 0, n;
    uint8_t *data = calloc(1, size + 1);
    rewind(f);
    while ((n = fread(data + done, 1, 12345, f)) > 0) done += n;
    check(done == size && !fclose(f), "fread");
    save("stdio.out", data, done);

    // the Windows functions, backwards, with overlapping reads
    HANDLE h = open_archive(0);
    LARGE_INTEGER large;
    BY_HANDLE_FILE_INFORMATION info;
    check(GetFileSize(h, NULL) == size, "GetFileSize");
    check(GetFileSizeEx(h, &large) && large.QuadPart == (LONGLONG)size, "GetFileSizeEx");
    check(GetFileInformationByHandle(h, &info) && info.nFileSizeLow == size, "GetFileInformationByHandle");
    memset(data, 0, size);
    DWORD read;
    for (LONG at = (LONG)size - 1; at >= 0; at -= 7919) {
        LONG start = at > 7999 ? at - 7999 : 0;
        check(SetFilePointer(h, start, NULL, FILE_BEGIN) == (DWORD)start, "SetFilePointer");
        check(ReadFile(h, data + start, at - start + 1, &read, NULL) && read == (DWORD)(at - start + 1), "ReadFile");
        check(SetFilePointer(h, 0, NULL, FILE_CURRENT) == (DWORD)at + 1, "position after ReadFile");
    }
    save("seek.out", data, size);
    check(SetFilePointer(h, 5, NULL, FILE_END) == size + 5, "SetFilePointer behind the end");
    check(ReadFile(h, data, 10, &read, NULL) && read == 0, "ReadFile behind the end");
    check(SetFilePointer(h, -1, NULL, FILE_BEGIN) == INVALID_SET_FILE_POINTER && GetLastError() == ERROR_NEGATIVE_SEEK,
          "SetFilePointer in front of the start");

    // two handles at once, one of them with positions in the call
    HANDLE other = open_archive(0);
    memset(data, 0, size);
    for (DWORD at = 0; at < size; at += 4096) {
        OVERLAPPED position = {.Offset = at};
        uint8_t first;
        check(ReadFile(other, data + at, 4096, &read, &position), "ReadFile with a position");
        check(!SetFilePointer(h, 0, NULL, FILE_BEGIN) && ReadFile(h, &first, 1, &read, NULL) && first == data[0],
              "ReadFile on the other handle");
    }
    save("position.out", data, size);
    check(CloseHandle(h) && CloseHandle(other), "CloseHandle");

    // a mapping of the whole file, and one of its start
    WIN32_FIND_DATAA found;
    WIN32_FILE_ATTRIBUTE_DATA attributes;
    h = open_archive(0);
    HANDLE mapping = CreateFileMappingA(h, NULL, PAGE_READONLY, 0, 0, NULL);
    const void *view = MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 0);
    check(view != NULL, "MapViewOfFile");
    save("mapping.out", view, size);
    check(UnmapViewOfFile(view) && CloseHandle(mapping), "UnmapViewOfFile");
    mapping = CreateFileMappingW(h, NULL, PAGE_READONLY, 0, 100, NULL);
    view = MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 100);
    check(view && !memcmp(view, data, 100), "MapViewOfFile of the start");
    check(UnmapViewOfFile(view) && CloseHandle(mapping) && CloseHandle(h), "UnmapViewOfFile of the start");

    // the size without opening the file
    h = FindFirstFileA(ARCHIVE, &found);
    check(h != INVALID_HANDLE_VALUE && found.nFileSizeLow == size && FindClose(h), "FindFirstFileA");
    check(GetFileAttributesExA(ARCHIVE, GetFileExInfoStandard, &attributes) && attributes.nFileSizeLow == size,
          "GetFileAttributesExA");

    // a file that is not modified
    f = fopen("other.txt", "rb");
    char text[16] = "";
    check(f && fread(text, 1, 15, f) == 5 && !strcmp(text, "plain"), "another file");
    puts("ok");
    return 0;
}
