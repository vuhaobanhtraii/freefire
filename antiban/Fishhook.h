#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct antiban_rebinding {
    const char *name;
    void *replacement;
    void **replaced;
};

int antiban_rebind_symbols(struct antiban_rebinding rebindings[], size_t rebindings_nel);
int antiban_rebind_symbols_image(void *header, intptr_t slide,
                                 struct antiban_rebinding rebindings[], size_t rebindings_nel);

#ifdef __cplusplus
}
#endif
