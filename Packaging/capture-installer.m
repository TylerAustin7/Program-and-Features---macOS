#import <Cocoa/Cocoa.h>
#import <InstallerPlugins/InstallerPlugins.h>

// Capture the actual plug-in content in a host without installing any payload.
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) { return 2; }
        [NSApplication sharedApplication];
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 3; }
        InstallerSection *section = [[bundle.principalClass alloc] init];
        [section willLoadMainNib];
        [section didLoadMainNib];
        InstallerPane *pane = section.firstPane;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 920)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.contentView = pane.contentView;
        [pane.contentView layoutSubtreeIfNeeded];
        NSBitmapImageRep *bitmap = [pane.contentView bitmapImageRepForCachingDisplayInRect:pane.contentView.bounds];
        [pane.contentView cacheDisplayInRect:pane.contentView.bounds toBitmapImageRep:bitmap];
        NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if (![png writeToFile:@(argv[2]) atomically:YES]) { return 4; }
    }
    return 0;
}
