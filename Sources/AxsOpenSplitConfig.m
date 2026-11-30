#import "AxsOpenSplitConfig.h"
#import <CoreFoundation/CoreFoundation.h>
#import "../AxsOpenSplitPrefs/AxsOpenSplitPrefsPaths.h"
#import <math.h>
NSString * const AxsOpenSplitPreferenceDomain = @"com.axs.opensplit";
NSString * const AxsOpenSplitPreferenceNotification = @"com.axs.opensplit.preferences-changed";
// Main-thread-only immutable snapshots. Never seed defaults or touch TrollOpen's domain.
static NSDictionary *axs_opensplit_values;
static double axs_opensplit_number(NSString *key, double fallback, double low, double high) {
    id value = axs_opensplit_values[key];
    if (![value isKindOfClass:NSNumber.class]) return fallback;
    double n = [value doubleValue];
    return isfinite(n) ? fmin(high, fmax(low, n)) : fallback;
}
static BOOL axs_opensplit_bool(NSString *key, BOOL fallback) {
    id value = axs_opensplit_values[key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}
void axs_opensplit_reloadConfig(void) {
    NSCAssert(NSThread.isMainThread, @"OpenSplit config must be read on main thread");
    // The panel atomically writes this exact jbroot path; do not consult a stale cfprefsd cache.
    id values = [NSDictionary dictionaryWithContentsOfFile:axs_opensplit_preferencesPath()];
    axs_opensplit_values = [values isKindOfClass:NSDictionary.class] ? [values copy] : @{};
}
BOOL axs_opensplit_enabled(void) { return axs_opensplit_bool(@"enabled", NO); }
BOOL axs_opensplit_singleWindow(void) { return axs_opensplit_bool(@"singleWindow", YES); }
BOOL axs_opensplit_persistLayout(void) { return axs_opensplit_bool(@"persistLayout", YES); }
CGFloat axs_opensplit_initialScale(void) { return axs_opensplit_number(@"initialScale", .62, .2, 1.0); }
NSUInteger axs_opensplit_windowLimit(void) { return (NSUInteger)axs_opensplit_number(@"windowLimit", 5, 0, 10); }
BOOL axs_opensplit_longPressEnabled(void) { return axs_opensplit_bool(@"longPressEnabled", NO); }
NSTimeInterval axs_opensplit_longPressDuration(void) { return axs_opensplit_number(@"longPressDuration", .5, .3, 10); }
