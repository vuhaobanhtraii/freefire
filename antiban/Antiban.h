#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Initializes native dyld/jailbreak/anti-debug cloaking and schedules IL2CPP antihack hooks.
void AntibanInit(void);

// Returns true once IL2CPP antihack hooks have been applied.
bool AntibanIsReady(void);

#ifdef __cplusplus
}
#endif
