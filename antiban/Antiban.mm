#import "Antiban.h"
#import "Fishhook.h"

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <errno.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/mach.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <unistd.h>

// ---------------------------------------------------------------------------
// 1. Self-identity & blocklist for dyld / dladdr / path cloaking
// ---------------------------------------------------------------------------
static const void *g_selfHeader = NULL;
static char g_selfImageName[512] = {0};
static bool g_il2cppHooked = false;

static const char *kBlockedImageSubstrings[] = {
    "Substrate", "substrate", "TweakInject", "ElleKit", "ellekit",
    "libhooker", "Frida", "frida", "cycript", "Veltrix", "veltrix",
    "FFPanel", "Monite", "Monalisa", "Shadow", "Choicy", "A-Bypass"
};

static const char *kBlockedJailbreakPaths[] = {
    "/Applications/Cydia.app",
    "/Applications/Sileo.app",
    "/Applications/Zebra.app",
    "/Applications/Installer.app",
    "/Applications/MxTube.app",
    "/Applications/RockApp.app",
    "/Applications/SBSettings.app",
    "/Applications/WinterBoard.app",
    "/Applications/blackra1n.app",
    "/Applications/FakeCarrier.app",
    "/Applications/Icy.app",
    "/Applications/IntelliScreen.app",
    "/Library/MobileSubstrate",
    "/var/jb",
    "/private/var/jb",
    "/var/lib/apt",
    "/var/lib/cydia",
    "/var/cache/apt",
    "/etc/apt",
    "/bin/bash",
    "/usr/sbin/sshd",
    "/usr/libexec/sftp-server",
    "/private/var/stash",
    "/usr/lib/libhooker",
    "/usr/lib/ellekit"
};

static bool isBlockedImageName(const char *name) {
    if (!name) return false;
    if (g_selfImageName[0] != '\0' && strcmp(name, g_selfImageName) == 0) return true;
    for (size_t i = 0; i < sizeof(kBlockedImageSubstrings) / sizeof(kBlockedImageSubstrings[0]); i++) {
        if (strstr(name, kBlockedImageSubstrings[i]) != NULL) return true;
    }
    return false;
}

static bool isBlockedPath(const char *path) {
    if (!path) return false;
    for (size_t i = 0; i < sizeof(kBlockedJailbreakPaths) / sizeof(kBlockedJailbreakPaths[0]); i++) {
        if (strstr(path, kBlockedJailbreakPaths[i]) != NULL) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// 2. Dyld & dladdr hooks
// ---------------------------------------------------------------------------
static uint32_t (*orig_dyld_image_count)(void) = NULL;
static const char *(*orig_dyld_get_image_name)(uint32_t image_index) = NULL;
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t image_index) = NULL;
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t image_index) = NULL;
static void (*orig_dyld_register_func_for_add_image)(void (*func)(const struct mach_header *, intptr_t)) = NULL;
static int (*orig_dladdr)(const void *addr, Dl_info *info) = NULL;

static uint32_t mapVisibleIndex(uint32_t visible_idx) {
    if (!orig_dyld_image_count || !orig_dyld_get_image_name) return visible_idx;
    uint32_t total = orig_dyld_image_count();
    uint32_t seen = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char *name = orig_dyld_get_image_name(i);
        if (isBlockedImageName(name)) continue;
        if (seen == visible_idx) return i;
        seen++;
    }
    return total;
}

static uint32_t hook_dyld_image_count(void) {
    if (!orig_dyld_image_count || !orig_dyld_get_image_name) return 0;
    uint32_t total = orig_dyld_image_count();
    uint32_t count = 0;
    for (uint32_t i = 0; i < total; i++) {
        if (!isBlockedImageName(orig_dyld_get_image_name(i))) count++;
    }
    return count;
}

static const char *hook_dyld_get_image_name(uint32_t image_index) {
    uint32_t real_idx = mapVisibleIndex(image_index);
    if (!orig_dyld_get_image_name || real_idx >= orig_dyld_image_count()) return NULL;
    return orig_dyld_get_image_name(real_idx);
}

static const struct mach_header *hook_dyld_get_image_header(uint32_t image_index) {
    uint32_t real_idx = mapVisibleIndex(image_index);
    if (!orig_dyld_get_image_header || real_idx >= orig_dyld_image_count()) return NULL;
    return orig_dyld_get_image_header(real_idx);
}

static intptr_t hook_dyld_get_image_vmaddr_slide(uint32_t image_index) {
    uint32_t real_idx = mapVisibleIndex(image_index);
    if (!orig_dyld_get_image_vmaddr_slide || real_idx >= orig_dyld_image_count()) return 0;
    return orig_dyld_get_image_vmaddr_slide(real_idx);
}

static int hook_dladdr(const void *addr, Dl_info *info) {
    if (!orig_dladdr) return 0;
    int res = orig_dladdr(addr, info);
    if (res != 0 && info) {
        if ((g_selfHeader && info->dli_fbase == g_selfHeader) ||
            isBlockedImageName(info->dli_fname)) {
            memset(info, 0, sizeof(Dl_info));
            return 0;
        }
    }
    return res;
}

// Wrap registered add_image callbacks so they never receive blocked images.
typedef void (*dyld_add_cb_t)(const struct mach_header *, intptr_t);
static dyld_add_cb_t g_userCallbacks[16] = {0};
static size_t g_userCallbackCount = 0;

static void filtered_add_image_trampoline(const struct mach_header *mh, intptr_t slide) {
    Dl_info info;
    if (orig_dladdr && orig_dladdr(mh, &info) != 0) {
        if ((g_selfHeader && info.dli_fbase == g_selfHeader) ||
            isBlockedImageName(info.dli_fname)) {
            return;
        }
    }
    for (size_t i = 0; i < g_userCallbackCount; i++) {
        if (g_userCallbacks[i]) g_userCallbacks[i](mh, slide);
    }
}

static void hook_dyld_register_func_for_add_image(dyld_add_cb_t func) {
    if (!func) return;
    if (g_userCallbackCount < 16) {
        g_userCallbacks[g_userCallbackCount++] = func;
        if (g_userCallbackCount == 1 && orig_dyld_register_func_for_add_image) {
            orig_dyld_register_func_for_add_image(filtered_add_image_trampoline);
        }
    }
}

// ---------------------------------------------------------------------------
// 3. Anti-debug & jailbreak path hooks
// ---------------------------------------------------------------------------
static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) = NULL;
static int (*orig_sysctlbyname)(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) = NULL;
static const char **(*orig_objc_copyImageNames)(unsigned int *outCount) = NULL;
static void *(*orig_dlsym)(void *handle, const char *symbol) = NULL;
static kern_return_t (*orig_task_get_exception_ports)(task_t task, exception_mask_t exception_mask,
                                                    exception_mask_array_t masks, mach_msg_type_number_t *masksCnt,
                                                    exception_handler_array_t old_handlers,
                                                    exception_behavior_array_t old_behaviors,
                                                    exception_flavor_array_t old_flavors) = NULL;
static int (*orig_stat)(const char *path, struct stat *buf) = NULL;
static int (*orig_lstat)(const char *path, struct stat *buf) = NULL;
static int (*orig_access)(const char *path, int mode) = NULL;
static FILE *(*orig_fopen)(const char *path, const char *mode) = NULL;

static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl ? orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen) : -1;
    if (ret == 0 && name && namelen >= 4 &&
        name[0] == CTL_KERN && name[1] == KERN_PROC && name[2] == KERN_PROC_PID &&
        oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *kp = (struct kinfo_proc *)oldp;
        kp->kp_proc.p_flag &= ~P_TRACED;
        kp->kp_eproc.e_ppid = 1;
    }
    return ret;
}

static int hook_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctlbyname ? orig_sysctlbyname(name, oldp, oldlenp, newp, newlen) : -1;
    if (ret == 0 && name && strstr(name, "kern.proc") != NULL &&
        oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *kp = (struct kinfo_proc *)oldp;
        kp->kp_proc.p_flag &= ~P_TRACED;
        kp->kp_eproc.e_ppid = 1;
    }
    return ret;
}

static const char **hook_objc_copyImageNames(unsigned int *outCount) {
    if (!orig_objc_copyImageNames) {
        if (outCount) *outCount = 0;
        return NULL;
    }
    unsigned int total = 0;
    const char **origList = orig_objc_copyImageNames(&total);
    if (!origList || total == 0) {
        if (outCount) *outCount = total;
        return origList;
    }
    const char **filtered = (const char **)malloc(sizeof(const char *) * (total + 1));
    if (!filtered) {
        if (outCount) *outCount = total;
        return origList;
    }
    unsigned int kept = 0;
    for (unsigned int i = 0; i < total; i++) {
        if (!isBlockedImageName(origList[i])) {
            filtered[kept++] = origList[i];
        }
    }
    filtered[kept] = NULL;
    free((void *)origList);
    if (outCount) *outCount = kept;
    return filtered;
}

static kern_return_t hook_task_get_exception_ports(task_t task, exception_mask_t exception_mask,
                                                   exception_mask_array_t masks, mach_msg_type_number_t *masksCnt,
                                                   exception_handler_array_t old_handlers,
                                                   exception_behavior_array_t old_behaviors,
                                                   exception_flavor_array_t old_flavors) {
    kern_return_t kr = orig_task_get_exception_ports
        ? orig_task_get_exception_ports(task, exception_mask, masks, masksCnt, old_handlers, old_behaviors, old_flavors)
        : KERN_SUCCESS;
    if (kr == KERN_SUCCESS && masksCnt) {
        *masksCnt = 0;
    }
    return kr;
}

static int hook_stat(const char *path, struct stat *buf) {
    if (isBlockedPath(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_stat ? orig_stat(path, buf) : -1;
}

static int hook_lstat(const char *path, struct stat *buf) {
    if (isBlockedPath(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_lstat ? orig_lstat(path, buf) : -1;
}

static int hook_access(const char *path, int mode) {
    if (isBlockedPath(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_access ? orig_access(path, mode) : -1;
}

static FILE *hook_fopen(const char *path, const char *mode) {
    if (isBlockedPath(path)) {
        errno = ENOENT;
        return NULL;
    }
    return orig_fopen ? orig_fopen(path, mode) : NULL;
}

static int stub_ptrace_noop(int request, pid_t pid, caddr_t addr, int data) {
    return 0;
}

static void *hook_dlsym(void *handle, const char *symbol) {
    if (symbol) {
        if (strcmp(symbol, "_dyld_image_count") == 0) return (void *)hook_dyld_image_count;
        if (strcmp(symbol, "_dyld_get_image_name") == 0) return (void *)hook_dyld_get_image_name;
        if (strcmp(symbol, "_dyld_get_image_header") == 0) return (void *)hook_dyld_get_image_header;
        if (strcmp(symbol, "_dyld_get_image_vmaddr_slide") == 0) return (void *)hook_dyld_get_image_vmaddr_slide;
        if (strcmp(symbol, "_dyld_register_func_for_add_image") == 0) return (void *)hook_dyld_register_func_for_add_image;
        if (strcmp(symbol, "dladdr") == 0) return (void *)hook_dladdr;
        if (strcmp(symbol, "objc_copyImageNames") == 0) return (void *)hook_objc_copyImageNames;
        if (strcmp(symbol, "sysctl") == 0) return (void *)hook_sysctl;
        if (strcmp(symbol, "sysctlbyname") == 0) return (void *)hook_sysctlbyname;
        if (strcmp(symbol, "task_get_exception_ports") == 0) return (void *)hook_task_get_exception_ports;
        if (strcmp(symbol, "stat") == 0) return (void *)hook_stat;
        if (strcmp(symbol, "lstat") == 0) return (void *)hook_lstat;
        if (strcmp(symbol, "access") == 0) return (void *)hook_access;
        if (strcmp(symbol, "fopen") == 0) return (void *)hook_fopen;
        if (strcmp(symbol, "ptrace") == 0) return (void *)stub_ptrace_noop;
    }
    return orig_dlsym ? orig_dlsym(handle, symbol) : NULL;
}

// ---------------------------------------------------------------------------
// 4. IL2CPP Antihack methodPointer patching
// ---------------------------------------------------------------------------
typedef void *(*il2cpp_domain_get_t)(void);
typedef void *(*il2cpp_thread_attach_t)(void *domain);
typedef const void **(*il2cpp_domain_get_assemblies_t)(const void *domain, size_t *size);
typedef const void *(*il2cpp_assembly_get_image_t)(const void *assembly);
typedef void *(*il2cpp_class_from_name_t)(const void *image, const char *namespaze, const char *name);
typedef const void *(*il2cpp_class_get_methods_t)(void *klass, void **iter);
typedef const char *(*il2cpp_method_get_name_t)(const void *method);

// MethodInfo layout in IL2CPP v29/v31 (arm64): first field is methodPointer (void*).
struct RawMethodInfo {
    void *methodPointer;
};

static void stub_ret_void(void) {}
static bool stub_ret_false(void) { return false; }
static bool stub_ret_true(void) { return true; }
static int32_t stub_ret_zero(void) { return 0; }

static void patchClassMethods(void *klass,
                              il2cpp_class_get_methods_t get_methods,
                              il2cpp_method_get_name_t get_name,
                              bool isIntegrityCheck) {
    if (!klass) return;
    void *iter = NULL;
    const void *m = NULL;
    while ((m = get_methods(klass, &iter)) != NULL) {
        const char *mname = get_name(m);
        if (!mname) continue;
        struct RawMethodInfo *rm = (struct RawMethodInfo *)m;
        if (!rm->methodPointer) continue;

        // Skip constructors/finalizers so object allocation never crashes.
        if (strcmp(mname, ".ctor") == 0 || strcmp(mname, ".cctor") == 0 || strcmp(mname, "Finalize") == 0) {
            continue;
        }

        if (isIntegrityCheck) {
            if (strncmp(mname, "Is", 2) == 0 || strncmp(mname, "Verify", 6) == 0 ||
                strncmp(mname, "Validate", 8) == 0 || strncmp(mname, "Check", 5) == 0) {
                rm->methodPointer = (void *)stub_ret_true;
            } else {
                rm->methodPointer = (void *)stub_ret_void;
            }
        } else {
            if (strstr(mname, "Enabled") != NULL || strstr(mname, "Need") != NULL ||
                strncmp(mname, "Is", 2) == 0 || strncmp(mname, "Check", 5) == 0) {
                rm->methodPointer = (void *)stub_ret_false;
            } else if (strncmp(mname, "Get", 3) == 0) {
                rm->methodPointer = (void *)stub_ret_zero;
            } else {
                rm->methodPointer = (void *)stub_ret_void;
            }
        }
    }
}

static void patchNamedMethods(void *klass,
                              il2cpp_class_get_methods_t get_methods,
                              il2cpp_method_get_name_t get_name,
                              const char *const *names,
                              size_t count,
                              void *replacement) {
    if (!klass) return;
    void *iter = NULL;
    const void *m = NULL;
    while ((m = get_methods(klass, &iter)) != NULL) {
        const char *mname = get_name(m);
        if (!mname) continue;
        for (size_t i = 0; i < count; i++) {
            if (strcmp(mname, names[i]) == 0) {
                struct RawMethodInfo *rm = (struct RawMethodInfo *)m;
                if (rm->methodPointer) rm->methodPointer = replacement;
                break;
            }
        }
    }
}

static void applyIl2CppAntiban(void) {
    if (g_il2cppHooked) return;

    auto domain_get = (il2cpp_domain_get_t)dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    auto thread_attach = (il2cpp_thread_attach_t)dlsym(RTLD_DEFAULT, "il2cpp_thread_attach");
    auto get_assemblies = (il2cpp_domain_get_assemblies_t)dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    auto get_image = (il2cpp_assembly_get_image_t)dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    auto class_from_name = (il2cpp_class_from_name_t)dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    auto get_methods = (il2cpp_class_get_methods_t)dlsym(RTLD_DEFAULT, "il2cpp_class_get_methods");
    auto get_method_name = (il2cpp_method_get_name_t)dlsym(RTLD_DEFAULT, "il2cpp_method_get_name");

    if (!domain_get || !get_assemblies || !get_image || !class_from_name || !get_methods || !get_method_name) {
        return;
    }

    void *domain = domain_get();
    if (!domain) return;
    if (thread_attach) thread_attach(domain);

    size_t count = 0;
    const void **assemblies = get_assemblies(domain, &count);
    if (!assemblies || count == 0) return;

    static const char *kEventLoggerVoid[] = {"LogReportCheat", "LogReportCheatInHistory", "SendEventTypeHackClientFix"};
    static const char *kLoginBoolFalse[] = {"GetffantihackEnabled", "GetEffectiveffantihackEnabled", "GetffantihackEnabledTempValue"};
    static const char *kLoginVoid[] = {"ProcessffantihackOpen", "ProcessffantihackGGP"};
    static const char *kFacadeBoolFalse[] = {"NeedffantihackEmulatorCheck"};
    static const char *kLadderVoid[] = {"InitAntiHackProtect"};

    bool foundTarget = false;
    for (size_t i = 0; i < count; i++) {
        const void *img = get_image(assemblies[i]);
        if (!img) continue;

        if (void *c = class_from_name(img, "COW", "EventLogger")) {
            foundTarget = true;
            patchNamedMethods(c, get_methods, get_method_name, kEventLoggerVoid, 3, (void *)stub_ret_void);
        }
        if (void *c = class_from_name(img, "COW", "UIModelLogin")) {
            foundTarget = true;
            patchNamedMethods(c, get_methods, get_method_name, kLoginBoolFalse, 3, (void *)stub_ret_false);
            patchNamedMethods(c, get_methods, get_method_name, kLoginVoid, 2, (void *)stub_ret_void);
        }
        if (void *c = class_from_name(img, "COW", "GameFacade")) {
            patchNamedMethods(c, get_methods, get_method_name, kFacadeBoolFalse, 1, (void *)stub_ret_false);
        }
        if (void *c = class_from_name(img, "COW", "UIHudLadderMatchResultController")) {
            patchNamedMethods(c, get_methods, get_method_name, kLadderVoid, 1, (void *)stub_ret_void);
        }
        if (void *c = class_from_name(img, "COW", "UIHudLadderMatchResult_2027Controller")) {
            patchNamedMethods(c, get_methods, get_method_name, kLadderVoid, 1, (void *)stub_ret_void);
        }
    }

    if (foundTarget) {
        g_il2cppHooked = true;
    }
}

// ---------------------------------------------------------------------------
// 5. Public entry & constructor
// ---------------------------------------------------------------------------
bool AntibanIsReady(void) {
    return g_il2cppHooked;
}

void AntibanInit(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Dl_info selfInfo;
        if (dladdr((const void *)&AntibanInit, &selfInfo) != 0) {
            g_selfHeader = selfInfo.dli_fbase;
            if (selfInfo.dli_fname) {
                strncpy(g_selfImageName, selfInfo.dli_fname, sizeof(g_selfImageName) - 1);
            }
        }

        // Resolve original symbols first so orig_* are always valid before any rebind.
        orig_dyld_image_count = (uint32_t (*)(void))dlsym(RTLD_DEFAULT, "_dyld_image_count");
        orig_dyld_get_image_name = (const char *(*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        orig_dyld_get_image_header = (const struct mach_header *(*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_header");
        orig_dyld_get_image_vmaddr_slide = (intptr_t (*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_vmaddr_slide");
        orig_dyld_register_func_for_add_image = (void (*)(void (*)(const struct mach_header *, intptr_t)))dlsym(RTLD_DEFAULT, "_dyld_register_func_for_add_image");
        orig_dladdr = (int (*)(const void *, Dl_info *))dlsym(RTLD_DEFAULT, "dladdr");
        orig_sysctl = (int (*)(int *, u_int, void *, size_t *, void *, size_t))dlsym(RTLD_DEFAULT, "sysctl");
        orig_sysctlbyname = (int (*)(const char *, void *, size_t *, void *, size_t))dlsym(RTLD_DEFAULT, "sysctlbyname");
        orig_objc_copyImageNames = (const char **(*)(unsigned int *))dlsym(RTLD_DEFAULT, "objc_copyImageNames");
        orig_dlsym = (void *(*)(void *, const char *))dlsym(RTLD_DEFAULT, "dlsym");
        orig_task_get_exception_ports = (kern_return_t (*)(task_t, exception_mask_t, exception_mask_array_t, mach_msg_type_number_t *, exception_handler_array_t, exception_behavior_array_t, exception_flavor_array_t))dlsym(RTLD_DEFAULT, "task_get_exception_ports");
        orig_stat = (int (*)(const char *, struct stat *))dlsym(RTLD_DEFAULT, "stat");
        orig_lstat = (int (*)(const char *, struct stat *))dlsym(RTLD_DEFAULT, "lstat");
        orig_access = (int (*)(const char *, int))dlsym(RTLD_DEFAULT, "access");
        orig_fopen = (FILE *(*)(const char *, const char *))dlsym(RTLD_DEFAULT, "fopen");

        struct antiban_rebinding rebinds[] = {
            {"_dyld_image_count", (void *)hook_dyld_image_count, (void **)&orig_dyld_image_count},
            {"_dyld_get_image_name", (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name},
            {"_dyld_get_image_header", (void *)hook_dyld_get_image_header, (void **)&orig_dyld_get_image_header},
            {"_dyld_get_image_vmaddr_slide", (void *)hook_dyld_get_image_vmaddr_slide, (void **)&orig_dyld_get_image_vmaddr_slide},
            {"_dyld_register_func_for_add_image", (void *)hook_dyld_register_func_for_add_image, (void **)&orig_dyld_register_func_for_add_image},
            {"dladdr", (void *)hook_dladdr, (void **)&orig_dladdr},
            {"objc_copyImageNames", (void *)hook_objc_copyImageNames, (void **)&orig_objc_copyImageNames},
            {"dlsym", (void *)hook_dlsym, (void **)&orig_dlsym},
            {"sysctl", (void *)hook_sysctl, (void **)&orig_sysctl},
            {"sysctlbyname", (void *)hook_sysctlbyname, (void **)&orig_sysctlbyname},
            {"task_get_exception_ports", (void *)hook_task_get_exception_ports, (void **)&orig_task_get_exception_ports},
            {"stat", (void *)hook_stat, (void **)&orig_stat},
            {"lstat", (void *)hook_lstat, (void **)&orig_lstat},
            {"access", (void *)hook_access, (void **)&orig_access},
            {"fopen", (void *)hook_fopen, (void **)&orig_fopen}
        };
        antiban_rebind_symbols(rebinds, sizeof(rebinds) / sizeof(rebinds[0]));

        // Poll at 50ms on main queue until UIApplication is active and IL2CPP assemblies are loaded.
        dispatch_async(dispatch_get_main_queue(), ^{
            __block int attempts = 0;
            [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
                attempts++;
                if (g_il2cppHooked || attempts > 400) {
                    [timer invalidate];
                    return;
                }
                if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
                    applyIl2CppAntiban();
                    if (g_il2cppHooked) [timer invalidate];
                }
            }];
        });
    });
}

__attribute__((constructor))
static void AntibanAutoStart(void) {
    AntibanInit();
}
