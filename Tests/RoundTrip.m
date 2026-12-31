#import "SevenZip.h"
void checkEngine(NSString *dir);
void checkSettings(ArchiveController *dialog, NSString *base);
@interface FileController (Testing)
- (BOOL)copyParts:(NSString *)base bytes:(uint64_t)size error:(NSString **)failure;
@end
#define CHECK(x) do { if (!(x)) { NSLog(@"Failure %s",#x); exit(1); } } while(0)
void waitFor(id owner, NSString *key) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:8];
    while ([owner valueForKey:key] && [end timeIntervalSinceNow]>0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK(![owner valueForKey:key]);
}
static void render(NSWindowController *controller, NSString *name) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.4]];
    NSView *view = [[controller window] contentView];
    if ([name hasPrefix:@"preferences-"] || [name hasPrefix:@"manager"]) view = view.superview;
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    NSSize size = [view bounds].size;
    NSBitmapImageRep *canvas = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size.width pixelsHigh:size.height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:canvas]];
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill([view bounds]);
    [rep drawInRect:[view bounds] fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png = [canvas representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    CHECK([png writeToFile:[@".build/" stringByAppendingString:name] atomically:YES]);
}

static NSURL *opened;
@interface TestManager : FileController
@end
@implementation TestManager
- (void)openTemporaryURL:(NSURL *)url { opened = [url copy]; }
@end

int main() {
 @autoreleasepool {
    [NSApplication sharedApplication];
    NSString *langDir = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"7-Zip/Lang"];
    NSArray *catalogs = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:langDir error:NULL];
    CHECK([catalogs count] == 93);
    for (NSString *name in catalogs) {
        @autoreleasepool {
            NSDictionary *catalog = SevenCatalog(name);
            if (!catalog) NSLog(@"Invalid catalog %@",name);
            CHECK([[catalog objectForKey:@0] isEqual:@"7-Zip"]);
        }
    }
    CHECK([[[SevenCatalog(@"zh-cn.txt") objectForKey:@401] description] isEqual:@"确定"]);
    NSLog(@"All 93 upstream language catalogs passed");

    FileController *f = [[TestManager alloc] initWithWindowNibName:@"7zFM"];
    [NSApp setDelegate:f];
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"RealIcons":@YES}];
    [f showWindow:nil];
    NSToolbar *toolbar = f.window.toolbar;
    CHECK(f.window.toolbarStyle == NSWindowToolbarStyleUnified);
    CHECK([toolbar.items.firstObject.itemIdentifier isEqual:NSToolbarFlexibleSpaceItemIdentifier]);
    CHECK(toolbar.items.count == 9);
    for (NSToolbarItem *button in toolbar.items) {
        if (!button.image) continue;
        CHECK(button.target == f && button.action);
        NSBitmapImageRep *bitmap = (NSBitmapImageRep *)[[[button image] representations] firstObject];
        CHECK(bitmap && [bitmap pixelsWide]==48);
        NSUInteger opaque = 0;
        for (NSInteger i=0; i<48*36; i++) if ([bitmap bitmapData][i*4+3]) opaque++;
        CHECK(opaque && opaque<48*36);
    }
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    [prefs setObject:@"zh-cn.txt" forKey:@"SevenLanguage"];
    LoadLanguage();
    [f localize];
    CHECK([f.window.toolbar.items[1].label isEqual:L7(7200)] && ![L7(7200) isEqual:@"Add"]);
    CHECK([L7(401) isEqual:@"确定"]);
    render(f,@"manager-zh.png");
    [prefs setObject:@"en.ttt" forKey:@"SevenLanguage"];
    LoadLanguage();
    [f localize];
    CHECK([L7(7200) isEqual:@"Add"]);
    [prefs removeObjectForKey:@"SevenLanguage"];
    NSLog(@"Toolbar transparency and language switching passed");
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    [[NSFileManager defaultManager] createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"sample" writeToFile:[base stringByAppendingPathComponent:@"example.txt"] atomically:YES encoding:4 error:NULL];
    [[f valueForKey:@"address"] setStringValue:base];
    [f navigate:nil];
    NSTableView *table=[f valueForKey:@"table"];
    CHECK([table superview] && [table numberOfRows]==1);
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    render(f,@"manager.png");
    [prefs setObject:@"zh-cn.txt" forKey:@"SevenLanguage"];
    LoadLanguage();
    [f addItem:nil];
    ArchiveController *localized = [f valueForKey:@"dialog"];
    CHECK([[[localized window] title] isEqual:L7(4000)]);
    render(localized,@"add-zh.png");
    [localized cancel:nil];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    [prefs setObject:@"en.ttt" forKey:@"SevenLanguage"];
    LoadLanguage();
    [prefs removeObjectForKey:@"SevenLanguage"];
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [f addItem:nil];
    ArchiveController *d = [f valueForKey:@"dialog"];
    CHECK([[[d valueForKey:@"format"] titleOfSelectedItem] isEqual:@"7z"]);
    CHECK([[d valueForKey:@"output"] documentView]);
    render(d,@"add.png");
    checkSettings(d,base);
    NSButton *toggle = [d valueForKey:@"showKey"];
    [[d valueForKey:@"password"] setStringValue:@"sample"];
    [toggle performClick:nil];
    CHECK([[[d valueForKey:@"password"] stringValue] isEqual:@"sample"]);
    [toggle performClick:nil];
    CHECK([[[d valueForKey:@"password"] cell] isKindOfClass:[NSSecureTextFieldCell class]]);
    [[d valueForKey:@"password"] setStringValue:@""];
    [d start:nil];
    waitFor(d,@"job");
    NSProgressIndicator *bar = [d valueForKey:@"meter"];
    CHECK(!bar.indeterminate && bar.doubleValue == 100 && bar.maxValue == 100);
    NSString *archivePath = [base stringByAppendingPathComponent:@"example.7z"];
    unsigned long long packedSize = [[[NSFileManager defaultManager] attributesOfItemAtPath:archivePath error:NULL] fileSize];
    CHECK(packedSize > 0);
    CHECK([[[d valueForKey:@"inputSize"] toolTip] longLongValue] == 6);
    CHECK([[[d valueForKey:@"outputSize"] toolTip] longLongValue] == packedSize);
    NSString *expectedRatio = [NSString localizedStringWithFormat:@"%.1f%%",100.0 * packedSize / 6];
    CHECK([[[d valueForKey:@"ratio"] stringValue] isEqual:expectedRatio]);
    NSString *originalSize = [[d valueForKey:@"inputSize"] stringValue];
    NSString *compressedSize = [[d valueForKey:@"outputSize"] stringValue];
    render(d,@"progress.png");
    [d cancel:nil];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    CHECK([table numberOfRows]==2);
    NSMenu *types = [table.menu itemAtIndex:1].submenu;
    CHECK([[types.itemArray valueForKey:@"title"] isEqual:[FileController openTypes]]);
    for (NSString *type in @[@"*", @"7z"]) {
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        NSMenuItem *choice = [types itemWithTitle:type];
        CHECK([NSApp sendAction:choice.action to:choice.target from:choice]);
        waitFor(f,@"listing");
        CHECK([[f valueForKey:@"openType"] isEqual:type] && table.numberOfRows == 1);
        [f up:nil];
        CHECK(![f valueForKey:@"openType"]);
    }
    NSString *embedded = [base stringByAppendingPathComponent:@"embedded.bin"];
    NSMutableData *container = [NSMutableData dataWithLength:128];
    NSData *original = [NSData dataWithContentsOfFile:archivePath];
    [container appendData:original];
    CHECK([container writeToFile:embedded atomically:YES]);
    for (NSString *type in @[@"#", @"#:e"]) {
        [f refresh:nil];
        NSInteger index = [[[f valueForKey:@"rows"] valueForKey:@"Path"] indexOfObject:embedded];
        CHECK(index != NSNotFound);
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
        [f openWithType:[types itemWithTitle:type]];
        waitFor(f,@"listing");
        CHECK([f valueForKey:@"archive"] && table.numberOfRows == 2);
        [f refresh:nil];
        waitFor(f,@"listing");
        CHECK([[f valueForKey:@"openType"] isEqual:type] && table.numberOfRows == 2);
        if ([type isEqual:@"#:e"]) {
            NSString *member = nil;
            for (NSDictionary *entry in [f valueForKey:@"entries"])
                if ([entry[@"Path"] hasSuffix:@".7z"]) member = entry[@"Path"];
            CHECK(member);
            [f openMember:member];
            waitFor([f valueForKey:@"dialog"],@"job");
            CHECK(opened && [[NSData dataWithContentsOfURL:opened] isEqual:original]);
            [[NSFileManager defaultManager] removeItemAtURL:opened.URLByDeletingLastPathComponent error:NULL];
            [opened release];
            opened = nil;
        }
        [f up:nil];
    }
    CHECK([[NSFileManager defaultManager] removeItemAtPath:embedded error:NULL]);
    NSLog(@"Advanced open, parser refresh and embedded extraction passed");
    // Populate and open in separate event pools, as a double-click or Return would.
    @autoreleasepool {
        [f refresh:nil];
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    }
    [f openSelected:nil];
    waitFor(f,@"listing");
    CHECK([[f valueForKey:@"archive"] isEqual:[base stringByAppendingPathComponent:@"example.7z"]]);
    CHECK([table numberOfRows]==1);
    [f up:nil];
    [[f valueForKey:@"address"] setStringValue:[base stringByAppendingPathComponent:@"example.7z"]];
    [f navigate:nil];
    waitFor(f,@"listing");
    CHECK([table numberOfRows]==1 && [f valueForKey:@"archive"]);
    [f testItem:nil];
    d=[f valueForKey:@"dialog"];
    waitFor(d,@"job");
    CHECK([[[[d valueForKey:@"output"] documentView] string] hasPrefix:L7(3001)]);
    [d cancel:nil];
    waitFor(f,@"listing");
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    [f extractItem:nil];
    d=[f valueForKey:@"dialog"];
    render(d,@"extract.png");
    [d start:nil];
    waitFor(d,@"job");
    CHECK([[[d valueForKey:@"inputSize"] stringValue] isEqual:compressedSize]);
    CHECK([[[d valueForKey:@"outputSize"] stringValue] isEqual:originalSize]);
    render(d,@"progress-extract.png");
    CHECK([[[d valueForKey:@"outputSize"] toolTip] longLongValue] == 6);
    CHECK([[[d valueForKey:@"inputSize"] toolTip] longLongValue] == packedSize);
    CHECK([[[d valueForKey:@"ratio"] stringValue] isEqual:expectedRatio]);
    CHECK([[NSString stringWithContentsOfFile:[base stringByAppendingPathComponent:@"example/example.txt"] encoding:4 error:NULL] isEqual:@"sample"]);
    [d cancel:nil];
    waitFor(f,@"listing");
    [f up:nil];
    [f up:nil];
    checkEngine(base);
    NSString *zip = [base stringByAppendingPathComponent:@"formats.zip"];
    CHECK([f application:NSApp openFile:zip]);
    waitFor(f,@"listing");
    CHECK([[f valueForKey:@"archive"] isEqual:zip] && [table numberOfRows]==1);
    [prefs registerDefaults:@{@"DirectOpen":@YES}];
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [f openSelected:nil];
    waitFor([f valueForKey:@"dialog"],@"job");
    CHECK(opened && [[NSString stringWithContentsOfURL:opened encoding:4 error:NULL] isEqual:@"sample"]);
    [[NSFileManager defaultManager] removeItemAtURL:opened.URLByDeletingLastPathComponent error:NULL];
    [opened release];
    [f up:nil];
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    [board writeObjects:@[[NSURL fileURLWithPath:zip]]];
    NSString *serviceError = nil;
    [f finderAction:board userData:@"open" error:&serviceError];
    waitFor(f,@"listing");
    CHECK(!serviceError && [[f valueForKey:@"archive"] isEqual:zip]);
    [board releaseGlobally];
    [f up:nil];
    [f options:nil];
    BOOL checkedPreferences = NO;
    for (NSWindow *w in NSApp.windows) if ([w.toolbar.identifier isEqual:@"SevenZipPreferences"]) {
        CHECK(w.toolbar.items.count == 4);
        NSButton *grid = [w.windowController valueForKey:@"grid"];
        BOOL originalGrid = grid.state;
        [grid performClick:nil];
        CHECK([prefs boolForKey:@"ShowGrid"] != originalGrid);
        CHECK((table.gridStyleMask != NSTableViewGridNone) != originalGrid);
        for (NSToolbarItem *item in w.toolbar.items) {
            CHECK(item.image && [NSApp sendAction:item.action to:item.target from:item]);
            CHECK([w.title isEqual:item.label] && [w.toolbar.selectedItemIdentifier isEqual:item.itemIdentifier]);
            NSUInteger visible = 0;
            for (NSString *key in @[@"generalPane",@"appearancePane",@"tempPane",@"finderPane"])
                if (![[w.windowController valueForKey:key] isHidden]) visible++;
            CHECK(visible == 1);
            render(w.windowController,[NSString stringWithFormat:@"preferences-%@.png",item.itemIdentifier]);
        }
        CHECK(grid.state != originalGrid);
        [w close];
        [f options:nil];
        CHECK(grid.state != originalGrid);
        [grid performClick:nil];
        [w close];
        CHECK([prefs boolForKey:@"ShowGrid"] == originalGrid);
        checkedPreferences = YES;
    }
    CHECK(checkedPreferences);
    NSLog(@"File list, address bar and Finder archive opening passed");
    NSString *part = [base stringByAppendingPathComponent:@"parts"];
    [@"abcdefg" writeToFile:part atomically:YES encoding:4 error:NULL];
    NSString *error = nil;
    CHECK([f copyParts:part bytes:3 error:&error]);
    CHECK(![f copyParts:part bytes:0 error:&error]);
    CHECK([[NSFileManager defaultManager] removeItemAtPath:part error:NULL]);
    CHECK([f copyParts:part bytes:0 error:&error]);
    CHECK([[NSString stringWithContentsOfFile:part encoding:4 error:NULL] isEqual:@"abcdefg"]);
    [[NSFileManager defaultManager] removeItemAtPath:base error:NULL];
    NSLog(@"Round trip passed");
 }
 return 0;
}
