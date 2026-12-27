// Checks for mx_core.c. "core_test" runs the checks; "core_test batch <C:\path> <file>" prints the batch for a real program.
#include "../mx_core.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void name(const char *in, const char *want) {
    char out[128]; mx_safe_name(in, out, sizeof out);
    if (strcmp(out, want)) { printf("mx_safe_name(%s) = %s, expected %s\n", in, out, want); exit(1); }
}
int main(int argc, char **argv) {
    if (argc == 4) {
        mx_kind k = mx_kind_of(argv[3]); mx_pe p = mx_read_pe(argv[3]);
        char *b = mx_batch(argv[2], k, p.subsystem == 3);
        if (!b) return 2;
        fputs(b, stdout); free(b); return 0;
    }
    if (argc == 2) { mx_pe p = mx_read_pe(argv[1]); printf("status=%d machine=%x subsystem=%u dotnet=%d\n", p.status, p.machine, p.subsystem, p.dotnet); return 0; }
    name("Topil.exe", "Topil.exe"); name("Éditeur d'images.exe", "_diteur d_images.exe"); name("100% & Co.EXE", "100_ _ Co.EXE");
    name("con.exe", "_con.exe"); name("COM1.exe", "_COM1.exe"); name("Console.exe", "Console.exe"); name("....exe", "programme.exe"); name("日本.msi", "__.msi");
    char longname[400]; memset(longname, 'a', 390); strcpy(longname + 390, ".exe");
    char out[128]; mx_safe_name(longname, out, sizeof out); assert(strlen(out) == 84 && !strcmp(out + 80, ".exe"));
    assert(mx_kind_of("a.EXE") == MX_KIND_EXE && mx_kind_of("a.msi") == MX_KIND_MSI && mx_kind_of("a.Cmd") == MX_KIND_BATCH && !mx_kind_of("a.zip") && !mx_kind_of("exe"));
    assert(!mx_batch("C:\\a\\\"&calc&\".exe", MX_KIND_EXE, 0)); assert(!mx_batch("C:\\\xc3\xa9.exe", MX_KIND_EXE, 0));
    assert(!mx_batch("D:\\a.exe", MX_KIND_EXE, 0)); assert(!mx_batch("C:\\a\\..\\b.exe", MX_KIND_EXE, 0)); assert(!mx_batch("C:\\a\r\nb.exe", MX_KIND_EXE, 0));
    char *b = mx_batch("C:\\100% x\\a.exe", MX_KIND_EXE, 0); assert(b && strstr(b, "cd /d \"C:\\100%% x\"\r\nstart \"\" \"C:\\100%% x\\a.exe\"\r\n")); free(b);
    b = mx_batch("C:\\a.exe", MX_KIND_EXE, 0); assert(b && strstr(b, "cd /d \"C:\\\"\r\n")); free(b);
    puts("core ok"); return 0;
}
