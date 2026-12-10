#import <Cocoa/Cocoa.h>
#import <InstallerPlugins/InstallerPlugins.h>
#import <errno.h>

@interface PFInstallerBackgroundView : NSView
@end
@implementation PFInstallerBackgroundView
- (void)drawRect:(NSRect)dirtyRect {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(dirtyRect);
}
@end

@interface PFInstallerDocumentView : NSView
@end
@implementation PFInstallerDocumentView
- (BOOL)isFlipped { return YES; }
@end

@interface PFInstallerPane : InstallerPane
@property (nonatomic, strong) NSURL *existingUserPane;
@property (nonatomic, strong) NSURL *userPanesDirectory;
@property (nonatomic, strong) NSURL *backupRootURL;
@property (nonatomic, strong) NSTextField *migrationNotice;
@property (nonatomic, strong) NSButton *backupButton;
@property (nonatomic, strong) NSError *migrationScanError;
@end

@implementation PFInstallerPane
- (instancetype)initWithSection:(id)section {
    self = [super initWithSection:section];
    if (self) {
        NSView *view = [[PFInstallerBackgroundView alloc] initWithFrame:NSMakeRect(0, 0, 520, 340)];
        NSBundle *bundle = [NSBundle bundleForClass:PFInstallerPane.class];
        NSView *brand = [[NSView alloc] init];
        brand.wantsLayer = YES;
        brand.layer.backgroundColor = NSColor.blackColor.CGColor;
        brand.layer.cornerRadius = 12;
        NSImage *logo = [[NSImage alloc] initWithContentsOfURL:[bundle URLForResource:@"CountriesXL_Logo" withExtension:@"png"]];
        NSImageView *logoView = [NSImageView imageViewWithImage:logo ?: [[NSImage alloc] initWithSize:NSMakeSize(1, 1)]];
        logoView.imageScaling = NSImageScaleProportionallyUpOrDown;
        [logoView setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        logoView.accessibilityLabel = @"CountriesXL";
        logoView.translatesAutoresizingMaskIntoConstraints = NO;
        [brand addSubview:logoView];
        [NSLayoutConstraint activateConstraints:@[
            [brand.heightAnchor constraintEqualToConstant:108],
            [logoView.leadingAnchor constraintEqualToAnchor:brand.leadingAnchor constant:20],
            [logoView.trailingAnchor constraintEqualToAnchor:brand.trailingAnchor constant:-20],
            [logoView.topAnchor constraintEqualToAnchor:brand.topAnchor constant:20],
            [logoView.bottomAnchor constraintEqualToAnchor:brand.bottomAnchor constant:-20]
        ]];
        NSTextField *betaTitle = [NSTextField labelWithString:@"DEVELOPMENT BETA"];
        betaTitle.font = [NSFont systemFontOfSize:11 weight:NSFontWeightBold];
        betaTitle.textColor = NSColor.secondaryLabelColor;
        NSTextField *heading = [NSTextField labelWithString:NSLocalizedString(@"Manage your installed apps", @"Installer heading")];
        heading.font = [NSFont systemFontOfSize:22 weight:NSFontWeightSemibold];
        NSTextField *betaNotice = [NSTextField wrappingLabelWithString:NSLocalizedString(@"This is pre-release software under active development. Features may change and unexpected behavior may occur. Keep backups of important data and review app management actions before continuing.", @"Development beta notice")];
        betaNotice.font = [NSFont systemFontOfSize:12];
        [betaNotice setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSBox *betaCard = [[NSBox alloc] init];
        betaCard.boxType = NSBoxCustom;
        betaCard.borderWidth = 1;
        betaCard.borderColor = NSColor.separatorColor;
        betaCard.fillColor = NSColor.controlBackgroundColor;
        betaCard.cornerRadius = 8;
        betaCard.contentViewMargins = NSMakeSize(12, 12);
        NSStackView *betaContents = [NSStackView stackViewWithViews:@[betaTitle, betaNotice]];
        betaContents.orientation = NSUserInterfaceLayoutOrientationVertical;
        betaContents.alignment = NSLayoutAttributeLeading;
        betaContents.spacing = 6;
        betaContents.translatesAutoresizingMaskIntoConstraints = NO;
        [betaCard.contentView addSubview:betaContents];
        [NSLayoutConstraint activateConstraints:@[
            [betaContents.leadingAnchor constraintEqualToAnchor:betaCard.contentView.leadingAnchor],
            [betaContents.trailingAnchor constraintEqualToAnchor:betaCard.contentView.trailingAnchor],
            [betaContents.topAnchor constraintEqualToAnchor:betaCard.contentView.topAnchor],
            [betaContents.bottomAnchor constraintEqualToAnchor:betaCard.contentView.bottomAnchor],
            [betaNotice.widthAnchor constraintEqualToAnchor:betaContents.widthAnchor]
        ]];
        NSTextField *description = [NSTextField wrappingLabelWithString:NSLocalizedString(@"Program and Features provides app management in System Settings for everyone who uses this Mac.", @"Installer description")];
        NSTextField *features = [NSTextField wrappingLabelWithString:NSLocalizedString(@"• Find and search installed applications\n• Sort apps and switch between list and grid views\n• Open apps, reveal them in Finder, or repair their launch registration\n• Move apps to Trash with administrator authorization", @"Installer features")];
        NSTextField *instructions = [NSTextField wrappingLabelWithString:NSLocalizedString(@"After installation, quit and reopen System Settings, then select Program and Features.\n\nIf you have an older user-specific copy, back it up below to activate the newly installed version.", @"Installer instructions")];
        instructions.textColor = NSColor.secondaryLabelColor;
        NSString *userHome = NSHomeDirectoryForUser(NSUserName()) ?: NSHomeDirectory();
        self.userPanesDirectory = [NSURL fileURLWithPath:[userHome stringByAppendingPathComponent:@"Library/PreferencePanes"] isDirectory:YES];
        [self refreshExistingUserPane];
        self.migrationNotice = [NSTextField wrappingLabelWithString:@""];
        self.backupButton = [NSButton buttonWithTitle:NSLocalizedString(@"Back Up Existing User Copy", @"Installer migration button") target:self action:@selector(backUpUserCopy:)];
        self.backupButton.accessibilityIdentifier = @"backUpExistingPane";
        NSString *version = bundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"";
        NSString *copyright = bundle.infoDictionary[@"NSHumanReadableCopyright"] ?: @"© 2026 CountriesXL.";
        NSTextField *footer = [NSTextField wrappingLabelWithString:[NSString stringWithFormat:@"Program and Features %@ • Development Beta\n%@", version, copyright]];
        footer.font = [NSFont systemFontOfSize:11];
        footer.textColor = NSColor.secondaryLabelColor;
        NSStackView *stack = [NSStackView stackViewWithViews:@[brand, heading, description, betaCard, features, instructions, self.migrationNotice, self.backupButton, footer]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.alignment = NSLayoutAttributeLeading;
        stack.spacing = 18;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:view.bounds];
        scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        scroll.hasVerticalScroller = YES;
        scroll.autohidesScrollers = YES;
        scroll.drawsBackground = NO;
        PFInstallerDocumentView *document = [[PFInstallerDocumentView alloc] init];
        document.translatesAutoresizingMaskIntoConstraints = NO;
        scroll.documentView = document;
        [document addSubview:stack];
        [view addSubview:scroll];
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:20],
            [stack.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-20],
            [stack.topAnchor constraintEqualToAnchor:document.topAnchor constant:20],
            [stack.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-20],
            [document.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
            [stack.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor constant:-40],
            [brand.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [betaCard.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [self.migrationNotice.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [description.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [features.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [instructions.widthAnchor constraintEqualToAnchor:stack.widthAnchor]
        ]];
        self.contentView = view;
        [self updateMigrationNotice];
    }
    return self;
}

- (NSString *)paneIdentifierAtURL:(NSURL *)url {
    // Read fresh metadata instead of NSBundle's cache when checking a copy
    // that can be replaced while Installer remains open.
    NSURL *infoURL = [url URLByAppendingPathComponent:@"Contents/Info.plist"];
    id identifier = [NSDictionary dictionaryWithContentsOfURL:infoURL error:nil][@"CFBundleIdentifier"];
    return [identifier isKindOfClass:NSString.class] ? identifier : nil;
}

- (void)refreshExistingUserPane {
    NSString *identifier = [NSBundle bundleForClass:PFInstallerPane.class].infoDictionary[@"ManagedPreferencePaneIdentifier"];
    self.existingUserPane = nil;
    self.migrationScanError = nil;
    if (![identifier isKindOfClass:NSString.class] || identifier.length == 0) { return; }
    NSError *scanError = nil;
    NSArray<NSURL *> *entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:self.userPanesDirectory includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:&scanError];
    BOOL missingDirectory = ([scanError.domain isEqualToString:NSCocoaErrorDomain] &&
        (scanError.code == NSFileReadNoSuchFileError || scanError.code == NSFileNoSuchFileError)) ||
        ([scanError.domain isEqualToString:NSPOSIXErrorDomain] && scanError.code == ENOENT);
    if (scanError && !missingDirectory) { self.migrationScanError = scanError; }
    // Match the installed product, not a particular filename. Multiple old copies
    // are backed up one at a time with the user's consent.
    for (NSURL *entry in entries) {
        if (![entry.pathExtension.lowercaseString isEqualToString:@"prefpane"]) { continue; }
        id candidate = [self paneIdentifierAtURL:entry];
        if ([candidate isKindOfClass:NSString.class] && [candidate isEqualToString:identifier]) {
            self.existingUserPane = entry;
            return;
        }
    }
}

- (BOOL)hasExistingUserCopy {
    return self.existingUserPane && [NSFileManager.defaultManager fileExistsAtPath:self.existingUserPane.path];
}

- (BOOL)installationSucceeded {
    InstallerState *state = self.section.installerState;
    return state.installStarted && state.installSucceeded;
}

- (void)updateMigrationNotice {
    BOOL succeeded = [self installationSucceeded];
    BOOL exists = [self hasExistingUserCopy];
    NSString *notice = @"";
    if (!succeeded) {
        notice = NSLocalizedString(@"Installation has not completed successfully. Your existing user copy has not been changed.", @"Incomplete installation");
    } else if (self.migrationScanError) {
        notice = [NSString stringWithFormat:@"%@\n\n%@", NSLocalizedString(@"Could not check user-specific preference panes. You can continue. If the new version does not appear, check your user Library/PreferencePanes folder for an older copy.", @"Migration discovery failure"), self.migrationScanError.localizedDescription];
    } else if (exists) {
        notice = NSLocalizedString(@"An existing user-specific copy may hide the new version. You can back it up below, or continue and manage the old copy later. The backup remains in your Application Support folder.", @"Existing preference pane warning");
    }
    self.migrationNotice.stringValue = notice;
    self.migrationNotice.hidden = notice.length == 0;
    self.backupButton.hidden = !succeeded || !exists;
}

- (void)backUpUserCopy:(id)sender {
    if (![self installationSucceeded]) { return; }
    // Revalidate the selected copy: it may have disappeared or been replaced
    // while the user was reviewing this pane. Never move an unrelated product.
    NSString *identifier = [NSBundle bundleForClass:PFInstallerPane.class].infoDictionary[@"ManagedPreferencePaneIdentifier"];
    id candidate = self.existingUserPane ? [self paneIdentifierAtURL:self.existingUserPane] : nil;
    if (![self hasExistingUserCopy] || ![candidate isKindOfClass:NSString.class] || ![candidate isEqual:identifier]) {
        [self refreshExistingUserPane];
        [self updateMigrationNotice];
        return;
    }
    NSError *error = nil;
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *backups = self.backupRootURL;
    if (!backups) {
        NSURL *support = [manager URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:&error];
        backups = [support URLByAppendingPathComponent:@"Program and Features/Backups" isDirectory:YES];
    }
    if (backups && [manager createDirectoryAtURL:backups withIntermediateDirectories:YES attributes:nil error:&error]) {
        NSURL *destination = [backups URLByAppendingPathComponent:[NSString stringWithFormat:@"Program and Features-%@.prefPane", NSUUID.UUID.UUIDString]];
        // Runs as the logged-in user. No privileged package script touches user files.
        if ([manager moveItemAtURL:self.existingUserPane toURL:destination error:&error]) {
            [self refreshExistingUserPane];
            [self updateMigrationNotice];
            return;
        }
    }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = NSLocalizedString(@"Could not back up the existing pane", @"Backup failure");
    alert.informativeText = error.localizedDescription ?: NSLocalizedString(@"Move the old copy out of your user PreferencePanes folder, then continue.", @"Backup fallback");
    if (self.contentView.window) {
        [alert beginSheetModalForWindow:self.contentView.window completionHandler:nil];
    }
}

- (void)willEnterPane:(InstallerSectionDirection)direction {
    [super willEnterPane:direction];
    [self refreshExistingUserPane];
    [self updateMigrationNotice];
}

- (BOOL)shouldExitPane:(InstallerSectionDirection)direction {
    // Migration is optional. A failed backup must not trap the user after a
    // successful system installation, or require moving files to finish.
    [self refreshExistingUserPane];
    [self updateMigrationNotice];
    return [super shouldExitPane:direction];
}

- (NSString *)title {
    return NSLocalizedString(@"Program and Features", @"Installer pane title");
}
@end

@interface PFInstallerSection : InstallerSection
@property (nonatomic, strong) PFInstallerPane *managementPane;
@end

@implementation PFInstallerSection
- (NSString *)title {
    return NSLocalizedString(@"App management", @"Installer sidebar title");
}

- (InstallerPane *)firstPane {
    if (!self.managementPane) {
        self.managementPane = [[PFInstallerPane alloc] initWithSection:self];
    }
    return self.managementPane;
}
@end
