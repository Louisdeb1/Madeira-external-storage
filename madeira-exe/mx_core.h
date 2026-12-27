// SPDX-License-Identifier: GPL-3.0-or-later
// Portable part of the "open an .exe" add-on for Madeira: no Apple API here, so it is tested on Linux with Wine too.
#ifndef MX_CORE_H
#define MX_CORE_H
#include <stddef.h>

typedef enum { MX_KIND_UNSUPPORTED = 0, MX_KIND_EXE, MX_KIND_MSI, MX_KIND_BATCH } mx_kind;
typedef enum { MX_PE_OK = 0, MX_PE_UNREADABLE, MX_PE_NOT_WINDOWS, MX_PE_16BIT, MX_PE_DLL, MX_PE_DRIVER, MX_PE_MACHINE } mx_pe_status;

typedef struct {
    mx_pe_status status;
    unsigned machine;      // 0x14c x86, 0x8664 x64, 0xaa64 ARM64
    unsigned subsystem;    // 2 GUI, 3 console, 1 driver
    int dotnet;            // has a CLR header (.NET Framework, or a .NET assembly)
} mx_pe;

mx_kind mx_kind_of(const char *file_name);
mx_pe mx_read_pe(const char *path);
/// An ASCII name both Windows and a cmd.exe batch file (OEM code page) can hold. Keeps the extension.
void mx_safe_name(const char *utf8, char *out, size_t size);
/// 1 when a batch file can carry this Windows path as it is.
int mx_batch_can_hold(const char *windows_path);
/// The batch that starts `windows_path`, CRLF lines. malloc'd; NULL when it cannot be written safely.
char *mx_batch(const char *windows_path, mx_kind kind, int console);
#endif
