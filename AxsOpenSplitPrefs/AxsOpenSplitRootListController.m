#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import "AxsOpenSplitPrefsStorage.h"

@interface AxsOpenSplitRootListController : PSListController
@end

@implementation AxsOpenSplitRootListController
- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"AxsOpenSplitRoot" target:self] mutableCopy];
        PSSpecifier *picker = [PSSpecifier preferenceSpecifierNamed:@"选择应用并打开小窗"
            target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        picker.buttonAction = @selector(axs_opensplit_showPicker:);
        [_specifiers addObject:picker];
        PSSpecifier *close = [PSSpecifier preferenceSpecifierNamed:@"关闭所有小窗"
            target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        close.buttonAction = @selector(axs_opensplit_closeAll:);
        [_specifiers addObject:close];
    }
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    return key.length ? (axs_opensplit_prefsRead()[key] ?: [specifier propertyForKey:@"default"]) : nil;
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    NSSet *allowed = [NSSet setWithArray:@[@"enabled", @"singleWindow", @"persistLayout", @"initialScale",
        @"windowLimit", @"longPressEnabled", @"longPressDuration"]];
    if (![allowed containsObject:key]) return;
    NSError *error = nil;
    if (!axs_opensplit_prefsWrite(key, value, &error)) {
        [self reloadSpecifiers];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置未保存"
            message:error.localizedDescription ?: @"请检查隐根规范配置路径的读写权限。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
- (void)axs_opensplit_showPicker:(id)__unused sender {
    if (![axs_opensplit_prefsRead()[@"enabled"] boolValue]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"请先启用自由分屏"
            message:@"插件默认关闭。启用后可向 SpringBoard 请求选择应用；面板不保证远程场景可用。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.axs.opensplit.show-picker"), NULL, NULL, true);
}
- (void)axs_opensplit_closeAll:(id)__unused sender {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.axs.opensplit.close-all"), NULL, NULL, true);
}
@end
