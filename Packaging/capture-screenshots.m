#import <Cocoa/Cocoa.h>
#import <PreferencePanes/PreferencePanes.h>
#import <objc/runtime.h>
@interface NSPreferencePane (Capture)
- (NSArray *)scanApplicationRoots:(NSArray *)roots unavailable:(NSMutableArray *)unavailable;
- (void)reloadAppsAndGamesList;
@end

// Render the real pane in a standalone AppKit host without installing it.
// Restrict the list to system applications so screenshots contain no personal apps.
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) { return 2; }
        [NSApplication sharedApplication];
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 3; }
        Class captureClass = objc_allocateClassPair(bundle.principalClass, "PFScreenshotPane", 0);
        class_addMethod(captureClass, @selector(reloadAppsAndGamesList), imp_implementationWithBlock(^(id object) {}), "v@:");
        objc_registerClassPair(captureClass);
        NSPreferencePane *pane = [[captureClass alloc] initWithBundle:bundle];
        NSView *view = [pane loadMainView];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 960, 720)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Program and Features";
        window.contentView = view;
        NSMutableArray *records = [NSMutableArray array];
        for (NSDictionary *record in [pane scanApplicationRoots:@[@"/System/Applications"] unavailable:[NSMutableArray array]]) {
            NSMutableDictionary *systemRecord = record.mutableCopy;
            systemRecord[@"location"] = @2;
            [records addObject:systemRecord];
        }
        if (records.count == 0) { return 5; }
        [pane setValue:records forKey:@"appRecords"];
        NSPopUpButton *filter = [pane valueForKey:@"locationFilter"];
        [filter selectItemAtIndex:3];
        [NSApp sendAction:filter.action to:filter.target from:filter];
        [NSFileManager.defaultManager createDirectoryAtPath:@(argv[2]) withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSInteger layout = 0; layout < 2; layout++) {
            NSSegmentedControl *toggle = [pane valueForKey:@"layoutToggle"];
            toggle.selectedSegment = layout;
            [NSApp sendAction:toggle.action to:toggle.target from:toggle];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
            [view layoutSubtreeIfNeeded];
            NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
            NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *filename = layout ? @"grid.png" : @"list.png";
            if (![png writeToFile:[@(argv[2]) stringByAppendingPathComponent:filename] atomically:YES]) { return 4; }
        }
    }
    return 0;
}
