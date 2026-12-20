// il2cpp_api.mm — поиск экспортов il2cpp в UnityFramework
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <string.h>
#include <stdio.h>
#include "il2cpp_api.h"

namespace il2 {

Il2CppDomain*        (*domain_get)() = nullptr;
const Il2CppAssembly*(*domain_get_assemblies)(const Il2CppDomain*, size_t*) = nullptr;
const Il2CppImage*   (*assembly_get_image)(const Il2CppAssembly*) = nullptr;
const char*          (*image_get_name)(const Il2CppImage*) = nullptr;
Il2CppClass*         (*class_from_name)(const Il2CppImage*, const char*, const char*) = nullptr;
FieldInfo*           (*class_get_field_from_name)(Il2CppClass*, const char*) = nullptr;
size_t               (*field_get_offset)(FieldInfo*) = nullptr;
MethodInfo*          (*class_get_method_from_name)(Il2CppClass*, const char*, int) = nullptr;
const MethodInfo*    (*class_get_methods)(Il2CppClass*, void**) = nullptr;
const char*          (*method_get_name)(const MethodInfo*) = nullptr;
void*                (*runtime_invoke)(const MethodInfo*, void*, void**, Il2CppException**) = nullptr;
void*                (*object_unbox)(Il2CppObject*) = nullptr;
const Il2CppType*    (*class_get_type)(Il2CppClass*) = nullptr;
Il2CppObject*        (*type_get_object)(const Il2CppType*) = nullptr;
Il2CppDomain*        (*thread_attach)(Il2CppDomain*) = nullptr;
Il2CppObject*        (*string_new)(const char*) = nullptr;
Il2CppClass*         (*object_get_class)(Il2CppObject*) = nullptr;
const char*          (*class_get_name)(Il2CppClass*) = nullptr;
const char*          (*class_get_namespace)(Il2CppClass*) = nullptr;

static void* g_unity = nullptr;
static bool  g_ready = false;

static void* DlopenUnity() {
    // 1) по прямому пути внутри бандла
    NSString* fw = [NSBundle.mainBundle.privateFrameworksPath
                    stringByAppendingPathComponent:@"UnityFramework.framework/UnityFramework"];
    if (fw) {
        void* h = dlopen(fw.UTF8String, RTLD_NOLOAD | RTLD_NOW);
        if (h) return h;
    }
    // 2) перебором по загруженным образам
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        if (strstr(name, "UnityFramework")) {
            void* h = dlopen(name, RTLD_NOLOAD | RTLD_NOW);
            if (h) return h;
        }
    }
    return nullptr;
}

#define RESOLVE(sym) do { *(void**)(&sym) = dlsym(g_unity, "il2cpp_" #sym); } while (0)

bool Resolve() {
    if (g_ready) return true;
    if (!g_unity) g_unity = DlopenUnity();
    if (!g_unity) return false;

    RESOLVE(domain_get);
    RESOLVE(domain_get_assemblies);
    RESOLVE(assembly_get_image);
    RESOLVE(image_get_name);
    RESOLVE(class_from_name);
    RESOLVE(class_get_field_from_name);
    RESOLVE(field_get_offset);
    RESOLVE(class_get_method_from_name);
    RESOLVE(class_get_methods);
    RESOLVE(method_get_name);
    RESOLVE(runtime_invoke);
    RESOLVE(object_unbox);
    RESOLVE(class_get_type);
    RESOLVE(type_get_object);
    RESOLVE(thread_attach);
    RESOLVE(string_new);
    RESOLVE(object_get_class);
    RESOLVE(class_get_name);
    RESOLVE(class_get_namespace);

    if (!domain_get || !domain_get_assemblies || !class_from_name ||
        !class_get_field_from_name || !field_get_offset ||
        !class_get_method_from_name || !runtime_invoke) {
        return false;
    }
    if (domain_get() == nullptr) return false;
    if (thread_attach) thread_attach(domain_get());

    g_ready = true;
    return true;
}

bool Ready() { return g_ready; }

const Il2CppImage* AssemblyCSharpImage() {
    if (!g_ready) return nullptr;
    size_t count = 0;
    const Il2CppAssembly** asms = domain_get_assemblies(domain_get(), &count);
    if (!asms) return nullptr;
    for (size_t i = 0; i < count; i++) {
        const Il2CppImage* img = assembly_get_image(asms[i]);
        const char* nm = image_get_name(img);
        if (nm && strstr(nm, "Assembly-CSharp")) return img;
    }
    return nullptr;
}

Il2CppClass* FindClass(const char* ns, const char* name) {
    if (!g_ready) return nullptr;
    const Il2CppImage* img = AssemblyCSharpImage();
    if (img) {
        Il2CppClass* c = class_from_name(img, ns, name);
        if (c) return c;
    }
    size_t count = 0;
    const Il2CppAssembly** asms = domain_get_assemblies(domain_get(), &count);
    if (!asms) return nullptr;
    for (size_t i = 0; i < count; i++) {
        Il2CppClass* c = class_from_name(assembly_get_image(asms[i]), ns, name);
        if (c) return c;
    }
    return nullptr;
}

Il2CppObject* TypeObject(Il2CppClass* cls) {
    if (!cls || !class_get_type || !type_get_object) return nullptr;
    const Il2CppType* t = class_get_type(cls);
    if (!t) return nullptr;
    return type_get_object(t);
}

void* MethodPointer(const MethodInfo* m) {
    if (!m) return nullptr;
    return *(void**)m; // methodPointer — первое поле Il2CppMethodInfo
}

} // namespace il2
