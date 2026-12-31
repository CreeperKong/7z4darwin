#import "SevenZip.h"
#include <wchar.h>
#import "../Engine/Progress.h"

@implementation OptionMenu
@end

@implementation JobOutput
- (void)awakeFromNib {
    [super awakeFromNib];
    [self setHasVerticalScroller:YES];
    [self setBorderType:NSBezelBorder];
    NSTextView *log = [[[NSTextView alloc] initWithFrame:[[self contentView] bounds]] autorelease];
    [log setEditable:NO];
    [log setFont:[NSFont userFixedPitchFontOfSize:12]];
    [log setAutoresizingMask:NSViewWidthSizable];
    [[log textContainer] setWidthTracksTextView:YES];
    [self setDocumentView:log];
}
@end

// Draw the measured fraction directly, including fast jobs that finish before
// the native indeterminate indicator has completed its first animation.
@interface MeasuredProgress : NSView
@property double fraction;
@end
@implementation MeasuredProgress
- (void)drawRect:(NSRect)dirty {
    NSRect track = NSInsetRect(self.bounds,0,4);
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:track xRadius:4 yRadius:4];
    [[NSColor separatorColor] setFill];
    [shape fill];
    [shape addClip];
    track.size.width *= _fraction;
    [[NSColor controlAccentColor] setFill];
    NSRectFill(track);
}
@end

@implementation ArchiveController
- (void)dealloc {
    [inputs release];
    [members release];
    [mode release];
    [activeFormat release];
    [formatSettings release];
    [configuration release];
    [_openType release];
    [_memberType release];
    [temporaryPath release];
    [job release];
    [super dealloc];
}

- (void)message:(NSString *)text {
    [[output documentView] setString:text];
}

- (void)selectPaths:(NSArray *)paths {
    [inputs release];
    inputs = [paths copy];
    [source setStringValue:[[paths valueForKey:@"lastPathComponent"] componentsJoinedByString:@", "]];
    [source setToolTip:[paths componentsJoinedByString:@"\n"]];
    [start setEnabled:[paths count] > 0];
    if (![paths count]) {
        [self message:@"Choose a source with the … button."];
        return;
    }
    NSString *base = [paths firstObject];
    if ([paths count] > 1) base = [base stringByDeletingLastPathComponent];
    BOOL directory = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:base isDirectory:&directory];
    if (!directory) base = [base stringByDeletingPathExtension];
    if ([mode isEqual:@"a"]) {
        NSString *type = [format titleOfSelectedItem];
        NSString *ext = [@{@"gzip":@"gz", @"bzip2":@"bz2"} objectForKey:type] ?: type;
        base = [base stringByAppendingPathExtension:ext];
    }
    else if ([base isEqual:[paths firstObject]]) base = [base stringByAppendingString:@"-extracted"];
    [destination setStringValue:base];
    if ([mode isEqual:@"x"]) {
        [self message:[[L7(3402) stringByAppendingString:@"\n"]
                       stringByAppendingString:[members componentsJoinedByString:@"\n"]]];
    } else [self message:[source toolTip]];
}

- (IBAction)togglePassword:(id)sender {
    [[self window] makeFirstResponder:nil];
    for (NSTextField *control in @[password,confirm]) {
        NSString *text = [[control stringValue] copy];
        Class cellClass = [sender state] ? [NSTextFieldCell class] : [NSSecureTextFieldCell class];
        NSTextFieldCell *cell = [[[cellClass alloc] initTextCell:text] autorelease];
        [cell setEditable:YES];
        [cell setSelectable:YES];
        [cell setScrollable:YES];
        [cell setBordered:YES];
        [cell setDrawsBackground:YES];
        [control setCell:cell];
        [text release];
    }
}

- (IBAction)pause:(id)sender {
    if (!job) return;
    paused = !paused;
    [job setPaused:paused];
    [pauseJob setTitle:paused ? L7(411) : L7(446)];
    if (paused) pausedAt = [NSProcessInfo processInfo].systemUptime;
    else started += [NSProcessInfo processInfo].systemUptime - pausedAt;
}

static NSString *duration(double t) {
    long n = (long)MAX(0,t);
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld",n/3600,n/60%60,n%60];
}
static NSString *bytes(uint64_t n) {
    return [NSByteCountFormatter stringFromByteCount:(long long)n countStyle:NSByteCountFormatterCountStyleBinary];
}
- (void)displayStats:(SevenZipProgress)p {
    double elapsed = (paused ? pausedAt : [NSProcessInfo processInfo].systemUptime) - started;
    double speed = elapsed > 0 ? p.completed / elapsed : 0;
    BOOL known = p.total && p.total != UINT64_MAX && p.total >= p.completed;
    if (p.name[0]) {
        NSString *name = [[[NSString alloc] initWithBytes:p.name length:wcslen(p.name)*sizeof(wchar_t)
            encoding:NSUTF32LittleEndianStringEncoding] autorelease];
        if (name.length) [jobPath setStringValue:name];
    }
    [meter setHidden:known];
    [measured setHidden:!known];
    if (known && meter.indeterminate) {
        [meter stopAnimation:self];
        [meter setIndeterminate:NO];
    } else if (!known && !meter.indeterminate && job) {
        [meter setIndeterminate:YES];
        [meter startAnimation:self];
    }
    if (known) {
        measured.fraction = (double)p.completed/p.total;
        [measured setNeedsDisplay:YES];
        [meter setDoubleValue:100*measured.fraction];
    }
    [value0 setStringValue:duration(elapsed)];
    [value1 setStringValue:known && speed > 0 ? duration((p.total-p.completed)/speed) : @"—"];
    [value2 setStringValue:@(p.files).stringValue];
    [value4 setStringValue:[bytes((uint64_t)speed) stringByAppendingString:@"/s"]];
    [value5 setStringValue:bytes(p.completed)];
    inputSize.stringValue = p.hasInput ? bytes(p.inputSize) : @"—";
    outputSize.stringValue = p.hasOutput ? bytes(p.outputSize) : @"—";
    inputSize.toolTip = p.hasInput ? @(p.inputSize).stringValue : nil;
    outputSize.toolTip = p.hasOutput ? @(p.outputSize).stringValue : nil;
    uint64_t packed = unpacking ? p.inputSize : p.outputSize;
    uint64_t unpacked = unpacking ? p.outputSize : p.inputSize;
    ratio.stringValue = p.hasInput && p.hasOutput && unpacked ?
        [NSString localizedStringWithFormat:@"%.1f%%",100.0 * packed / unpacked] : @"—";
}
- (void)tick:(NSTimer *)sender {
    if ([job isActive]) [self displayStats:SevenZipStatus()];
}

- (void)place:(NSView *)view x:(CGFloat)x top:(CGFloat)y width:(CGFloat)width {
    NSRect frame = [view frame];
    frame.origin.x = x;
    frame.origin.y = NSHeight([[[self window] contentView] bounds])-y-frame.size.height;
    frame.size.width = width;
    [view setFrame:frame];
}

- (void)windowDidLoad {
    [super windowDidLoad];
    for (NSTextField *field in @[destination, parameters, password, confirm]) {
        [field setBordered:YES];
        [field setBezeled:NO];
        [field setDrawsBackground:YES];
        [field setBackgroundColor:[NSColor textBackgroundColor]];
        [field setLineBreakMode:NSLineBreakByTruncatingMiddle];
    }
}

- (void)frameGroup:(NSRect)rect {
    NSBox *box = [[[NSBox alloc] initWithFrame:rect] autorelease];
    [box setBoxType:NSBoxCustom];
    [box setTitlePosition:NSNoTitle];
    [box setBorderWidth:1];
    [box setBorderColor:[NSColor gridColor]];
    [box setFillColor:[NSColor clearColor]];
    [box setCornerRadius:3];
    [[[self window] contentView] addSubview:box positioned:NSWindowBelow relativeTo:nil];
}

- (void)translateControls {
    for (NSArray *pair in @[@[formatLabel,@4003],@[levelLabel,@4004],@[methodLabel,@4005],
         @[dictionaryLabel,@4006],@[wordLabel,@4007],@[solidLabel,@4008],@[threadsLabel,@4009],
         @[parametersLabel,@4010],@[optionsTitle,@4011],@[encryptionTitle,@4014],@[encryptionLabel,@4015],
         @[updateModeLabel,@4002],@[pathModeLabel,@3410],@[passwordLabel,@3801],@[confirmLabel,@3802],@[volumesLabel,@7302]]) {
        NSTextField *label = [pair firstObject];
        NSString *title = L7([[pair lastObject] unsignedIntValue]);
        [label setStringValue:title];
        [label setToolTip:title];
    }
    [sfx setTitle:L7(4012)];
    [sharedFiles setTitle:L7(4013)];
    [removeSource setTitle:L7(4019)];
    [showKey setTitle:L7(3803)];
    [hideNames setTitle:L7(4016)];
    [deduplicate setTitle:L7(3430)];
    [optionsTitle setFont:[NSFont boldSystemFontOfSize:13]];
    [encryptionTitle setFont:[NSFont boldSystemFontOfSize:13]];
    [start setTitle:L7(401)];
    [cancel setTitle:L7(402)];
    [pause setHidden:YES];
}

- (NSArray *)compressionControls {
    return @[method, dictionary, solid, threads, updateMode, volumes, encryption, sfx, methodLabel,
             dictionaryLabel, solidLabel, threadsLabel, updateModeLabel, volumesLabel, encryptionLabel,
             word, wordLabel, pathMode, pathModeLabel, parameters, parametersLabel, optionsTitle, encryptionTitle, sharedFiles, removeSource, hideNames, confirm, confirmLabel];
}

- (void)present:(NSString *)operation paths:(NSArray *)paths members:(NSArray *)names parent:(NSWindow *)parent {
    NSWindow *window = [self window];
    mode = [operation copy];
    members = [names copy];
    BOOL add = [mode isEqual:@"a"], test = [mode isEqual:@"t"];
    [self translateControls];
    [window setTitle:add ? L7(4000) : test ? L7(2325) : L7(3400)];
    [deduplicate setHidden:add || test];
    [window setDelegate:self];
    [source setEditable:NO];
    [source setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [source setSelectable:YES];
    [sourceLabel setStringValue:add ? L7(1003) : L7(4001)];
    [destinationLabel setStringValue:add ? L7(4001) : L7(3401)];
    for (NSView *control in @[destinationLabel, destination, destinationPick, format, level, formatLabel, levelLabel])
        [control setHidden:test];
    for (NSView *control in [self compressionControls]) [control setHidden:!add];
    if (add) {
        [self frameGroup:NSMakeRect(362,324,346,103)];
        [self frameGroup:NSMakeRect(362,149,346,175)];
        formatSettings = [[NSMutableDictionary alloc] initWithDictionary:
            [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"CompressionSettings"] ?: @{}];
        [format addItemsWithTitles:@[@"7z", @"zip", @"tar", @"gzip", @"bzip2", @"xz", @"wim"]];
        [format setTarget:self];
        [format setAction:@selector(changeFormat:)];
        for (NSControl *v in @[level,method,dictionary,threads,sfx,solid]) [v setTarget:self];
        [level setAction:@selector(changeLevel:)];
        [sfx setAction:@selector(changeLevel:)];
        [method setAction:@selector(changeMethod:)];
        [dictionary setAction:@selector(changeDictionary:)];
        [threads setAction:@selector(updateMemory:)];
        [solid setAction:@selector(updateMemory:)];
        [progress setFrame:NSMakeRect(16,6,430,46)];
        [progress setFont:[NSFont systemFontOfSize:12]];
        [progress setMaximumNumberOfLines:2];
        [progress setLineBreakMode:NSLineBreakByTruncatingTail];
        [[progress cell] setWraps:YES];
        [updateMode addItemsWithTitles:@[T7(@"New archive"), @"Add & replace", @"Update newer", @"Freshen"]];
        [volumes addItemsWithTitles:@[T7(@"None"), @"1m", @"10m", @"100m", @"700m", @"1g", @"2g", @"4g"]];
        [pathMode addItemsWithTitles:@[L7(3414),L7(3413)]];
        [parameters setPlaceholderString:@"mt=2  fb=64"];
        for (unsigned i=1; i<4; i++) [[updateMode itemAtIndex:i] setTitle:L7(4059+i)];
        [self changeFormat:nil];
    } else {
        [formatLabel setStringValue:L7(3410)];
        [levelLabel setStringValue:L7(3420)];
        [format addItemsWithTitles:@[L7(3411), L7(3412)]];
        [level addItemsWithTitles:@[L7(3424), L7(3423), L7(3425), L7(3422)]];
        [window setContentSize:NSMakeSize(720, 362)];
        [self frameGroup:NSMakeRect(362,182,346,105)];
        [self place:levelLabel x:16 top:154 width:144];
        [self place:level x:160 top:148 width:190];
        [self place:deduplicate x:16 top:117 width:344];
        [self place:passwordLabel x:372 top:84 width:325];
        [self place:password x:372 top:108 width:325];
        [self place:showKey x:372 top:145 width:325];
        [self place:output x:16 top:198 width:688];
        [self place:progress x:16 top:326 width:332];
        [self place:pause x:354 top:318 width:108];
        [self place:start x:464 top:318 width:112];
        [self place:cancel x:580 top:318 width:124];
    }
    for (NSView *control in @[destination, password, confirm, parameters]) {
        if (![control isHidden]) [self frameGroup:NSInsetRect([control frame], -1, -1)];
    }
    [start setKeyEquivalent:@"\r"];
    [cancel setKeyEquivalent:@"\033"];
    [self selectPaths:paths];
    [parent beginSheet:window completionHandler:NULL];
    if (test && [paths count]) [self start:self];
}

// Match the 64-bit defaults in UI/GUI/CompressDialog.cpp. Tags carry actual
// values so a translated label or the first item never acts as a sentinel.
static const NSInteger MiB = 1 << 20;

static void addNumber(NSPopUpButton *menu, NSInteger value, NSString *title) {
    [menu addItemWithTitle:title ?: [@(value) stringValue]];
    [[menu lastItem] setTag:value];
}

static void addSize(NSPopUpButton *menu, NSInteger bytes) {
    if ([[menu menu] itemWithTag:bytes]) return;
    NSInteger unit = bytes % (1024*MiB) == 0 ? 1024*MiB : bytes % MiB == 0 ? MiB : 1024;
    NSString *suffix = unit == 1024 ? @"KB" : unit == MiB ? @"MB" : @"GB";
    addNumber(menu, bytes, [NSString stringWithFormat:@"%ld %@",(long)(bytes/unit),suffix]);
}

static NSInteger chunkSize(NSInteger bytes) {
    NSInteger size = MAX(bytes, MIN(bytes*4,256*MiB));
    return MAX(MiB, ((size+MiB-1)/MiB)*MiB);
}

- (void)configureLevels {
    NSString *type = [format titleOfSelectedItem];
    NSArray *levels = [@{@"7z":@[@0,@1,@2,@3,@4,@5,@6,@7,@8,@9],
        @"zip":@[@0,@1,@3,@5,@7,@9], @"gzip":@[@1,@5,@7,@9],
        @"bzip2":@[@1,@3,@5,@7,@9], @"xz":@[@1,@2,@3,@4,@5,@6,@7,@8,@9],
        @"tar":@[@0], @"wim":@[@0]} objectForKey:type];
    [level removeAllItems];
    for (NSNumber *value in levels) {
        unsigned n = [value unsignedIntValue];
        NSString *title = n && !(n%2) ? [value stringValue] :
            [NSString stringWithFormat:@"%u - %@",n,L7(4050+(n+1)/2)];
        addNumber(level,n,title);
    }
    [level selectItemWithTag:5];
    [level setEnabled:[level numberOfItems]>1];
    [self changeLevel:nil];
}

- (void)changeLevel:(id)sender {
    NSString *type = [format titleOfSelectedItem];
    NSString *previous = sender == sfx ? [[[method titleOfSelectedItem] copy] autorelease] : nil;
    [method removeAllItems];
    if ([type isEqual:@"tar"]) [method addItemsWithTitles:@[@"GNU",@"POSIX"]];
    else if ([level selectedTag] != 0) {
        NSArray *methods = [@{@"7z":@[ @"LZMA2",@"LZMA",@"PPMd",@"BZip2"],
            @"zip":@[@"Deflate",@"Deflate64",@"BZip2",@"LZMA",@"PPMd"],
            @"gzip":@[@"Deflate"],@"bzip2":@[@"BZip2"],@"xz":@[@"LZMA2"]} objectForKey:type];
        [method addItemsWithTitles:methods];
        if ([type isEqual:@"7z"] && [sfx state]) [method removeItemWithTitle:@"BZip2"];
    }
    if (previous && [method itemWithTitle:previous]) [method selectItemWithTitle:previous];
    [method setEnabled:[method numberOfItems]>1];
    [self changeMethod:nil];
}

- (void)changeMethod:(id)sender {
    NSString *codec = [method titleOfSelectedItem];
    BOOL zip = [[format titleOfSelectedItem] isEqual:@"zip"];
    NSInteger n = [level selectedTag], bytes = 0, order = 0;
    [dictionary removeAllItems];
    [word removeAllItems];
    BOOL lz = [codec hasPrefix:@"LZMA"], deflate = [codec hasPrefix:@"Deflate"];
    if (lz || [codec isEqual:@"PPMd"]) {
        if (lz) {
            bytes = 1L << (n<=4 ? 16+2*n : 20+MIN(n,8));
            addSize(dictionary,64*1024);
            addSize(dictionary,256*1024);
        } else bytes = 1L << (n+19);
        NSInteger limit = lz ? 3840*MiB : zip ? 256*MiB : 1024*MiB;
        for (NSInteger size=MiB; size<=limit; size*=2) {
            addSize(dictionary,size);
            if (size>MiB && size+size/2<=limit && (lz || !zip)) addSize(dictionary,size+size/2);
        }
        addSize(dictionary,limit);
    } else if (deflate) {
        bytes = [codec isEqual:@"Deflate"] ? 32768 : 65536;
        addSize(dictionary,bytes);
    } else if ([codec isEqual:@"BZip2"]) {
        bytes = (n>=5 ? 900 : n>=3 ? 500 : 100)*1024;
        for (NSInteger i=1;i<=9;i++) addSize(dictionary,i*100*1024);
    }
    if (lz || deflate) {
        order = deflate && n>=9 ? 128 : n>=7 ? 64 : 32;
        for (NSInteger i=8;i<=256;i*=2) {
            addNumber(word,i,nil);
            if (i<256) addNumber(word,i+i/2,nil);
        }
        addNumber(word,lz ? 273 : [codec isEqual:@"Deflate"] ? 258 : 257,nil);
    } else if ([codec isEqual:@"PPMd"]) {
        order = zip ? n+3 : n>=9 ? 32 : n>=7 ? 16 : n>=5 ? 6 : 4;
        for (NSInteger i=2;i<=(zip ? 16 : 32);i++)
            if (zip || i<=8 || i%(i<16 ? 2 : 4)==0) addNumber(word,i,nil);
    }
    [dictionary selectItemWithTag:bytes];
    [word selectItemWithTag:order];
    [dictionary setEnabled:[dictionary numberOfItems]>1];
    [word setEnabled:[word numberOfItems]>1];
    [self changeDictionary:nil];
}

// Estimate encoder working space for the Windows 80% physical-memory budget.
- (NSInteger)memoryForThreads:(NSInteger)count {
    NSInteger n = [level selectedTag], d = [dictionary selectedTag];
    NSString *codec = [method titleOfSelectedItem];
    BOOL zip = [[format titleOfSelectedItem] isEqual:@"zip"];
    NSInteger cost = [[format titleOfSelectedItem] isEqual:@"7z"] && n==9 ? 29*MiB : 0;
    NSInteger blocks = count / (n>=5 && count>1 ? 2 : 1);
    NSInteger lanes = [codec isEqual:@"LZMA"] ? blocks : count;
    if (zip && lanes>1) cost += lanes*64*MiB;
    if ([codec hasPrefix:@"Deflate"]) return cost + lanes*4*MiB;
    if ([codec isEqual:@"BZip2"]) return cost + count*10*MiB;
    if ([codec isEqual:@"PPMd"]) return cost + count*(d+2*MiB);
    if (![codec hasPrefix:@"LZMA"]) return MiB;
    NSInteger hash = d-1;
    for (int shift=1;shift<=8;shift*=2) hash |= hash >> shift;
    hash >>= 1;
    if (hash>=16*MiB) hash >>= 1;
    hash = (hash | (n<5 ? 262143 : 65535))+1;
    NSInteger work = hash*4 + d*(n>=5 ? 8 : 4) + 2*MiB;
    BOOL dual = n>=5 && count>1;
    if (dual) work += 6*MiB;
    if ([codec isEqual:@"LZMA2"] && blocks>1) {
        NSInteger chunk = chunkSize(d);
        if ([[format titleOfSelectedItem] isEqual:@"xz"]) {
            if ([solid selectedTag] == -1) return cost + work + (d+65536)*3/2;
            if ([solid selectedTag]>0) chunk = [solid selectedTag];
        }
        return cost + blocks*(work+chunk) + (blocks+blocks/8+1)*chunk;
    }
    NSInteger buffer = d+65536+(dual ? MiB : 0);
    buffer += buffer/(buffer<1024*MiB ? 2 : 4);
    return cost + blocks*(work+MIN(buffer,4096*MiB-65536));
}

- (void)changeDictionary:(id)sender {
    NSString *type = [format titleOfSelectedItem], *codec = [method titleOfSelectedItem];
    BOOL seven = [type isEqual:@"7z"], xz = [type isEqual:@"xz"], zip = [type isEqual:@"zip"];
    BOOL lz2 = [codec isEqual:@"LZMA2"];
    NSInteger d = [dictionary selectedTag];
    [solid removeAllItems];
    if ((seven || xz) && d>0) {
        NSInteger block = chunkSize(d);
        if (seven) {
            if ([codec isEqual:@"BZip2"]) d = (d/100000)*100000;
            block = lz2 ? MIN(block*64,16384*MiB) : MAX(16*MiB,MIN(d*128,4096*MiB));
            addNumber(solid,0,L7(4072));
        }
        for (NSInteger size=MiB; size<=65536*MiB; size*=2) addSize(solid,size);
        addSize(solid,block);
        addNumber(solid,-1,L7(4073));
        [solid selectItemWithTag:block];
    }
    [solid setEnabled:[solid numberOfItems]>1];
    [threads removeAllItems];
    if (seven || zip || xz || [type isEqual:@"bzip2"]) {
        NSInteger cpus = MAX(1,[[NSProcessInfo processInfo] activeProcessorCount]);
        NSInteger limit = zip ? 128 : lz2 ? 512 : [codec isEqual:@"LZMA"] ? 2 :
            [codec isEqual:@"BZip2"] ? 64 : 1;
        for (NSInteger i=1;i<=MIN(limit,cpus*2);i++) addNumber(threads,i,nil);
        NSInteger count = MIN(cpus,limit);
        if (zip || lz2) {
            NSInteger step = lz2 && [level selectedTag]>=5 && count>1 ? 2 : 1;
            count -= count%step;
            NSInteger budget = [[NSProcessInfo processInfo] physicalMemory]*4/5;
            while (count>step && [self memoryForThreads:count]>budget) count-=step;
        }
        [threads selectItemWithTag:count];
    }
    [threads setEnabled:[threads numberOfItems]>1];
    [self updateMemory:nil];
}

- (void)updateMemory:(id)sender {
    NSInteger count = MAX(1,[threads selectedTag]);
    NSInteger memory = [self memoryForThreads:count];
    NSString *codec = [method titleOfSelectedItem];
    NSInteger decode = [level selectedTag]==0 ? MiB : [codec isEqual:@"BZip2"] ? 7*MiB :
        [codec hasPrefix:@"Deflate"] ? 2*MiB : [dictionary selectedTag]+2*MiB;
    [progress setStringValue:[NSString stringWithFormat:@"%@ %ld MB\n%@ %ld MB",
        L7(4017),(long)((memory+MiB-1)/MiB),L7(4018),(long)((decode+MiB-1)/MiB)]];
    [progress setToolTip:[progress stringValue]];
}

- (NSArray *)compressionProperties {
    NSMutableArray *args = [NSMutableArray array];
    NSString *type = [format titleOfSelectedItem], *codec = [method titleOfSelectedItem];
    BOOL seven = [type isEqual:@"7z"], ppm = [codec isEqual:@"PPMd"];
    if ([level isEnabled]) [args addObject:[NSString stringWithFormat:@"x=%ld",(long)[level selectedTag]]];
    if ([method numberOfItems]>1)
        [args addObject:[(seven ? @"0=" : @"m=") stringByAppendingString:codec]];
    NSString *prefix = seven ? @"0" : @"";
    if ([dictionary isEnabled]) [args addObject:[NSString stringWithFormat:@"%@%@=%ldb",prefix,
        ppm ? @"mem" : @"d",(long)[dictionary selectedTag]]];
    if ([word isEnabled]) [args addObject:[NSString stringWithFormat:@"%@%@=%ld",prefix,
        ppm ? @"o" : @"fb",(long)[word selectedTag]]];
    if ([solid isEnabled]) {
        NSInteger block = [solid selectedTag];
        [args addObject:block<0 ? @"s=on" : block==0 ? @"s=off" :
            [NSString stringWithFormat:@"s=%ldb",(long)block]];
    }
    if ([threads isEnabled]) [args addObject:[NSString stringWithFormat:@"mt=%ld",(long)[threads selectedTag]]];
    return args;
}

- (void)rememberCompression {
    if (!activeFormat) return;
    [formatSettings setObject:@{@"level":@([level selectedTag]), @"method":[method titleOfSelectedItem] ?: @"",
        @"dictionary":@([dictionary selectedTag]), @"word":@([word selectedTag]),
        @"solid":@([solid selectedTag]), @"threads":@([threads selectedTag])} forKey:activeFormat];
}

- (void)restoreCompression {
    NSDictionary *saved = [formatSettings objectForKey:activeFormat];
    if (!saved) return;
    [level selectItemWithTag:[[saved objectForKey:@"level"] integerValue]];
    [self changeLevel:nil];
    [method selectItemWithTitle:[saved objectForKey:@"method"]];
    [self changeMethod:nil];
    [dictionary selectItemWithTag:[[saved objectForKey:@"dictionary"] integerValue]];
    [word selectItemWithTag:[[saved objectForKey:@"word"] integerValue]];
    [self changeDictionary:nil];
    [solid selectItemWithTag:[[saved objectForKey:@"solid"] integerValue]];
    [threads selectItemWithTag:[[saved objectForKey:@"threads"] integerValue]];
    [self updateMemory:nil];
}

- (void)changeFormat:(id)sender {
    [self rememberCompression];
    [activeFormat release];
    activeFormat = [[format titleOfSelectedItem] copy];
    NSString *type = [format titleOfSelectedItem];
    BOOL seven = [type isEqual:@"7z"], zip = [type isEqual:@"zip"];
    BOOL stream = [@[@"gzip", @"bzip2", @"xz"] containsObject:type];
    [sfx setEnabled:seven];
    if (!seven) [sfx setState:NSControlStateValueOff];
    [self configureLevels];
    [self restoreCompression];
    [updateMode setEnabled:!stream];
    if (stream) [updateMode selectItemAtIndex:0];
    [encryption removeAllItems];
    [encryption addItemWithTitle:@"AES-256"];
    [hideNames setEnabled:seven];
    [showKey setEnabled:seven || zip];
    if (zip) [encryption addItemWithTitle:@"ZipCrypto"];
    for (NSControl *v in @[password, confirm, encryption]) [v setEnabled:seven || zip];
    NSString *path = [destination stringValue];
    NSString *ext = [@{@"gzip":@"gz", @"bzip2":@"bz2"} objectForKey:type] ?: type;
    if ([path length] && sender) [destination setStringValue:[[path stringByDeletingPathExtension] stringByAppendingPathExtension:ext]];
}

- (void)setArchivePassword:(NSString *)value {
    [self window];
    [password setStringValue:value];
}

- (void)updateArchive:(NSString *)path {
    [format selectItemWithTitle:[[path pathExtension] lowercaseString]];
    [self changeFormat:nil];
    [destination setStringValue:path];
    [updateMode selectItemAtIndex:1];
}

- (void)runTool:(NSString *)title job:(ArchiveJob *)request parent:(NSWindow *)parent {
    NSWindow *window = [self window];
    [window setTitle:T7(title)];
    [window setDelegate:self];
    [self begin:request];
    [parent beginSheet:window completionHandler:NULL];
}

- (void)openMember:(NSString *)member archive:(NSString *)path directory:(NSString *)dir parent:(NSWindow *)parent {
    temporaryPath = [[dir stringByAppendingPathComponent:member.lastPathComponent] copy];
    ArchiveJob *request = [ArchiveJob operation:SZExtract archive:path paths:@[member]];
    request.format = self.openType;
    request.flat = YES;
    request.overwrite = 1;
    request.destination = dir;
    request.password = password.stringValue;
    [self runTool:L7(3303) job:request parent:parent];
}

- (IBAction)sourcePick:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories:[mode isEqual:@"a"]];
    [panel setAllowsMultipleSelection:[mode isEqual:@"a"]];
    if ([panel runModal] == NSModalResponseOK) {
        [members release];
        members = [[NSArray alloc] init];
        [self selectPaths:[[panel URLs] valueForKey:@"path"]];
    }
}

- (IBAction)destinationPick:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories:YES];
    [panel setCanChooseFiles:NO];
    [panel setCanCreateDirectories:YES];
    if ([panel runModal] == NSModalResponseOK) {
        NSString *path = [[panel URL] path];
        if ([mode isEqual:@"a"]) path = [path stringByAppendingPathComponent:[[destination stringValue] lastPathComponent]];
        [destination setStringValue:path];
    }
}

- (void)begin:(ArchiveJob *)request {
    if (activeFormat) [self rememberCompression];
    NSWindow *window = self.window;
    [window makeFirstResponder:nil];
    configuration = [window.contentView retain];
    NSArray *objects = nil;
    [[NSBundle mainBundle] loadNibNamed:@"Progress" owner:self topLevelObjects:&objects];
    NSSize size = progressView.frame.size;
    [window setContentView:progressView];
    [window setContentSize:size];
    [jobTitle setFont:[NSFont boldSystemFontOfSize:14]];
    [jobTitle setStringValue:mode ? L7([mode isEqual:@"a"] ? 3301 : [mode isEqual:@"t"] ? 3302 : 3300) : window.title];
    [jobPath setStringValue:temporaryPath.lastPathComponent ?: request.archive ?: request.paths.firstObject ?: @""];
    unpacking = request.operation == SZExtract || request.operation == SZTest;
    NSArray *labels = @[label0,label1,label2,label4,label5,inputSizeLabel,outputSizeLabel,ratioLabel];
    NSArray *titles = @[L7(3900),L7(3901),L7(1032),L7(3903),L7(3904),T7(@"Input size:"),T7(@"Output size:"),L7(3905)];
    for (NSUInteger i=0;i<labels.count;i++) [labels[i] setStringValue:titles[i]];
    for (NSTextField *v in @[value0,value1,value2,value4,value5,inputSize,outputSize,ratio]) [v setAlignment:NSTextAlignmentRight];
    [pauseJob setTitle:L7(446)];
    [stopJob setTitle:L7(402)];
    [stopJob setKeyEquivalent:@"\033"];
    paused = NO;
    started = [NSProcessInfo processInfo].systemUptime;
    measured = [[[MeasuredProgress alloc] initWithFrame:meter.frame] autorelease];
    [measured setHidden:YES];
    [progressView addSubview:measured];
    [meter setMinValue:0];
    [meter setMaxValue:100];
    [meter setIndeterminate:YES];
    [meter startAnimation:self];
    timer = [NSTimer scheduledTimerWithTimeInterval:0.15 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    job = [request retain];
    [job run:self];
    [password setStringValue:@""];
    [confirm setStringValue:@""];
}

- (IBAction)start:(id)sender {
    if (job || ![inputs count]) return;
    NSString *first = [inputs firstObject];
    NSString *target = [[destination stringValue] stringByExpandingTildeInPath];
    if (![mode isEqual:@"t"] && ![target isAbsolutePath]) {
        [self message:@"Enter an absolute destination path."];
        return;
    }
    ArchiveJob *request = [ArchiveJob operation:[mode isEqual:@"t"] ? SZTest : SZExtract archive:first paths:members];
    request.password = password.stringValue;
    request.format = self.openType;
    if ([mode isEqual:@"a"]) {
        NSString *type = [format titleOfSelectedItem];
        BOOL seven = [type isEqual:@"7z"], zip = [type isEqual:@"zip"];
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:target];
        NSInteger update = [updateMode indexOfSelectedItem];
        if (exists && !update) {
            [self message:@"Archive exists. Choose an update mode or a new destination."];
            return;
        }
        if ([inputs containsObject:target]) {
            [self message:@"The destination must differ from the source."];
            return;
        }
        if ([@[@"gzip", @"bzip2", @"xz"] containsObject:type]) {
            BOOL dir = NO;
            [[NSFileManager defaultManager] fileExistsAtPath:first isDirectory:&dir];
            if (dir || [inputs count] != 1) {
                [self message:@"Choose one regular file for this format. Use tar for directories."];
                return;
            }
        }
        if (update == 3 && !exists) { [self message:@"Freshen requires an existing archive."]; return; }
        request.operation = update == 2 ? SZUpdate : update == 3 ? SZFreshen : SZAdd;
        request.archive = target;
        request.paths = inputs;
        request.format = type;
        NSMutableArray *properties = [NSMutableArray arrayWithArray:[self compressionProperties]];
        if ([volumes indexOfSelectedItem]) {
            if (exists || (seven && [sfx state])) {
                [self message:@"Choose a new, non-SFX archive for split volumes."];
                return;
            }
            NSString *size = volumes.titleOfSelectedItem;
            request.volume = size.longLongValue << ([size hasSuffix:@"g"] ? 30 : 20);
        }
        if (seven && [sfx state]) {
            NSString *stub = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"7-Zip/7zCon.sfx"];
            request.sfx = stub;
        }
        if (seven || zip) {
            NSString *key = [password stringValue];
            if (![key isEqual:[confirm stringValue]]) { [self message:L7(3804)]; return; }
            if ([key length]) {
                if (seven && [hideNames state]) [properties addObject:@"he=on"];
                if (zip) [properties addObject:[encryption indexOfSelectedItem] ? @"em=ZipCrypto" : @"em=AES256"];
            } else if (seven && [hideNames state]) {
                [self message:@"Enter a password to encrypt file names."];
                return;
            }
        }
        request.absolute = [pathMode indexOfSelectedItem] != 0;
        request.shared = [sharedFiles state];
        for (NSString *option in [[parameters stringValue] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
            if (![option length]) continue;
            [properties addObject:option];
        }
        if ([removeSource state]) {
            NSAlert *warning = [[[NSAlert alloc] init] autorelease];
            [warning setMessageText:L7(4019)];
            [warning setInformativeText:[inputs componentsJoinedByString:@"\n"]];
            [warning addButtonWithTitle:L7(402)];
            [warning addButtonWithTitle:L7(7205)];
            if ([warning runModal] != NSAlertSecondButtonReturn) return;
            request.removeSource = YES;
        }
        request.properties = properties;
    } else if ([mode isEqual:@"x"]) {
        request.deduplicate = [deduplicate state];
        request.flat = [format indexOfSelectedItem] != 0;
        request.overwrite = [level indexOfSelectedItem];
        if (request.overwrite == 3) {
            NSAlert *alert = [[[NSAlert alloc] init] autorelease];
            [alert setMessageText:@"Replace conflicting files in the destination?"];
            [alert setInformativeText:target];
            [alert addButtonWithTitle:@"Cancel"];
            [alert addButtonWithTitle:@"Replace"];
            if ([alert runModal] != NSAlertSecondButtonReturn) return;
        }
        request.destination = target;
    }
    [self begin:request];
}

- (void)finished:(NSString *)text success:(BOOL)success {
    [timer invalidate];
    timer = nil;
    [meter stopAnimation:self];
    ArchiveJob *completed = [job autorelease];
    job = nil;
    [self displayStats:completed.stats];
    [meter setIndeterminate:NO];
    if (success) {
        [meter setDoubleValue:meter.maxValue];
        [meter setHidden:YES];
        measured.fraction = 1;
        [measured setHidden:NO];
        [measured setNeedsDisplay:YES];
        [jobPath setToolTip:jobPath.stringValue];
        [value1 setStringValue:@"00:00:00"];
    }
    [pauseJob setHidden:YES];
    [stopJob setTitle:L7(408)];
    [stopJob setKeyEquivalent:@"\r"];
    [jobTitle setStringValue:success ? [NSString stringWithFormat:@"100%%   %@",L7(3001)] : text];
    [self message:success ? L7(3001) : text];
    if (temporaryPath) {
        if (success) {
            NSWindow *parent = self.window.sheetParent;
            [parent endSheet:self.window];
            FileController *manager = (FileController *)parent.windowController;
            NSURL *url = [NSURL fileURLWithPath:temporaryPath];
            if (self.memberType) [manager openTemporaryURL:url type:self.memberType];
            else [manager openTemporaryURL:url];
            return;
        }
        [[NSFileManager defaultManager] removeItemAtPath:temporaryPath.stringByDeletingLastPathComponent error:NULL];
    }
    if (success && activeFormat) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *saved = [NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"CompressionSettings"] ?: @{}];
        [saved setObject:[formatSettings objectForKey:activeFormat] forKey:activeFormat];
        [defaults setObject:saved forKey:@"CompressionSettings"];
    }
    if (!success && mode && completed.result != SZStopped) {
        NSSize size = configuration.frame.size;
        [self.window setContentView:configuration];
        [self.window setContentSize:size];
        [configuration release];
        configuration = nil;
        [self.window makeFirstResponder:password];
    } else if (success && completed.items.count) {
        NSMutableArray *lines = [NSMutableArray array];
        for (NSArray *pair in completed.items) [lines addObject:[pair componentsJoinedByString:@"    "]];
        for (NSView *view in progressView.subviews) [view setHidden:view != jobTitle && view != stopJob];
        [self.window setContentSize:NSMakeSize(660,400)];
        [jobTitle setFrame:NSMakeRect(18,358,624,24)];
        [[output retain] autorelease];
        [output removeFromSuperviewWithoutNeedingDisplay];
        [output setFrame:NSMakeRect(16,54,628,293)];
        [progressView addSubview:output];
        [output setHidden:NO];
        [self message:[lines componentsJoinedByString:@"\n"]];
        [stopJob setFrameOrigin:NSMakePoint(524,12)];
    }
}

- (IBAction)cancel:(id)sender {
    if (job) [job stop];
    else {
        NSWindow *parent = [[self window] sheetParent];
        [parent endSheet:[self window]];
        [(FileController *)[parent windowController] refresh:self];
    }
}

- (BOOL)windowShouldClose:(NSWindow *)window {
    [self cancel:self];
    return NO;
}
@end
