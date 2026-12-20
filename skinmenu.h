// skinmenu.h — плавающая кнопка + панель выбора скина
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

void SRSkinMenu_Install(void);   // вешать после старта игрового цикла
void SRSkinMenu_Tick(void);      // дешёвое обновление подписей (можно каждый кадр)

#ifdef __cplusplus
}
#endif
