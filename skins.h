// skins.h — скинченджер (материалы оружия), клиентская сторона
#pragma once
#include <stdint.h>
#include <vector>
#include "skins_data.h"

namespace Skins {

// ---------------------------------------------------------------- init/tick
bool Init();
void Tick();                 // зовётся из CADisplayLink, внутри троттлинг
bool Ready();

// ---------------------------------------------------------------- состояние
int  CurrentWeapon();        // оружие в руках (WeaponId), -1 если не нашли
int  Controllers();          // сколько WeaponMaterialController видно
bool OnlyMe();               // true = меняем только свои пушки
void SetOnlyMe(bool v);

int  Selected(int weaponId); // выбранный скин для оружия, -1 если нет
void Select(int weaponId, int skinId);
void ClearWeapon(int weaponId);
void ResetAll();             // вернуть как было

const char* Status();        // короткая строка для меню/лога

// ---------------------------------------------------------------- каталог
// Скины, относящиеся к оружию weaponId (по префиксу имени).
std::vector<const SkinEntry*> SkinsForWeapon(int weaponId);
bool  WeaponHasSkins(int weaponId);
const char* WeaponName(int weaponId);
const char* SkinName(int skinId);

} // namespace Skins
