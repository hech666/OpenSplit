#pragma once
#import <Foundation/Foundation.h>
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#import <roothide.h>
#else
#error OpenSplit requires the native RootHide scheme and official roothide.h
#endif

// Identical logical path for both processes; no sandbox HOME or root scanning.
static inline NSString *axs_opensplit_preferencesPath(void) {
    return jbroot(@"/var/mobile/Library/Preferences/com.axs.opensplit.plist");
}
