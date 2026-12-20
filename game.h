// game.h — поиск игроков, камеры, костей
#pragma once
#include <array>
#include <vector>
#include "il2cpp_api.h"

struct Vector3 { float x, y, z; };

enum BoneIdx {
    B_HEAD, B_NECK, B_SPINE2, B_SPINE1, B_HIP,
    B_LSHOULDER, B_LUPPERARM, B_LFOREARM, B_LHAND,
    B_RSHOULDER, B_RUPPERARM, B_RFOREARM, B_RHAND,
    B_LTHIGH, B_LCALF, B_LFOOT,
    B_RTHIGH, B_RCALF, B_RFOOT,
    B_COUNT
};

struct Entity {
    void*                  pc        = nullptr;
    void*                  transform = nullptr;
    bool                   local     = false;
    bool                   valid     = false;
    std::array<Vector3, B_COUNT> bone{};
    std::array<uint8_t, B_COUNT> boneOk{};
    float                  dist      = 0.f;
};

namespace Game {

bool Init();
void Tick();

const std::vector<Entity>& Entities();
int  ScreenW();
int  ScreenH();
bool WorldToScreen(const Vector3& world, float& sx, float& sy); // пиксели Unity, Y вверх

} // namespace Game
