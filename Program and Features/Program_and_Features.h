#import <PreferencePanes/PreferencePanes.h>

@interface Program_and_Features : NSPreferencePane

- (void)reloadAppsAndGamesList;
- (void)uninstallSelectedApp;
- (void)repairSelectedApp;

@end
