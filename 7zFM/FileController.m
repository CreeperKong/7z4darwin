#import "SevenZip.h"

@implementation FileList
@end

@interface FileTable : NSTableView
@end
@implementation FileTable
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSInteger row = [self rowAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
    if (row < 0) [self deselectAll:self];
    else if (![self isRowSelected:row]) [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    return [super menuForEvent:event];
}

- (void)keyDown:(NSEvent *)event {
    NSString *chars = [event charactersIgnoringModifiers];
    if (![chars length] || ([event modifierFlags] & NSEventModifierFlagCommand)) { [super keyDown:event]; return; }
    SEL command = NULL;
    switch ([chars characterAtIndex:0]) {
        case NSF2FunctionKey: command = @selector(renameItem:); break;
        case NSF3FunctionKey: command = @selector(viewFile:); break;
        case NSF4FunctionKey: command = @selector(editFile:); break;
        case NSF5FunctionKey: command = @selector(copyItem:); break;
        case NSF6FunctionKey: command = @selector(moveItem:); break;
        case NSF7FunctionKey: command = @selector(newFolder:); break;
        case NSF9FunctionKey: command = @selector(twoPanels:); break;
        case NSDeleteFunctionKey: command = @selector(deleteItem:); break;
        case NSDeleteCharacter: command = @selector(up:); break;
        case NSCarriageReturnCharacter: command = ([event modifierFlags] & NSEventModifierFlagShift) ?
            @selector(openOutside:) : @selector(openSelected:); break;
        case '+': command = @selector(selectPattern:); break;
        case '-': command = @selector(deselectPattern:); break;
        case '*': command = @selector(invertSelection:); break;
        case '\\': command = @selector(rootFolder:); break;
    }
    if (command) [NSApp sendAction:command to:[self target] from:nil];
    else [super keyDown:event];
}
@end

@implementation FileController
// The native toolbar bitmaps use magenta as a transparency key (App.cpp).
static NSImage *toolbarImage(NSString *name, BOOL small) {
    NSString *file = [name stringByAppendingString:small ? @"2" : @""];
    NSString *path = [[NSBundle mainBundle] pathForResource:file ofType:@"bmp" inDirectory:@"7-Zip"];
    // Both sets are bottom-up 4-bit indexed DIBs with 16 BGRA palette entries.
    NSData *data = [NSData dataWithContentsOfFile:path];
    const unsigned char *bytes = [data bytes];
    NSInteger w = small ? 24 : 48, h = small ? 24 : 36;
    if ([data length] != 118 + w*h/2 || bytes[28] != 4) return nil;
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:w*4 bitsPerPixel:32] autorelease];
    for (NSInteger y=0; y<h; ++y) for (NSInteger x=0; x<w; ++x) {
        unsigned pair = bytes[118+(h-1-y)*w/2+x/2];
        const unsigned char *rgb = bytes+54+4*((x&1) ? pair&15 : pair>>4);
        unsigned char *pixel = [bitmap bitmapData]+4*(y*w+x);
        if (rgb[0]==255 && !rgb[1] && rgb[2]==255) memset(pixel,0,4);
        else { pixel[0]=rgb[2]; pixel[1]=rgb[1]; pixel[2]=rgb[0]; pixel[3]=255; }
    }
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(w,h)] autorelease];
    [image addRepresentation:bitmap];
    return image;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableArray *items = [NSMutableArray arrayWithObject:NSToolbarFlexibleSpaceItemIdentifier];
    if (![prefs boolForKey:@"HideArchive"]) [items addObjectsFromArray:@[@"Add",@"Extract",@"Test"]];
    if (![prefs boolForKey:@"HideStandard"]) {
        if (items.count > 1) [items addObject:NSToolbarSpaceItemIdentifier];
        [items addObjectsFromArray:@[@"Copy",@"Move",@"Delete",@"Info"]];
    }
    return items;
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)name
    willBeInsertedIntoToolbar:(BOOL)insert {
    NSArray *names = @[@"Add",@"Extract",@"Test",@"Copy",@"Move",@"Delete",@"Info"];
    NSUInteger index = [names indexOfObject:name];
    if (index == NSNotFound) return nil;
    SEL actions[] = {@selector(addItem:), @selector(extractItem:), @selector(testItem:),
        @selector(copyItem:), @selector(moveItem:), @selector(deleteItem:), @selector(infoItem:)};
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:name] autorelease];
    item.label = L7(7200+(unsigned)index);
    item.toolTip = item.label;
    item.target = self;
    item.action = actions[index];
    item.autovalidates = NO;
    item.bordered = YES;
    BOOL small = [NSUserDefaults.standardUserDefaults boolForKey:@"SmallButtons"];
    NSImage *icon = toolbarImage(name,small);
    icon.size = small ? NSMakeSize(16,16) : NSMakeSize(28,21);
    item.image = icon;
    return item;
}

- (void)layoutToolbar {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    self.window.toolbarStyle = NSWindowToolbarStyleUnified;
    if ([prefs boolForKey:@"HideArchive"] && [prefs boolForKey:@"HideStandard"]) {
        self.window.toolbar = nil;
        return;
    }
    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"SevenZipManager"] autorelease];
    toolbar.delegate = self;
    toolbar.displayMode = [prefs boolForKey:@"IconsOnly"] ? NSToolbarDisplayModeIconOnly : NSToolbarDisplayModeIconAndLabel;
    self.window.toolbar = toolbar;
    [self updateSelection];
}

- (void)toolbarOption:(NSMenuItem *)sender {
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSString *key = [sender representedObject];
    [prefs setBool:![prefs boolForKey:key] forKey:key];
    [sender setState:![prefs boolForKey:key]];
    [self layoutToolbar];
}

- (void)installContextMenu {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"File"] autorelease];
    for (NSArray *option in @[@[@"Open Inside",@"openSelected:"],@[@"Open Outside",@"openOutside:"],
          @[@"Add to Archive…",@"addItem:"],@[@"Extract…",@"extractItem:"],@[@"Test",@"testItem:"],
          @[@"Rename…",@"renameItem:"],@[@"Copy To…",@"copyItem:"],@[@"Move To…",@"moveItem:"],
          @[@"Delete…",@"deleteItem:"],@[@"Properties",@"infoItem:"]]) {
        NSMenuItem *item = [menu addItemWithTitle:[option firstObject] action:NSSelectorFromString([option lastObject]) keyEquivalent:@""];
        [item setTarget:self];
    }
    [menu insertItem:[FileController openTypesMenuForTarget:self] atIndex:1];
    TranslateMenu(menu);
    [table setMenu:menu];
}


- (void)localize {
    [self layoutToolbar];
    [self installContextMenu];
    for (NSTableColumn *column in [table tableColumns])
        [[column headerCell] setStringValue:T7([column identifier])];
    for (NSView *view in [[[self window] contentView] subviews])
        if ([view isKindOfClass:[NSButton class]] && [(NSButton *)view action]==@selector(refresh:))
            [(NSButton *)view setTitle:L7(737)];
    [self updateSelection];
}

- (void)dealloc {
    [lastChange release];
    [sortKey release];
    [openType release];
    [archivePassword release];
    [otherPanel release];
    [folder release];
    [archive release];
    [prefix release];
    [rows release];
    [entries release];
    [listing release];
    [dialog release];
    [super dealloc];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [[self window] center];
    [self showWindow:self];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)path {
    if (![path isAbsolutePath]) return NO;
    [self receivePaths:@[path] action:@"open"];
    return YES;
}

- (void)application:(NSApplication *)app openURLs:(NSArray *)urls {
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in urls) if ([url isFileURL]) [paths addObject:[url path]];
    [self receivePaths:paths action:@"open"];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }

- (void)windowDidLoad {
    [super windowDidLoad];
    [[self window] setContentMinSize:NSMakeSize(600, 300)];
    NSUInteger i;
    [address setBezeled:NO];
    [address setBordered:YES];
    [address setDrawsBackground:YES];
    [address setBackgroundColor:[NSColor textBackgroundColor]];
    rows = [[NSMutableArray alloc] init];
    entries = [[NSMutableArray alloc] init];
    [files setHasVerticalScroller:YES];
    [files setHasHorizontalScroller:YES];
    [files setBorderType:NSBezelBorder];
    table = [[[FileTable alloc] initWithFrame:[[files contentView] bounds]] autorelease];
    NSArray *widths = @[@350, @115, @110, @182, @98];
    i = 0;
    for (NSString *name in @[@"Name", @"Size", @"Packed", @"Modified", @"Attributes"]) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:name] autorelease];
        [[column headerCell] setStringValue:name];
        [column setWidth:[[widths objectAtIndex:i++] doubleValue]];
        if ([name isEqual:@"Size"] || [name isEqual:@"Packed"]) [[column dataCell] setAlignment:NSTextAlignmentRight];
        [column setEditable:NO];
        [table addTableColumn:column];
    }
    [table setRowHeight:21];
    [table setAllowsMultipleSelection:YES];
    [table registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    [table setDataSource:self];
    [table setDelegate:self];
    [table setTarget:self];
    [table setDoubleAction:@selector(openRow:)];
    [files setDocumentView:table];
    [self localize];
    [[self window] setInitialFirstResponder:table];
    [self applyViewOptions];
    showHidden = [[NSUserDefaults standardUserDefaults] boolForKey:@"ShowHidden"];
    [self showFolder:NSHomeDirectory()];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)view { return [rows count]; }

- (id)tableView:(NSTableView *)view objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)index {
    NSDictionary *row = [rows objectAtIndex:index];
    NSString *key = [column identifier];
    if ([key isEqual:@"Name"] && ([table rowHeight]>21 || [[NSUserDefaults standardUserDefaults] boolForKey:@"RealIcons"])) {
        NSString *path = [row objectForKey:@"Path"];
        NSImage *icon = archive ? [NSImage imageNamed:[[row objectForKey:@"Directory"] boolValue] ?
            NSImageNameFolder : NSImageNameMultipleDocuments] : [[NSWorkspace sharedWorkspace] iconForFile:path];
        NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];
        CGFloat side = [table rowHeight] > 30 ? 40 : 16;
        [attachment setImage:icon];
        [attachment setBounds:NSMakeRect(0,-3,side,side)];
        NSMutableAttributedString *value = [[[NSMutableAttributedString alloc] initWithAttributedString:
            [NSAttributedString attributedStringWithAttachment:attachment]] autorelease];
        [value appendAttributedString:[[[NSAttributedString alloc] initWithString:
            [@"  " stringByAppendingString:[row objectForKey:key]] attributes:@{
                NSForegroundColorAttributeName:[NSColor labelColor], NSFontAttributeName:[NSFont systemFontOfSize:13]}] autorelease]];
        return value;
    }
    if ([key isEqual:@"Name"] && [[row objectForKey:@"Directory"] boolValue])
        return [@"▸  " stringByAppendingString:[row objectForKey:key]];
    return [row objectForKey:key] ?: @"";
}

- (NSArray *)selected {
    NSMutableArray *result = [NSMutableArray array];
    NSIndexSet *indexes = [table selectedRowIndexes];
    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound; i = [indexes indexGreaterThanIndex:i])
        [result addObject:[[rows objectAtIndex:i] objectForKey:@"Path"]];
    return result;
}

- (void)tableViewSelectionDidChange:(NSNotification *)note { [self updateSelection]; }

- (void)updateSelection {
    NSInteger count = [table numberOfSelectedRows];
    unsigned long long bytes = 0;
    NSIndexSet *indexes = [table selectedRowIndexes];
    for (NSUInteger i = [indexes firstIndex]; i!=NSNotFound && i<[rows count]; i=[indexes indexGreaterThanIndex:i])
        bytes += [[[rows objectAtIndex:i] objectForKey:@"Size"] longLongValue];
    [status setStringValue:[NSString stringWithFormat:@"%@       |       %@       |       %@",
        [L7(3002) stringByReplacingOccurrencesOfString:@"{0}" withString:[NSString stringWithFormat:@"%ld / %lu",(long)count,(unsigned long)[rows count]]], [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile], archive ?: folder ?: @""]];
    for (NSToolbarItem *item in self.window.toolbar.items) {
        SEL action = item.action;
        if (!action) continue;
        BOOL enabled = YES;
        if (action == @selector(moveItem:)) enabled = !archive && count > 0;
        if (action == @selector(deleteItem:) || action == @selector(copyItem:)) enabled = count > 0;
        if (action == @selector(infoItem:)) enabled = count == 1;
        item.enabled = !listing && enabled;
    }
}

- (void)displayRows {
    NSString *key = sortKey ?: @"Name";
    BOOL descending = reverse;
    if (![key isEqual:@"Unsorted"]) [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult dir = [[b objectForKey:@"Directory"] compare:[a objectForKey:@"Directory"]];
        if (dir!=NSOrderedSame) return dir;
        NSString *va = [[a objectForKey:key] description] ?: @"", *vb = [[b objectForKey:key] description] ?: @"";
        if ([key isEqual:@"Type"]) {
            va = [[a objectForKey:@"Name"] pathExtension];
            vb = [[b objectForKey:@"Name"] pathExtension];
        }
        NSComparisonResult result = [va localizedStandardCompare:vb];
        return descending ? -result : result;
    }];
    [table deselectAll:nil];
    [table reloadData];
    [table scrollPoint:NSZeroPoint];
    [self updateSelection];
}

- (void)showFolder:(NSString *)path {
    if (listing) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSArray *names = [fm contentsOfDirectoryAtPath:path error:&error];
    if (!names) { [self presentError:error]; return; }
    [path retain];
    [folder release];
    folder = path;
    [self remember:folder key:@"Folder History"];
    [archivePassword release];
    archivePassword = nil;
    [openType release];
    openType = nil;
    [archive release];
    archive = nil;
    [entries removeAllObjects];
    [address setStringValue:folder];
    [rows removeAllObjects];
    NSDateFormatter *date = [[[NSDateFormatter alloc] init] autorelease];
    [date setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    for (NSString *name in names) {
        if (!showHidden && [name hasPrefix:@"."]) continue;
        NSString *full = [folder stringByAppendingPathComponent:name];
        NSDictionary *attributes = [fm attributesOfItemAtPath:full error:NULL];
        BOOL dir = [[attributes fileType] isEqual:NSFileTypeDirectory];
        [rows addObject:@{@"Name":name, @"Path":full, @"Directory":@(dir),
            @"Size":dir ? @"" : @([attributes fileSize]), @"Attributes":dir ? @"D" : @"",
            @"Modified":[date stringFromDate:[attributes fileModificationDate]] ?: @""}];
    }
    [self displayRows];
}

- (void)showPrefix:(NSString *)path {
    [path retain];
    [prefix release];
    prefix = path;
    [address setStringValue:[archive stringByAppendingPathComponent:prefix]];
    [rows removeAllObjects];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *item in entries) {
        NSString *full = [item objectForKey:@"Path"];
        if ([prefix length] && ![full hasPrefix:prefix]) continue;
        NSString *rest = [full substringFromIndex:[prefix length]];
        NSString *name = flat ? rest : [[rest componentsSeparatedByString:@"/"] firstObject];
        if (![name length] || [seen containsObject:name]) continue;
        [seen addObject:name];
        BOOL implicit = ![name isEqual:rest];
        BOOL dir = implicit || [[item objectForKey:@"Attributes"] hasPrefix:@"D"] || [[item objectForKey:@"Folder"] isEqual:@"+"];
        [rows addObject:@{@"Name":name, @"Directory":@(dir), @"Path":[prefix stringByAppendingString:name],
            @"Size":dir ? @"" : [item objectForKey:@"Size"] ?: @"",
            @"Packed":dir ? @"" : [item objectForKey:@"Packed Size"] ?: @"",
            @"Modified":implicit ? @"" : [[[item objectForKey:@"Modified"] componentsSeparatedByString:@"."] firstObject] ?: @"",
            @"Attributes":dir ? @"D" : [item objectForKey:@"Attributes"] ?: @""}];
    }
    [self displayRows];
}

- (void)finished:(NSString *)text success:(BOOL)success {
    ArchiveJob *completed = [listing autorelease];
    listing = nil;
    if (!success) {
        if (completed.result == SZPassword) {
            NSString *key = [self prompt:@"Archive password" value:@"" secret:YES];
            if ([key length]) {
                [archivePassword release];
                archivePassword = [key copy];
                [self refresh:self];
                return;
            }
        }
        [self showFolder:folder];
        [status setStringValue:[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
        return;
    }
    [entries setArray:completed.items];
    [self showPrefix:prefix];
}

// Keep the order used by kOpenTypes in UI/Explorer/ContextMenu.cpp.
+ (NSArray *)openTypes {
    return @[@"*", @"#", @"#:e", @"7z", @"zip", @"cab", @"rar"];
}

+ (NSMenuItem *)openTypesMenuForTarget:(FileController *)target {
    NSMenuItem *root = [[[NSMenuItem alloc] initWithTitle:@"Open archive" action:NULL keyEquivalent:@""] autorelease];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:root.title] autorelease];
    NSDictionary *tips = @{@"*":@"Open one archive layer", @"#":@"Find embedded archives",
        @"#:e":@"Scan every position for embedded archives. This may take longer."};
    for (NSString *type in [self openTypes]) {
        NSMenuItem *item = [menu addItemWithTitle:type action:@selector(openWithType:) keyEquivalent:@""];
        item.target = target;
        item.representedObject = type;
        item.toolTip = tips[type] ?: [NSString stringWithFormat:@"Open as %@",type];
    }
    root.submenu = menu;
    return root;
}

- (void)openWithType:(NSMenuItem *)sender {
    if (listing || self.window.attachedSheet) return;
    NSString *type = sender.representedObject;
    if (![[FileController openTypes] containsObject:type]) return;
    NSInteger index = table.selectedRow;
    if (table.numberOfSelectedRows > 1 || (index >= 0 && [rows[index][@"Directory"] boolValue])) {
        [status setStringValue:@"Select one file to open."];
        return;
    }
    if (index < 0) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        if ([panel runModal] == NSModalResponseOK) [self openPath:panel.URL.path type:type];
    } else if (archive) [self openMember:rows[index][@"Path"] type:type];
    else [self openPath:rows[index][@"Path"] type:type];
}

- (void)openPath:(NSString *)path { [self openPath:path type:nil]; }

- (void)openPath:(NSString *)path type:(NSString *)type {
    if (listing) return;
    BOOL dir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&dir]) {
        [status setStringValue:@"Path does not exist."];
        return;
    }
    if (dir) { [self showFolder:path]; return; }
    // A row may be the last owner of path. showFolder: replaces those rows.
    NSString *selectedPath = [path copy];
    NSString *parent = [selectedPath stringByDeletingLastPathComponent];
    [self showFolder:parent];
    if (![folder isEqual:parent] || archive) {
        [selectedPath release];
        return;
    }
    archive = selectedPath;
    openType = [type copy];
    [prefix release];
    prefix = [@"" copy];
    [status setStringValue:@"Reading archive…"];
    [self refresh:self];
}

- (void)openRowAtIndex:(NSInteger)index {
    if (listing || index < 0 || (NSUInteger)index >= [rows count]) return;
    NSDictionary *item = [rows objectAtIndex:index];
    NSString *path = [item objectForKey:@"Path"];
    if (!archive) [self openPath:path];
    else if ([[item objectForKey:@"Directory"] boolValue]) [self showPrefix:[path stringByAppendingString:@"/"]];
    else if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DirectOpen"]) [self openMember:path];
    else [self extractItem:self];
}

- (void)openRow:(id)sender { [self openRowAtIndex:[table clickedRow]]; }

- (void)openPanel:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories:YES];
    if ([panel runModal] == NSModalResponseOK) [self openPath:[[panel URL] path]];
}

- (IBAction)navigate:(id)sender {
    NSString *path = [[address stringValue] stringByExpandingTildeInPath];
    if (![path isAbsolutePath]) path = [folder stringByAppendingPathComponent:path];
    [self openPath:[path stringByStandardizingPath]];
}

- (IBAction)up:(id)sender {
    if (listing) return;
    if (!archive) [self showFolder:[folder stringByDeletingLastPathComponent]];
    else if (![prefix length]) [self showFolder:folder];
    else {
        NSString *parent = [prefix stringByDeletingLastPathComponent];
        [self showPrefix:[parent length] ? [parent stringByAppendingString:@"/"] : @""];
    }
}

- (IBAction)refresh:(id)sender {
    if (listing) return;
    if (!archive) [self showFolder:folder];
    else {
        listing = [[ArchiveJob operation:SZList archive:archive paths:nil] retain];
        listing.format = openType;
        listing.password = archivePassword;
        [listing run:self];
    }
}

- (void)performOperation:(NSString *)mode {
    if (listing || [[self window] attachedSheet]) return;
    if (archive && [mode isEqual:@"a"]) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setCanChooseDirectories:YES];
        [panel setAllowsMultipleSelection:YES];
        if ([panel runModal] != NSModalResponseOK) return;
        [dialog release];
        dialog = [[ArchiveController alloc] initWithWindowNibName:@"7zG"];
        [dialog present:mode paths:[[panel URLs] valueForKey:@"path"] members:@[] parent:[self window]];
        [dialog updateArchive:archive];
        return;
    }
    NSArray *paths = archive ? @[archive] : [self selected];
    if (![mode isEqual:@"a"] && [paths count] > 1) {
        [status setStringValue:@"Select one archive at a time."];
        return;
    }
    [dialog release];
    dialog = [[ArchiveController alloc] initWithWindowNibName:@"7zG"];
    dialog.openType = openType;
    if (archivePassword) [dialog setArchivePassword:archivePassword];
    [dialog present:mode paths:paths members:archive ? [self selected] : @[] parent:[self window]];
}

- (IBAction)addItem:(id)sender { [self performOperation:@"a"]; }
- (IBAction)extractItem:(id)sender { [self performOperation:@"x"]; }
- (IBAction)testItem:(id)sender { [self performOperation:@"t"]; }

- (void)transfer:(BOOL)move {
    if (archive || ![[self selected] count]) return;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseFiles:NO];
    [panel setCanChooseDirectories:YES];
    [panel setCanCreateDirectories:YES];
    FileController *primary = (FileController *)[NSApp delegate];
    FileController *peer = self == primary ? otherPanel : primary;
    if ([[peer window] isVisible] && !peer->archive && ![peer->folder isEqual:folder])
        [panel setDirectoryURL:[NSURL fileURLWithPath:peer->folder]];
    [panel setPrompt:move ? @"Move" : @"Copy"];
    if ([panel runModal] != NSModalResponseOK) return;
    for (NSString *path in [self selected]) {
        NSString *target = [[[panel URL] path] stringByAppendingPathComponent:[path lastPathComponent]];
        NSError *error = nil;
        NSFileManager *fm = [NSFileManager defaultManager];
        BOOL ok = move ? [fm moveItemAtPath:path toPath:target error:&error]
                       : [fm copyItemAtPath:path toPath:target error:&error];
        if (!ok) { [self presentError:error]; break; }
    }
    [self refresh:self];
    if ([[peer window] isVisible] && !peer->archive) [peer refresh:self];
}

- (IBAction)copyItem:(id)sender { if (archive) [self extractItem:self]; else [self transfer:NO]; }
- (IBAction)moveItem:(id)sender { [self transfer:YES]; }

- (IBAction)deleteItem:(id)sender {
    NSArray *paths = [self selected];
    if (![paths count] || listing) return;
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:archive ? @"Permanently delete selected entries from this archive?" : @"Move selected items to the Trash?"];
    [alert setInformativeText:[paths componentsJoinedByString:@"\n"]];
    [alert addButtonWithTitle:L7(402)];
    [alert addButtonWithTitle:archive ? @"Delete Entries" : @"Move to Trash"];
    if ([alert runModal] != NSAlertSecondButtonReturn) return;
    if (archive) {
        [self tool:@"Delete Entries" job:[ArchiveJob operation:SZDelete archive:archive paths:paths]];
        return;
    }
    for (NSString *path in paths) {
        NSError *error = nil;
        if (![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:NULL error:&error]) {
            [self presentError:error];
            break;
        }
    }
    [self refresh:self];
}

- (IBAction)infoItem:(id)sender {
    if ([table numberOfSelectedRows] != 1) return;
    NSDictionary *item = [rows objectAtIndex:[table selectedRow]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:[item objectForKey:@"Name"]];
    NSMutableString *details = [NSMutableString string];
    for (NSString *key in @[@"Path", @"Size", @"Packed", @"Modified", @"Attributes"]) {
        id value = [item objectForKey:key];
        if ([[value description] length]) [details appendFormat:@"%@: %@\n", key, value];
    }
    [alert setInformativeText:details];
    [alert runModal];
}
- (void)tool:(NSString *)title job:(ArchiveJob *)request {
    if (listing || [[self window] attachedSheet]) return;
    [dialog release];
    dialog = [[ArchiveController alloc] initWithWindowNibName:@"7zG"];
    if (request.operation == SZDelete || request.operation == SZRename) request.format = openType;
    request.password = archivePassword;
    [dialog runTool:title job:request parent:[self window]];
}

- (void)benchmark:(id)sender { [self tool:@"Benchmark" job:[ArchiveJob operation:SZBenchmark archive:nil paths:nil]]; }
- (void)formats:(id)sender { [self tool:@"Formats and Codecs" job:[ArchiveJob operation:SZFormats archive:nil paths:nil]]; }
- (void)documentation:(id)sender {
    NSString *path = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"7-Zip/readme.txt"];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path]];
}

- (void)hashFiles:(NSMenuItem *)sender {
    NSArray *paths = archive ? @[archive] : [self selected];
    if (![paths count]) { [status setStringValue:@"Select files to calculate checksums."]; return; }
    NSString *algorithm = [[sender title] isEqual:@"All"] ? @"*" : [sender title];
    ArchiveJob *request = [ArchiveJob operation:SZHash archive:nil paths:paths];
    request.algorithm = algorithm;
    [self tool:@"Checksums" job:request];
}

- (void)openSelected:(id)sender { [self openRowAtIndex:[table selectedRow]]; }

- (void)openOutside:(id)sender {
    if (archive) { [self openMember:[[self selected] firstObject]]; return; }
    for (NSString *path in [self selected])
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path]];
}

- (void)viewFile:(id)sender {
    if (archive) { [self extractItem:self]; return; }
    NSString *path = [[self selected] firstObject];
    if (!path) return;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    NSError *error = nil;
    NSData *data = [handle readDataUpToLength:1024*1024 error:&error];
    [handle closeFile];
    if (!data) {
        [status setStringValue:[error localizedDescription] ?: @"Choose a readable file."];
        return;
    }
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (!text) {
        NSMutableString *hex = [NSMutableString string];
        const unsigned char *bytes = [data bytes];
        for (NSUInteger i=0; i<MIN([data length],65536); i++)
            [hex appendFormat:@"%02X%s",bytes[i],i%16==15?"\n":" "];
        text = hex;
    }
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:[path lastPathComponent]];
    [alert setInformativeText:@"Preview of up to 1 MiB of text or 64 KiB of binary data"];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,580,360)] autorelease];
    [scroll setHasVerticalScroller:YES];
    NSTextView *content = [[[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]] autorelease];
    [content setEditable:NO];
    [content setFont:[NSFont userFixedPitchFontOfSize:12]];
    [content setString:text];
    [scroll setDocumentView:content];
    [alert setAccessoryView:scroll];
    [alert runModal];
}

- (void)editFile:(id)sender {
    NSString *path = [[self selected] firstObject];
    if (archive || !path) return;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSURL *editor = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.TextEdit"];
    if (editor) [workspace openURLs:@[[NSURL fileURLWithPath:path]] withApplicationAtURL:editor
        configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

- (NSString *)prompt:(NSString *)title value:(NSString *)value secret:(BOOL)secret {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:T7(title)];
    NSTextField *field = [[[(secret ? [NSSecureTextField class] : [NSTextField class]) alloc]
                           initWithFrame:NSMakeRect(0,0,350,24)] autorelease];
    [field setStringValue:value];
    [alert setAccessoryView:field];
    [[alert window] setInitialFirstResponder:field];
    [alert addButtonWithTitle:L7(401)];
    [alert addButtonWithTitle:L7(402)];
    return [alert runModal] == NSAlertFirstButtonReturn ? [field stringValue] : nil;
}

- (NSString *)nameFor:(NSString *)title initial:(NSString *)name {
    NSString *value = [self prompt:title value:name secret:NO];
    if (![value length]) return nil;
    if ([value containsString:@"/"] || [value isEqual:@"."] || [value isEqual:@".."]) {
        [status setStringValue:@"Enter a file name without path separators."];
        return nil;
    }
    return value;
}

- (void)renameItem:(id)sender {
    if ([table numberOfSelectedRows] != 1 || listing) return;
    NSString *path = [[self selected] firstObject];
    NSString *name = [self nameFor:@"Rename" initial:[path lastPathComponent]];
    if (!name || [name isEqual:[path lastPathComponent]]) return;
    NSString *target = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
    if (archive) {
        [self tool:@"Rename in Archive" job:[ArchiveJob operation:SZRename archive:archive paths:@[path,target]]];
        return;
    }
    NSError *error = nil;
    if (![[NSFileManager defaultManager] moveItemAtPath:path toPath:target error:&error]) [self presentError:error];
    [self refresh:self];
}

- (void)create:(NSString *)kind {
    if (archive) return;
    NSString *name = [self nameFor:kind initial:@""];
    if (!name) return;
    NSString *path = [folder stringByAppendingPathComponent:name];
    NSError *error = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([kind isEqual:@"New Folder"])
        [fm createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:&error];
    else if ([kind isEqual:@"New File"])
        [[NSData data] writeToFile:path options:NSDataWritingWithoutOverwriting error:&error];
    else if ([[self selected] count] == 1)
        [fm createSymbolicLinkAtPath:path withDestinationPath:[[self selected] firstObject] error:&error];
    if (error) [self presentError:error];
    [self refresh:self];
}

- (void)newFolder:(id)sender { [self create:@"New Folder"]; }
- (void)newFile:(id)sender { [self create:@"New File"]; }
- (void)newLink:(id)sender { if ([[self selected] count] == 1) [self create:@"New Symbolic Link"]; }

- (void)compareFiles:(id)sender {
    NSArray *paths = [self selected];
    if (archive || [paths count] != 2) { [status setStringValue:@"Select two local files to compare."]; return; }
    [status setStringValue:[[NSFileManager defaultManager] contentsEqualAtPath:[paths firstObject]
        andPath:[paths lastObject]] ? @"Files are identical." : @"Files differ."];
}

- (void)clearSelection:(id)sender { [table deselectAll:self]; }
- (void)invertSelection:(id)sender {
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0,[rows count])];
    [indexes removeIndexes:[table selectedRowIndexes]];
    [table selectRowIndexes:indexes byExtendingSelection:NO];
}

- (void)match:(BOOL)type select:(BOOL)select {
    if (type && [table selectedRow] < 0) return;
    NSString *pattern = type ? [[[self selected] firstObject] pathExtension] :
        [self prompt:@"File pattern (* and ?)" value:@"*" secret:NO];
    if (!pattern) return;
    NSMutableIndexSet *indexes = [[[table selectedRowIndexes] mutableCopy] autorelease];
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"SELF LIKE[c] %@", pattern];
    NSUInteger i = 0;
    for (NSDictionary *row in rows) {
        NSString *name = [row objectForKey:@"Name"];
        if (type ? [[name pathExtension] caseInsensitiveCompare:pattern] == NSOrderedSame : [predicate evaluateWithObject:name]) {
            if (select) [indexes addIndex:i]; else [indexes removeIndex:i];
        }
        ++i;
    }
    [table selectRowIndexes:indexes byExtendingSelection:NO];
}

- (void)selectPattern:(id)sender { [self match:NO select:YES]; }
- (void)deselectPattern:(id)sender { [self match:NO select:NO]; }
- (void)selectType:(id)sender { [self match:YES select:YES]; }
- (void)deselectType:(id)sender { [self match:YES select:NO]; }

- (void)rootFolder:(id)sender { [self showFolder:@"/"]; }

- (void)remember:(NSString *)path key:(NSString *)key {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableArray *items = [NSMutableArray arrayWithArray:[defaults arrayForKey:key]];
    [items removeObject:path];
    [items insertObject:path atIndex:0];
    if ([items count]>50) [items removeLastObject];
    [defaults setObject:items forKey:key];
}

- (void)chooseFolder:(NSString *)key remove:(BOOL)remove {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *paths = [defaults arrayForKey:key];
    if (![paths count]) { [status setStringValue:@"No folders saved yet."]; return; }
    NSPopUpButton *menu = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,420,28) pullsDown:NO] autorelease];
    [menu addItemsWithTitles:paths];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:key];
    [alert setAccessoryView:menu];
    [alert addButtonWithTitle:remove ? @"Remove" : @"Open"];
    [alert addButtonWithTitle:L7(402)];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    if (remove) {
        NSMutableArray *updated = [NSMutableArray arrayWithArray:paths];
        [updated removeObject:[menu titleOfSelectedItem]];
        [defaults setObject:updated forKey:key];
    } else [self showFolder:[menu titleOfSelectedItem]];
}

- (void)folderHistory:(id)sender { [self chooseFolder:@"Folder History" remove:NO]; }
- (void)addFavorite:(id)sender { [self remember:folder key:@"Favorites"]; [status setStringValue:@"Added to Favorites."]; }
- (void)openFavorite:(id)sender { [self chooseFolder:@"Favorites" remove:NO]; }
- (void)removeFavorite:(id)sender { [self chooseFolder:@"Favorites" remove:YES]; }

- (void)toggleHidden:(id)sender {
    showHidden = !showHidden;
    [[NSUserDefaults standardUserDefaults] setBool:showHidden forKey:@"ShowHidden"];
    [sender setState:showHidden];
    [self refresh:self];
}
- (void)flatView:(id)sender {
    flat = !flat;
    [sender setState:flat];
    if (archive && !listing) [self showPrefix:@""];
}
- (void)applyViewOptions {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [table setGridStyleMask:[defaults boolForKey:@"ShowGrid"] ?
        NSTableViewSolidVerticalGridLineMask | NSTableViewSolidHorizontalGridLineMask : NSTableViewGridNone];
    BOOL oneClick = [defaults boolForKey:@"SingleClick"];
    [table setAction:oneClick ? @selector(openRow:) : NULL];
    [table setDoubleAction:oneClick ? NULL : @selector(openRow:)];
    [table reloadData];
}

- (void)options:(id)sender { ShowPreferences(); }

- (void)applyPreferences {
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    BOOL hiddenChanged = showHidden != [prefs boolForKey:@"ShowHidden"];
    showHidden = [prefs boolForKey:@"ShowHidden"];
    [self applyViewOptions];
    if (hiddenChanged && !archive) [self refresh:self];
}

- (void)autoRefresh:(id)sender {
    if (refreshTimer) {
        [refreshTimer invalidate];
        refreshTimer = nil;
    } else {
        refreshTimer = [NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(checkChanges:) userInfo:nil repeats:YES];
    }
    [sender setState:refreshTimer != nil];
}

- (void)checkChanges:(NSTimer *)sender {
    if (listing || ![[self window] isVisible] || [[self window] attachedSheet]) return;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:archive ?: folder error:NULL];
    NSDate *date = [attrs fileModificationDate];
    if ([date isEqual:lastChange]) return;
    [lastChange release];
    lastChange = [date retain];
    if (!date) return;
    NSArray *selection = [self selected];
    NSPoint position = [[files contentView] bounds].origin;
    [self refresh:nil];
    if (!archive) {
        NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
        NSUInteger i=0;
        for (NSDictionary *item in rows) {
            if ([selection containsObject:[item objectForKey:@"Path"]]) [indexes addIndex:i];
            i++;
        }
        [table selectRowIndexes:indexes byExtendingSelection:NO];
        [table scrollPoint:position];
    }
}

- (void)largeIcons:(id)sender { [self listMode:sender]; [table setRowHeight:48]; [table reloadData]; }
- (void)smallIcons:(id)sender { [self listMode:sender]; [table setRowHeight:24]; [table reloadData]; }

- (void)listMode:(id)sender {
    [table setRowHeight:21];
    for (NSTableColumn *column in [table tableColumns]) [column setHidden:![[column identifier] isEqual:@"Name"]];
}
- (void)detailsMode:(id)sender {
    [table setRowHeight:21];
    for (NSTableColumn *column in [table tableColumns]) [column setHidden:NO];
}

- (void)sortBy:(id)sender { [self chooseSort:[sender representedObject] ?: [sender title]]; }
- (void)tableView:(NSTableView *)view didClickTableColumn:(NSTableColumn *)column {
    [self chooseSort:[column identifier]];
}
- (void)chooseSort:(NSString *)key {
    reverse = [key isEqual:sortKey ?: @"Name"] && !reverse;
    [sortKey release];
    sortKey = [key copy];
    if (archive) [self showPrefix:prefix]; else [self refresh:self];
}

- (void)twoPanels:(id)sender {
    FileController *primary = (FileController *)[NSApp delegate];
    if (primary != self) { [primary twoPanels:sender]; return; }
    if ([[otherPanel window] isVisible]) {
        [[otherPanel window] orderOut:self];
        [[self window] setFrame:singleFrame display:YES];
        [sender setState:NSControlStateValueOff];
        return;
    }
    if (!otherPanel) otherPanel = [[FileController alloc] initWithWindowNibName:@"7zFM"];
    singleFrame = [[self window] frame];
    NSRect left = [[[self window] screen] visibleFrame];
    left.size.width /= 2;
    [[self window] setFrame:left display:YES];
    [[otherPanel window] setFrame:NSOffsetRect(left,left.size.width,0) display:YES];
    [otherPanel showWindow:self];
    [sender setState:NSControlStateValueOn];
}

- (void)splitFile:(id)sender {
    if (archive || [[self selected] count]!=1) return;
    NSString *size = [self prompt:@"Volume size in MiB" value:@"100" secret:NO];
    if ([size integerValue]<1 || [size integerValue]>1048576) return;
    [self processParts:[[self selected] firstObject] bytes:(uint64_t)[size integerValue]*1024*1024];
}

- (void)combineFiles:(id)sender {
    NSString *path = [[self selected] firstObject];
    if (archive || ![path hasSuffix:@".001"]) {
        [status setStringValue:@"Select the first part ending in .001."];
        return;
    }
    [self processParts:[path stringByDeletingPathExtension] bytes:0];
}

- (void)processParts:(NSString *)base bytes:(uint64_t)size {
    [status setStringValue:size ? @"Splitting…" : @"Combining…"];
    [[NSOperationQueue mainQueue] addOperationWithBlock:^{
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{
            @autoreleasepool {
                NSString *failure = nil;
                BOOL ok = [self copyParts:base bytes:size error:&failure];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self refresh:self];
                    [self->status setStringValue:ok ? @"Completed" : failure ?: @"Could not copy data."];
                });
            }
        });
    }];
}

- (BOOL)copyParts:(NSString *)base bytes:(uint64_t)size error:(NSString **)failure {
    BOOL split = size != 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *created = [NSMutableArray array];
    FILE *single = fopen([base fileSystemRepresentation], split ? "rb" : "wbx");
    if (!single) { *failure = [NSString stringWithUTF8String:strerror(errno)]; return NO; }
    if (!split) [created addObject:base];
    unsigned char buffer[65536];
    BOOL ok = YES;
    for (unsigned i=1; ok; ++i) {
        NSString *part = [base stringByAppendingFormat:@".%03u",i];
        if (split) {
            int c = fgetc(single);
            if (c==EOF) { ok = !ferror(single) && i>1; break; }
            ungetc(c,single);
        } else if (![fm fileExistsAtPath:part]) {
            ok = i>1;
            NSString *stem = [[base lastPathComponent] stringByAppendingString:@"."];
            for (NSString *name in [fm contentsOfDirectoryAtPath:[base stringByDeletingLastPathComponent] error:NULL])
                if ([name hasPrefix:stem] && [[name pathExtension] integerValue] > i) ok = NO;
            if (!ok) *failure = [@"Missing part " stringByAppendingString:[part lastPathComponent]];
            break;
        }
        FILE *piece = fopen([part fileSystemRepresentation],split ? "wbx" : "rb");
        if (!piece) { *failure = [NSString stringWithUTF8String:strerror(errno)]; ok=NO; break; }
        if (split) [created addObject:part];
        FILE *in = split ? single : piece, *out = split ? piece : single;
        uint64_t remaining = split ? size : UINT64_MAX;
        while (remaining) {
            size_t n = fread(buffer,1,MIN(remaining,sizeof(buffer)),in);
            if (!n) { ok = !ferror(in); break; }
            if (fwrite(buffer,1,n,out)!=n) { ok=NO; break; }
            remaining -= n;
        }
        if (fclose(piece)) ok=NO;
    }
    if (fclose(single)) ok=NO;
    if (!ok) for (NSString *path in created) [fm removeItemAtPath:path error:NULL];
    return ok;
}

@end
