#import "SevenZip.h"
#include <sys/stat.h>

static NSString *tempRoot(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"7-Zip"];
}

@interface PreferencesController : NSWindowController <NSToolbarDelegate> {
    IBOutlet NSView *generalPane, *appearancePane, *tempPane, *finderPane;
    IBOutlet NSPopUpButton *language;
    IBOutlet NSTextField *general, *hint, *tempPath, *servicesHint;
    IBOutlet NSButton *realIcons, *grid, *singleClick, *showHidden, *direct, *newWindow;
}
@end

@implementation PreferencesController
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[@"General", @"Appearance", @"Temporary Files", @"Finder"];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSArray *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)insert {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
    NSDictionary *symbols = @{@"General":@"gearshape", @"Appearance":@"list.bullet.rectangle",
        @"Temporary Files":@"clock.arrow.circlepath", @"Finder":@"macwindow"};
    item.label = T7(identifier);
    item.image = [NSImage imageWithSystemSymbolName:symbols[identifier] accessibilityDescription:item.label];
    if (!item.image) item.image = [NSImage imageNamed:NSImageNameFolder];
    item.target = self;
    item.action = @selector(selectPane:);
    return item;
}
- (void)selectPane:(NSToolbarItem *)item {
    NSDictionary *panes = @{@"General":generalPane, @"Appearance":appearancePane,
        @"Temporary Files":tempPane, @"Finder":finderPane};
    for (NSString *name in panes) [panes[name] setHidden:![name isEqual:item.itemIdentifier]];
    self.window.toolbar.selectedItemIdentifier = item.itemIdentifier;
    self.window.title = item.label;
    [self.window recalculateKeyViewLoop];
}
- (void)windowDidLoad {
    [super windowDidLoad];
    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"SevenZipPreferences"] autorelease];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconAndLabel;
    toolbar.allowsUserCustomization = NO;
    self.window.toolbarStyle = NSWindowToolbarStylePreference;
    self.window.toolbar = toolbar;
    [self selectPane:toolbar.items.firstObject];
    for (NSControl *control in [[[self buttons] allValues] arrayByAddingObject:language]) {
        control.target = self;
        control.action = @selector(preferenceChanged:);
    }
}
- (NSDictionary *)buttons {
    return @{@"RealIcons":realIcons, @"ShowGrid":grid, @"SingleClick":singleClick,
             @"ShowHidden":showHidden, @"DirectOpen":direct, @"IncomingWindow":newWindow};
}
- (void)localizePreferences {
    [realIcons setTitle:L7(2502)];
    [grid setTitle:L7(2505)];
    [singleClick setTitle:L7(2506)];
    [showHidden setTitle:T7(@"Show Hidden Files")];
    [general setStringValue:L7(2101)];
    for (NSToolbarItem *item in self.window.toolbar.items) {
        item.label = T7(item.itemIdentifier);
        if ([item.itemIdentifier isEqual:self.window.toolbar.selectedItemIdentifier]) self.window.title = item.label;
    }
}

- (void)showWindow:(id)sender {
    [self window];
    [self localizePreferences];
    PopulateLanguages(language);
    for (NSTextField *label in @[hint,servicesHint,tempPath]) {
        label.textColor = [NSColor secondaryLabelColor];
        label.font = [NSFont systemFontOfSize:12];
    }
    [tempPath setStringValue:tempRoot()];
    [tempPath setToolTip:tempRoot()];
    NSDictionary *buttons = [self buttons];
    for (NSString *key in buttons) [buttons[key] setState:[[NSUserDefaults standardUserDefaults] boolForKey:key]];
    [super showWindow:sender];
}
- (IBAction)revealTemp:(id)sender {
    NSError *error = nil;
    if ([[NSFileManager defaultManager] createDirectoryAtPath:tempRoot() withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:&error])
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:tempRoot()]];
    else [self presentError:error];
}
- (IBAction)preferenceChanged:(NSControl *)sender {
    if (sender == language) {
        ApplyLanguage(language);
        [self localizePreferences];
        return;
    }
    NSDictionary *buttons = [self buttons];
    NSString *key = [[buttons allKeysForObject:sender] firstObject];
    if (!key) return;
    [[NSUserDefaults standardUserDefaults] setBool:[(NSButton *)sender state] forKey:key];
    if (sender == direct || sender == newWindow) return;
    for (NSWindow *w in [NSApp windows]) {
        FileController *manager = [w windowController];
        if ([manager isKindOfClass:[FileController class]]) [manager applyPreferences];
    }
}
@end

void ShowPreferences(void) {
    static PreferencesController *preferences;
    if (!preferences) preferences = [[PreferencesController alloc] initWithWindowNibName:@"Preferences"];
    [preferences showWindow:nil];
}

static NSArray *filePaths(NSPasteboard *board) {
    NSArray *urls = [board readObjectsForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    if ([urls count]) return [urls valueForKey:@"path"];
    id paths = [board propertyListForType:@"NSFilenamesPboardType"];
    if (![paths isKindOfClass:[NSArray class]]) return nil;
    for (id path in paths) if (![path isKindOfClass:[NSString class]] || ![path isAbsolutePath]) return nil;
    return paths;
}

@implementation FileController (Integration)
- (void)secondaryClosed:(NSNotification *)note {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSWindowWillCloseNotification object:note.object];
    [refreshTimer invalidate];
    refreshTimer = nil;
    [self autorelease];
}
- (FileController *)secondary {
    FileController *manager = [[FileController alloc] initWithWindowNibName:@"7zFM"];
    [[NSNotificationCenter defaultCenter] addObserver:manager selector:@selector(secondaryClosed:)
        name:NSWindowWillCloseNotification object:manager.window];
    [manager.window cascadeTopLeftFromPoint:NSMakePoint(NSMinX(self.window.frame)+24,NSMaxY(self.window.frame)-24)];
    return manager;
}
- (void)receivePaths:(NSArray *)paths action:(NSString *)action {
    NSString *type = nil;
    if ([action isEqual:@"advanced"]) {
        NSAlert *chooser = [[[NSAlert alloc] init] autorelease];
        chooser.messageText = T7(@"Open archive");
        chooser.informativeText = @"Choose an archive type or parser mode.";
        NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,280,28) pullsDown:NO] autorelease];
        [popup addItemsWithTitles:[FileController openTypes]];
        chooser.accessoryView = popup;
        [chooser addButtonWithTitle:L7(401)];
        [chooser addButtonWithTitle:L7(402)];
        if ([chooser runModal] != NSAlertFirstButtonReturn) return;
        type = popup.titleOfSelectedItem;
        action = @"open";
    }
    BOOL add = [action isEqual:@"a"];
    BOOL separate = listing || self.window.attachedSheet ||
        (self.window.visible && [[NSUserDefaults standardUserDefaults] boolForKey:@"IncomingWindow"]);
    for (NSString *path in paths) {
        FileController *target = separate ? [self secondary] : self;
        separate = YES;
        [target showWindow:nil];
        if ([action isEqual:@"open"]) [target openPath:path type:type];
        else {
            [target->dialog release];
            target->dialog = [[ArchiveController alloc] initWithWindowNibName:@"7zG"];
            [target->dialog present:action paths:add ? paths : @[path] members:@[] parent:target.window];
            if (add) break;
        }
    }
}
- (void)finderAction:(NSPasteboard *)board userData:(NSString *)action error:(NSString **)error {
    NSArray *paths = filePaths(board);
    if (![paths count] || ![@[@"open",@"advanced",@"a",@"x",@"t"] containsObject:action]) {
        if (error) *error = @"Select files in Finder.";
        return;
    }
    [NSApp activateIgnoringOtherApps:YES];
    [self receivePaths:paths action:action];
}
- (NSDragOperation)tableView:(NSTableView *)view validateDrop:(id<NSDraggingInfo>)info
                 proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)operation {
    [view setDropRow:-1 dropOperation:NSTableViewDropOn];
    return [filePaths(info.draggingPasteboard) count] ? NSDragOperationCopy : NSDragOperationNone;
}
- (BOOL)tableView:(NSTableView *)view acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row
    dropOperation:(NSTableViewDropOperation)operation {
    NSArray *paths = filePaths(info.draggingPasteboard);
    [self receivePaths:paths action:@"open"];
    return [paths count] != 0;
}
- (void)openMember:(NSString *)member { [self openMember:member type:nil]; }
- (void)openMember:(NSString *)member type:(NSString *)type {
    if (!member || listing || self.window.attachedSheet) return;
    if ([member isAbsolutePath] || [[member pathComponents] containsObject:@".."] ||
        [[member lastPathComponent] isEqual:@"."] || [member containsString:@"\\"]) {
        [status setStringValue:@"Unsafe archive path."];
        return;
    }
    NSString *key = archivePassword;
    NSUInteger matches = 0;
    for (NSDictionary *entry in entries) if ([entry[@"Path"] isEqual:member]) {
        if ([entry[@"Folder"] isEqual:@"+"]) return;
        matches++;
        if ([entry[@"Encrypted"] boolValue] && !key.length) {
            key = [self prompt:@"Archive password" value:@"" secret:YES];
            if (!key.length) return;
        }
    }
    if (matches != 1) { [status setStringValue:@"Select a single, unique file."]; return; }
    NSString *dir = [tempRoot() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:&error]) { [self presentError:error]; return; }
    [dialog release];
    dialog = [[ArchiveController alloc] initWithWindowNibName:@"7zG"];
    dialog.openType = openType;
    dialog.memberType = type;
    if (key.length) [dialog setArchivePassword:key];
    [dialog openMember:member archive:archive directory:dir parent:self.window];
}
- (void)openTemporaryURL:(NSURL *)url { [self openTemporaryURL:url type:nil]; }
- (void)openTemporaryURL:(NSURL *)url type:(NSString *)type {
    struct stat st;
    if (lstat(url.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || st.st_nlink != 1) {
        [status setStringValue:@"Cannot open a link or special file."];
        return;
    }
    NSString *ext = url.pathExtension.lowercaseString;
    NSArray *types = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
    if (type || [[types firstObject][@"CFBundleTypeExtensions"] containsObject:ext]) {
        FileController *target = [self secondary];
        [target showWindow:nil];
        [target openPath:url.path type:type];
        return;
    }
    // Reveal unknown file types instead of handing scripts or apps to Launch Services.
    NSArray *documents = [@"txt md csv log rtf pdf png jpg jpeg gif webp heic tiff bmp mp3 wav mp4 mov m4a doc docx xls xlsx ppt pptx odt ods odp json xml" componentsSeparatedByString:@" "];
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    if ((st.st_mode & 0111) || ![documents containsObject:ext] || ![workspace openURL:url])
        [workspace activateFileViewerSelectingURLs:@[url]];
}
@end
