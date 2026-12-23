#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>

// The trackpad's raw touches, from macOS's private MultitouchSupport framework. It has no public
// header; this is the layout every trackpad app relies on.

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t finger;
    int32_t hand;
    MTVector normalized;
    float size;
    int32_t pressure;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector millimeters;
    int32_t unknown[2];
    float density;
} MTTouch;

enum { MTTouchStateMaking = 3, MTTouchStateTouching = 4 };

typedef void *MTDeviceRef;
typedef void (*MTFrameCallback)(MTDeviceRef device, const MTTouch *touches, int32_t count, double timestamp, int32_t frame);

/// Whether macOS still has everything below.
bool MTIsAvailable(void);
/// The connected devices, or NULL. The caller releases the array.
CFArrayRef MTCopyDevices(void);
void MTDeviceSurfaceSize(MTDeviceRef device, int32_t *width, int32_t *height);
bool MTDeviceRunning(MTDeviceRef device);
void MTDeviceListen(MTDeviceRef device, MTFrameCallback callback);
void MTDeviceIgnore(MTDeviceRef device, MTFrameCallback callback);

/// Private calls the actions use. Each returns false when macOS no longer has it.
bool GSDockNotify(CFStringRef name);
bool GSToggleDarkMode(void);

#endif
