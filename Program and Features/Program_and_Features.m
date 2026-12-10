#import <Cocoa/Cocoa.h>
#import <Foundation/Foundation.h>
#import "Program_and_Features.h"
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>

// Start the scrolling app list at its first row.
@interface PFAppsDocumentView : NSView
@end
@implementation PFAppsDocumentView
- (BOOL)isFlipped { return YES; }
@end

// Resolve semantic colors again whenever the host switches appearance.
@interface PFAppSurfaceView : NSView
@property (nonatomic, assign) BOOL appCard;
- (void)updateSurfaceColors;
@end
@implementation PFAppSurfaceView
- (void)updateSurfaceColors {
    self.wantsLayer = YES;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.layer.backgroundColor = (self.appCard ? NSColor.controlBackgroundColor : NSColor.windowBackgroundColor).CGColor;
        self.layer.borderColor = NSColor.separatorColor.CGColor;
    }];
    self.layer.borderWidth = self.appCard ? 0.5 : 0;
    self.layer.cornerRadius = self.appCard ? 8 : 0;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateSurfaceColors];
}
@end

// Settings can embed a preference pane in a larger scrolling document. Size the
// pane to the enclosing viewport, rather than inheriting that document's width.
@interface PFPaneContentView : PFAppSurfaceView
@property (nonatomic, weak) NSClipView *hostViewport;
@property (nonatomic, assign) BOOL updatingViewport;
@end
@implementation PFPaneContentView
- (NSSize)fittingSize {
    // A plain host has no clip view. Its current bounds must still agree with
    // the pane's reported size, otherwise the host may lay out a wider document.
    NSView *host = self.hostViewport ?: self.superview;
    NSSize size = host ? host.bounds.size : self.bounds.size;
    if (size.width > 0 && size.height > 0) { return size; }
    size = self.bounds.size;
    return size.width > 0 && size.height > 0 ? size : NSMakeSize(720, 560);
}
- (void)updateHostViewport:(NSNotification *)notification {
    if (self.updatingViewport || !self.superview) { return; }
    self.updatingViewport = YES;
    NSRect viewport = self.hostViewport ? [self.superview convertRect:self.hostViewport.bounds fromView:self.hostViewport] : self.superview.bounds;
    if (viewport.size.width > 0 && viewport.size.height > 0 && !NSEqualRects(self.frame, viewport)) {
        self.frame = viewport;
    }
    self.updatingViewport = NO;
}
- (void)observeHostViewport {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    self.hostViewport = nil;
    for (NSView *ancestor = self.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:NSClipView.class]) {
            self.hostViewport = (NSClipView *)ancestor;
            break;
        }
    }
    if (self.hostViewport) {
        self.hostViewport.postsFrameChangedNotifications = YES;
        self.hostViewport.postsBoundsChangedNotifications = YES;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateHostViewport:) name:NSViewFrameDidChangeNotification object:self.hostViewport];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateHostViewport:) name:NSViewBoundsDidChangeNotification object:self.hostViewport];
    }
    [self updateHostViewport:nil];
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    [self observeHostViewport];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self observeHostViewport];
}
- (void)resizeWithOldSuperviewSize:(NSSize)oldSize {
    [self updateHostViewport:nil];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

@interface Program_and_Features ()

@property (nonatomic, strong) NSButton *updateButton;
@property (nonatomic, strong) NSURLSessionTask *updateTask;
@property (nonatomic, strong) NSSearchField *searchField;
@property (nonatomic, strong) NSSegmentedControl *layoutToggle;
@property (nonatomic, copy) NSString *selectedAppPath;
@property (nonatomic, strong) NSArray *filteredAppsAndGames;
@property (nonatomic, assign) BOOL appOperationInProgress;
@property (nonatomic, strong) NSPopUpButton *locationFilter;
@property (nonatomic, strong) NSPopUpButton *sortControl;
@property (nonatomic, strong) NSTextField *countLabel;
@property (nonatomic, strong) NSStackView *appsStack;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSButton *> *appMenuButtons;
@property (nonatomic, copy) NSArray<NSDictionary *> *appRecords;
@property (nonatomic, copy) NSArray<NSDictionary *> *visibleRecords;
@property (nonatomic, copy) NSString *scanWarning;
@property (nonatomic, assign) BOOL scanning;
@property (nonatomic, assign) BOOL needsRescan;
@property (nonatomic, assign) NSUInteger displayLimit;
@property (nonatomic, strong) NSStackView *filterRow;
@property (nonatomic, assign) NSUInteger renderedColumns;
@property (nonatomic, assign) NSUInteger renderGeneration;
@property (nonatomic, strong) NSOperationQueue *iconQueue;
@property (nonatomic, strong) NSCache<NSString *, NSImage *> *iconCache;

@end

@implementation Program_and_Features

// Tell the preference pane to load the view from Program_and_Features.xib
- (NSString *)mainNibName {
    return @"Program_and_Features";
}

- (void)configureMainView {
    self.iconQueue = [[NSOperationQueue alloc] init];
    self.iconQueue.maxConcurrentOperationCount = 2;
    self.iconCache = [[NSCache alloc] init];
    self.iconCache.countLimit = 256;
    self.mainView = [[PFPaneContentView alloc] initWithFrame:NSMakeRect(0, 0, 720, 560)];
    NSView *contentView = self.mainView;
    contentView.wantsLayer = YES;
    [(PFAppSurfaceView *)contentView updateSurfaceColors];
    contentView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    contentView.postsFrameChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(paneSizeChanged:) name:NSViewFrameDidChangeNotification object:contentView];
    NSTextField *heading = [NSTextField labelWithString:NSLocalizedString(@"Apps  ›  Installed apps", @"Installed apps heading")];
    heading.font = [NSFont systemFontOfSize:24 weight:NSFontWeightSemibold];
    self.searchField = [[NSSearchField alloc] init];
    self.searchField.placeholderString = NSLocalizedString(@"Search apps", @"App search");
    self.searchField.target = self;
    self.searchField.action = @selector(filtersChanged:);
    self.searchField.sendsSearchStringImmediately = YES;
    self.searchField.accessibilityIdentifier = @"searchApps";
    self.layoutToggle = [NSSegmentedControl segmentedControlWithImages:@[
        [NSImage imageWithSystemSymbolName:@"list.bullet" accessibilityDescription:NSLocalizedString(@"List view", @"List layout")],
        [NSImage imageWithSystemSymbolName:@"square.grid.2x2" accessibilityDescription:NSLocalizedString(@"Grid view", @"Grid layout")]
    ] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(layoutChanged:)];
    [self.layoutToggle setToolTip:NSLocalizedString(@"List view", @"List layout") forSegment:0];
    [self.layoutToggle setToolTip:NSLocalizedString(@"Grid view", @"Grid layout") forSegment:1];
    self.layoutToggle.selectedSegment = 0;
    self.layoutToggle.accessibilityLabel = NSLocalizedString(@"App layout", @"Layout accessibility label");
    self.updateButton = [NSButton buttonWithTitle:@"Check for Updates…" target:self action:@selector(checkForUpdates:)];
    self.updateButton.accessibilityIdentifier = @"checkForUpdates";
    NSButton *about = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"info.circle" accessibilityDescription:@"About Program and Features"] target:self action:@selector(showAbout:)];
    about.bordered = NO;
    about.toolTip = @"About Program and Features";
    about.accessibilityLabel = @"About Program and Features";
    NSStackView *actions = [NSStackView stackViewWithViews:@[self.updateButton, about]];
    actions.spacing = 8;
    NSStackView *searchRow = [NSStackView stackViewWithViews:@[self.searchField, self.layoutToggle]];
    searchRow.spacing = 12;
    searchRow.distribution = NSStackViewDistributionFill;
    [self.searchField setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    self.locationFilter = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.locationFilter addItemsWithTitles:@[@"All locations", @"Applications", @"My applications", @"System applications"]];
    self.locationFilter.target = self;
    self.locationFilter.action = @selector(filtersChanged:);
    self.locationFilter.accessibilityLabel = @"Filter by location";
    self.sortControl = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.sortControl addItemsWithTitles:@[@"Name (A to Z)", @"Name (Z to A)", @"Recently modified"]];
    self.sortControl.target = self;
    self.sortControl.action = @selector(filtersChanged:);
    self.sortControl.accessibilityIdentifier = @"sortApps";
    self.sortControl.accessibilityLabel = @"Sort apps";
    NSButton *refresh = [NSButton buttonWithTitle:@"Refresh" target:self action:@selector(refreshApps:)];
    NSStackView *locationGroup = [NSStackView stackViewWithViews:@[[NSTextField labelWithString:@"Filter by:"], self.locationFilter]];
    NSStackView *sortGroup = [NSStackView stackViewWithViews:@[[NSTextField labelWithString:@"Sort by:"], self.sortControl, refresh]];
    locationGroup.spacing = 8;
    sortGroup.spacing = 8;
    self.filterRow = [NSStackView stackViewWithViews:@[locationGroup, sortGroup]];
    self.filterRow.spacing = 8;
    NSStackView *filters = self.filterRow;
    filters.distribution = NSStackViewDistributionFill;
    self.countLabel = [NSTextField labelWithString:@"Finding installed apps…"];
    self.countLabel.textColor = NSColor.secondaryLabelColor;
    self.appsStack = [NSStackView stackViewWithViews:@[]];
    self.appsStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.appsStack.alignment = NSLayoutAttributeLeading;
    self.appsStack.spacing = 8;
    NSView *document = [[PFAppsDocumentView alloc] init];
    [document addSubview:self.appsStack];
    self.appsStack.translatesAutoresizingMaskIntoConstraints = NO;
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.automaticallyAdjustsContentInsets = NO;
    scroll.contentInsets = NSEdgeInsetsMake(0, 0, 0, 0);
    [scroll setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [scroll setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationVertical];
    scroll.documentView = document;
    document.translatesAutoresizingMaskIntoConstraints = NO;
    NSStackView *page = [NSStackView stackViewWithViews:@[heading, actions, searchRow, filters, self.countLabel, scroll]];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 16;
    page.distribution = NSStackViewDistributionFill;
    page.translatesAutoresizingMaskIntoConstraints = NO;
    [contentView addSubview:page];
    [NSLayoutConstraint activateConstraints:@[
        [page.leadingAnchor constraintEqualToAnchor:contentView.safeAreaLayoutGuide.leadingAnchor constant:24],
        [page.trailingAnchor constraintEqualToAnchor:contentView.safeAreaLayoutGuide.trailingAnchor constant:-24],
        [page.topAnchor constraintEqualToAnchor:contentView.safeAreaLayoutGuide.topAnchor constant:24],
        [page.bottomAnchor constraintEqualToAnchor:contentView.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [searchRow.widthAnchor constraintEqualToAnchor:page.widthAnchor],
        [scroll.widthAnchor constraintEqualToAnchor:page.widthAnchor],
        [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:80],
        [filters.widthAnchor constraintLessThanOrEqualToAnchor:page.widthAnchor],
        [document.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [self.appsStack.leadingAnchor constraintEqualToAnchor:document.leadingAnchor],
        [self.appsStack.trailingAnchor constraintEqualToAnchor:document.trailingAnchor],
        [self.appsStack.topAnchor constraintEqualToAnchor:document.topAnchor],
        [self.appsStack.bottomAnchor constraintEqualToAnchor:document.bottomAnchor]
    ]];
    [self paneSizeChanged:nil];
    [self reloadAppsAndGamesList];
}

// Use the pane bundle: the main bundle belongs to System Settings.
- (NSBundle *)paneBundle {
    return [NSBundle bundleForClass:self.class];
}

- (void)showUpdateMessage:(NSString *)message detail:(NSString *)detail {
    if (!self.mainView.window || self.mainView.hiddenOrHasHiddenAncestor) { return; }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = detail ?: @"";
    [alert beginSheetModalForWindow:self.mainView.window completionHandler:nil];
}

- (void)showAbout:(id)sender {
    NSBundle *bundle = [self paneBundle];
    NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"Unknown";
    NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"Unknown";
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"About Program and Features";
    alert.informativeText = [NSString stringWithFormat:@"Version %@ (%@) • Development Beta\n\nPre-release software under active development. Features may change and unexpected behavior may occur.\n\nBrowse, open, and manage the applications installed on your Mac.\n\n%@", version, build, [bundle objectForInfoDictionaryKey:@"PFCopyright"] ?: @"© 2026 CountriesXL."];
    alert.icon = [[NSImage alloc] initWithContentsOfFile:[bundle pathForResource:@"Program_and_Features" ofType:@"tiff"]];
    [alert beginSheetModalForWindow:self.mainView.window completionHandler:nil];
}

- (void)finishUpdate {
    self.updateTask = nil;
    self.updateButton.title = @"Check for Updates…";
}

- (void)checkForUpdates:(id)sender {
    if (self.updateTask) {
        [self.updateTask cancel];
        [self finishUpdate];
        return;
    }
    NSString *repository = [[self paneBundle] objectForInfoDictionaryKey:@"PFUpdateRepository"];
    if (![repository isKindOfClass:NSString.class] || repository.length == 0) {
        [self showUpdateMessage:@"Updates are not configured" detail:@"Set PFUpdateRepository in the preference pane’s Info.plist to the GitHub owner/repository that publishes its installer releases."];
        return;
    }
    NSArray *parts = [repository componentsSeparatedByString:@"/"];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."] invertedSet];
    if (parts.count != 2 || [parts[0] length] == 0 || [parts[1] length] == 0 ||
        [parts[0] rangeOfCharacterFromSet:invalid].location != NSNotFound ||
        [parts[1] rangeOfCharacterFromSet:invalid].location != NSNotFound) {
        [self showUpdateMessage:@"Invalid update repository" detail:@"PFUpdateRepository must contain a GitHub owner/repository."];
        return;
    }
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", repository]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 30;
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"Program-and-Features-Updater" forHTTPHeaderField:@"User-Agent"];
    self.updateButton.title = @"Cancel Update Check";
    __block NSURLSessionDataTask *task;
    task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.updateTask != task) { return; }
            [self finishUpdate];
            if (error) {
                if (error.code != NSURLErrorCancelled) { [self showUpdateMessage:@"Could not check for updates" detail:error.localizedDescription]; }
                return;
            }
            if (((NSHTTPURLResponse *)response).statusCode != 200) {
                [self showUpdateMessage:@"Could not check for updates" detail:@"GitHub did not return a release. Check your connection and repository configuration, or try again later."];
                return;
            }
            NSDictionary *release = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (![release isKindOfClass:NSDictionary.class]) {
                [self showUpdateMessage:@"Invalid release information" detail:@"GitHub returned an unexpected response."];
                return;
            }
            NSString *tag = release[@"tag_name"];
            NSString *version = [tag isKindOfClass:NSString.class] ? tag : @"";
            if ([version hasPrefix:@"v"]) { version = [version substringFromIndex:1]; }
            NSCharacterSet *versionCharacters = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
            if (version.length == 0 || [version rangeOfCharacterFromSet:versionCharacters.invertedSet].location != NSNotFound) {
                [self showUpdateMessage:@"Unsupported release version" detail:@"Release tags must use numeric versions, such as v1.2.3."];
                return;
            }
            NSString *installed = [[self paneBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
            if (!installed.length) {
                [self showUpdateMessage:@"Cannot determine installed version" detail:@"This build has no CFBundleShortVersionString."];
                return;
            }
            if ([version compare:installed options:NSNumericSearch] != NSOrderedDescending) {
                [self showUpdateMessage:@"You’re up to date" detail:[NSString stringWithFormat:@"Program and Features %@ is installed.", installed]];
                return;
            }
            NSArray *assets = release[@"assets"];
            NSMutableArray *packages = [NSMutableArray array];
            if ([assets isKindOfClass:NSArray.class]) {
                for (id asset in assets) {
                    if (![asset isKindOfClass:NSDictionary.class]) { continue; }
                    NSString *name = asset[@"name"];
                    if ([name isKindOfClass:NSString.class] && [name.pathExtension.lowercaseString isEqualToString:@"pkg"]) { [packages addObject:asset]; }
                }
            }
            if (packages.count != 1) {
                [self showUpdateMessage:@"No compatible installer" detail:@"The latest release must contain exactly one universal .pkg installer."];
                return;
            }
            NSString *download = packages.firstObject[@"browser_download_url"];
            NSURL *downloadURL = [download isKindOfClass:NSString.class] ? [NSURL URLWithString:download] : nil;
            NSString *expectedPath = [NSString stringWithFormat:@"/%@/releases/download/", repository];
            if (![downloadURL.scheme isEqualToString:@"https"] || ![downloadURL.host isEqualToString:@"github.com"] || ![downloadURL.path hasPrefix:expectedPath]) {
                [self showUpdateMessage:@"Invalid installer URL" detail:@"The installer must be hosted in the configured GitHub repository’s release assets."];
                return;
            }
            if (!self.mainView.window || self.mainView.hiddenOrHasHiddenAncestor) { return; }
            NSAlert *alert = [[NSAlert alloc] init];
            alert.messageText = [NSString stringWithFormat:@"Program and Features %@ is available", version];
            alert.informativeText = @"Download the installer from GitHub and open macOS Installer. Installer will ask you to review and authorize installation. Reopen System Settings after installing.";
            [alert addButtonWithTitle:@"Download and Install"];
            [alert addButtonWithTitle:@"Cancel"];
            [alert beginSheetModalForWindow:self.mainView.window completionHandler:^(NSModalResponse result) {
                if (result == NSAlertFirstButtonReturn) { [self downloadUpdate:downloadURL]; }
            }];
        });
    }];
    self.updateTask = task;
    [task resume];
}

- (void)downloadUpdate:(NSURL *)url {
    self.updateButton.title = @"Cancel Download…";
    // Move the temporary download before the URLSession callback returns.
    __block NSURLSessionDownloadTask *task;
    task = [NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *temporaryURL, NSURLResponse *response, NSError *error) {
        NSError *failure = error;
        NSURL *directory = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        NSURL *package = [directory URLByAppendingPathComponent:@"Program and Features.pkg"];
        if (!failure && ((NSHTTPURLResponse *)response).statusCode != 200) {
            failure = [NSError errorWithDomain:@"PFUpdater" code:1 userInfo:@{NSLocalizedDescriptionKey: @"GitHub could not download the installer. Please try again later."}];
        }
        if (!failure && [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&failure]) {
            [NSFileManager.defaultManager moveItemAtURL:temporaryURL toURL:package error:&failure];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.updateTask != task) {
                [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
                return;
            }
            [self finishUpdate];
            if (failure) {
                [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
                if (failure.code != NSURLErrorCancelled) { [self showUpdateMessage:@"Download failed" detail:failure.localizedDescription]; }
                return;
            }
            // Installer owns signature review, authorization, and replacement of the pane.
            if (![NSWorkspace.sharedWorkspace openURL:package]) {
                [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
                [self showUpdateMessage:@"Could not open Installer" detail:@"The downloaded package could not be opened. Please try again."];
            }
        });
    }];
    self.updateTask = task;
    [task resume];
}

- (void)mainViewDidLoad {
    [self configureMainView];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSUInteger)appColumnCount {
    return self.layoutToggle.selectedSegment == 1 && self.mainView.bounds.size.width >= 620 ? 2 : 1;
}

- (void)paneSizeChanged:(NSNotification *)notification {
    // Reflow controls at narrow widths, using the pane's current size inside Settings.
    BOOL compact = self.mainView.bounds.size.width < 640;
    self.filterRow.orientation = compact ? NSUserInterfaceLayoutOrientationVertical : NSUserInterfaceLayoutOrientationHorizontal;
    self.filterRow.alignment = compact ? NSLayoutAttributeLeading : NSLayoutAttributeCenterY;
    if (self.visibleRecords && self.renderedColumns != [self appColumnCount]) {
        [self updateAppLayoutPreservingPosition];
    }
}

- (NSView *)appCardForPath:(NSString *)path {
    for (NSView *view = self.appMenuButtons[path]; view && view != self.mainView; view = view.superview) {
        if ([view isKindOfClass:PFAppSurfaceView.class] && ((PFAppSurfaceView *)view).appCard) { return view; }
    }
    return nil;
}

- (void)updateAppLayoutPreservingPosition {
    NSScrollView *scroll = self.appsStack.enclosingScrollView;
    NSClipView *viewport = scroll.contentView;
    NSView *document = scroll.documentView;
    NSPoint origin = viewport.bounds.origin;
    NSString *anchorPath = nil;
    CGFloat offset = 0;
    // Anchor to an app, rather than a pixel offset: the same app moves to a
    // different row when switching between one and two columns.
    for (NSDictionary *record in self.visibleRecords) {
        NSView *card = [self appCardForPath:record[@"path"]];
        if (!card) { continue; }
        NSRect frame = [document convertRect:card.bounds fromView:card];
        if (NSMaxY(frame) > origin.y) {
            anchorPath = record[@"path"];
            offset = origin.y - NSMinY(frame);
            break;
        }
    }
    [self renderApps];
    [self.mainView layoutSubtreeIfNeeded];
    NSView *anchor = anchorPath ? [self appCardForPath:anchorPath] : nil;
    if (anchor) { origin.y = NSMinY([document convertRect:anchor.bounds fromView:anchor]) + offset; }
    NSRect desired = viewport.bounds;
    desired.origin = origin;
    [viewport scrollToPoint:[viewport constrainBoundsRect:desired].origin];
    [scroll reflectScrolledClipView:viewport];
}

- (void)layoutChanged:(id)sender {
    [self updateAppLayoutPreservingPosition];
}

- (void)refreshApps:(id)sender {
    [self reloadAppsAndGamesList];
}

// iOS apps installed on Apple silicon Macs expose a WrappedBundle link instead
// of a top-level Info.plist. Keep management actions on the outer .app, while
// reading metadata/executables from its contained flat application bundle.
- (NSURL *)metadataBundleURLForApplicationAtURL:(NSURL *)url {
    NSFileManager *manager = NSFileManager.defaultManager;
    if ([manager fileExistsAtPath:[url URLByAppendingPathComponent:@"Contents/Info.plist"].path] ||
        [manager fileExistsAtPath:[url URLByAppendingPathComponent:@"Info.plist"].path]) { return url; }
    NSURL *outer = url.URLByResolvingSymlinksInPath;
    NSURL *wrapped = [outer URLByAppendingPathComponent:@"WrappedBundle"].URLByResolvingSymlinksInPath;
    NSString *wrapperPath = [outer.path stringByAppendingPathComponent:@"Wrapper"];
    // Accept only a direct child of this wrapper. A redirected or escaping link
    // must not make another installed app's metadata describe this directory.
    if ([wrapped.pathExtension.lowercaseString isEqualToString:@"app"] &&
        [wrapped.URLByDeletingLastPathComponent.path isEqualToString:wrapperPath]) { return wrapped; }
    return url;
}

- (NSDictionary *)applicationMetadataAtURL:(NSURL *)url {
    // NSBundle caches Info.plist for the process lifetime. Apps may be updated
    // or replaced while System Settings stays open, so reread it for each scan.
    url = [self metadataBundleURLForApplicationAtURL:url];
    for (NSString *relativePath in @[@"Contents/Info.plist", @"Info.plist"]) {
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfURL:[url URLByAppendingPathComponent:relativePath] error:nil];
        if (metadata) { return metadata; }
    }
    return @{};
}

- (NSURL *)executableURLForApplicationAtURL:(NSURL *)url {
    // Resolve the declared filename from current metadata, rather than a cached
    // NSBundle executableURL. Mac apps and flat iOS apps use different layouts.
    url = [self metadataBundleURLForApplicationAtURL:url];
    for (NSString *infoPath in @[@"Contents/Info.plist", @"Info.plist"]) {
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfURL:[url URLByAppendingPathComponent:infoPath] error:nil];
        if (!metadata) { continue; }
        id name = metadata[@"CFBundleExecutable"];
        if (![name isKindOfClass:NSString.class] || [name length] == 0 ||
            ![[name lastPathComponent] isEqual:name] || [name isEqual:@"."] || [name isEqual:@".."]) { return nil; }
        NSURL *directory = [infoPath hasPrefix:@"Contents/"] ? [url URLByAppendingPathComponent:@"Contents/MacOS" isDirectory:YES] : url;
        NSURL *executable = [directory URLByAppendingPathComponent:name];
        struct stat info;
        if (stat(executable.fileSystemRepresentation, &info) == 0 && S_ISREG(info.st_mode) &&
            [NSFileManager.defaultManager isExecutableFileAtPath:executable.path]) { return executable; }
        return nil;
    }
    return nil;
}

- (BOOL)isApplicationBundleAtURL:(NSURL *)url {
    if (![url.pathExtension.lowercaseString isEqualToString:@"app"]) { return NO; }
    NSNumber *directory = nil;
    [url getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil];
    if (!directory.boolValue) { return NO; }
    NSDictionary *metadata = [self applicationMetadataAtURL:url];
    // A damaged application can still be removed even when its executable is gone.
    id packageType = metadata[@"CFBundlePackageType"];
    if (packageType) {
        return [packageType isKindOfClass:NSString.class] && [packageType isEqualToString:@"APPL"];
    }
    id identifier = metadata[@"CFBundleIdentifier"];
    id executable = metadata[@"CFBundleExecutable"];
    return [identifier isKindOfClass:NSString.class] && [identifier length] > 0 &&
        [executable isKindOfClass:NSString.class] && [executable length] > 0 && [self executableURLForApplicationAtURL:url] != nil;
}

- (NSArray<NSDictionary *> *)scanApplicationRoots:(NSArray<NSString *> *)roots unavailable:(NSMutableArray<NSString *> *)unavailable {
    NSMutableArray *records = [NSMutableArray array];
    NSFileManager *manager = [[NSFileManager alloc] init];
    for (NSUInteger index = 0; index < roots.count; index++) {
        NSString *root = roots[index];
        NSError *rootError = nil;
        NSDictionary *attributes = [manager attributesOfItemAtPath:root error:&rootError];
        BOOL missing = ([rootError.domain isEqualToString:NSCocoaErrorDomain] &&
            (rootError.code == NSFileReadNoSuchFileError || rootError.code == NSFileNoSuchFileError)) ||
            ([rootError.domain isEqualToString:NSPOSIXErrorDomain] && rootError.code == ENOENT);
        if (missing) { continue; } // A user Applications folder need not exist.
        NSNumber *isDirectory = nil;
        [[NSURL fileURLWithPath:root] getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:nil];
        if (!attributes || !isDirectory.boolValue) {
            [unavailable addObject:root];
            continue;
        }
        NSDirectoryEnumerator *enumerator = [manager enumeratorAtURL:[NSURL fileURLWithPath:root] includingPropertiesForKeys:@[NSURLContentModificationDateKey] options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants errorHandler:^BOOL(NSURL *url, NSError *error) {
            if (![unavailable containsObject:root]) { [unavailable addObject:root]; }
            return YES;
        }];
        if (!enumerator && ![unavailable containsObject:root]) { [unavailable addObject:root]; }
        for (NSURL *url in enumerator) {
            if (![url.pathExtension.lowercaseString isEqualToString:@"app"]) { continue; }
            // Wrapped iOS containers may not be classified as packages by the
            // enumerator. Never list or manage their inner .app separately.
            [enumerator skipDescendants];
            NSURL *resolved = url.URLByResolvingSymlinksInPath;
            NSDictionary *metadata = [self applicationMetadataAtURL:resolved];
            NSURL *localizedInfoURL = [[NSBundle bundleWithURL:[self metadataBundleURLForApplicationAtURL:resolved]] URLForResource:@"InfoPlist" withExtension:@"strings"];
            NSDictionary *localizedInfo = localizedInfoURL ? [NSDictionary dictionaryWithContentsOfURL:localizedInfoURL error:nil] : nil;
            NSArray *candidateNames = @[
                localizedInfo[@"CFBundleDisplayName"] ?: NSNull.null,
                metadata[@"CFBundleDisplayName"] ?: NSNull.null,
                localizedInfo[@"CFBundleName"] ?: NSNull.null,
                metadata[@"CFBundleName"] ?: NSNull.null
            ];
            NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
            for (id candidate in candidateNames) {
                // A malformed or blank optional label must not hide a valid
                // lower-priority name used by search, sorting and the cards.
                if ([candidate isKindOfClass:NSString.class] &&
                    [candidate stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0) {
                    name = candidate;
                    break;
                }
            }
            NSString *version = metadata[@"CFBundleShortVersionString"];
            if (![version isKindOfClass:NSString.class]) { version = @""; }
            NSDate *modified = nil;
            [url getResourceValue:&modified forKey:NSURLContentModificationDateKey error:nil];
            if (![self isApplicationBundleAtURL:resolved]) { continue; }
            [records addObject:@{@"path": url.path, @"canonicalPath": resolved.path, @"name": name, @"version": version, @"location": @(index), @"modified": modified ?: NSDate.distantPast}];
        }
    }
    return records;
}

- (void)reloadAppsAndGamesList {
    if (self.scanning) { self.needsRescan = YES; return; }
    self.scanning = YES;
    self.countLabel.stringValue = @"Finding installed apps…";
    // Enumerate application directories off the main thread, never descend into app bundles.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<NSString *> *roots = @[@"/Applications", [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"], @"/System/Applications"];
        NSMutableArray *unavailable = [NSMutableArray array];
        NSArray *records = [self scanApplicationRoots:roots unavailable:unavailable];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.scanning = NO;
            if (self.needsRescan) {
                self.needsRescan = NO;
                [self reloadAppsAndGamesList];
                return;
            }
            [self.iconCache removeAllObjects];
            self.appRecords = records;
            self.scanWarning = unavailable.count ? @"Some locations could not be read." : @"";
            self.scanning = NO;
            [self filtersChanged:nil];
        });
    });
}

- (void)filtersChanged:(id)sender {
    NSString *query = self.searchField.stringValue;
    NSInteger location = self.locationFilter.indexOfSelectedItem - 1;
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSArray *filtered = [self.appRecords filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *record, NSDictionary *bindings) {
        if ((location >= 0 && [record[@"location"] integerValue] != location) ||
            (query.length > 0 && ![record[@"name"] localizedStandardContainsString:query])) { return NO; }
        // Deduplicate after filtering, so an app linked from a different root
        // remains discoverable when that particular location is selected.
        NSString *identity = record[@"canonicalPath"] ?: record[@"path"];
        if ([seen containsObject:identity]) { return NO; }
        [seen addObject:identity];
        return YES;
    }]];
    NSInteger sort = self.sortControl.indexOfSelectedItem;
    self.visibleRecords = [filtered sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        if (sort == 2) {
            NSComparisonResult dateOrder = [b[@"modified"] compare:a[@"modified"]];
            if (dateOrder != NSOrderedSame) { return dateOrder; }
        }
        NSComparisonResult order = [a[@"name"] localizedStandardCompare:b[@"name"]];
        if (order == NSOrderedSame) { order = [a[@"path"] localizedStandardCompare:b[@"path"]]; }
        return sort == 1 ? -order : order;
    }];
    self.filteredAppsAndGames = [self.visibleRecords valueForKey:@"path"];
    self.countLabel.stringValue = self.scanning ? @"Finding installed apps…" : [NSString stringWithFormat:@"%lu apps found%@", (unsigned long)self.visibleRecords.count, self.scanWarning.length ? [@" · " stringByAppendingString:self.scanWarning] : @""];
    self.displayLimit = 60;
    [self renderApps];
    [self.mainView layoutSubtreeIfNeeded];
    [self.appsStack.enclosingScrollView.documentView scrollPoint:NSZeroPoint];
}

- (void)renderApps {
    self.renderGeneration += 1;
    NSResponder *focused = self.mainView.window.firstResponder;
    NSString *focusedPath = [focused isKindOfClass:NSButton.class] ? ((NSButton *)focused).identifier : nil;
    BOOL restoreFocus = focusedPath && self.appMenuButtons[focusedPath] == focused;
    self.appMenuButtons = [NSMutableDictionary dictionary];
    [self.iconQueue cancelAllOperations];
    self.renderedColumns = [self appColumnCount];
    for (NSView *view in self.appsStack.arrangedSubviews.copy) {
        [self.appsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    if (self.visibleRecords.count == 0) {
        NSTextField *empty = [NSTextField wrappingLabelWithString:self.scanning ? @"Finding installed apps…" : (self.searchField.stringValue.length ? @"No apps match your search." : @"No applications found in this location.")];
        [self.appsStack addArrangedSubview:empty];
        if (restoreFocus) { [self.mainView.window makeFirstResponder:self.searchField]; }
        return;
    }
    NSUInteger columns = [self appColumnCount];
    self.renderedColumns = columns;
    NSUInteger count = MIN(self.visibleRecords.count, self.displayLimit);
    for (NSUInteger index = 0; index < count; index += columns) {
        NSStackView *row = [NSStackView stackViewWithViews:@[]];
        row.spacing = 8;
        row.distribution = NSStackViewDistributionFillEqually;
        for (NSUInteger column = 0; column < columns; column++) {
            NSView *card = index + column < count ? [self cardForApp:self.visibleRecords[index + column]] : [[NSView alloc] init];
            [row addArrangedSubview:card];
        }
        [self.appsStack addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:self.appsStack.widthAnchor].active = YES;
    }
    if (count < self.visibleRecords.count) {
        NSButton *more = [NSButton buttonWithTitle:@"Show more apps" target:self action:@selector(showMoreApps:)];
        [self.appsStack addArrangedSubview:more];
    }
    if (restoreFocus) {
        [self.mainView.window makeFirstResponder:self.appMenuButtons[focusedPath] ?: self.searchField];
    }
}

- (void)showMoreApps:(id)sender {
    NSClipView *viewport = self.appsStack.enclosingScrollView.contentView;
    NSPoint origin = viewport.bounds.origin;
    NSUInteger previousLimit = self.displayLimit;
    BOOL keyboardRequest = sender && self.mainView.window.firstResponder == sender;
    self.displayLimit += 60;
    [self renderApps];
    [self.mainView layoutSubtreeIfNeeded];
    [viewport scrollToPoint:[viewport constrainBoundsRect:NSMakeRect(origin.x, origin.y, viewport.bounds.size.width, viewport.bounds.size.height)].origin];
    [self.appsStack.enclosingScrollView reflectScrolledClipView:viewport];
    if (keyboardRequest && previousLimit < self.visibleRecords.count) {
        NSString *path = self.visibleRecords[previousLimit][@"path"];
        [self.mainView.window makeFirstResponder:self.appMenuButtons[path]];
    }
}

- (NSView *)cardForApp:(NSDictionary *)record {
    PFAppSurfaceView *card = [[PFAppSurfaceView alloc] init];
    card.appCard = YES;
    [card updateSurfaceColors];
    NSString *path = record[@"path"];
    NSImage *cachedIcon = [self.iconCache objectForKey:path];
    NSImageView *icon = [NSImageView imageViewWithImage:cachedIcon ?: [NSImage imageWithSystemSymbolName:@"app.fill" accessibilityDescription:@"Application"]];
    if (!cachedIcon) {
        // Icon lookup can involve Launch Services; keep it off the UI thread.
        NSUInteger generation = self.renderGeneration;
        __weak NSImageView *weakIcon = icon;
        __weak typeof(self) weakSelf = self;
        [self.iconQueue addOperationWithBlock:^{
            if (!weakIcon) { return; }
            NSImage *image = [NSWorkspace.sharedWorkspace iconForFile:path];
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) pane = weakSelf;
                NSImageView *target = weakIcon;
                if (image && pane && target && pane.renderGeneration == generation) {
                    [pane.iconCache setObject:image forKey:path];
                    target.image = image;
                }
            });
        }];
    }
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    icon.contentTintColor = NSColor.controlAccentColor;
    icon.accessibilityElement = NO;
    NSTextField *name = [NSTextField labelWithString:record[@"name"]];
    name.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    [name setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSString *version = record[@"version"];
    NSString *location = @[@"Applications", @"My applications", @"System applications"][[record[@"location"] unsignedIntegerValue]];
    NSTextField *detail = [NSTextField labelWithString:version.length ? [NSString stringWithFormat:@"%@ · %@", version, location] : location];
    detail.font = [NSFont systemFontOfSize:11];
    detail.textColor = NSColor.secondaryLabelColor;
    detail.lineBreakMode = NSLineBreakByTruncatingTail;
    [detail setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *labels = [NSStackView stackViewWithViews:@[name, detail]];
    labels.orientation = NSUserInterfaceLayoutOrientationVertical;
    labels.alignment = NSLayoutAttributeLeading;
    labels.spacing = 4;
    [labels setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *more = [NSButton buttonWithTitle:@"•••" target:self action:@selector(showAppMenu:)];
    more.identifier = record[@"path"];
    self.appMenuButtons[record[@"path"]] = more;
    more.bordered = NO;
    more.accessibilityLabel = [NSString stringWithFormat:@"More options for %@", record[@"name"]];
    NSStackView *contents = [NSStackView stackViewWithViews:@[icon, labels, more]];
    contents.spacing = 12;
    contents.distribution = NSStackViewDistributionFill;
    [labels setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    contents.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:contents];
    [NSLayoutConstraint activateConstraints:@[
        [contents.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [contents.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [contents.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [contents.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [icon.widthAnchor constraintEqualToConstant:32],
        [icon.heightAnchor constraintEqualToConstant:32],
        [more.widthAnchor constraintEqualToConstant:28],
        [labels.widthAnchor constraintGreaterThanOrEqualToConstant:100],
        [name.widthAnchor constraintEqualToAnchor:labels.widthAnchor],
        [detail.widthAnchor constraintEqualToAnchor:labels.widthAnchor]
    ]];
    card.toolTip = record[@"path"];
    return card;
}

- (void)showAppMenu:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"More…"];
    menu.autoenablesItems = NO;
    NSArray *titles = @[@"Open", @"Show in Finder", @"Repair Launch Registration…", @"Uninstall…"];
    NSArray *actions = @[@"openApp:", @"revealApp:", @"repairApp:", @"uninstallApp:"];
    NSString *resolvedPath = [NSURL fileURLWithPath:sender.identifier].URLByResolvingSymlinksInPath.path;
    BOOL protected = [resolvedPath hasPrefix:@"/System/"] || [resolvedPath isEqualToString:NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath.path];
    for (NSUInteger index = 0; index < titles.count; index++) {
        if (index == 2) { [menu addItem:NSMenuItem.separatorItem]; }
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:titles[index] action:NSSelectorFromString(actions[index]) keyEquivalent:@""];
        item.target = self;
        item.representedObject = sender.identifier;
        item.enabled = !self.appOperationInProgress && (index < 2 || !protected);
        [menu addItem:item];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, sender.bounds.size.height) inView:sender];
}

- (NSWorkspace *)applicationWorkspace {
    return NSWorkspace.sharedWorkspace;
}

- (void)openApp:(NSMenuItem *)sender {
    id path = sender.representedObject;
    NSURL *url = [path isKindOfClass:NSString.class] && [path length] > 0 ? [NSURL fileURLWithPath:path].URLByResolvingSymlinksInPath : nil;
    if (!url || ![self isApplicationBundleAtURL:url]) {
        [self showOperationMessage:NSLocalizedString(@"Could not open the application", @"Open failure")
                            detail:NSLocalizedString(@"The selected application is no longer available. Refresh the list and select it again.", @"Unavailable launch target")
                            window:self.mainView.window];
        return;
    }
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.activates = YES;
    __weak typeof(self) weakSelf = self;
    __weak NSWindow *launchWindow = self.mainView.window;
    [self.applicationWorkspace openApplicationAtURL:url configuration:configuration completionHandler:^(NSRunningApplication *app, NSError *error) {
        if (!error) { return; }
        // AppKit delivers launch results on a concurrent queue. Do not retain
        // the pane, or show an old error in a different Settings page/window.
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) pane = weakSelf;
            NSWindow *window = launchWindow;
            if (!pane || !window || pane.mainView.window != window || [pane.mainView isHiddenOrHasHiddenAncestor]) { return; }
            NSString *guidance = NSLocalizedString(@"Try repairing its launch registration or reinstalling the app from its original source.", @"Launch failure guidance");
            [pane showOperationMessage:NSLocalizedString(@"Could not open the application", @"Open failure")
                               detail:[NSString stringWithFormat:@"%@\n\n%@", error.localizedDescription, guidance]
                               window:window];
        });
    }];
}

- (void)revealApp:(NSMenuItem *)sender {
    id path = sender.representedObject;
    NSURL *url = [path isKindOfClass:NSString.class] && [path length] > 0 ? [NSURL fileURLWithPath:path] : nil;
    if (!url || ![self isApplicationBundleAtURL:url.URLByResolvingSymlinksInPath]) {
        [self showOperationMessage:NSLocalizedString(@"Could not show the application in Finder", @"Reveal failure")
                            detail:NSLocalizedString(@"The selected application is no longer available. Refresh the list and select it again.", @"Unavailable reveal target")
                            window:self.mainView.window];
        return;
    }
    // Reveal the listed shortcut itself rather than silently selecting its target.
    [self.applicationWorkspace activateFileViewerSelectingURLs:@[url]];
}

- (void)repairApp:(NSMenuItem *)sender {
    if (self.appOperationInProgress) { return; }
    self.selectedAppPath = sender.representedObject;
    [self repairSelectedApp];
}

- (void)uninstallApp:(NSMenuItem *)sender {
    if (self.appOperationInProgress) { return; }
    self.selectedAppPath = sender.representedObject;
    [self uninstallSelectedApp];
}

- (IBAction)uninstallButtonPressed:(id)sender {
    [self uninstallSelectedApp];
}

- (IBAction)repairButtonPressed:(id)sender {
    [self repairSelectedApp];
}

- (void)uninstallSelectedApp {
    [self presentAppOperation:YES];
}

- (void)repairSelectedApp {
    [self presentAppOperation:NO];
}

- (void)showOperationMessage:(NSString *)title detail:(NSString *)detail window:(NSWindow *)window {
    if (!window) { return; }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = title;
    alert.informativeText = detail;
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Dismiss operation result")];
    [alert beginSheetModalForWindow:window completionHandler:nil];
}

// Capture the selected URL before presenting the sheet so later selection changes
// cannot redirect the operation to another app.
- (NSString *)identityForApplicationAtURL:(NSURL *)url {
    struct stat info;
    if (lstat(url.fileSystemRepresentation, &info) != 0 || !S_ISDIR(info.st_mode)) { return nil; }
    return [NSString stringWithFormat:@"%llu:%llu", (unsigned long long)info.st_dev, (unsigned long long)info.st_ino];
}

- (void)presentAppOperation:(BOOL)uninstall {
    NSWindow *window = self.mainView.window;
    if (!window || window.attachedSheet || self.appOperationInProgress) {
        return;
    }
    if (self.selectedAppPath.length == 0) {
        NSOpenPanel *chooser = [NSOpenPanel openPanel];
        chooser.message = NSLocalizedString(@"Choose the application you want to manage.", @"App chooser prompt");
        chooser.directoryURL = [NSURL fileURLWithPath:@"/Applications" isDirectory:YES];
        chooser.canChooseDirectories = NO;
        chooser.canChooseFiles = YES;
        chooser.allowsMultipleSelection = NO;
        chooser.treatsFilePackagesAsDirectories = NO;
        [chooser beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            if (response == NSModalResponseOK && chooser.URL) {
                self.selectedAppPath = chooser.URL.path;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self presentAppOperation:uninstall];
                });
            }
        }];
        return;
    }
    NSURL *originalURL = [NSURL fileURLWithPath:self.selectedAppPath];
    NSString *symbolicLinkTarget = [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:originalURL.path error:nil];
    NSURL *url = originalURL.URLByResolvingSymlinksInPath;
    if (self.selectedAppPath.length == 0 ||
        ![self isApplicationBundleAtURL:url] ||
        (!uninstall && ![self executableURLForApplicationAtURL:url])) {
        [self showOperationMessage:NSLocalizedString(@"Select an app", @"Missing app title")
                            detail:NSLocalizedString(@"Select an installed application before continuing.", @"Missing app detail")
                            window:window];
        return;
    }
    NSString *identity = [self identityForApplicationAtURL:url];
    if (!identity) {
        [self showOperationMessage:@"Application unavailable" detail:@"Refresh the list and select the application again." window:window];
        return;
    }
    NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
    NSAlert *confirmation = [[NSAlert alloc] init];
    confirmation.alertStyle = NSAlertStyleWarning;
    confirmation.messageText = [NSString stringWithFormat:
        uninstall ? NSLocalizedString(@"Uninstall %@?", @"Uninstall confirmation") :
                    NSLocalizedString(@"Repair %@?", @"Repair confirmation"), name];
    confirmation.informativeText = uninstall ?
        NSLocalizedString(@"Move this application to Trash. macOS will request administrator authorization. Your documents, preferences, and support files will remain. You can restore the application from Trash.", @"Uninstall explanation") :
        NSLocalizedString(@"Rebuild this application's macOS launch registration. This may help with opening the app and recognizing its file types. It preserves app files and settings; damaged app files require reinstalling from the developer or App Store.", @"Repair explanation");
    [confirmation addButtonWithTitle:uninstall ? NSLocalizedString(@"Move to Trash", @"Confirm uninstall") : NSLocalizedString(@"Repair", @"Confirm repair")];
    [confirmation addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel operation")];
    confirmation.buttons[0].hasDestructiveAction = uninstall;
    confirmation.buttons[1].keyEquivalent = @"\e";
    [confirmation beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertFirstButtonReturn) {
            return;
        }
        // System apps and this host must never be changed by this flow.
        if ([url.path hasPrefix:@"/System/"] ||
            [url.path isEqualToString:NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath.path]) {
            [self showOperationMessage:NSLocalizedString(@"App cannot be changed", @"Protected app title")
                                detail:NSLocalizedString(@"Choose a different application. System applications and the current host are protected.", @"Protected app detail")
                                window:window];
            return;
        }
        for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
            if ([app.bundleURL.URLByResolvingSymlinksInPath isEqual:url]) {
                [self showOperationMessage:NSLocalizedString(@"Quit the app first", @"Running app title")
                                    detail:NSLocalizedString(@"Quit the selected application, then try again.", @"Running app detail")
                                    window:window];
                return;
            }
        }
        [self performAppOperation:uninstall URL:url identity:identity originalURL:originalURL symbolicLinkTarget:symbolicLinkTarget window:window];
    }];
}

// Arguments are passed as data to osascript, then quoted by AppleScript before
// reaching the shell. App names cannot become shell or AppleScript commands.
- (NSString *)authenticatedTrashScript {
    return @"on run arguments\n"
        "set sourcePath to item 1 of arguments\n"
        "set destinationPath to item 2 of arguments\n"
        "set expectedIdentity to item 3 of arguments\n"
        "try\n"
        "set commandText to \"actual=$(/usr/bin/stat -f '%d:%i' -- \" & quoted form of sourcePath & \"); [ \\\"$actual\\\" = \" & quoted form of expectedIdentity & \" ] || exit 73; [ ! -e \" & quoted form of destinationPath & \" ] && [ ! -L \" & quoted form of destinationPath & \" ] || exit 74; /bin/mv -n -h -- \" & quoted form of sourcePath & \" \" & quoted form of destinationPath & \" || exit $?; [ ! -e \" & quoted form of sourcePath & \" ] && [ ! -L \" & quoted form of sourcePath & \" ] || exit 75; [ -d \" & quoted form of destinationPath & \" ] && [ ! -L \" & quoted form of destinationPath & \" ] || exit 76\"\n"
        "do shell script commandText with administrator privileges\n"
        "return \"trashed\"\n"
        "on error messageText number errorNumber\n"
        "if errorNumber is -128 then return \"cancelled\"\n"
        "error messageText number errorNumber\n"
        "end try\n"
        "end run\n";
}

// Leave room for the unique suffix even when the installed filename already
// approaches NAME_MAX. Keep composed characters intact when shortening it.
- (NSString *)trashDestinationNameForApplicationURL:(NSURL *)url {
    NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
    NSMutableString *prefix = [NSMutableString string];
    [name enumerateSubstringsInRange:NSMakeRange(0, name.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *substring, NSRange range, NSRange enclosingRange, BOOL *stop) {
        if ([prefix lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + [substring lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 160) {
            *stop = YES;
        } else {
            [prefix appendString:substring];
        }
    }];
    return [NSString stringWithFormat:@"%@-%@.app", prefix.length ? prefix : @"Application", NSUUID.UUID.UUIDString];
}

- (void)trashApplicationWithAuthorization:(NSURL *)url identity:(NSString *)identity completion:(void (^)(NSError *))completion {
    NSString *script = [self authenticatedTrashScript];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *manager = [[NSFileManager alloc] init];
        NSError *error = nil;
        // Use this user's Trash, even though the move itself runs as administrator.
        NSURL *trash = [manager URLForDirectory:NSTrashDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:&error];
        if (!trash) { completion(error ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil]); return; }
        NSString *destinationName = [self trashDestinationNameForApplicationURL:url];
        NSURL *destination = [trash URLByAppendingPathComponent:destinationName];
        // Recheck the captured URL immediately before requesting elevated access.
        NSURL *resolved = url.URLByResolvingSymlinksInPath;
        if (![resolved isEqual:url] || ![[self identityForApplicationAtURL:url] isEqualToString:identity] || [url.path hasPrefix:@"/System/"] ||
            [url isEqual:NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath] ||
            ![self isApplicationBundleAtURL:url]) {
            completion([NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteNoPermissionError userInfo:@{NSLocalizedDescriptionKey: @"The selected application changed or is protected. Select it again."}]);
            return;
        }
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
        task.arguments = @[@"-e", script, url.path, destination.path, identity];
        NSPipe *output = [NSPipe pipe];
        task.standardOutput = output;
        task.standardError = output;
        if (![task launchAndReturnError:&error]) { completion(error); return; }
        // osascript emits only a short result or error; no password is passed or read.
        NSData *outputData = [output.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];
        NSString *result = [[NSString alloc] initWithData:outputData encoding:NSUTF8StringEncoding];
        if ([[result stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:@"cancelled"]) {
            completion([NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);
            return;
        }
        if (task.terminationStatus != 0 || [manager fileExistsAtPath:url.path] || ![manager fileExistsAtPath:destination.path]) {
            NSString *detail = result;
            NSString *message = [NSString stringWithFormat:@"%@\n\n%@", @"macOS could not move this app to Trash. If access is still denied after authorization, check Privacy & Security → App Management in System Settings, or move the app to Trash in Finder.", detail.length ? detail : @"The application was not moved."];
            completion([NSError errorWithDomain:@"ProgramAndFeaturesUninstall" code:task.terminationStatus ?: NSFileWriteUnknownError userInfo:@{NSLocalizedDescriptionKey: message}]);
            return;
        }
        completion(nil);
    });
}

// Remove only the unchanged directory entry; unlink never follows its final
// symbolic link, and this cleanup never runs with administrator privileges.
- (BOOL)removeUnchangedSymbolicLinkAtURL:(NSURL *)url expectedTarget:(NSString *)expectedTarget error:(NSError **)error {
    struct stat info;
    if (lstat(url.fileSystemRepresentation, &info) != 0) {
        int code = errno;
        // Finder or another operation may already have removed the shortcut.
        // The requested cleanup is complete; do not report a false warning.
        if (code == ENOENT) { return YES; }
        if (error) { *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil]; }
        return NO;
    }
    NSString *currentTarget = [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:url.path error:nil];
    if (!S_ISLNK(info.st_mode) || ![currentTarget isEqualToString:expectedTarget]) {
        if (error) { *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{NSLocalizedDescriptionKey: @"The app shortcut changed and was left untouched."}]; }
        return NO;
    }
    if (unlink(url.fileSystemRepresentation) != 0) {
        if (error) { *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @"The application was moved to Trash, but its shortcut could not be removed. You can remove the broken shortcut in Finder."}]; }
        return NO;
    }
    return YES;
}

- (void)presentOperationProgress:(NSAlert *)progress window:(NSWindow *)window {
    [progress beginSheetModalForWindow:window completionHandler:nil];
}

- (void)dismissOperationProgress:(NSAlert *)progress window:(NSWindow *)window {
    [window endSheet:progress.window];
    [progress.window orderOut:nil];
}

- (void)performAppOperation:(BOOL)uninstall URL:(NSURL *)url identity:(NSString *)identity originalURL:(NSURL *)originalURL symbolicLinkTarget:(NSString *)symbolicLinkTarget window:(NSWindow *)window {
    // Confirmation can remain open while an updater changes bundle contents
    // without replacing the app directory. Revalidate before presenting progress
    // or handing work off; the Trash worker also performs its own later checks.
    BOOL protected = [url.path hasPrefix:@"/System/"] ||
        [url isEqual:NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath];
    if (protected || ![url.URLByResolvingSymlinksInPath isEqual:url] ||
        ![[self identityForApplicationAtURL:url] isEqualToString:identity] ||
        ![self isApplicationBundleAtURL:url] ||
        (!uninstall && ![self executableURLForApplicationAtURL:url])) {
        [self showOperationMessage:@"Application changed" detail:@"Select the application again before continuing." window:window];
        return;
    }
    self.appOperationInProgress = YES;
    NSAlert *progress = [[NSAlert alloc] init];
    progress.messageText = uninstall ? NSLocalizedString(@"Authorizing move to Trash…", @"Uninstall progress") :
                                      NSLocalizedString(@"Repairing launch registration…", @"Repair progress");
    progress.informativeText = url.lastPathComponent;
    [progress addButtonWithTitle:NSLocalizedString(@"Please Wait", @"Operation in progress")];
    progress.buttons.firstObject.enabled = NO;
    NSProgressIndicator *indicator = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 280, 20)];
    indicator.style = NSProgressIndicatorStyleBar;
    indicator.indeterminate = YES;
    [indicator startAnimation:nil];
    progress.accessoryView = indicator;
    [self presentOperationProgress:progress window:window];

    void (^finish)(NSError *) = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [indicator stopAnimation:nil];
            [self dismissOperationProgress:progress window:window];
            self.appOperationInProgress = NO;
            NSError *shortcutError = nil;
            if (!error && uninstall && symbolicLinkTarget) {
                [self removeUnchangedSymbolicLinkAtURL:originalURL expectedTarget:symbolicLinkTarget error:&shortcutError];
            }
            if (!error && uninstall) {
                self.selectedAppPath = nil;
                [self reloadAppsAndGamesList];
            }
            // Cancellation is an expected choice; leave the app and selection intact.
            if ([error.domain isEqualToString:NSCocoaErrorDomain] && error.code == NSUserCancelledError) {
                return;
            }
            // Present the result after AppKit has dismissed the progress sheet.
            dispatch_async(dispatch_get_main_queue(), ^{
                // The operation still finishes and refreshes state after navigation,
                // but its result must not interrupt another Settings page.
                if (self.mainView.window != window || [self.mainView isHiddenOrHasHiddenAncestor]) { return; }
                [self showOperationMessage:error ? NSLocalizedString(@"Operation failed", @"App operation failure") :
                    (uninstall ? NSLocalizedString(@"App moved to Trash", @"Uninstall success") : NSLocalizedString(@"Repair complete", @"Repair success"))
                                    detail:error ? error.localizedDescription :
                    (uninstall ? (shortcutError.localizedDescription ?: NSLocalizedString(@"You can restore the app from Trash. Documents and settings were kept.", @"Uninstall result")) :
                                 NSLocalizedString(@"The app's macOS launch registration was rebuilt. Try opening it again. If the problem continues, reinstall it from its original source.", @"Repair result"))
                                    window:window];
            });
        });
    };

    if (uninstall) {
        [self trashApplicationWithAuthorization:url identity:identity completion:finish];
    } else {
        // Launch Services provides registration repair through its bundled utility.
        // Run off the main thread so the progress sheet remains responsive.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSTask *task = [[NSTask alloc] init];
            task.executableURL = [NSURL fileURLWithPath:@"/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"];
            task.arguments = @[@"-f", url.path];
            task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
            task.standardError = [NSFileHandle fileHandleWithNullDevice];
            NSError *error = nil;
            if ([task launchAndReturnError:&error]) {
                [task waitUntilExit];
                if (task.terminationStatus != 0) {
                    error = [NSError errorWithDomain:@"ProgramAndFeaturesRepair" code:task.terminationStatus
                                           userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"macOS could not rebuild this app's launch registration. Try reinstalling the app from its original source.", @"Repair failure")}];
                }
            }
            finish(error);
        });
    }
}

@end
