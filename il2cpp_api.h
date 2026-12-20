// il2cpp_api.h — резолв рантайм-API Unity IL2CPP через dlsym
#pragma once
#include <stddef.h>
#include <stdint.h>

struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct Il2CppObject;
struct Il2CppType;
struct MethodInfo;
struct FieldInfo;
struct Il2CppException;

namespace il2 {

extern Il2CppDomain*        (*domain_get)();
extern const Il2CppAssembly*(*domain_get_assemblies)(const Il2CppDomain*, size_t*);
extern const Il2CppImage*   (*assembly_get_image)(const Il2CppAssembly*);
extern const char*          (*image_get_name)(const Il2CppImage*);
extern Il2CppClass*         (*class_from_name)(const Il2CppImage*, const char*, const char*);
extern FieldInfo*           (*class_get_field_from_name)(Il2CppClass*, const char*);
extern size_t               (*field_get_offset)(FieldInfo*);
extern MethodInfo*          (*class_get_method_from_name)(Il2CppClass*, const char*, int);
extern const MethodInfo*    (*class_get_methods)(Il2CppClass*, void**);
extern const char*          (*method_get_name)(const MethodInfo*);
extern void*                (*runtime_invoke)(const MethodInfo*, void*, void**, Il2CppException**);
extern void*                (*object_unbox)(Il2CppObject*);
extern const Il2CppType*    (*class_get_type)(Il2CppClass*);
extern Il2CppObject*        (*type_get_object)(const Il2CppType*);
extern Il2CppDomain*        (*thread_attach)(Il2CppDomain*);
extern Il2CppObject*        (*string_new)(const char*);
extern Il2CppClass*         (*object_get_class)(Il2CppObject*);
extern const char*          (*class_get_name)(Il2CppClass*);
extern const char*          (*class_get_namespace)(Il2CppClass*);

// Инициализация: ищет UnityFramework, цепляет символы il2cpp_*.
bool Resolve();
bool Ready();

Il2CppClass*       FindClass(const char* ns, const char* name);
Il2CppObject*      TypeObject(Il2CppClass* cls);       // System.Type для FindObjectsOfType
const Il2CppImage* AssemblyCSharpImage();
void*              MethodPointer(const MethodInfo* m); // первый член Il2CppMethodInfo

// Чтение полей по смещению
inline void*   ReadPtr(void* obj, size_t off)   { return *(void**)((char*)obj + off); }
inline float   ReadFloat(void* obj, size_t off) { return *(float*)((char*)obj + off); }
inline int32_t ReadInt(void* obj, size_t off)   { return *(int32_t*)((char*)obj + off); }

} // namespace il2
