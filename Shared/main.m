#import "SevenZip.h"

static NSMenu *submenu(NSMenu *bar, NSString *name) {
    NSMenuItem *item = [bar addItemWithTitle:name action:NULL keyEquivalent:@""];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:name] autorelease];
    [item setSubmenu:menu];
    return menu;
}

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    FileController *manager = [[FileController alloc] initWithWindowNibName:@"7zFM"];
    [NSApp setDelegate:manager];
    NSMenu *bar = [[[NSMenu alloc] init] autorelease];
    NSMenu *app = submenu(bar, @"7-Zip");
    [app addItemWithTitle:@"About 7-Zip" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app addItemWithTitle:@"Preferences…" action:@selector(options:) keyEquivalent:@","];
    [NSApp setServicesMenu:submenu(app,@"Services")];
    [NSApp setServicesProvider:manager];
    [app addItemWithTitle:@"Quit 7-Zip" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *file = submenu(bar, @"File");
    [file addItemWithTitle:@"Open…" action:@selector(openPanel:) keyEquivalent:@"o"];
    [file addItemWithTitle:@"Copy To…" action:@selector(copyItem:) keyEquivalent:@"K"];
    [file addItemWithTitle:@"Move To…" action:@selector(moveItem:) keyEquivalent:@"M"];
    [file addItemWithTitle:@"Delete…" action:@selector(deleteItem:) keyEquivalent:@"\177"];
    [file addItemWithTitle:@"Properties" action:@selector(infoItem:) keyEquivalent:@"i"];
    [file addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    NSMenu *edit = submenu(bar, @"Edit");
    [edit addItemWithTitle:@"Undo" action:NSSelectorFromString(@"undo:") keyEquivalent:@"z"];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenu *view = submenu(bar, @"View");
    [view addItemWithTitle:@"Up One Level" action:@selector(up:) keyEquivalent:@"\u2191"];
    [view addItemWithTitle:@"Refresh" action:@selector(refresh:) keyEquivalent:@"r"];
    NSMenu *commands = submenu(bar, @"Commands");
    [commands addItemWithTitle:@"Add to Archive…" action:@selector(addItem:) keyEquivalent:@"n"];
    [commands addItemWithTitle:@"Extract…" action:@selector(extractItem:) keyEquivalent:@"e"];
    [commands addItemWithTitle:@"Test Archive" action:@selector(testItem:) keyEquivalent:@"t"];
    [file insertItemWithTitle:@"Open Inside" action:@selector(openSelected:) keyEquivalent:@"\r" atIndex:1];
    [file insertItemWithTitle:@"Open Outside" action:@selector(openOutside:) keyEquivalent:@"O" atIndex:2];
    [file insertItemWithTitle:@"View" action:@selector(viewFile:) keyEquivalent:@"y" atIndex:3];
    [file insertItemWithTitle:@"Edit" action:@selector(editFile:) keyEquivalent:@"E" atIndex:4];
    [file insertItemWithTitle:@"Rename…" action:@selector(renameItem:) keyEquivalent:@"R" atIndex:5];
    [file insertItemWithTitle:@"Split File…" action:@selector(splitFile:) keyEquivalent:@"" atIndex:9];
    [file insertItemWithTitle:@"Combine Files…" action:@selector(combineFiles:) keyEquivalent:@"" atIndex:10];
    [file addItem:[NSMenuItem separatorItem]];
    [file addItemWithTitle:@"Create Folder…" action:@selector(newFolder:) keyEquivalent:@"N"];
    [file addItemWithTitle:@"Create File…" action:@selector(newFile:) keyEquivalent:@""];
    [file addItemWithTitle:@"Create Link…" action:@selector(newLink:) keyEquivalent:@""];
    [file addItemWithTitle:@"Compare Files" action:@selector(compareFiles:) keyEquivalent:@""];
    NSMenu *hash = submenu(file, @"CRC / SHA");
    for (NSString *name in @[@"CRC32", @"CRC64", @"XXH64", @"MD5", @"SHA1", @"SHA256",
                              @"SHA384", @"SHA512", @"SHA3-256", @"BLAKE2sp", @"All"]) {
        [hash addItemWithTitle:name action:@selector(hashFiles:) keyEquivalent:@""];
    }
    [edit addItem:[NSMenuItem separatorItem]];
    [edit addItemWithTitle:@"Deselect All" action:@selector(clearSelection:) keyEquivalent:@"d"];
    [edit addItemWithTitle:@"Invert Selection" action:@selector(invertSelection:) keyEquivalent:@"I"];
    [edit addItemWithTitle:@"Select by Pattern…" action:@selector(selectPattern:) keyEquivalent:@""];
    [edit addItemWithTitle:@"Deselect by Pattern…" action:@selector(deselectPattern:) keyEquivalent:@""];
    [edit addItemWithTitle:@"Select by Type" action:@selector(selectType:) keyEquivalent:@""];
    [edit addItemWithTitle:@"Deselect by Type" action:@selector(deselectType:) keyEquivalent:@""];
    [view addItemWithTitle:@"Root Folder" action:@selector(rootFolder:) keyEquivalent:@"/"];
    [view addItemWithTitle:@"Folder History…" action:@selector(folderHistory:) keyEquivalent:@"H"];
    [view addItemWithTitle:@"Show Hidden Files" action:@selector(toggleHidden:) keyEquivalent:@">"];
    [view addItemWithTitle:@"Flat Archive View" action:@selector(flatView:) keyEquivalent:@"f"];
    [view addItemWithTitle:@"Two Panels" action:@selector(twoPanels:) keyEquivalent:@""];
    [view addItemWithTitle:@"Auto Refresh" action:@selector(autoRefresh:) keyEquivalent:@""];
    [view addItemWithTitle:@"Large Icons" action:@selector(largeIcons:) keyEquivalent:@"1"];
    [view addItemWithTitle:@"Small Icons" action:@selector(smallIcons:) keyEquivalent:@"2"];
    [view addItemWithTitle:@"List" action:@selector(listMode:) keyEquivalent:@"3"];
    [view addItemWithTitle:@"Details" action:@selector(detailsMode:) keyEquivalent:@"4"];
    NSMenu *toolbar = submenu(view, @"Toolbars");
    for (NSArray *entry in @[@[@"Archive Toolbar",@"HideArchive"], @[@"Standard Toolbar",@"HideStandard"],
                              @[@"Large Buttons",@"SmallButtons"], @[@"Show Buttons Text",@"IconsOnly"]]) {
        NSMenuItem *item = [toolbar addItemWithTitle:[entry firstObject] action:@selector(toolbarOption:) keyEquivalent:@""];
        [item setRepresentedObject:[entry lastObject]];
        [item setState:![[NSUserDefaults standardUserDefaults] boolForKey:[entry lastObject]]];
    }
    NSMenu *sort = submenu(view, @"Sort By");
    for (NSString *key in @[@"Name", @"Type", @"Size", @"Packed", @"Modified", @"Attributes", @"Unsorted"])
        [sort addItemWithTitle:key action:@selector(sortBy:) keyEquivalent:@""];
    NSMenu *favorites = submenu(bar, @"Favorites");
    [favorites addItemWithTitle:@"Add Current Folder" action:@selector(addFavorite:) keyEquivalent:@"D"];
    [favorites addItemWithTitle:@"Open Favorite…" action:@selector(openFavorite:) keyEquivalent:@"b"];
    [favorites addItemWithTitle:@"Remove Favorite…" action:@selector(removeFavorite:) keyEquivalent:@""];
    NSMenu *tools = submenu(bar, @"Tools");
    [tools addItemWithTitle:@"Benchmark" action:@selector(benchmark:) keyEquivalent:@"B"];
    [tools addItemWithTitle:@"Supported Formats and Codecs" action:@selector(formats:) keyEquivalent:@""];
    [tools addItemWithTitle:@"7-Zip Documentation" action:@selector(documentation:) keyEquivalent:@"?"];
    [tools insertItemWithTitle:@"Options…" action:@selector(options:) keyEquivalent:@"" atIndex:0];
    [tools insertItemWithTitle:@"Language" action:@selector(chooseLanguage:) keyEquivalent:@"" atIndex:0];
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"RealIcons":@YES,@"DirectOpen":@YES}];
    LoadLanguage();
    TranslateMenu(bar);
    [NSApp setMainMenu:bar];
    [NSApp run];
    [manager release];
    [pool drain];
    return 0;
}
