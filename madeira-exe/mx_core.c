// SPDX-License-Identifier: GPL-3.0-or-later
#include "mx_core.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

mx_kind mx_kind_of(const char *name) {
    const char *dot = name ? strrchr(name, '.') : NULL;
    if (!dot) return MX_KIND_UNSUPPORTED;
    if (!strcasecmp(dot, ".exe")) return MX_KIND_EXE;
    if (!strcasecmp(dot, ".msi")) return MX_KIND_MSI;
    if (!strcasecmp(dot, ".bat") || !strcasecmp(dot, ".cmd")) return MX_KIND_BATCH;
    return MX_KIND_UNSUPPORTED;
}

static unsigned u16(const unsigned char *p) { return p[0] | p[1] << 8; }
static uint32_t u32(const unsigned char *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

mx_pe mx_read_pe(const char *path) {
    mx_pe r = { MX_PE_UNREADABLE, 0, 0, 0 };
    FILE *f = fopen(path, "rb");
    if (!f) return r;
    unsigned char dos[64], pe[24], opt[240];
    r.status = MX_PE_NOT_WINDOWS;
    if (fread(dos, 1, 64, f) != 64 || dos[0] != 'M' || dos[1] != 'Z') goto done;
    uint32_t at = u32(dos + 60);
    // An MZ file with no PE header is a DOS or 16-bit Windows program.
    if (at < 64 || at > 16u * 1024 * 1024 || fseek(f, (long)at, SEEK_SET) || fread(pe, 1, 24, f) != 24 || memcmp(pe, "PE\0\0", 4)) {
        r.status = MX_PE_16BIT; goto done;
    }
    r.machine = u16(pe + 4);
    unsigned size = u16(pe + 20), flags = u16(pe + 22);
    memset(opt, 0, sizeof opt);
    size_t got = fread(opt, 1, size < sizeof opt ? size : sizeof opt, f);
    if (got < 72) goto done;
    int plus = u16(opt) == 0x20b;
    r.subsystem = u16(opt + 68);
    size_t dirs = plus ? 112 : 96;                       // first data directory
    uint32_t count = u32(opt + dirs - 4);
    if (count > 14 && got >= dirs + 15 * 8) r.dotnet = u32(opt + dirs + 14 * 8) != 0;
    if (flags & 0x2000) r.status = MX_PE_DLL;
    else if (r.subsystem == 1) r.status = MX_PE_DRIVER;
    else if (r.machine != 0x14c && r.machine != 0x8664 && r.machine != 0xaa64) r.status = MX_PE_MACHINE;
    else r.status = MX_PE_OK;
done:
    fclose(f);
    return r;
}

void mx_safe_name(const char *in, char *out, size_t size) {
    const char *dot = strrchr(in, '.');
    char ext[8] = "";
    size_t stem = strlen(in);
    if (dot && dot != in && strlen(dot) < sizeof ext) {
        strcpy(ext, dot);
        stem = (size_t)(dot - in);
        for (char *e = ext + 1; *e; e++) if (!strchr("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", *e)) *e = '_';
    }
    size_t n = 0, room = size > sizeof ext + 1 ? size - sizeof ext : 1;
    if (room > 81) room = 81;
    for (size_t i = 0; i < stem && n + 1 < room; i++) {
        unsigned char c = (unsigned char)in[i];
        if ((c & 0xC0) == 0x80) continue;                // the rest of one non-ASCII letter
        int ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || (c && strchr(" -_.()+", c));
        out[n++] = ok ? (char)c : '_';
    }
    while (n && (out[n - 1] == ' ' || out[n - 1] == '.')) n--;
    size_t lead = 0;
    while (lead < n && (out[lead] == ' ' || out[lead] == '.')) lead++;
    memmove(out, out + lead, n - lead); n -= lead;
    if (!n) { strcpy(out, "programme"); n = 9; }
    out[n] = 0;
    static const char *const reserved[] = { "con", "prn", "aux", "nul", "com", "lpt" };
    size_t base = strcspn(out, ".");
    for (int i = 0; i < 6; i++) {
        int port = i >= 4;
        if (!strncasecmp(out, reserved[i], 3) && base == (size_t)(port ? 4 : 3) && (!port || (out[3] >= '1' && out[3] <= '9'))) {
            memmove(out + 1, out, n + 1); out[0] = '_'; break;
        }
    }
    strcat(out, ext);
}

int mx_batch_can_hold(const char *p) {
    if (!p || strlen(p) > 1000 || strncmp(p, "C:\\", 3)) return 0;
    for (const unsigned char *c = (const unsigned char *)p; *c; c++) {
        if (*c < 0x20 || *c > 0x7e || strchr("\"<>|*?/", *c)) return 0;
        if (*c == ':' && c != (const unsigned char *)p + 1) return 0;
    }
    return strstr(p, "\\..") == NULL;
}

// cmd.exe expands '%' once per batch line, and CALL a second time.
static void percent(char *out, const char *in, int times) {
    for (; *in; in++) {
        int n = *in == '%' ? 1 << times : 1;
        while (n--) *out++ = *in;
    }
    *out = 0;
}

char *mx_batch(const char *path, mx_kind kind, int console) {
    if (kind == MX_KIND_UNSUPPORTED || !mx_batch_can_hold(path)) return NULL;
    size_t len = strlen(path);
    char *dir = malloc(len + 1), *d = malloc(len * 4 + 1), *t = malloc(len * 4 + 1), *out = malloc(len * 8 + 512);
    size_t room = len * 8 + 512;
    if (!dir || !d || !t || !out) { free(dir); free(d); free(t); free(out); return NULL; }
    strcpy(dir, path);
    char *cut = strrchr(dir, '\\');
    if (cut == dir + 2) cut[1] = 0; else *cut = 0;       // C:\x.exe is in C:\ itself
    percent(d, dir, 1);
    percent(t, path, kind == MX_KIND_BATCH ? 2 : 1);
    int n = snprintf(out, room, "@echo off\r\nrem Written by the open-an-exe add-on; replaced at every start.\r\ncd /d \"%s\"\r\n", d);
    if (kind == MX_KIND_MSI) snprintf(out + n, room - (size_t)n, "start \"\" msiexec /i \"%s\"\r\n", t);
    else if (kind == MX_KIND_EXE && !console) snprintf(out + n, room - (size_t)n, "start \"\" \"%s\"\r\n", t);   // cmd ends, its window closes
    else snprintf(out + n, room - (size_t)n, "%s\"%s\"\r\necho.\r\necho [Programme termine, code %%ERRORLEVEL%%]\r\npause\r\n", kind == MX_KIND_BATCH ? "call " : "", t);
    free(dir); free(d); free(t);
    return out;
}
