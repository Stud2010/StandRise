// skins.mm — скинченджер: подмена материала оружия на выбранный скин.
//
// Как работает (клиентская, чисто визуальная сторона):
//   У каждого оружия в сцене висит компонент WeaponMaterialController.
//   В нём лежит текущий SkinId (enum) + словарь MeshRenderer/слот -> материал.
//   Менеджер (WeaponMaterialManager) держит материалы всех скинов.
//   Мы находим контроллеры, читаем их WeaponId, и если для этого оружия
//   выбран скин — просим менеджер отдать материалы нужного скина и
//   применяем на контроллер. Клиент рисует скин локально, сервер про это
//   не знает (у других игроков остаётся их скин).
//
// Всё через il2cpp-рефлексию: код игры не патчим, хеш __TEXT не трогаем.

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>
#include <stdio.h>
#include <map>
#include "skins.h"
#include "il2cpp_api.h"

namespace Skins {

// ---------------------------------------------------------------- state
static bool  s_ready = false;
static bool  s_onlyMe = true;

static Il2CppClass* c_ctrl = nullptr;
static Il2CppClass* c_mgr  = nullptr;
static Il2CppClass* c_pc   = nullptr;
static Il2CppClass* c_obj  = nullptr;
static Il2CppClass* c_comp = nullptr;
static Il2CppClass* c_tr   = nullptr;
static Il2CppClass* c_cam  = nullptr;

static MethodInfo* m_getWeapon = nullptr;  // ctrl.WeaponId   -> Enum
static MethodInfo* m_getSkin   = nullptr;  // ctrl.Skin       -> Enum
static MethodInfo* m_applyA    = nullptr;  // ctrl.(Skin)     -> void
static MethodInfo* m_applyB    = nullptr;  // ctrl.(Skin)     -> void
static MethodInfo* m_refresh   = nullptr;  // ctrl.()         -> void
static MethodInfo* m_mgrLoad   = nullptr;  // mgr.(Skin,int)  -> void
static MethodInfo* m_mgrLoaded = nullptr;  // mgr.(Skin,int)  -> bool
static MethodInfo* m_findType  = nullptr;  // Object.FindObjectsOfType(Type)
static MethodInfo* m_getTrans  = nullptr;  // Component.transform
static MethodInfo* m_isChildOf = nullptr;  // Transform.IsChildOf(Transform)
static MethodInfo* m_getCamera = nullptr;  // Camera.main

static Il2CppObject* t_ctrlObj = nullptr;
static Il2CppObject* t_pcObj   = nullptr;

static Il2CppClass* c_settings = nullptr;   // SkinSettings-класс (SkinDefinition[])
static Il2CppClass* c_skindef  = nullptr;   // Axlebolt.Standoff.Main.Inventory.SkinDefinition
static size_t off_mgrSettings = 0;          // mgr.FAGECBFGBGBEEAD -> settings
static size_t off_setArr      = 0;          // settings.AAFCADBBFDDBGFG -> SkinDefinition[]
static size_t off_sdFolder    = 0;          // SkinDefinition.SkinsFolder (string)
static size_t off_sdWeapon    = 0;          // SkinDefinition._weaponId (enum)
static bool   s_catalogRuntime = false;     // удалось ли собрать каталог из игры

static size_t off_skinField = 0;   // ctrl.DDAAGFHCHBHABAH (SkinId)
static size_t off_wpnField  = 0;   // ctrl.FAGBFHBFHAGCBEC (WeaponId)

static void*  mgrObj      = nullptr;
static void*  localTr     = nullptr;
static double t_ctrlScan  = 0, t_localScan = 0, t_tick = 0;

struct CtrlInfo {
    void* obj    = nullptr;
    int   weapon = -1;
    int   last   = -1;   // последний скин, который мы применили
    int   orig   = -1;   // что стояло до нас
};
static std::vector<CtrlInfo> s_ctrls;

static std::map<int,int> s_selected;   // weaponId -> skinId
static std::map<int,int> s_original;   // weaponId -> исходный скин
static int  s_curWeapon = -1;
static char s_status[192] = "init...";
static char s_lastApply[96] = "-";

// ---------------------------------------------------------------- invoke
static inline void* InvokeRef(MethodInfo* m, void* obj, void** args) {
    if (!m) return nullptr;
    Il2CppException* exc = nullptr;
    void* r = il2::runtime_invoke(m, obj, args, &exc);
    if (exc) return nullptr;
    return r;
}

static inline void InvokeVoid(MethodInfo* m, void* obj, void** args) {
    if (!m) return;
    Il2CppException* exc = nullptr;
    il2::runtime_invoke(m, obj, args, &exc);
}

static inline int InvokeInt(MethodInfo* m, void* obj, void** args = nullptr) {
    if (!m) return -1;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, args, &exc);
    if (exc || !boxed) return -1;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    return raw ? *(int32_t*)raw : -1;
}

static inline bool InvokeBool(MethodInfo* m, void* obj, void** args) {
    if (!m) return false;
    Il2CppException* exc = nullptr;
    void* boxed = il2::runtime_invoke(m, obj, args, &exc);
    if (exc || !boxed) return false;
    void* raw = il2::object_unbox((Il2CppObject*)boxed);
    return raw ? (*(uint8_t*)raw != 0) : false;
}

static void* GetTransform(void* component) {
    if (!component || !m_getTrans) return nullptr;
    return InvokeRef(m_getTrans, component, nullptr);
}

static bool IsChildOf(void* child, void* parent) {
    if (!child || !parent || !m_isChildOf) return false;
    void* args[1] = { parent };
    return InvokeBool(m_isChildOf, child, args);
}

// обход Il2CppArray: данные с 32, длина с 24
static void CollectObjects(Il2CppObject* typeObj, std::vector<void*>& out) {
    out.clear();
    if (!typeObj || !m_findType) return;
    void* args[1] = { typeObj };
    void* arr = InvokeRef(m_findType, nullptr, args);
    if (!arr) return;
    int32_t len = *(int32_t*)((char*)arr + 24);
    void** data = (void**)((char*)arr + 32);
    if (len < 0 || len > 4096) return;
    for (int32_t i = 0; i < len; i++) if (data[i]) out.push_back(data[i]);
}

// ---------------------------------------------------------------- resolve
static bool ResolveAll() {
    c_ctrl = il2::FindClass("Axlebolt.Standoff.Inventory", "WeaponMaterialController");
    c_mgr  = il2::FindClass("Axlebolt.Standoff.Inventory", "WeaponMaterialManager");
    c_pc   = il2::FindClass("Axlebolt.Standoff.Player", "PlayerController");
    c_obj  = il2::FindClass("UnityEngine", "Object");
    c_comp = il2::FindClass("UnityEngine", "Component");
    c_tr   = il2::FindClass("UnityEngine", "Transform");
    c_cam  = il2::FindClass("UnityEngine", "Camera");

    if (!c_ctrl || !c_obj || !c_tr) return false;

    m_findType  = il2::class_get_method_from_name(c_obj, "FindObjectsOfType", 1);
    m_getCamera = c_cam ? il2::class_get_method_from_name(c_cam, "get_main", 0) : nullptr;
    if (c_comp) m_getTrans = il2::class_get_method_from_name(c_comp, "get_transform", 0);
    m_isChildOf = il2::class_get_method_from_name(c_tr, "IsChildOf", 1);

    m_getWeapon = il2::class_get_method_from_name(c_ctrl, "FGDCGFHAADFCEEB", 0);
    m_getSkin   = il2::class_get_method_from_name(c_ctrl, "HACHCEGABDGABGF", 0);
    m_applyA    = il2::class_get_method_from_name(c_ctrl, "CHEFFEHGFFBDEED", 1);
    m_applyB    = il2::class_get_method_from_name(c_ctrl, "CGEGDGDACCBGCBH", 1);
    m_refresh   = il2::class_get_method_from_name(c_ctrl, "AHECFFFBDDGAGGG", 0);

    if (c_mgr) {
        m_mgrLoad   = il2::class_get_method_from_name(c_mgr, "FFACGADDAEEDHHE", 2);
        m_mgrLoaded = il2::class_get_method_from_name(c_mgr, "EFDBCHGDGCAEACB", 2);
    }

    c_settings = il2::FindClass("", "EDHDHFACADDAFGE");
    c_skindef  = il2::FindClass("Axlebolt.Standoff.Main.Inventory", "SkinDefinition");
    if (c_mgr) {
        FieldInfo* fm = il2::class_get_field_from_name(c_mgr, "FAGECBFGBGBEEAD");
        if (fm) off_mgrSettings = il2::field_get_offset(fm);
    }
    if (c_settings) {
        FieldInfo* fa = il2::class_get_field_from_name(c_settings, "AAFCADBBFDDBGFG");
        if (fa) off_setArr = il2::field_get_offset(fa);
    }
    if (c_skindef) {
        FieldInfo* ff = il2::class_get_field_from_name(c_skindef, "SkinsFolder");
        if (ff) off_sdFolder = il2::field_get_offset(ff);
        FieldInfo* fw2 = il2::class_get_field_from_name(c_skindef, "_weaponId");
        if (fw2) off_sdWeapon = il2::field_get_offset(fw2);
    }

    FieldInfo* fs = il2::class_get_field_from_name(c_ctrl, "DDAAGFHCHBHABAH");
    if (fs) off_skinField = il2::field_get_offset(fs);
    FieldInfo* fw = il2::class_get_field_from_name(c_ctrl, "FAGBFHBFHAGCBEC");
    if (fw) off_wpnField = il2::field_get_offset(fw);

    t_ctrlObj = il2::TypeObject(c_ctrl);
    t_pcObj   = c_pc ? il2::TypeObject(c_pc) : nullptr;

    if (!m_findType || !m_getWeapon || !m_getSkin) return false;
    NSLog(@"[SRSKIN] resolve: ctrl=%p mgr=%p skinField=%zu applyA=%d applyB=%d",
          c_ctrl, c_mgr, off_skinField, m_applyA != nullptr, m_applyB != nullptr);
    return true;
}

bool Init() {
    if (s_ready) return true;
    if (!il2::Resolve()) return false;
    if (!ResolveAll()) return false;
    s_ready = true;
    snprintf(s_status, sizeof(s_status), "init ok: skins=%d", kSkinCount);
    return true;
}

bool Ready() { return s_ready; }

// ---------------------------------------------------------------- catalog
static std::map<int,int> s_skinWpn;   // SkinId -> WeaponId (из самой игры)

static void Utf16ToUtf8(const uint16_t* src, int len, char* out, int cap) {
    int o = 0;
    for (int i = 0; i < len && o < cap - 1; i++) {
        uint32_t c = src[i];
        if (c < 0x80) out[o++] = (char)c;
        else if (c < 0x800) {
            if (o + 2 > cap - 1) break;
            out[o++] = (char)(0xC0 | (c >> 6));
            out[o++] = (char)(0x80 | (c & 0x3F));
        } else {
            if (o + 3 > cap - 1) break;
            out[o++] = (char)(0xE0 | (c >> 12));
            out[o++] = (char)(0x80 | ((c >> 6) & 0x3F));
            out[o++] = (char)(0x80 | (c & 0x3F));
        }
    }
    out[o] = 0;
}

// из игры: SkinDefinition[] -> {SkinId по имени, WeaponId поля}
static void BuildRuntimeCatalog(void* mgr) {
    if (!mgr || !off_mgrSettings || !off_setArr) return;
    void* st = il2::ReadPtr(mgr, off_mgrSettings);
    if (!st) return;
    void* arr = il2::ReadPtr(st, off_setArr);
    if (!arr) return;
    int32_t n = *(int32_t*)((char*)arr + 24);
    if (n <= 0 || n > 20000) return;
    void** data = (void**)((char*)arr + 32);

    s_skinWpn.clear();
    int mapped = 0;
    for (int32_t i = 0; i < n; i++) {
        void* sd = data[i];
        if (!sd) continue;
        int wpn = off_sdWeapon ? il2::ReadInt(sd, off_sdWeapon) : -1;
        void* sp = off_sdFolder ? il2::ReadPtr(sd, off_sdFolder) : nullptr;
        if (!sp || wpn <= 0) continue;
        int32_t l = *(int32_t*)((char*)sp + 16);          // Il2CppString.length
        const uint16_t* ch = (const uint16_t*)((char*)sp + 20);
        if (l <= 0 || l > 120) continue;
        char name[160];
        Utf16ToUtf8(ch, l, name, sizeof(name));
        char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        char* dot = strchr(base, '.');
        if (dot) *dot = 0;
        for (int k = 0; k < kSkinCount; k++) {
            if (strcmp(kSkins[k].name, base) == 0) { s_skinWpn[kSkins[k].id] = wpn; mapped++; break; }
        }
    }
    s_catalogRuntime = mapped > 0;
    NSLog(@"[SRSKIN] runtime catalog: %d skins из %d определений", mapped, n);
}

const char* WeaponName(int weaponId) {
    for (int i = 0; i < kWeaponCount; i++)
        if (kWeapons[i].id == weaponId) return kWeapons[i].name;
    return "?";
}

const char* SkinName(int skinId) {
    for (int i = 0; i < kSkinCount; i++)
        if (kSkins[i].id == skinId) return kSkins[i].name;
    return "?";
}

// префикс имени скина -> WeaponId (порядок важен: длинные раньше коротких)
struct PrefixRule { const char* prefix; int weapon; };
static const PrefixRule kRules[] = {
    // пистолеты
    {"G22",        11}, {"USP",        12}, {"P350",       13},
    {"Deagle",     15}, {"Tec9",       16}, {"FiveSeven",  17}, {"Berettas",   18},
    // ПП
    {"UMP45",      32}, {"MP7",        34}, {"MP5",        36},
    {"P90",        35}, {"MAC10",      37},
    // автоматы
    {"AKR12",      45}, {"AKA12",      45}, {"AKR",        44},
    {"M4A1",       43},
    {"M16",        47},
    // тяжёлые/снайперские — строго до коротких префиксов M4/M6
    {"M40",        52}, {"M110",       53}, {"M60",        64},
    {"AWMSport",   51}, {"AWM",        51}, {"AMW",        51},
    {"M4",         46},
    {"FAMAS",      48}, {"Famas",      48}, {"FabM",       63}, {"FABM",       63},
    {"FnFAL",      49}, {"FnFal",      49},
    // дробовики
    {"SM1014",     62}, {"SPAS",       65},
    // ножи
    {"KnifeBayonet",71}, {"M9Bayonet",  71}, {"M9Byonet",   71},
    {"KnifeKarambit",72},{"Karambit",   72},
    {"jKommando",  73},
    {"KnifeButterfly",75},{"Butterfly", 75},
    {"FlipKnife",  77}, {"Flip",       77},
    {"KunaiKnife", 78}, {"Kunai",      78},
    {"ScorpionKnife",79},{"Scorpion",  79},
    {"KnifeTanto", 80},
    {"DaggerKnife",81}, {"Dagger",     81},
    {"KnifeKukri", 82}, {"Kukri",      82},
    {"KnifeStilet",83},
    {"Knife",      70},
};
static const int kRuleCount = (int)(sizeof(kRules) / sizeof(kRules[0]));

// мусор, который не является скином оружия
static bool IsNonWeaponName(const char* n) {
    static const char* bad[] = {
        "Sticker", "Charm", "Graffiti", "Medal", "Badge", "Avatar",
        "Shield", "Gloves", "Case", "Box", "GoldPass", "Spin",
        "CompetitiveCollection", "XP_", "Legends", "Halloween", "NewYear",
        "WinterFun", "Revival", "CursedSouls", "DragonRise", "ProjectZ9",
        "Empire", "Sharp", "ScorpionCase", "Random", "Test"
    };
    for (size_t i = 0; i < sizeof(bad)/sizeof(bad[0]); i++) {
        size_t l = strlen(bad[i]);
        if (strncmp(n, bad[i], l) == 0) return true;
    }
    return false;
}

static int WeaponForSkinId(int skinId, int fallback) {
    auto it = s_skinWpn.find(skinId);
    return it == s_skinWpn.end() ? fallback : it->second;
}

static int WeaponForSkinName(const char* n) {
    if (!n || !*n) return -1;
    if (IsNonWeaponName(n)) return -1;
    for (int i = 0; i < kRuleCount; i++) {
        size_t l = strlen(kRules[i].prefix);
        if (strncmp(n, kRules[i].prefix, l) == 0) {
            // "M4" не должен съедать "M4A1" — длинные правила идут раньше, здесь ок
            return kRules[i].weapon;
        }
    }
    return -1;
}

std::vector<const SkinEntry*> SkinsForWeapon(int weaponId) {
    std::vector<const SkinEntry*> out;
    if (weaponId <= 0) return out;
    for (int i = 0; i < kSkinCount; i++) {
        int wpn = WeaponForSkinId(kSkins[i].id, WeaponForSkinName(kSkins[i].name));
        if (wpn == weaponId) out.push_back(&kSkins[i]);
    }
    return out;
}

bool WeaponHasSkins(int weaponId) { return !SkinsForWeapon(weaponId).empty(); }

// ---------------------------------------------------------------- selection
int Selected(int weaponId) {
    auto it = s_selected.find(weaponId);
    return it == s_selected.end() ? -1 : it->second;
}

void Select(int weaponId, int skinId) {
    if (weaponId <= 0) return;
    s_selected[weaponId] = skinId;
    // заставляем переприменить на всех контроллерах этого оружия
    for (CtrlInfo& c : s_ctrls) if (c.weapon == weaponId) c.last = -1;
    NSLog(@"[SRSKIN] select wpn=%s skin=%s", WeaponName(weaponId), SkinName(skinId));
}

void ClearWeapon(int weaponId) {
    auto it = s_original.find(weaponId);
    if (it != s_original.end()) s_selected[weaponId] = it->second;
    else s_selected.erase(weaponId);
    for (CtrlInfo& c : s_ctrls) if (c.weapon == weaponId) c.last = -1;
}

void ResetAll() {
    s_selected.clear();
    for (CtrlInfo& c : s_ctrls) c.last = -1;
    NSLog(@"[SRSKIN] reset all");
}

bool OnlyMe() { return s_onlyMe; }
void SetOnlyMe(bool v) { s_onlyMe = v; NSLog(@"[SRSKIN] onlyMe=%d", (int)v); }
int  Controllers() { return (int)s_ctrls.size(); }
int  CurrentWeapon() { return s_curWeapon; }
const char* Status() { return s_status; }

// ---------------------------------------------------------------- apply
static int GetSkin(void* c)  { return InvokeInt(m_getSkin, c); }
static int GetWeapon(void* c){ return InvokeInt(m_getWeapon, c); }

// 'A' — CHEFFEHGFFBDEED, 'B' — CGEGDGDACCBGCBH, 'F' — прямое поле + refresh
static char s_via = '-';

static bool ApplySkin(void* c, int skin) {
    if (!c || skin < 0) return false;
    if (GetSkin(c) == skin) return true;   // уже стоит

    // 1) попросить менеджер отдать материалы этого скина
    if (mgrObj && m_mgrLoad) {
        int q = 0;
        void* a[2] = { (void*)&skin, (void*)&q };
        InvokeVoid(m_mgrLoad, mgrObj, a);
    }

    void* a1[1] = { (void*)&skin };

    // 2) путь A
    if (m_applyA) {
        InvokeVoid(m_applyA, c, a1);
        if (GetSkin(c) == skin) { s_via = 'A'; return true; }
    }
    // 3) путь B
    if (m_applyB) {
        InvokeVoid(m_applyB, c, a1);
        if (GetSkin(c) == skin) { s_via = 'B'; return true; }
    }
    // 4) прямое поле + refresh
    if (off_skinField) {
        *(int32_t*)((char*)c + off_skinField) = skin;
        InvokeVoid(m_refresh, c, nullptr);
        if (GetSkin(c) == skin) { s_via = 'F'; return true; }
    }
    return false;
}

// ---------------------------------------------------------------- scans
static void ScanLocalPlayer() {
    localTr = nullptr;
    if (!t_pcObj) return;
    void* cam = m_getCamera ? InvokeRef(m_getCamera, nullptr, nullptr) : nullptr;
    void* camTr = cam ? GetTransform(cam) : nullptr;
    std::vector<void*> pcs;
    CollectObjects(t_pcObj, pcs);
    for (void* pc : pcs) {
        void* tr = GetTransform(pc);
        if (!tr) continue;
        if (camTr && IsChildOf(camTr, tr)) { localTr = tr; break; }  // камера внутри игрока
    }
}

static void ScanControllers() {
    std::vector<CtrlInfo> fresh;
    std::vector<void*> objs;
    CollectObjects(t_ctrlObj, objs);

    for (void* o : objs) {
        CtrlInfo ci;
        ci.obj = o;
        ci.weapon = GetWeapon(o);
        ci.orig = GetSkin(o);
        // сохранить исходный скин оружия (для «СБРОС»)
        if (ci.weapon > 0 && ci.orig >= 0 && s_original.find(ci.weapon) == s_original.end())
            s_original[ci.weapon] = ci.orig;
        // перенести состояние с прошлого прохода
        for (CtrlInfo& old : s_ctrls) {
            if (old.obj == o) { ci.last = old.last; break; }
        }
        fresh.push_back(ci);
    }
    s_ctrls.swap(fresh);

    // оружие в руках: контроллер, который принадлежит локальному игроку
    s_curWeapon = -1;
    if (localTr) {
        for (CtrlInfo& c : s_ctrls) {
            void* tr = GetTransform(c.obj);
            if (tr && IsChildOf(tr, localTr)) { s_curWeapon = c.weapon; break; }
        }
    }
    if (s_curWeapon <= 0 && !s_ctrls.empty() && s_ctrls[0].weapon > 0)
        s_curWeapon = s_ctrls[0].weapon;

    // менеджер материалов — ищем один раз
    if (!mgrObj && c_mgr) {
        Il2CppObject* tMgr = il2::TypeObject(c_mgr);
        std::vector<void*> mgrs;
        if (tMgr) CollectObjects(tMgr, mgrs);
        if (!mgrs.empty()) {
            mgrObj = mgrs[0];
            NSLog(@"[SRSKIN] manager found: %p", mgrObj);
            BuildRuntimeCatalog(mgrObj);
        }
    }
}

// ---------------------------------------------------------------- tick
void Tick() {
    if (!s_ready) return;
    double now = CACurrentMediaTime();
    if (now - t_tick < 0.20) return;      // 5 раз в секунду достаточно
    t_tick = now;

    if (now - t_localScan > 3.0) { t_localScan = now; ScanLocalPlayer(); }
    if (now - t_ctrlScan > 1.0)  { t_ctrlScan  = now; ScanControllers(); }

    int applied = 0, failed = 0;
    for (CtrlInfo& c : s_ctrls) {
        int desired = Selected(c.weapon);
        if (desired < 0) continue;
        if (s_onlyMe && localTr) {           // фильтр «только моё оружие»
            void* tr = GetTransform(c.obj);
            if (!tr || !IsChildOf(tr, localTr)) continue;
        }
        if (c.last == desired && GetSkin(c.obj) == desired) { applied++; continue; }
        if (ApplySkin(c.obj, desired)) { c.last = desired; applied++; }
        else { failed++; }
    }

    if (!s_ctrls.empty()) {
        snprintf(s_status, sizeof(s_status),
                 "ctrls=%d wpn=%s sk=%d/%d via=%c cat=%s",
                 (int)s_ctrls.size(),
                 s_curWeapon > 0 ? WeaponName(s_curWeapon) : "?",
                 applied, (int)s_ctrls.size(), s_via,
                 s_catalogRuntime ? "game" : "name");
    } else {
        snprintf(s_status, sizeof(s_status), "нет оружия в кадре (skins=%d)", kSkinCount);
    }
    if (failed && applied == 0) {
        snprintf(s_lastApply, sizeof(s_lastApply), "не применилось (via=%c)", s_via);
    }
}

} // namespace Skins

// ------------------------------------------------------------------ лог
// одна строка в системный лог устройства: удобно смотреть через Console/idevicesyslog
extern "C" void SRSkin_DumpState(void) {
    NSLog(@"[SRSKIN] status: %s", Skins::Status());
}
