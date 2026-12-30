#pragma once
#include <cmath>
// Fly step math. No game, Objective-C or Unity types, so it can be checked on the host.
// Units: meters, seconds, meters per second. Y is up.
// Vec3 has the same three-float layout as UnityEngine.Vector3, so it can be passed to
// managed methods through OB56::call.
namespace FlyControl {

struct Vec3 { float x, y, z; };

// Uncalibrated tuning values. They are not measured on the OB56 build.
constexpr float kMinSpeed = 1.0f;          // m/s, lower bound of the Fly Speed slider
constexpr float kMaxSpeed = 30.0f;         // m/s, upper bound of the Fly Speed slider
constexpr float kMaxVerticalSpeed = 8.0f;  // m/s, cap on altitude correction toward the target
constexpr float kGravity = 9.81f;          // m/s^2, assumed gravity the game applies each tick
constexpr float kMinDt = 1.0f / 240.0f;    // s, clamp for frame time
constexpr float kMaxDt = 1.0f / 20.0f;     // s, clamp for frame time
constexpr float kMaxCoord = 1.0e6f;        // reject positions beyond this magnitude

inline bool IsFinite(float v) { return std::isfinite(v); }

inline bool IsValidPoint(Vec3 v) {
    return IsFinite(v.x) && IsFinite(v.y) && IsFinite(v.z) &&
           std::fabs(v.x) < kMaxCoord && std::fabs(v.y) < kMaxCoord && std::fabs(v.z) < kMaxCoord;
}

inline float Clamp(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

struct Input {
    Vec3 playerPos;      // hip position, world space
    Vec3 facing;         // hip transform forward, world space
    float targetAltitude;
    bool moving;         // game reports the character is moving
    float speed;         // m/s, user setting
    float dt;            // s, frame time
};

// Returns the displacement to apply this tick. Returns zero when any input is invalid.
inline Vec3 ComputeStep(const Input& in) {
    Vec3 out{0.0f, 0.0f, 0.0f};
    if (!IsValidPoint(in.playerPos) || !IsValidPoint(in.facing) || !IsFinite(in.targetAltitude) ||
        !IsFinite(in.speed) || !IsFinite(in.dt)) {
        return out;
    }
    const float dt = Clamp(in.dt, kMinDt, kMaxDt);
    const float speed = Clamp(in.speed, kMinSpeed, kMaxSpeed);

    if (in.moving) {
        const float len = std::sqrt(in.facing.x * in.facing.x + in.facing.z * in.facing.z);
        if (len > 1e-4f) {
            out.x = in.facing.x / len * speed * dt;
            out.z = in.facing.z / len * speed * dt;
        }
    }

    // Move toward the altitude target at a capped rate, then cancel one tick of gravity.
    const float maxStep = kMaxVerticalSpeed * dt;
    const float err = in.targetAltitude - in.playerPos.y;
    out.y = Clamp(err, -maxStep, maxStep) + kGravity * dt * dt;
    return out;
}

}  // namespace FlyControl
