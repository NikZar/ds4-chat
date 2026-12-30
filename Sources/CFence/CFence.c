#include "CFence.h"
#include <libproc.h>
#include <stdlib.h>
#include <unistd.h>

// In libSystem, but in no public header. Its last arguments are variadic, which
// Swift cannot call: hence this file.
extern int sandbox_check(pid_t pid, const char *operation, int filter, ...);
enum { FILTER_NONE = 0, FILTER_GLOBAL_NAME = 2, NO_REPORT = 0x40000000 };

static int allows(pid_t p, const char *name) {
    return sandbox_check(p, "mach-lookup", FILTER_GLOBAL_NAME | NO_REPORT, name) == 0;
}

int fence_find(const char *mark, pid_t *out, int max) {
    int room = proc_listallpids(NULL, 0);
    if (room <= 0) return 0;
    room += 256;
    pid_t *all = calloc((size_t)room, sizeof(pid_t));
    if (!all) return 0;
    int n = proc_listallpids(all, room * (int)sizeof(pid_t)), found = 0;
    for (int i = 0; i < n && found < max; i++) {
        pid_t p = all[i];
        if (p <= 1 || p == getpid() || !sandbox_check(p, NULL, FILTER_NONE)) continue;
        // A fence that allows every name is not ours.
        if (allows(p, mark) && !allows(p, "dwarfshell.fence.nobody")) out[found++] = p;
    }
    free(all);
    return found;
}
