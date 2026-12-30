#pragma once
#include <cstdint>
// FreeFireVN 1.135.1 exact RVAs from UnityFramework + global-metadata.dat.
struct Offsets {
    static constexpr uintptr_t get_main = 0x8D343AC;
    static constexpr uintptr_t get_transform = 0x8D8A914;
    static constexpr uintptr_t get_transformNode = 0x714D934;
    static constexpr uintptr_t WorldToViewpoint = 0x8D33D2C;
    static constexpr uintptr_t get_position = 0x8D99E30;
    static constexpr uintptr_t Team = 0x5B39414;
    static constexpr uintptr_t Local = 0x5ADA6F0;
    static constexpr uintptr_t Nickname = 0x5B1180C;
    static constexpr uintptr_t get_HP = 0x5B8FB50;
    static constexpr uintptr_t get_maxHP = 0x5AF1864;
    static constexpr uintptr_t get_IsDieing = 0x5AFF090;
    static constexpr uintptr_t get_IsVisible = 0x5B1CF2C;
    static constexpr uintptr_t GetLocalPlayer = 0x5DB40F4;
    static constexpr uintptr_t CurrentMatch = 0x5DB3C60;
    static constexpr uintptr_t GetRotation = 0x8D9A120;
    static constexpr uintptr_t GetAimRotation = 0x5B05734;
    static constexpr uintptr_t get_IsSighting = 0x5B0B1D4;
    static constexpr uintptr_t get_IsFiring = 0x5B011A8;
    static constexpr uintptr_t WorldToScreenPoint = 0x8D33CB8;
    static constexpr uintptr_t GetHeadPositions = 0x5BB1A48;
    static constexpr uintptr_t GetForward = 0x8D9A750;
    static constexpr uintptr_t Player_GetHeadCollider = 0x5B160C0;
    static constexpr uintptr_t set_aim = 0x5B180F8;
    static constexpr uintptr_t IsAvatarReady = 0x1B55670;
    static constexpr uintptr_t HipTF = 0x5BB1BF8;
    static constexpr uintptr_t LeftShoulderTF = 0x5CD9394;
    static constexpr uintptr_t RightShoulderTF = 0x5CD9500;
    static constexpr uintptr_t LeftAnkleTF = 0x5BB2040;
    static constexpr uintptr_t RightAnkleTF = 0x5BB214C;
    static constexpr uintptr_t LeftToeTF = 0x5BB2258;
    static constexpr uintptr_t RightToeTF = 0x5BB2370;
    static constexpr uintptr_t LeftHandTF = 0x5B17090;
    static constexpr uintptr_t RightHandTF = 0x5B17194;
    static constexpr uintptr_t LeftForeArmTF = 0x5B17298;
    static constexpr uintptr_t RightForeArmTF = 0x5B1739C;
    static constexpr uintptr_t ResetSwapWeaponTime = 0x5B17F74;
    static constexpr uintptr_t GuestManager = 0x7333464;
    static constexpr uintptr_t ResetGuest = 0x7330B70;
    static constexpr uintptr_t CameraMain = 0x460;
    static constexpr uintptr_t IsClientBot = 0x518;
    static constexpr uintptr_t MatchPlayers = 0x148;
    static constexpr uintptr_t GuestSDKBind = 0x78;
    static constexpr uintptr_t Camera_main = 0x8D343AC;
    static constexpr uintptr_t Component_GetTransform = 0x8D8A914;
    static constexpr uintptr_t Transform_GetPosition = 0x8D99E30;
    static constexpr uintptr_t get_isLocalTeam = 0x5B39414;
    static constexpr uintptr_t APICCTMove = 0x5B0D094;   // Player.IPhysicalCharacter.APICCTMove(Vector3)
    static constexpr uintptr_t IsMoving = 0x5B0AD1C;     // Player.IsMoving()
    static constexpr uintptr_t IsInVehicle = 0x5AFF358;  // Player.IsInVehicle()
    static constexpr uintptr_t IsParachuting = 0x5AFF0F0; // Player.get_IsParachuting()
};
