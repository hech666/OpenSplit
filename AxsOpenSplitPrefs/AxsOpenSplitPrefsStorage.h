#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "AxsOpenSplitPrefsPaths.h"

static inline NSDictionary *axs_opensplit_prefsRead(void) {
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfFile:axs_opensplit_preferencesPath()];
    if ([values isKindOfClass:NSDictionary.class]) return values;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.axs.opensplit"];
    [defaults synchronize];
    return [defaults persistentDomainForName:@"com.axs.opensplit"] ?: @{};
}

// Only this PreferenceBundle writes settings. Existing invalid files fail closed.
static inline BOOL axs_opensplit_prefsWrite(NSString *key, id value, NSError **error) {
    NSString *path = axs_opensplit_preferencesPath();
    NSFileManager *manager = NSFileManager.defaultManager;
    NSMutableDictionary *values;
    if ([manager fileExistsAtPath:path]) {
        NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
        if (!data) return NO;
        id decoded = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:error];
        if (![decoded isKindOfClass:NSDictionary.class]) {
            if (error && !*error) *error = [NSError errorWithDomain:@"com.axs.opensplit" code:1
                userInfo:@{NSLocalizedDescriptionKey: @"配置文件不是字典；为保护现有数据，未覆盖文件。"}];
            return NO;
        }
        values = [decoded mutableCopy];
    } else {
        values = [axs_opensplit_prefsRead() mutableCopy];
    }
    if (value) values[key] = value;
    else [values removeObjectForKey:key];
    if (![manager createDirectoryAtPath:path.stringByDeletingLastPathComponent
            withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:error]) return NO;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.axs.opensplit"];
    [defaults setPersistentDomain:values forName:@"com.axs.opensplit"];
    [defaults synchronize];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.axs.opensplit.preferences-changed"), NULL, NULL, true);
    return YES;
}
