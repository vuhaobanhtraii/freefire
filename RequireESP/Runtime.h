#pragma once
#import <UIKit/UIKit.h>
bool OB56RuntimeReady();
void OB56TickUtilities();
void PanelPresentGuestReset(UIViewController* presenter);
// Main thread only. Queues a change of the fly altitude target; applied on the next tick.
void OB56FlyAdjustAltitude(float meters);
