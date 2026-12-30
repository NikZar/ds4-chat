#ifndef CFENCE_H
#define CFENCE_H
#include <sys/types.h>

/// The processes inside a fence that carries this mark, whoever started them and
/// whatever they did since: a process cannot leave its fence nor change it.
/// Returns how many it wrote.
int fence_find(const char *mark, pid_t *out, int max);

#endif
