// game.mm — вся логика выборки игроков/костей
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>
#include <math.h>
#include "game.h"

namespace Game {

// ---------------------------------------------------------------- static state
static bool  s_ready = false;
static double s_lastScan = 0.0;
static std::vector<Entity> s_entities;

static Il2CppClass* c_pc        = nullptr;   // PlayerController
static Il2CppClass* c_hitboxCfg = nullptr;   // PlayerHitboxConfigurator
static Il2CppClass* c_bipedMap  = nullptr;   // BipedMap
static Il2CppClass* c_camera    = nullptr;   // UnityEngine.Camera
static Il2CppClass* c_transform = nullptr;   // UnityEngine.Transform
static Il2CppClass* c_object    = nullptr;   // UnityEngine.Object
static Il2CppClass* c_component = nullptr;   // UnityEngine.Component
static Il2CppClass* c_screen    = nullptr;   // UnityEngine.Screen

static MethodInfo* m_findType   = nullptr;   // Object.FindObjectsOfType(Type)
static MethodInfo* m_getCamera  = nullptr;   // Camera.get_main()
static MethodInfo* m_w2s        = nullptr;   // Camera.WorldToScreenPoint(Vector3)
static MethodInfo* m_getPos     = nullptr;   // Transform.get_position()
static MethodInfo* m_isChildOf  = nullptr;   // Transform.IsChildOf(Transform)
static MethodInfo* m_getTrans   = nullptr;   // Component.get_transform()
static MethodInfo* m_getComp    = nullptr;   // Component.GetComponent(Type)
static MethodInfo* m_scrW       = nullptr;
static MethodInfo* m_scrH       = nullptr;
static MethodInfo* m_gameCamGet = nullptr;   // Axlebolt.Standoff.Cam.MainCamera::get_...

static Il2CppObject* t_pcObj    = nullptr;   // System.Type для PlayerController
static Il2CppObject* t_hitboxObj= nullptr;   // System.Type для PlayerHitboxConfigurator

static size_t off_bipedMap      = 0;         // PlayerHitboxConfigurator.bipedMap
static size_t off_charBiped     = 0;         // PlayerController._characterBiped
static size_t boneOff[B_COUNT]  = {0};

static void* camObj = nullptr;
static void* camTrans = nullptr;
static Vector3 camPos = {0,0,0};

static const char* k_BoneNames[B_COUNT] = {
    "Head", "Neck", "Spine2", "Spine1", "Hip",
    "LeftShoulder", "LeftUpperarm", "LeftForearm", "LeftHand",
    "RightShoulder", "RightUpperarm", "RightForearm", "RightHand",
    "LeftThigh", "LeftCalf", "LeftFoot",
    "RightThigh", "RightCalf", "RightFoot"
};

// ---------------------------------------------------------------- helpers
static inline void* InvokeRef(MethodInfo* m, void* obj, void** params) {
    if (!m) return nullptr;
    Il2CppException* exc = nullptr;
    void* r = il2::runtime_invoke(m, obj, params, &exc);
    if (exc) return nullptr;
    return r;
}

static inline bool InvokeVec3(MethodInfo* m, void* obj, void** params, Vector3& out) {
    if (!m) return false;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, params, &exc);
    if (exc || !boxed) return false;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    if (!raw) return false;
    memcpy(&out, raw, sizeof(Vector3));
    return true;
}

static inline float InvokeFloat(MethodInfo* m, void* obj) {
    if (!m) return 0.f;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, nullptr, &exc);
    if (exc || !boxed) return 0.f;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    return raw ? *(float*)raw : 0.f;
}

static inline int32_t InvokeInt(MethodInfo* m, void* obj) {
    if (!m) return 0;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, nullptr, &exc);
    if (exc || !boxed) return 0;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    return raw ? *(int32_t*)raw : 0;
}

static inline bool InvokeBool(MethodInfo* m, void* obj, void** params) {
    if (!m) return false;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, params, &exc);
    if (exc || !boxed) return false;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    return raw ? (*(uint8_t*)raw != 0) : false;
}

static void* GetTransform(void* component) {
    if (!component || !m_getTrans) return nullptr;
    return InvokeRef(m_getTrans, component, nullptr);
}

static bool GetPosition(void* transform, Vector3& out) {
    if (!transform) return false;
    return InvokeVec3(m_getPos, transform, nullptr, out);
}

// ---------------------------------------------------------------- init
static bool ResolveFields() {
    if (!c_bipedMap) return false;
    for (int i = 0; i < B_COUNT; i++) {
        FieldInfo* f = il2::class_get_field_from_name(c_bipedMap, k_BoneNames[i]);
        boneOff[i] = f ? il2::field_get_offset(f) : 0;
    }
    // без головы и таза скелет не построить
    if (!boneOff[B_HEAD] || !boneOff[B_HIP]) return false;

    if (c_hitboxCfg) {
        FieldInfo* f = il2::class_get_field_from_name(c_hitboxCfg, "bipedMap");
        if (f) off_bipedMap = il2::field_get_offset(f);
    }
    FieldInfo* fb = il2::class_get_field_from_name(c_pc, "_characterBiped");
    if (fb) off_charBiped = il2::field_get_offset(fb);
    return true;
}

bool Init() {
    if (s_ready) return true;
    if (!il2::Resolve()) return false;

    c_pc        = il2::FindClass("Axlebolt.Standoff.Player", "PlayerController");
    c_hitboxCfg = il2::FindClass("Axlebolt.Standoff.Player.Hit", "PlayerHitboxConfigurator");
    c_bipedMap  = il2::FindClass("Axlebolt.Standoff.Player", "BipedMap");
    c_camera    = il2::FindClass("UnityEngine", "Camera");
    c_transform = il2::FindClass("UnityEngine", "Transform");
    c_object    = il2::FindClass("UnityEngine", "Object");
    c_component = il2::FindClass("UnityEngine", "Component");
    c_screen    = il2::FindClass("UnityEngine", "Screen");

    if (!c_pc || !c_camera || !c_transform || !c_object) return false;

    m_findType  = il2::class_get_method_from_name(c_object, "FindObjectsOfType", 1);
    m_getCamera = il2::class_get_method_from_name(c_camera, "get_main", 0);
    m_w2s       = il2::class_get_method_from_name(c_camera, "WorldToScreenPoint", 1);
    m_getPos    = il2::class_get_method_from_name(c_transform, "get_position", 0);
    m_isChildOf = il2::class_get_method_from_name(c_transform, "IsChildOf", 1);
    if (c_component) {
        m_getTrans = il2::class_get_method_from_name(c_component, "get_transform", 0);
        m_getComp  = il2::class_get_method_from_name(c_component, "GetComponent", 1);
    }
    if (c_screen) {
        m_scrW = il2::class_get_method_from_name(c_screen, "get_width", 0);
        m_scrH = il2::class_get_method_from_name(c_screen, "get_height", 0);
    }
    // запасной путь к камере: игровой статический геттер
    Il2CppClass* gc = il2::FindClass("Axlebolt.Standoff.Cam", "MainCamera");
    if (gc) m_gameCamGet = il2::class_get_method_from_name(gc, "get_HGGHFBCAGEEGBDH", 0);

    if (!m_findType || !m_getCamera || !m_w2s || !m_getPos) return false;

    t_pcObj = il2::TypeObject(c_pc);
    if (c_hitboxCfg) t_hitboxObj = il2::TypeObject(c_hitboxCfg);
    if (!ResolveFields()) return false;

    s_ready = true;
    NSLog(@"[SRESP] init ok: pc=%p biped=%p bones ok=%d", c_pc, c_bipedMap, (int)boneOff[B_HEAD]);
    return true;
}

// ---------------------------------------------------------------- scan
static void RefreshCamera() {
    camObj = InvokeRef(m_getCamera, nullptr, nullptr);
    if (!camObj && m_gameCamGet) {
        void* c = InvokeRef(m_gameCamGet, nullptr, nullptr);
        if (c && il2::object_get_class && il2::class_get_name) {
            Il2CppClass* k = il2::object_get_class((Il2CppObject*)c);
            const char* kn = k ? il2::class_get_name(k) : nullptr;
            if (kn && strcmp(kn, "Camera") == 0) camObj = c;
        }
    }
    if (!camObj) { camTrans = nullptr; return; }
    camTrans = GetTransform(camObj);
    if (camTrans) GetPosition(camTrans, camPos);
}

static void ReadBones(void* pc, Entity& e) {
    void* bp = nullptr;

    // 1) через PlayerHitboxConfigurator.bipedMap — там имена полей открытые
    if (c_hitboxCfg && m_getComp && off_bipedMap && t_hitboxObj) {
        void* args[1] = { t_hitboxObj };
        void* cfg = InvokeRef(m_getComp, pc, args);
        if (cfg) bp = il2::ReadPtr(cfg, off_bipedMap);
    }
    // 2) напрямую поле PlayerController._characterBiped
    if (!bp && off_charBiped) bp = il2::ReadPtr(pc, off_charBiped);
    if (!bp) return;

    for (int i = 0; i < B_COUNT; i++) {
        e.boneOk[i] = 0;
        if (!boneOff[i]) continue;
        void* tr = il2::ReadPtr(bp, boneOff[i]);
        if (!tr) continue;
        Vector3 p = {0,0,0};
        if (GetPosition(tr, p)) { e.bone[i] = p; e.boneOk[i] = 1; }
    }
}

static void Scan() {
    s_entities.clear();
    if (!t_pcObj || !m_findType) return;

    void* args[1] = { t_pcObj };
    void* arr = InvokeRef(m_findType, nullptr, args);
    if (!arr) return;

    // Il2CppArray: obj(16) + bounds(8) + max_length(4) + pad(4) => данные с 32
    void** data  = (void**)((char*)arr + 32);
    int32_t len  = *(int32_t*)((char*)arr + 24);
    if (len < 0 || len > 256) return;

    for (int32_t i = 0; i < len; i++) {
        void* pc = data[i];
        if (!pc) continue;

        Entity e;
        e.pc = pc;
        e.transform = GetTransform(pc);
        if (!e.transform) continue;

        if (camTrans && m_isChildOf) {
            void* cargs[1] = { camTrans };
            e.local = InvokeBool(m_isChildOf, e.transform, cargs);
        }
        if (e.local) continue;

        s_entities.push_back(e);
    }
}

// обновление костей/дистанции для уже найденных игроков — каждый кадр
static void UpdatePositions() {
    for (Entity& e : s_entities) {
        if (!e.pc) continue;
        ReadBones(e.pc, e);
        Vector3 head = e.bone[B_HEAD];
        float dx = head.x - camPos.x, dy = head.y - camPos.y, dz = head.z - camPos.z;
        e.dist  = sqrtf(dx*dx + dy*dy + dz*dz);
        e.valid = e.boneOk[B_HEAD] && (head.x != 0.f || head.y != 0.f || head.z != 0.f);
    }
}

void Tick() {
    if (!s_ready) return;

    RefreshCamera();
    if (!camObj) { s_entities.clear(); return; }

    double now = CACurrentMediaTime();
    if (now - s_lastScan > 0.5) {   // пересобрать список игроков
        s_lastScan = now;
        Scan();
    }
    UpdatePositions();
}

const std::vector<Entity>& Entities() { return s_entities; }

int ScreenW() { return InvokeInt(m_scrW, nullptr); }
int ScreenH() { return InvokeInt(m_scrH, nullptr); }

bool WorldToScreen(const Vector3& w, float& sx, float& sy) {
    if (!camObj) return false;
    Vector3 in = w;
    void* args[1] = { &in };
    Vector3 out = {0,0,0};
    if (!InvokeVec3(m_w2s, camObj, args, out)) return false;
    if (out.z < 0.05f) return false;             // за камерой
    sx = out.x; sy = out.y;
    return true;
}

} // namespace Game
