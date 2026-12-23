#include "CMultitouch.h"
#include <dispatch/dispatch.h>
#include <dlfcn.h>

static struct {
    CFArrayRef (*createList)(void);
    void (*registerCallback)(MTDeviceRef, MTFrameCallback);
    void (*unregisterCallback)(MTDeviceRef, MTFrameCallback);
    int (*start)(MTDeviceRef, int);
    int (*stop)(MTDeviceRef);
    bool (*isRunning)(MTDeviceRef);
    int (*surface)(MTDeviceRef, int32_t *, int32_t *);
} mt;

static void load(void *context) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (!handle) return;
    mt.createList = dlsym(handle, "MTDeviceCreateList");
    mt.registerCallback = dlsym(handle, "MTRegisterContactFrameCallback");
    mt.unregisterCallback = dlsym(handle, "MTUnregisterContactFrameCallback");
    mt.start = dlsym(handle, "MTDeviceStart");
    mt.stop = dlsym(handle, "MTDeviceStop");
    mt.isRunning = dlsym(handle, "MTDeviceIsRunning");
    mt.surface = dlsym(handle, "MTDeviceGetSensorSurfaceDimensions");
}

bool MTIsAvailable(void) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, load);
    return mt.createList && mt.registerCallback && mt.unregisterCallback && mt.start && mt.stop
        && mt.isRunning && mt.surface;
}

CFArrayRef MTCopyDevices(void) {
    return MTIsAvailable() ? mt.createList() : NULL;
}

void MTDeviceSurfaceSize(MTDeviceRef device, int32_t *width, int32_t *height) {
    mt.surface(device, width, height);
}

bool MTDeviceRunning(MTDeviceRef device) {
    return mt.isRunning(device);
}

void MTDeviceListen(MTDeviceRef device, MTFrameCallback callback) {
    mt.registerCallback(device, callback);
    mt.start(device, 0);
}

void MTDeviceIgnore(MTDeviceRef device, MTFrameCallback callback) {
    mt.unregisterCallback(device, callback);
    mt.stop(device);
}

bool GSDockNotify(CFStringRef name) {
    void (*send)(CFStringRef, int) = dlsym(RTLD_DEFAULT, "CoreDockSendNotification");
    if (!send) return false;
    send(name, 0);
    return true;
}

bool GSToggleDarkMode(void) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (!handle) return false;
    bool (*get)(void) = dlsym(handle, "SLSGetAppearanceThemeLegacy");
    void (*set)(bool) = dlsym(handle, "SLSSetAppearanceThemeLegacy");
    if (!get || !set) return false;
    set(!get());
    return true;
}
