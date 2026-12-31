#include <wchar.h>
#import "SevenZip.h"

extern int SevenZipLanguage(const char *, void *, void (*)(void *, unsigned, const wchar_t *));
static NSDictionary *english, *current;
static NSString *activeFile;

static NSMutableDictionary *identifiers;

static void readString(void *context, unsigned key, const wchar_t *value) {
    NSString *text = [[[NSString alloc] initWithBytes:value length:wcslen(value)*sizeof(*value)
        encoding:NSUTF32LittleEndianStringEncoding] autorelease];
    if (text) [(NSMutableDictionary *)context setObject:text forKey:@(key)];
}

static NSString *directory(void) {
    return [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"7-Zip/Lang"];
}

NSDictionary *SevenCatalog(NSString *file) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    NSString *path = [directory() stringByAppendingPathComponent:file];
    return SevenZipLanguage([path fileSystemRepresentation],values,readString) ? values : nil;
}

static NSString *normalize(NSString *name) {
    NSString *s = [[name lowercaseString] stringByReplacingOccurrencesOfString:@"&" withString:@""];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"….: "]];
}

void LoadLanguage(void) {
    if (!english) {
        english = [SevenCatalog(@"en.ttt") retain];
        identifiers = [[NSMutableDictionary alloc] init];
        for (NSNumber *key in [[english allKeys] sortedArrayUsingSelector:@selector(compare:)])
            [identifiers setObject:key forKey:normalize([english objectForKey:key])];
        [identifiers addEntriesFromDictionary:@{@"packed":@1008, @"flat archive view":@731, @"two panels":@732,
            @"root folder":@734, @"folder history":@736, @"select by pattern":@603, @"deselect by pattern":@604,
            @"compare files":@554, @"create link":@558, @"add current folder":@800, @"open favorite":@801,
            @"quit 7-zip":@557, @"7-zip documentation":@960, @"new folder":@555, @"new file":@556,
            @"no paths":@3412, @"full paths":@3411, @"rename new":@3424, @"rename existing":@3425,
            @"skip":@3423, @"overwrite":@3422, @"add & replace":@4060, @"update newer":@4061,
            @"freshen":@4062, @"archive password":@3800, @"completed":@3001}];
    }
    NSString *file = [[NSUserDefaults standardUserDefaults] stringForKey:@"SevenLanguage"];
    [activeFile release];
    activeFile = [file copy];
    [current release];
    current = nil;
    if ([file length]) current = [SevenCatalog([file lastPathComponent]) retain];
    else {
        NSArray *catalogFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory() error:NULL];
        for (NSString *locale in [NSLocale preferredLanguages]) {
            NSString *code = [locale lowercaseString];
            if ([code hasPrefix:@"zh"]) code = [code containsString:@"hant"] || [code containsString:@"tw"] || [code containsString:@"hk"] ? @"zh-tw" : @"zh-cn";
            NSString *shortCode = [[code componentsSeparatedByString:@"-"] firstObject];
            if ([shortCode isEqual:@"en"]) break;
            NSString *candidate = [code stringByAppendingPathExtension:@"txt"];
            if (![catalogFiles containsObject:candidate]) candidate = [shortCode stringByAppendingPathExtension:@"txt"];
            if ([catalogFiles containsObject:candidate]) { current = [SevenCatalog(candidate) retain]; [activeFile release]; activeFile = [candidate copy]; break; }
        }
    }
}

NSString *L7(unsigned key) {
    if (!english) LoadLanguage();
    NSString *s = [current objectForKey:@(key)] ?: [english objectForKey:@(key)] ?: @"";
    return [s stringByReplacingOccurrencesOfString:@"&" withString:@""];
}

NSString *T7(NSString *name) {
    if (!english) LoadLanguage();
    // Local additions without matching upstream resource IDs.
    static NSDictionary *extra;
    if (!extra) extra = [@{
        @"zh-cn.txt":@[@"自动",@"无",@"新建压缩包",@"显示隐藏文件",@"命令",@"一般",@"外观",@"临时文件",@"输入大小：",@"输出大小："],
        @"zh-tw.txt":@[@"自動",@"無",@"新增壓縮檔",@"顯示隱藏檔案",@"命令",@"一般",@"外觀",@"暫存檔",@"輸入大小：",@"輸出大小："],
        @"ja.txt":@[@"自動",@"なし",@"新規作成",@"隠しファイルを表示",@"コマンド",@"一般",@"外観",@"一時ファイル",@"入力サイズ：",@"出力サイズ："],
        @"de.txt":@[@"Automatisch",@"Keine",@"Neues Archiv",@"Versteckte Dateien anzeigen",@"Befehle",@"Allgemein",@"Darstellung",@"Temporäre Dateien",@"Eingabegröße:",@"Ausgabegröße:"],
        @"es.txt":@[@"Automático",@"Ninguno",@"Nuevo archivo",@"Mostrar archivos ocultos",@"Comandos",@"General",@"Aspecto",@"Temporales",@"Tamaño de entrada:",@"Tamaño de salida:"],
        @"fr.txt":@[@"Automatique",@"Aucun",@"Nouvelle archive",@"Afficher les fichiers cachés",@"Commandes",@"Général",@"Apparence",@"Fichiers temporaires",@"Taille en entrée :",@"Taille en sortie :"]
    } retain];
    NSArray *values = [extra objectForKey:activeFile ?: @""];
    NSUInteger index = [@[@"Auto",@"None",@"New archive",@"Show Hidden Files",@"Commands",@"General",@"Appearance",@"Temporary Files",@"Input size:",@"Output size:"] indexOfObject:name];
    if (index < [values count]) return [values objectAtIndex:index];
    NSNumber *key = [identifiers objectForKey:normalize(name)];
    return key ? L7([key unsignedIntValue]) : name;
}

void TranslateMenu(NSMenu *menu) {
    for (NSMenuItem *item in [menu itemArray]) {
        if ([item isSeparatorItem] || ![[item title] length]) continue;
        if ([[item title] isEqual:@"Commands"]) [item setTag:9001];
        if ([item action]==@selector(toggleHidden:)) [item setTag:9002];
        if ([item tag]==9001 || [item tag]==9002) {
            [item setTitle:T7([item tag]==9001 ? @"Commands" : @"Show Hidden Files")];
            [[item submenu] setTitle:[item title]];
        }
        if (![item tag]) {
            NSNumber *key = [identifiers objectForKey:normalize([item title])];
            if ([item action] == @selector(sortBy:)) [item setRepresentedObject:[item title]];
            if ([item action] == @selector(hashFiles:) || [item action] == @selector(openWithType:)) continue;
            if (key) [item setTag:[key integerValue]+10000];
        }
        if ([item tag]>=10000 && [item tag]<20000) {
            NSString *title = L7((unsigned)[item tag]-10000);
            if ([title length]) {
                [item setTitle:title];
                [[item submenu] setTitle:title];
            }
        }
        if ([item submenu]) TranslateMenu([item submenu]);
    }
}

void PopulateLanguages(NSPopUpButton *languages) {
    [languages removeAllItems];
    [languages addItemWithTitle:L7(2200)];
    NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:@"SevenLanguage"];
    NSArray *catalogFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory() error:NULL];
    for (NSString *file in [catalogFiles sortedArrayUsingSelector:@selector(compare:)]) {
        @autoreleasepool {
            NSDictionary *values = SevenCatalog(file);
            if (!values) continue;
            [languages addItemWithTitle:[NSString stringWithFormat:@"%@  ·  %@", [values objectForKey:@2], [values objectForKey:@1]]];
            [[languages lastItem] setRepresentedObject:file];
            if ([file isEqual:stored]) [languages selectItem:[languages lastItem]];
        }
    }
}

void ApplyLanguage(NSPopUpButton *languages) {
    [[NSUserDefaults standardUserDefaults] setObject:[[languages selectedItem] representedObject] ?: @"" forKey:@"SevenLanguage"];
    LoadLanguage();
    TranslateMenu([NSApp mainMenu]);
    for (NSWindow *window in [NSApp windows]) {
        FileController *controller = (FileController *)[window windowController];
        if ([controller isKindOfClass:[FileController class]]) [controller localize];
    }
}

@implementation FileController (Languages)
- (void)chooseLanguage:(id)sender {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSPopUpButton *languages = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,368,28) pullsDown:NO] autorelease];
    PopulateLanguages(languages);
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:L7(2101)];
    [alert setAccessoryView:languages];
    [alert addButtonWithTitle:L7(401)];
    [alert addButtonWithTitle:L7(402)];
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        ApplyLanguage(languages);
    }
    [pool drain];
}
@end
