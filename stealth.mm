// stealth.mm — обезвреживание Axlebolt.Standoff.Anitcheat.SRIosAc
// Меняем ТОЛЬКО указатели методов в il2cpp-метаданных (__DATA),
// сам машинный код UnityFramework не трогаем -> хеш __TEXT не меняется.
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#include <string.h>
#include "il2cpp_api.h"

static bool s_applied = false;

extern "C" void* SR_Stub() {
    return nullptr; // false / 0 / null для любого возвращаемого типа
}

static void PatchOne(const MethodInfo* m) {
    void** slot = (void**)m;            // [0] methodPointer, [1] invoker_method
    vm_address_t page = (vm_address_t)slot & ~(vm_address_t)(PAGE_SIZE - 1);
    vm_size_t sz = (vm_address_t)slot - page + sizeof(void*);
    vm_protect(mach_task_self(), page, sz, false,
               VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    slot[0] = (void*)&SR_Stub;
}

static int PatchClass(const char* ns, const char* name, const char* const* methods, int n) {
    Il2CppClass* cls = il2::FindClass(ns, name);
    if (!cls) return 0;

    int hits = 0;
    void* iter = nullptr;
    const MethodInfo* m = nullptr;
    while ((m = il2::class_get_methods(cls, &iter)) != nullptr) {
        const char* mn = il2::method_get_name(m);
        if (!mn) continue;
        for (int i = 0; i < n; i++) {
            if (strcmp(mn, methods[i]) == 0) {
                PatchOne(m);
                hits++;
                break;
            }
        }
    }
    return hits;
}

extern "C" int Stealth_Apply() {
    if (s_applied) return 1;

    static const char* k_ac[] = {
        "ScanImages", "ScanLoadCommands", "ScanFrameworkText", "ScanBundle",
        "ScanJailbreak", "ScanFridaPort", "Report", "Post", "Verdict", "RunOff"
    };
    int n = PatchClass("Axlebolt.Standoff.Anitcheat", "SRIosAc",
                       k_ac, (int)(sizeof(k_ac) / sizeof(k_ac[0])));

    s_applied = (n > 0);
    NSLog(@"[SRESP] anticheat methods neutralised: %d", n);
    return n;
}
