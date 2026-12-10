#import <Cocoa/Cocoa.h>
#import <InstallerPlugins/InstallerPlugins.h>
#import <objc/runtime.h>

@interface PFInstallerTestState : NSObject
@property (nonatomic, assign) BOOL installStarted;
@property (nonatomic, assign) BOOL installSucceeded;
@end
@implementation PFInstallerTestState
@end
int main(int argc, const char *argv[]) {
    if (argc != 3) { return 10; }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *path = [NSString stringWithUTF8String:argv[1]];
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"Load failed: %@", error); return 1; }
        if (![bundle.principalClass isSubclassOfClass:InstallerSection.class]) { return 2; }
        PFInstallerTestState *state = [[PFInstallerTestState alloc] init];
        Class checkClass = objc_allocateClassPair(bundle.principalClass, "PFInstallerSectionCheck", 0);
        class_addMethod(checkClass, @selector(installerState), imp_implementationWithBlock(^id(id object) { return state; }), "@@:");
        objc_registerClassPair(checkClass);
        InstallerSection *section = [[checkClass alloc] init];
        [section willLoadMainNib];
        [section didLoadMainNib];
        InstallerPane *pane = section.firstPane;
        if (!pane || pane != section.firstPane || !pane.contentView || pane.contentView != pane.contentView) { return 3; }
        NSURL *fixtures = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]] isDirectory:YES];
        NSURL *oldCopy = [fixtures URLByAppendingPathComponent:@"Old User Copy.prefPane"];
        NSURL *backup = [fixtures URLByAppendingPathComponent:@"Backups" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:oldCopy withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *oldContents = [oldCopy URLByAppendingPathComponent:@"Contents"];
        [NSFileManager.defaultManager createDirectoryAtURL:oldContents withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *managedID = bundle.infoDictionary[@"ManagedPreferencePaneIdentifier"];
        [@{@"CFBundleIdentifier":managedID} writeToURL:[oldContents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane setValue:fixtures forKey:@"userPanesDirectory"];
        [pane setValue:oldCopy forKey:@"existingUserPane"];
        [pane setValue:backup forKey:@"backupRootURL"];
        [pane willEnterPane:InstallerDirectionForward];
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if (![NSFileManager.defaultManager fileExistsAtPath:oldCopy.path]) { return 11; }
        state.installStarted = YES;
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if (![NSFileManager.defaultManager fileExistsAtPath:oldCopy.path]) { return 12; }
        state.installSucceeded = YES;
        [pane willEnterPane:InstallerDirectionForward];
        if (![pane shouldExitPane:InstallerDirectionForward] || ![NSFileManager.defaultManager fileExistsAtPath:oldCopy.path]) { return 4; }
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if ([NSFileManager.defaultManager fileExistsAtPath:oldCopy.path] || [NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil].count != 1) { return 6; }
        if (![pane shouldExitPane:InstallerDirectionForward]) { return 7; }
        NSURL *otherCopy = [fixtures URLByAppendingPathComponent:@"Different Name.prefPane/Contents" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:otherCopy withIntermediateDirectories:YES attributes:nil error:nil];
        [@{@"CFBundleIdentifier":managedID} writeToURL:[otherCopy URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane willEnterPane:InstallerDirectionForward];
        if (![pane shouldExitPane:InstallerDirectionForward]) { return 13; }
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if ([NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil].count != 2) { return 14; }
        if (![pane shouldExitPane:InstallerDirectionForward]) { return 15; }
        // A delayed repeated click after the last backup must be harmless.
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if ([NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil].count != 2) { return 16; }
        // Replacing the selected product before clicking must not move it.
        [NSFileManager.defaultManager createDirectoryAtURL:oldContents withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *infoURL = [oldContents URLByAppendingPathComponent:@"Info.plist"];
        [@{@"CFBundleIdentifier":managedID} writeToURL:infoURL error:nil];
        [pane willEnterPane:InstallerDirectionForward];
        [@{@"CFBundleIdentifier":@"example.unrelated.pane"} writeToURL:infoURL error:nil];
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if (![NSFileManager.defaultManager fileExistsAtPath:oldCopy.path] || [NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil].count != 2) { return 17; }
        // A failed migration scan must not look like a successful empty scan.
        NSURL *invalidDirectory = [fixtures URLByAppendingPathComponent:@"NotADirectory"];
        [@"fixture" writeToURL:invalidDirectory atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [pane setValue:invalidDirectory forKey:@"userPanesDirectory"];
        [pane willEnterPane:InstallerDirectionForward];
        NSTextField *notice = [pane valueForKey:@"migrationNotice"];
        NSButton *backupButton = [pane valueForKey:@"backupButton"];
        if (notice.hidden || notice.stringValue.length == 0 || !backupButton.hidden || ![pane shouldExitPane:InstallerDirectionForward]) { NSLog(@"Migration scan failure was hidden"); return 18; }
        [pane setValue:[fixtures URLByAppendingPathComponent:@"AbsentPreferencePanes"] forKey:@"userPanesDirectory"];
        [pane willEnterPane:InstallerDirectionForward];
        if (!notice.hidden || !backupButton.hidden) { NSLog(@"An absent user pane directory was reported as an error"); return 19; }
        // A failed destination must preserve the old pane and allow a later retry.
        [@{@"CFBundleIdentifier":managedID, @"CFBundleVersion":@"recovery-fixture"} writeToURL:infoURL error:nil];
        NSData *originalInfo = [NSData dataWithContentsOfURL:infoURL];
        [pane setValue:fixtures forKey:@"userPanesDirectory"];
        [pane setValue:invalidDirectory forKey:@"backupRootURL"];
        [pane willEnterPane:InstallerDirectionForward];
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if (![[NSData dataWithContentsOfURL:infoURL] isEqual:originalInfo] ||
            ![pane shouldExitPane:InstallerDirectionForward] || backupButton.hidden ||
            [NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil].count != 2) { NSLog(@"Failed backup changed the source or blocked navigation"); return 20; }
        // A contradictory state must not enable migration without an install start.
        state.installStarted = NO;
        [pane willEnterPane:InstallerDirectionForward];
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        if (!backupButton.hidden || ![[NSData dataWithContentsOfURL:infoURL] isEqual:originalInfo]) { return 21; }
        state.installStarted = YES;
        [pane setValue:backup forKey:@"backupRootURL"];
        [pane willEnterPane:InstallerDirectionForward];
        [pane performSelector:NSSelectorFromString(@"backUpUserCopy:") withObject:nil];
        NSArray<NSURL *> *backedUpCopies = [NSFileManager.defaultManager contentsOfDirectoryAtURL:backup includingPropertiesForKeys:nil options:0 error:nil];
        if ([NSFileManager.defaultManager fileExistsAtPath:oldCopy.path] || backedUpCopies.count != 3 || !backupButton.hidden) { NSLog(@"Backup retry did not recover"); return 22; }
        BOOL preservedCopy = NO;
        for (NSURL *copy in backedUpCopies) {
            NSData *data = [NSData dataWithContentsOfURL:[copy URLByAppendingPathComponent:@"Contents/Info.plist"]];
            if ([data isEqual:originalInfo]) { preservedCopy = YES; }
        }
        if (!preservedCopy) { return 23; }
        [pane.contentView layoutSubtreeIfNeeded];
        NSScrollView *scroll = (NSScrollView *)pane.contentView.subviews.firstObject;
        NSView *stack = scroll.documentView.subviews.firstObject;
        for (NSValue *value in @[[NSValue valueWithSize:NSMakeSize(520, 300)], [NSValue valueWithSize:NSMakeSize(680, 420)]]) {
            [pane.contentView setFrameSize:value.sizeValue];
            [pane.contentView layoutSubtreeIfNeeded];
            if (stack.frame.size.width > scroll.contentView.bounds.size.width || !NSContainsRect(pane.contentView.bounds, scroll.frame)) { NSLog(@"Clipped installer content: %@", NSStringFromRect(stack.frame)); return 5; }
        }
        NSLog(@"Installer section loaded: %@; pane: %@; navigation and layout passed", section.title, pane.title);
    }
    return 0;
}
