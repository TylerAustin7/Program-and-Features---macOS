#import <Cocoa/Cocoa.h>
#import <PreferencePanes/PreferencePanes.h>
#import <objc/runtime.h>
@interface NSPreferencePane (LayoutCheck)
- (NSArray<NSDictionary *> *)scanApplicationRoots:(NSArray<NSString *> *)roots unavailable:(NSMutableArray<NSString *> *)unavailable;
- (NSURL *)executableURLForApplicationAtURL:(NSURL *)url;
- (NSDictionary *)applicationMetadataAtURL:(NSURL *)url;
- (NSString *)trashDestinationNameForApplicationURL:(NSURL *)url;
- (void)reloadAppsAndGamesList;
- (void)filtersChanged:(id)sender;
- (void)paneSizeChanged:(id)sender;
- (BOOL)isApplicationBundleAtURL:(NSURL *)url;
- (NSView *)appCardForPath:(NSString *)path;
- (void)showMoreApps:(id)sender;
- (BOOL)removeUnchangedSymbolicLinkAtURL:(NSURL *)url expectedTarget:(NSString *)expectedTarget error:(NSError **)error;
@end
static BOOL WaitForScan(NSPreferencePane *pane) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([[pane valueForKey:@"scanning"] boolValue] && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return ![[pane valueForKey:@"scanning"] boolValue];
}
int main(int argc, const char *argv[]) {
    if (argc != 3) { return 10; }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        NSError *error;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
        // Layout/discovery fixtures do not need an uncontrolled scan of this
        // developer Mac. The separate refresh pane below tests actual scheduling.
        Class layoutClass = objc_allocateClassPair(bundle.principalClass, "PFLayoutCheckPane", 0);
        class_addMethod(layoutClass, @selector(reloadAppsAndGamesList), imp_implementationWithBlock(^(id object) {}), "v@:");
        objc_registerClassPair(layoutClass);
        NSPreferencePane *plainPane = [[layoutClass alloc] initWithBundle:bundle];
        NSView *plainView = [plainPane loadMainView];
        NSView *plainHost = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 400)];
        [plainHost addSubview:plainView];
        for (NSValue *size in @[[NSValue valueWithSize:NSMakeSize(480, 400)], [NSValue valueWithSize:NSMakeSize(720, 560)]]) {
            [plainHost setFrameSize:size.sizeValue];
            [plainView layoutSubtreeIfNeeded];
            if (!NSEqualSizes(plainView.frame.size, size.sizeValue) || !NSEqualSizes(plainView.fittingSize, size.sizeValue)) { NSLog(@"Plain host frame/fitting size disagree: %@ / %@", NSStringFromSize(plainView.frame.size), NSStringFromSize(plainView.fittingSize)); return 47; }
        }
        NSPreferencePane *pane = [[layoutClass alloc] initWithBundle:bundle];
        NSView *view = [pane loadMainView];
        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 720, 560)];
        NSScrollView *outer = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 720, 560)];
        [host setFrameSize:NSMakeSize(1400, 1800)];
        outer.documentView = host;
        [view setFrame:NSMakeRect(35, -90, 1100, 900)];
        [host addSubview:view];
        NSRect expected = [host convertRect:outer.contentView.bounds fromView:outer.contentView];
        if (!NSEqualRects(view.frame, expected)) { NSLog(@"Pane does not fit nested viewport"); return 4; }
        NSMutableArray *records = [NSMutableArray array];
        for (int i=0; i<70; i++) {
            [records addObject:@{@"path":[NSString stringWithFormat:@"/Applications/Example%d.app",i], @"name":[NSString stringWithFormat:@"My application with a very long name that must truncate without expanding the Settings viewport %d", i], @"version":@"1.0", @"location":@1, @"modified":NSDate.distantPast}];
        }
        // Filtering during initial discovery must not claim the scan is complete.
        [pane setValue:@YES forKey:@"scanning"];
        [pane setValue:@[] forKey:@"appRecords"];
        [pane filtersChanged:nil];
        NSTextField *loadingCount = [pane valueForKey:@"countLabel"];
        NSStackView *loadingStack = [pane valueForKey:@"appsStack"];
        NSTextField *loadingMessage = (NSTextField *)loadingStack.arrangedSubviews.firstObject;
        if (![loadingCount.stringValue containsString:@"Finding"] || ![loadingMessage.stringValue containsString:@"Finding"]) { NSLog(@"Filtering during discovery showed a completed empty result"); return 39; }
        [pane setValue:@NO forKey:@"scanning"];
        NSMutableArray *sortRecords = [NSMutableArray array];
        NSArray *paths = @[@"A", @"Z", @"Ten", @"Beta"];
        NSArray *names = @[@"App 2", @"App 2", @"App 10", @"Beta"];
        NSArray *dates = @[@10, @10, @30, @20];
        for (NSUInteger i = 0; i < paths.count; i++) {
            [sortRecords addObject:@{@"path":[NSString stringWithFormat:@"/Fixture/%@.app", paths[i]], @"name":names[i], @"version":@"", @"location":@1, @"modified":[NSDate dateWithTimeIntervalSince1970:[dates[i] doubleValue]]}];
        }
        [pane setValue:sortRecords forKey:@"appRecords"];
        NSPopUpButton *sort = [pane valueForKey:@"sortControl"];
        NSArray *expectedOrders = @[@[@"A", @"Z", @"Ten", @"Beta"], @[@"Beta", @"Ten", @"Z", @"A"], @[@"Ten", @"Beta", @"A", @"Z"]];
        for (NSUInteger mode = 0; mode < expectedOrders.count; mode++) {
            [sort selectItemAtIndex:mode];
            [pane filtersChanged:nil];
            NSMutableArray *actual = [NSMutableArray array];
            for (NSDictionary *record in [pane valueForKey:@"visibleRecords"]) {
                [actual addObject:[[record[@"path"] lastPathComponent] stringByDeletingPathExtension]];
            }
            if (![actual isEqual:expectedOrders[mode]]) { NSLog(@"Unexpected sort mode %lu: %@", (unsigned long)mode, actual); return 48; }
        }
        [sort selectItemAtIndex:0];
        [pane setValue:records forKey:@"appRecords"];
        NSPopUpButton *location = [pane valueForKey:@"locationFilter"];
        [location selectItemAtIndex:2];
        [pane filtersChanged:nil];
        if ([[pane valueForKey:@"visibleRecords"] count] != 70) { return 7; }
        NSSegmentedControl *toggle = [pane valueForKey:@"layoutToggle"];
        if (![toggle imageForSegment:0] || ![toggle imageForSegment:1] || [toggle labelForSegment:0].length) { return 2; }
        toggle.selectedSegment = 1;
        [pane filtersChanged:nil];
        CGFloat previousHeight = 0;
        NSArray *sizes = @[[NSValue valueWithSize:NSMakeSize(480, 400)], [NSValue valueWithSize:NSMakeSize(720, 560)], [NSValue valueWithSize:NSMakeSize(1000, 800)]];
        for (NSValue *size in sizes) {
            [outer setFrameSize:size.sizeValue];
            [outer tile];
            NSRect expected = [host convertRect:outer.contentView.bounds fromView:outer.contentView];
            if (!NSEqualRects(view.frame, expected)) { NSLog(@"Wrong viewport frame %@ expected %@", NSStringFromRect(view.frame), NSStringFromRect(expected)); return 5; }
            if (!NSEqualSizes(view.fittingSize, outer.contentView.bounds.size)) { return 6; }
            [pane paneSizeChanged:nil];
            [view layoutSubtreeIfNeeded];
            NSStackView *stack = [pane valueForKey:@"appsStack"];
            NSScrollView *scroll = stack.enclosingScrollView;
            CGRect rect = [view convertRect:scroll.bounds fromView:scroll];
            NSUInteger columns = [[pane valueForKey:@"renderedColumns"] unsignedIntegerValue];
            if (CGRectGetMinX(rect)<0 || CGRectGetMaxX(rect)>view.bounds.size.width+1 || CGRectGetMinY(rect)<0 || CGRectGetMaxY(rect)>view.bounds.size.height+1 || rect.size.height<=previousHeight || columns != (size.sizeValue.width<620 ? 1 : 2)) { NSLog(@"Invalid layout %@", NSStringFromRect(rect)); return 3; }
            for (NSString *key in @[@"searchField", @"sortControl", @"layoutToggle", @"locationFilter"]) {
                NSView *control = [pane valueForKey:key];
                NSRect controlRect = [view convertRect:control.bounds fromView:control];
                if (!NSContainsRect(view.bounds, controlRect)) { NSLog(@"Control %@ clipped: %@", key, NSStringFromRect(controlRect)); return 8; }
            }
            [outer.contentView scrollToPoint:NSMakePoint(70, 200)];
            expected = [host convertRect:outer.contentView.bounds fromView:outer.contentView];
            if (!NSEqualRects(view.frame, expected)) { return 9; }
            previousHeight = rect.size.height;
            NSLog(@"Size %@: scroll %@, %lu columns", NSStringFromSize(size.sizeValue), NSStringFromRect(rect), (unsigned long)columns);
            NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
            NSString *output = [[NSString stringWithUTF8String:argv[2]] stringByAppendingPathComponent:[NSString stringWithFormat:@"pane-resize-%.0f.png", size.sizeValue.width]];
            [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:output atomically:YES];
        }
        NSStackView *appRows = [pane valueForKey:@"appsStack"];
        NSClipView *listViewport = appRows.enclosingScrollView.contentView;
        [listViewport scrollToPoint:NSMakePoint(0, 100)];
        [pane showMoreApps:nil];
        if (fabs(listViewport.bounds.origin.y - 100) > 1) { return 13; }
        // The layout button must keep already loaded apps and the reading position.
        NSString *readingPath = [pane valueForKey:@"visibleRecords"][2][@"path"];
        NSView *readingCard = [pane appCardForPath:readingPath];
        NSRect readingFrame = [listViewport.documentView convertRect:readingCard.bounds fromView:readingCard];
        CGFloat readingOffset = listViewport.bounds.origin.y - NSMinY(readingFrame);
        if (readingOffset < 0 || readingOffset >= readingFrame.size.height) { return 43; }
        toggle.selectedSegment = 0;
        [toggle.target performSelector:toggle.action withObject:toggle];
        if ([[pane valueForKey:@"appMenuButtons"] count] != 70 || listViewport.bounds.origin.y == 0) { NSLog(@"Switching layout discarded loaded rows or reset scrolling"); return 42; }
        readingCard = [pane appCardForPath:readingPath];
        readingFrame = [listViewport.documentView convertRect:readingCard.bounds fromView:readingCard];
        if (fabs(listViewport.bounds.origin.y - NSMinY(readingFrame) - readingOffset) > 1) { NSLog(@"Layout toggle lost its visible app anchor"); return 44; }
        toggle.selectedSegment = 1;
        [toggle.target performSelector:toggle.action withObject:toggle];
        [outer setFrameSize:NSMakeSize(480, 400)];
        [outer tile];
        [pane paneSizeChanged:nil];
        [view layoutSubtreeIfNeeded];
        readingCard = [pane appCardForPath:readingPath];
        readingFrame = [listViewport.documentView convertRect:readingCard.bounds fromView:readingCard];
        if ([[pane valueForKey:@"appMenuButtons"] count] != 70 || fabs(listViewport.bounds.origin.y - NSMinY(readingFrame) - readingOffset) > 1) { NSLog(@"Column-changing resize lost its visible app anchor"); return 45; }

        NSString *fixtures = [NSString stringWithUTF8String:argv[2]];
        NSURL *damaged = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"Damaged.app"]];
        NSURL *contents = [damaged URLByAppendingPathComponent:@"Contents"];
        [NSFileManager.defaultManager createDirectoryAtURL:contents withIntermediateDirectories:YES attributes:nil error:nil];
        [@{@"CFBundleIdentifier": @"com.example.damaged", @"CFBundlePackageType": @"APPL", @"CFBundleExecutable": @"Missing"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if (![pane isApplicationBundleAtURL:damaged]) { return 14; }
        // Refresh must see replacement metadata even if NSBundle cached the old app.
        [@{@"CFBundleIdentifier": @"com.example.replaced", @"CFBundlePackageType": @"BNDL"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if ([pane isApplicationBundleAtURL:damaged]) { NSLog(@"Stale metadata still identifies replaced contents as an application"); return 25; }

        [@{@"CFBundlePackageType": @"APPL", @"CFBundleShortVersionString": @"2.0"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if (![[pane applicationMetadataAtURL:damaged][@"CFBundleShortVersionString"] isEqual:@"2.0"] || ![pane isApplicationBundleAtURL:damaged]) { return 26; }
        NSURL *flat = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"Flat.app"]];
        [NSFileManager.defaultManager createDirectoryAtURL:flat withIntermediateDirectories:YES attributes:nil error:nil];
        [@{@"CFBundlePackageType": @"APPL"} writeToURL:[flat URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if (![pane isApplicationBundleAtURL:flat]) { return 27; }
        NSURL *fake = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"FolderOnly.app"]];
        [NSFileManager.defaultManager createDirectoryAtURL:fake withIntermediateDirectories:YES attributes:nil error:nil];
        if ([pane isApplicationBundleAtURL:fake]) { return 15; }
        NSURL *notAnApp = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"PluginNamedApp.app"]];
        NSURL *notAppMacOS = [notAnApp URLByAppendingPathComponent:@"Contents/MacOS"];
        [NSFileManager.defaultManager createDirectoryAtURL:notAppMacOS withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *notAppExecutable = [notAppMacOS URLByAppendingPathComponent:@"Tool"];
        [@"fixture" writeToURL:notAppExecutable atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:notAppExecutable.path error:nil];
        [@{@"CFBundlePackageType":@"BNDL", @"CFBundleIdentifier":@"example.plugin", @"CFBundleExecutable":@"Tool"} writeToURL:[[notAnApp URLByAppendingPathComponent:@"Contents"] URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if ([pane isApplicationBundleAtURL:notAnApp]) { NSLog(@"A plug-in bundle was recognized as an application"); return 32; }
        NSURL *updating = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"Updating.app"]];
        NSURL *updatingMacOS = [updating URLByAppendingPathComponent:@"Contents/MacOS"];
        [NSFileManager.defaultManager createDirectoryAtURL:updatingMacOS withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *updatingInfo = [updating URLByAppendingPathComponent:@"Contents/Info.plist"];
        NSURL *oldExecutable = [updatingMacOS URLByAppendingPathComponent:@"Old"];
        [@"fixture" writeToURL:oldExecutable atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:oldExecutable.path error:nil];
        [@{@"CFBundlePackageType":@"APPL", @"CFBundleIdentifier":@"example.updating", @"CFBundleExecutable":@"Old"} writeToURL:updatingInfo error:nil];
        NSURL *cachedExecutable = [NSBundle bundleWithURL:updating].executableURL;
        if (![cachedExecutable.lastPathComponent isEqual:@"Old"]) { return 33; }
        [NSFileManager.defaultManager removeItemAtURL:oldExecutable error:nil];
        NSURL *newExecutable = [updatingMacOS URLByAppendingPathComponent:@"New"];
        [@"fixture" writeToURL:newExecutable atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:newExecutable.path error:nil];
        [@{@"CFBundlePackageType":@"APPL", @"CFBundleIdentifier":@"example.updating", @"CFBundleExecutable":@"New"} writeToURL:updatingInfo error:nil];
        if ([NSFileManager.defaultManager isExecutableFileAtPath:cachedExecutable.path] || ![[pane executableURLForApplicationAtURL:updating].lastPathComponent isEqual:@"New"]) { return 34; }
        [NSFileManager.defaultManager removeItemAtURL:newExecutable error:nil];
        [NSFileManager.defaultManager createDirectoryAtURL:newExecutable withIntermediateDirectories:YES attributes:nil error:nil];
        if ([pane executableURLForApplicationAtURL:updating]) { NSLog(@"Executable directory accepted as runnable file"); return 35; }
        [@{@"CFBundlePackageType":@"APPL", @"CFBundleExecutable":@"../outside"} writeToURL:updatingInfo error:nil];
        if ([pane executableURLForApplicationAtURL:updating]) { return 36; }
        NSURL *flatExecutable = [flat URLByAppendingPathComponent:@"Main"];
        [@"fixture" writeToURL:flatExecutable atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:flatExecutable.path error:nil];
        [@{@"CFBundlePackageType":@"APPL", @"CFBundleExecutable":@"Main"} writeToURL:[flat URLByAppendingPathComponent:@"Info.plist"] error:nil];
        if (![[pane executableURLForApplicationAtURL:flat].lastPathComponent isEqual:@"Main"]) { return 37; }
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:flatExecutable.path error:nil];
        if ([pane executableURLForApplicationAtURL:flat]) { return 38; }
        NSURL *wrappedOuter = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"WrappedRoot/Wrapped iOS.app"]];
        NSURL *wrappedInner = [wrappedOuter URLByAppendingPathComponent:@"Wrapper/Inner.app"];
        [NSFileManager.defaultManager createDirectoryAtURL:wrappedInner withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *wrappedInfo = [wrappedInner URLByAppendingPathComponent:@"Info.plist"];
        [@{@"CFBundlePackageType":@"APPL", @"CFBundleName":@"Wrapped mobile app", @"CFBundleShortVersionString":@"4.2", @"CFBundleExecutable":@"Mobile"} writeToURL:wrappedInfo error:nil];
        NSURL *mobileExecutable = [wrappedInner URLByAppendingPathComponent:@"Mobile"];
        [@"fixture" writeToURL:mobileExecutable atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:mobileExecutable.path error:nil];
        NSURL *wrappedLink = [wrappedOuter URLByAppendingPathComponent:@"WrappedBundle"];
        [NSFileManager.defaultManager createSymbolicLinkAtPath:wrappedLink.path withDestinationPath:@"Wrapper/Inner.app" error:nil];
        if (![pane isApplicationBundleAtURL:wrappedOuter] || ![[pane applicationMetadataAtURL:wrappedOuter][@"CFBundleName"] isEqual:@"Wrapped mobile app"] || ![[pane executableURLForApplicationAtURL:wrappedOuter].path isEqual:mobileExecutable.URLByResolvingSymlinksInPath.path]) { NSLog(@"Wrapped iOS application was omitted"); return 50; }
        NSArray *wrappedRecords = [pane scanApplicationRoots:@[wrappedOuter.URLByDeletingLastPathComponent.path] unavailable:[NSMutableArray array]];
        if (wrappedRecords.count != 1 || ![[NSURL fileURLWithPath:wrappedRecords.firstObject[@"path"]].URLByResolvingSymlinksInPath.path isEqual:wrappedOuter.URLByResolvingSymlinksInPath.path] || ![wrappedRecords.firstObject[@"version"] isEqual:@"4.2"]) { NSLog(@"Wrapped scan lost the outer app or duplicated its inner bundle: %@ (expected %@)", wrappedRecords, wrappedOuter.path); return 52; }
        [NSFileManager.defaultManager removeItemAtURL:mobileExecutable error:nil];
        if (![pane isApplicationBundleAtURL:wrappedOuter] || [pane executableURLForApplicationAtURL:wrappedOuter]) { NSLog(@"Damaged wrapped app recognition failed"); return 53; }
        [NSFileManager.defaultManager removeItemAtURL:wrappedLink error:nil];
        [NSFileManager.defaultManager createSymbolicLinkAtURL:wrappedLink withDestinationURL:flat error:nil];
        if ([pane isApplicationBundleAtURL:wrappedOuter] || [pane executableURLForApplicationAtURL:wrappedOuter]) { NSLog(@"Escaping wrapper link was accepted"); return 51; }
        [NSFileManager.defaultManager removeItemAtURL:wrappedLink error:nil];
        [NSFileManager.defaultManager createSymbolicLinkAtPath:wrappedLink.path withDestinationPath:@"Wrapper/Inner.app" error:nil];
        NSURL *discoveryRoot = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"Discovery"]];
        NSURL *sharedRoot = [discoveryRoot URLByAppendingPathComponent:@"Applications"];
        NSURL *userRoot = [discoveryRoot URLByAppendingPathComponent:@"UserApplications"];
        [NSFileManager.defaultManager createDirectoryAtURL:sharedRoot withIntermediateDirectories:YES attributes:nil error:nil];
        [NSFileManager.defaultManager createDirectoryAtURL:userRoot withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *invalidRoot = [discoveryRoot URLByAppendingPathComponent:@"NotADirectory"];
        [@"preserve" writeToURL:invalidRoot atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSURL *absentRoot = [discoveryRoot URLByAppendingPathComponent:@"Absent"];
        NSMutableArray *unavailableRoots = [NSMutableArray array];
        NSString *blockedRoot = [invalidRoot.path stringByAppendingPathComponent:@"Applications"];
        NSArray *invalidResults = [pane scanApplicationRoots:@[invalidRoot.path, blockedRoot, absentRoot.path] unavailable:unavailableRoots];
        if (invalidResults.count || ![unavailableRoots isEqual:@[invalidRoot.path, blockedRoot]]) { NSLog(@"Invalid discovery root was silently treated as empty: %@", unavailableRoots); return 49; }
        NSURL *sharedApp = [sharedRoot URLByAppendingPathComponent:@"Shared.app"];
        [NSFileManager.defaultManager copyItemAtURL:damaged toURL:sharedApp error:nil];
        // Invalid/empty display names must not mask a valid CFBundleName.
        NSURL *sharedInfo = [sharedApp URLByAppendingPathComponent:@"Contents/Info.plist"];
        for (id displayName in @[@42, @"", @"   "]) {
            [@{@"CFBundlePackageType":@"APPL", @"CFBundleDisplayName":displayName, @"CFBundleName":@"Friendly application", @"CFBundleShortVersionString":@"2.0"} writeToURL:sharedInfo error:nil];
            NSArray *namedRecords = [pane scanApplicationRoots:@[sharedRoot.path] unavailable:[NSMutableArray array]];
            if (namedRecords.count != 1 || ![namedRecords.firstObject[@"name"] isEqual:@"Friendly application"]) { NSLog(@"Invalid display name masked the valid bundle name: %@", namedRecords); return 40; }
        }
        NSURL *userAlias = [userRoot URLByAppendingPathComponent:@"User Shortcut.app"];
        [NSFileManager.defaultManager createSymbolicLinkAtURL:userAlias withDestinationURL:sharedApp error:nil];
        NSArray *discovered = [pane scanApplicationRoots:@[sharedRoot.path, userRoot.path] unavailable:[NSMutableArray array]];
        [pane setValue:discovered forKey:@"appRecords"];
        [location selectItemAtIndex:2];
        [pane filtersChanged:nil];
        NSArray *userResults = [pane valueForKey:@"visibleRecords"];
        if (userResults.count != 1 || ![[userResults.firstObject[@"path"] lastPathComponent] isEqual:userAlias.lastPathComponent] || ![[NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:userResults.firstObject[@"path"] error:nil] isEqual:sharedApp.path]) { NSLog(@"My applications lost a link to a shared app. Records: %@; filtered: %@; expected %@", discovered, userResults, userAlias.path); return 28; }
        [location selectItemAtIndex:0];
        [pane filtersChanged:nil];
        if ([[pane valueForKey:@"visibleRecords"] count] != 1) { NSLog(@"All locations duplicated a linked app"); return 29; }
        [pane setValue:records forKey:@"appRecords"];
        [location selectItemAtIndex:2];
        [pane filtersChanged:nil];
        NSURL *target = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"LinkTarget"]];
        [NSFileManager.defaultManager createDirectoryAtURL:target withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *link = [NSURL fileURLWithPath:[fixtures stringByAppendingPathComponent:@"Shortcut.app"]];
        [NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:target error:nil];
        if (![pane removeUnchangedSymbolicLinkAtURL:link expectedTarget:target.path error:nil] || ![NSFileManager.defaultManager fileExistsAtPath:target.path]) { return 16; }
        NSError *repeatCleanupError = nil;
        if (![pane removeUnchangedSymbolicLinkAtURL:link expectedTarget:target.path error:&repeatCleanupError] || repeatCleanupError) { NSLog(@"Already removed shortcut incorrectly reported a cleanup failure"); return 46; }

        [NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:target error:nil];
        if ([pane removeUnchangedSymbolicLinkAtURL:link expectedTarget:@"different-target" error:nil] || ![NSFileManager.defaultManager fileExistsAtPath:link.path]) { return 17; }
        [NSFileManager.defaultManager removeItemAtURL:link error:nil];
        [@"preserve this regular file" writeToURL:link atomically:YES encoding:NSUTF8StringEncoding error:nil];
        if ([pane removeUnchangedSymbolicLinkAtURL:link expectedTarget:target.path error:nil] || ![NSFileManager.defaultManager fileExistsAtPath:link.path]) { return 18; }
        NSWindow *window = [[NSWindow alloc] initWithContentRect:outer.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView = outer;
        NSString *firstPath = [[pane valueForKey:@"visibleRecords"] firstObject][@"path"];
        NSButton *action = [pane valueForKey:@"appMenuButtons"][firstPath];
        if (![window makeFirstResponder:action]) { return 19; }
        [pane filtersChanged:nil];
        NSButton *replacementAction = [pane valueForKey:@"appMenuButtons"][firstPath];
        if (window.firstResponder != replacementAction) { return 20; }
        NSSearchField *search = [pane valueForKey:@"searchField"];
        search.stringValue = @"no-such-app-987654321";
        [pane filtersChanged:nil];
        if ([[pane valueForKey:@"visibleRecords"] count] != 0) { return 11; }
        search.stringValue = @"";
        [pane filtersChanged:nil];
        [pane setValue:@YES forKey:@"scanning"];
        IMP reload = class_getMethodImplementation(bundle.principalClass, @selector(reloadAppsAndGamesList));
        ((void (*)(id, SEL))reload)(pane, @selector(reloadAppsAndGamesList));
        if (![[pane valueForKey:@"needsRescan"] boolValue]) { return 12; }
        NSString *script = [pane performSelector:NSSelectorFromString(@"authenticatedTrashScript")];
        NSString *longName = [[@"" stringByPaddingToLength:240 withString:@"a" startingAtIndex:0] stringByAppendingString:@".app"];
        NSString *trashName = [pane trashDestinationNameForApplicationURL:[NSURL fileURLWithPath:[@"/Applications" stringByAppendingPathComponent:longName]]];
        if ([trashName lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255 || ![trashName.pathExtension isEqualToString:@"app"]) { return 23; }
        NSString *unicodeName = [[@"" stringByPaddingToLength:120 withString:@"é" startingAtIndex:0] stringByAppendingString:@".app"];
        NSString *unicodeTrashName = [pane trashDestinationNameForApplicationURL:[NSURL fileURLWithPath:[@"/Applications" stringByAppendingPathComponent:unicodeName]]];
        if ([unicodeTrashName lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) { return 24; }
        [trashName writeToFile:[[NSString stringWithUTF8String:argv[2]] stringByAppendingPathComponent:@"long-trash-name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSString *scriptPath = [[NSString stringWithUTF8String:argv[2]] stringByAppendingPathComponent:@"authenticated-trash.applescript"];
        [script writeToFile:scriptPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        // Use the real asynchronous refresh lifecycle with a deterministic scanner.
        Class refreshClass = objc_allocateClassPair(bundle.principalClass, "PFRefreshCheckPane", 0);
        class_addMethod(refreshClass, @selector(scanApplicationRoots:unavailable:), imp_implementationWithBlock(^id(id object, id roots, id unavailable) { return discovered; }), "@@:@@");
        objc_registerClassPair(refreshClass);
        NSPreferencePane *refreshPane = [[refreshClass alloc] initWithBundle:bundle];
        [refreshPane loadMainView];
        if (!WaitForScan(refreshPane)) { return 30; }
        NSCache *cache = [refreshPane valueForKey:@"iconCache"];
        [cache setObject:[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] forKey:@"stale-refresh-marker"];
        [refreshPane reloadAppsAndGamesList];
        if (!WaitForScan(refreshPane)) { NSLog(@"Deterministic refresh timed out"); return 41; }
        if ([cache objectForKey:@"stale-refresh-marker"]) { NSLog(@"Refresh retained stale icons"); return 31; }
        NSLog(@"Nested viewport, My applications, long names, search, icon controls and queued refresh passed");
    }
    return 0;
}
