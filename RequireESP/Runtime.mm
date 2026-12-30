#include "Runtime.h"
#include "Offsets.hpp"
#include "../fishhook/patch.h"
#include "ManagedCall.h"
#include "GuestReset.h"
#include "../load/globals.h"
#include "../PanelIdentity.h"
#include "FlyControl.h"
#include <cstring>
bool OB56RuntimeReady() { return getRealOffset(Offsets::CurrentMatch)!=0; }

// Fly state. Only touched on the main thread: the draw tick and the menu buttons both run there.
namespace {
struct FlyState {
    bool active=false;
    float targetAltitude=0.0f;
    float pendingAdjust=0.0f;
    double lastTime=0.0;
};
FlyState gFly;

void FlyDisengage() {
    gFly.active=false;
    gFly.pendingAdjust=0.0f;
    gFly.lastTime=0.0;
}

void FlyTick() {
    if(!flyEnabled || !OB56RuntimeReady()) { FlyDisengage(); return; }
    auto match=OB56::call<void*>(Offsets::CurrentMatch);
    auto player=OB56::call<void*>(Offsets::GetLocalPlayer);
    if(!match || !player
       || OB56::call<bool>(Offsets::get_IsDieing,player)
       || OB56::call<bool>(Offsets::IsParachuting,player)
       || OB56::call<bool>(Offsets::IsInVehicle,player)) {
        FlyDisengage();
        return;
    }
    auto hip=OB56::call<void*>(Offsets::HipTF,player);
    if(!hip) return;

    const FlyControl::Vec3 pos=OB56::call<FlyControl::Vec3>(Offsets::get_position,hip);
    if(!FlyControl::IsValidPoint(pos)) return;
    if(!gFly.active) {
        gFly.active=true;
        gFly.targetAltitude=pos.y;
        gFly.pendingAdjust=0.0f;
    }
    gFly.targetAltitude+=gFly.pendingAdjust;
    gFly.pendingAdjust=0.0f;

    const double now=[NSProcessInfo processInfo].systemUptime;
    const float dt=gFly.lastTime>0.0 ? float(now-gFly.lastTime) : FlyControl::kMinDt;
    gFly.lastTime=now;

    FlyControl::Input in{};
    in.playerPos=pos;
    in.facing=OB56::call<FlyControl::Vec3>(Offsets::GetForward,hip);
    in.targetAltitude=gFly.targetAltitude;
    in.moving=OB56::call<bool>(Offsets::IsMoving,player);
    in.speed=flySpeed;
    in.dt=dt;
    const FlyControl::Vec3 step=FlyControl::ComputeStep(in);
    OB56::call<void>(Offsets::APICCTMove,player,step);
}
}  // namespace

void OB56FlyAdjustAltitude(float meters) {
    if(!FlyControl::IsFinite(meters)) return;
    gFly.pendingAdjust+=meters;
}

void OB56TickUtilities() {
    PanelVerifyIdentity();
    FlyTick();
    if(!swapweapon || !OB56RuntimeReady()) return;
    auto match=OB56::call<void*>(Offsets::CurrentMatch);
    auto player=OB56::call<void*>(Offsets::GetLocalPlayer);
    if(match && player) OB56::call<void>(Offsets::ResetSwapWeaponTime,player);
}
static NSString* RequestGuestReset() {
    switch(OB56::requestGuestReset()){
        case OB56::GuestResetResult::WrongBuild:return @"The matching OB56 binary is not loaded.";
        case OB56::GuestResetResult::InMatch:return @"Return to the login screen before resetting the guest login.";
        case OB56::GuestResetResult::NotReady:return @"The guest login SDK is not ready.";
        case OB56::GuestResetResult::Requested:return @"Guest reset requested. Return to login and select Guest. The game controls the result.";
    }
}
void PanelPresentGuestReset(UIViewController* presenter) {
    NSCAssert(NSThread.isMainThread,@"Guest reset must run on the main thread");
    UIViewController* host=presenter.view.window.rootViewController;
    if(!host) return;
    while(host.presentedViewController) host=host.presentedViewController;
    if([host isKindOfClass:UIAlertController.class]) return;
    presenter=host;
    UIAlertController* confirm=[UIAlertController alertControllerWithTitle:@"Reset Guest"
        message:@"This resets the local guest login. Link your current guest account first if you want to keep access."
        preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action){
        NSString* result=RequestGuestReset();
        dispatch_async(dispatch_get_main_queue(),^{
            UIAlertController* info=[UIAlertController alertControllerWithTitle:@"Guest Login" message:result preferredStyle:UIAlertControllerStyleAlert];
            [info addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [presenter presentViewController:info animated:YES completion:nil];
        });
    }]];
    [presenter presentViewController:confirm animated:YES completion:nil];
}
