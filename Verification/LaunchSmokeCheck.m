#import <Cocoa/Cocoa.h>
#import <PreferencePanes/PreferencePanes.h>
#import <objc/runtime.h>

@interface NSPreferencePane (LaunchCheck)
- (void)openApp:(NSMenuItem *)sender;
- (void)revealApp:(NSMenuItem *)sender;
- (NSString *)identityForApplicationAtURL:(NSURL *)url;
- (void)performAppOperation:(BOOL)uninstall URL:(NSURL *)url identity:(NSString *)identity originalURL:(NSURL *)originalURL symbolicLinkTarget:(NSString *)symbolicLinkTarget window:(NSWindow *)window;
@end

// Intercept the OS boundary: these tests never launch an installed app.
@interface PFLaunchWorkspace : NSObject
@property (nonatomic, copy) void (^completion)(NSRunningApplication *, NSError *);
@property (nonatomic, strong) NSURL *applicationURL;
@property (nonatomic, strong) NSWorkspaceOpenConfiguration *configuration;
@property (nonatomic, assign) NSUInteger launchCount;
@property (nonatomic, strong) NSArray<NSURL *> *revealedURLs;
@property (nonatomic, assign) NSUInteger revealCount;
@end
@implementation PFLaunchWorkspace
- (void)activateFileViewerSelectingURLs:(NSArray<NSURL *> *)urls {
    self.revealCount += 1;
    self.revealedURLs = urls;
}
- (void)openApplicationAtURL:(NSURL *)url configuration:(NSWorkspaceOpenConfiguration *)configuration completionHandler:(void (^)(NSRunningApplication *, NSError *))completion {
    self.launchCount += 1;
    self.applicationURL = url;
    self.configuration = configuration;
    self.completion = completion;
}
@end

static BOOL WaitUntil(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!condition() && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return condition();
}

static BOOL DeliverResult(PFLaunchWorkspace *workspace, NSError *error) {
    __block BOOL delivered = NO;
    void (^completion)(NSRunningApplication *, NSError *) = workspace.completion;
    NSRunningApplication *application = error ? nil : NSRunningApplication.currentApplication;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        completion(application, error);
        dispatch_async(dispatch_get_main_queue(), ^{ delivered = YES; });
    });
    return WaitUntil(^BOOL { return delivered; });
}

int main(int argc, const char *argv[]) {
    if (argc != 3) { return 10; }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        NSError *loadError = nil;
        if (![bundle loadAndReturnError:&loadError]) { NSLog(@"%@", loadError); return 1; }
        PFLaunchWorkspace *workspace = [[PFLaunchWorkspace alloc] init];
        NSMutableArray<NSString *> *messages = [NSMutableArray array];
        __block BOOL alertsOnMainThread = YES;
        __block NSUInteger operationRequests = 0;
        __block NSUInteger reloadRequests = 0;
        __block NSURL *mockTrashDestination = nil;
        __block NSURL *lastOperationURL = nil;
        __block NSError *workerError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil];
        Class checkClass = objc_allocateClassPair(bundle.principalClass, "PFLaunchCheckPane", 0);
        class_addMethod(checkClass, NSSelectorFromString(@"applicationWorkspace"), imp_implementationWithBlock(^id(id object) { return workspace; }), "@@:");
        class_addMethod(checkClass, NSSelectorFromString(@"showOperationMessage:detail:window:"), imp_implementationWithBlock(^(id object, NSString *title, NSString *detail, NSWindow *window) {
            alertsOnMainThread = alertsOnMainThread && NSThread.isMainThread;
            [messages addObject:detail];
        }), "v@:@@@");
        class_addMethod(checkClass, @selector(reloadAppsAndGamesList), imp_implementationWithBlock(^(id object) { reloadRequests += 1; }), "v@:");
        // Intercept authorization as well: no command or password prompt runs.
        class_addMethod(checkClass, NSSelectorFromString(@"trashApplicationWithAuthorization:identity:completion:"), imp_implementationWithBlock(^(id object, NSURL *url, NSString *identity, void (^completion)(NSError *)) {
            operationRequests += 1;
            lastOperationURL = url;
            if (mockTrashDestination) {
                NSError *moveError = nil;
                [NSFileManager.defaultManager moveItemAtURL:url toURL:mockTrashDestination error:&moveError];
                completion(moveError);
            } else {
                completion(workerError);
            }
        }), "v@:@@@?");
        // The CLI harness checks state transitions without ordering AppKit sheets.
        class_addMethod(checkClass, NSSelectorFromString(@"presentOperationProgress:window:"), imp_implementationWithBlock(^(id object, NSAlert *progress, NSWindow *window) {}), "v@:@@");
        class_addMethod(checkClass, NSSelectorFromString(@"dismissOperationProgress:window:"), imp_implementationWithBlock(^(id object, NSAlert *progress, NSWindow *window) {}), "v@:@@");
        objc_registerClassPair(checkClass);
        NSPreferencePane *pane = [[checkClass alloc] initWithBundle:bundle];
        pane.mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 400)];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:pane.mainView.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView = pane.mainView;
        NSURL *fixture = [[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]]] URLByAppendingPathComponent:@"Launch.app"];
        NSURL *contents = [fixture URLByAppendingPathComponent:@"Contents"];
        [NSFileManager.defaultManager createDirectoryAtURL:contents withIntermediateDirectories:YES attributes:nil error:nil];
        [@{@"CFBundlePackageType":@"APPL"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        NSMenuItem *item = [[NSMenuItem alloc] init];
        item.representedObject = fixture.path;
        [pane openApp:item];
        if (workspace.launchCount != 1 || !workspace.configuration.activates || messages.count != 0 || ![workspace.applicationURL.lastPathComponent isEqual:@"Launch.app"]) { return 2; }
        NSError *failure = [NSError errorWithDomain:@"LaunchFixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"The launch failed later"}];
        if (!DeliverResult(workspace, failure) || messages.count != 1 || ![messages.firstObject containsString:failure.localizedDescription] || !alertsOnMainThread) { return 3; }
        [pane openApp:item];
        if (!DeliverResult(workspace, nil) || messages.count != 1) { return 4; }
        [pane openApp:item];
        window.contentView = [[NSView alloc] init];
        if (!DeliverResult(workspace, failure) || messages.count != 1) { return 5; }
        window.contentView = pane.mainView;
        item.representedObject = @42;
        [pane openApp:item];
        if (workspace.launchCount != 3 || messages.count != 2) { return 6; }
        item.representedObject = fixture.path;
        [NSFileManager.defaultManager removeItemAtURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane openApp:item];
        if (workspace.launchCount != 3 || messages.count != 3) { return 7; }
        [@{@"CFBundlePackageType":@"APPL"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane openApp:item];
        pane.mainView.hidden = YES;
        if (!DeliverResult(workspace, failure) || messages.count != 3) { NSLog(@"A hidden pane reported an obsolete launch error"); return 8; }
        pane.mainView.hidden = NO;
        NSView *container = [[NSView alloc] initWithFrame:pane.mainView.frame];
        window.contentView = container;
        [container addSubview:pane.mainView];
        [pane openApp:item];
        container.hidden = YES;
        if (!DeliverResult(workspace, failure) || messages.count != 3) { return 9; }
        container.hidden = NO;
        NSURL *operationURL = fixture.URLByResolvingSymlinksInPath;
        NSString *identity = [pane identityForApplicationAtURL:operationURL];
        if (!identity) { return 11; }
        // Change metadata without replacing the containing directory/inode.
        [@{@"CFBundlePackageType":@"BNDL"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane performAppOperation:YES URL:operationURL identity:identity originalURL:fixture symbolicLinkTarget:nil window:window];
        if (!WaitUntil(^BOOL { return ![[pane valueForKey:@"appOperationInProgress"] boolValue]; }) || operationRequests != 0 || messages.count != 4) { NSLog(@"Changed application reached the worker boundary"); return 12; }
        [@{@"CFBundlePackageType":@"APPL"} writeToURL:[contents URLByAppendingPathComponent:@"Info.plist"] error:nil];
        [pane setValue:fixture.path forKey:@"selectedAppPath"];
        [pane performAppOperation:YES URL:operationURL identity:identity originalURL:fixture symbolicLinkTarget:nil window:window];
        if (!WaitUntil(^BOOL { return ![[pane valueForKey:@"appOperationInProgress"] boolValue]; }) || operationRequests != 1 || messages.count != 4 || ![[pane valueForKey:@"selectedAppPath"] isEqual:fixture.path] || ![NSFileManager.defaultManager fileExistsAtPath:fixture.path]) { return 13; }
        // Worker failure arrives after leaving the pane. Cleanup must run, but
        // no result alert should interrupt the new Settings page.
        workerError = failure;
        for (NSUInteger mode = 0; mode < 4; mode++) {
            [pane performAppOperation:YES URL:operationURL identity:identity originalURL:fixture symbolicLinkTarget:nil window:window];
            if (mode == 0) { pane.mainView.hidden = YES; }
            if (mode == 1) { container.hidden = YES; }
            if (mode == 2) { [pane.mainView removeFromSuperview]; }
            if (!WaitUntil(^BOOL { return ![[pane valueForKey:@"appOperationInProgress"] boolValue]; })) { return 17; }
            __block BOOL drained = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
            if (!WaitUntil(^BOOL { return drained; })) { return 18; }
            NSUInteger expectedMessages = mode == 3 ? 5 : 4;
            if (messages.count != expectedMessages || ![[pane valueForKey:@"selectedAppPath"] isEqual:fixture.path] || ![NSFileManager.defaultManager fileExistsAtPath:fixture.path]) { NSLog(@"Operation result interrupted a departed pane or lost state in mode %lu", (unsigned long)mode); return 19; }
            pane.mainView.hidden = NO;
            container.hidden = NO;
            if (mode == 2) { [container addSubview:pane.mainView]; }
        }
        [pane revealApp:item];
        if (workspace.revealCount != 1 || ![workspace.revealedURLs.firstObject.path isEqual:fixture.path]) { return 14; }
        NSURL *shortcut = [fixture.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Reveal Shortcut.app"];
        [NSFileManager.defaultManager createSymbolicLinkAtURL:shortcut withDestinationURL:fixture error:nil];
        item.representedObject = shortcut.path;
        [pane revealApp:item];
        if (workspace.revealCount != 2 || ![workspace.revealedURLs.firstObject.path isEqual:shortcut.path]) { return 15; }
        NSUInteger beforeRevealErrors = messages.count;
        for (id invalid in @[@42, @"", NSNull.null]) {
            item.representedObject = invalid == NSNull.null ? nil : invalid;
            [pane revealApp:item];
        }
        [NSFileManager.defaultManager removeItemAtURL:fixture error:nil];
        item.representedObject = fixture.path;
        [pane revealApp:item];
        item.representedObject = shortcut.path;
        [pane revealApp:item];
        if (workspace.revealCount != 2 || messages.count != beforeRevealErrors + 5 || !alertsOnMainThread) { NSLog(@"Invalid reveal targets reached Finder or lost diagnostics"); return 16; }
        // Exercise successful completion on wrapped-app fixtures. The intercepted
        // worker moves only these temporary directories, never installed apps.
        NSUInteger beforeSuccessMessages = messages.count;
        for (NSUInteger mode = 0; mode < 2; mode++) {
            NSURL *outer = [fixture.URLByDeletingLastPathComponent URLByAppendingPathComponent:[NSString stringWithFormat:@"Success%lu.app", (unsigned long)mode]];
            NSURL *inner = [outer URLByAppendingPathComponent:@"Wrapper/Mobile.app"];
            [NSFileManager.defaultManager createDirectoryAtURL:inner withIntermediateDirectories:YES attributes:nil error:nil];
            [@{@"CFBundlePackageType":@"APPL"} writeToURL:[inner URLByAppendingPathComponent:@"Info.plist"] error:nil];
            [NSFileManager.defaultManager createSymbolicLinkAtPath:[outer URLByAppendingPathComponent:@"WrappedBundle"].path withDestinationPath:@"Wrapper/Mobile.app" error:nil];
            NSURL *alias = [fixture.URLByDeletingLastPathComponent URLByAppendingPathComponent:[NSString stringWithFormat:@"SuccessAlias%lu.app", (unsigned long)mode]];
            [NSFileManager.defaultManager createSymbolicLinkAtURL:alias withDestinationURL:outer error:nil];
            NSString *rawTarget = [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:alias.path error:nil];
            NSURL *canonicalOuter = outer.URLByResolvingSymlinksInPath;
            item.representedObject = outer.path;
            [pane openApp:item];
            if (![workspace.applicationURL isEqual:canonicalOuter] || !DeliverResult(workspace, nil)) { return 20; }
            [pane revealApp:item];
            if (![workspace.revealedURLs.firstObject.path isEqual:outer.path]) { return 21; }
            mockTrashDestination = [fixture.URLByDeletingLastPathComponent URLByAppendingPathComponent:[NSString stringWithFormat:@"MockTrash%lu.app", (unsigned long)mode]];
            [pane setValue:alias.path forKey:@"selectedAppPath"];
            [pane performAppOperation:YES URL:canonicalOuter identity:[pane identityForApplicationAtURL:canonicalOuter] originalURL:alias symbolicLinkTarget:rawTarget window:window];
            pane.mainView.hidden = mode == 0;
            if (!WaitUntil(^BOOL { return ![[pane valueForKey:@"appOperationInProgress"] boolValue]; })) { return 22; }
            __block BOOL drained = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
            if (!WaitUntil(^BOOL { return drained; })) { return 23; }
            BOOL aliasRemains = [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:alias.path error:nil] != nil;
            if (![lastOperationURL isEqual:canonicalOuter] || [NSFileManager.defaultManager fileExistsAtPath:outer.path] || aliasRemains ||
                ![NSFileManager.defaultManager fileExistsAtPath:[mockTrashDestination URLByAppendingPathComponent:@"Wrapper/Mobile.app/Info.plist"].path] ||
                [pane valueForKey:@"selectedAppPath"] != nil || reloadRequests != mode + 1 ||
                messages.count != beforeSuccessMessages + mode) { NSLog(@"Successful wrapped operation did not preserve outer targeting, cleanup, refresh or result visibility"); return 24; }
            pane.mainView.hidden = NO;
        }
        NSLog(@"Asynchronous launch errors, success, main-thread reporting, detached pane and stale target and Finder reveal checks passed; no apps launched or Finder windows opened");
    }
    return 0;
}
