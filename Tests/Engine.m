#import "SevenZip.h"

@interface TestJob : NSObject <JobDelegate>
@property BOOL done, ok;
@property(copy) NSString *output;
@end

@implementation TestJob
- (void)finished:(NSString *)text success:(BOOL)success {
    self.output = text;
    self.ok = success;
    self.done = YES;
}
- (void)dealloc { [_output release]; [super dealloc]; }
@end

static NSArray *run(ArchiveJob *job, NSString *key, BOOL expected) {
    TestJob *result = [[[TestJob alloc] init] autorelease];
    job.password = key;
    [job run:result];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!result.done && [deadline timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    if (!result.done || result.ok != expected) {
        NSLog(@"Unexpected result for %@\n%@", @(job.operation), result.output);
        exit(1);
    }
    return job.items;
}

void checkEngine(NSString *dir) {
    NSString *file = [dir stringByAppendingPathComponent:@"example.txt"];
    TestJob *result = [[[TestJob alloc] init] autorelease];
    ArchiveJob *job = [ArchiveJob operation:SZAdd archive:[dir stringByAppendingPathComponent:@"pause.7z"] paths:@[file]];
    [job setPaused:YES];
    [job run:result];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
    if (result.done || ![job isActive]) { NSLog(@"Failure pausing"); exit(1); }
    [job setPaused:NO];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!result.done && [deadline timeIntervalSinceNow]>0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    if (!result.ok) { NSLog(@"Failure resuming"); exit(1); }
    NSLog(@"Pause and resume passed");
    for (NSString *type in @[@"7z", @"zip", @"tar", @"xz", @"gzip", @"bzip2", @"wim"]) {
        NSString *archive = [dir stringByAppendingPathComponent:[@"formats." stringByAppendingString:type]];
        ArchiveJob *add = [ArchiveJob operation:SZAdd archive:archive paths:@[file]];
        add.format = type;
        run(add,nil,YES);
        run([ArchiveJob operation:SZTest archive:archive paths:nil],nil,YES);
    }
    NSString *protected = [dir stringByAppendingPathComponent:@"secret.7z"];
    ArchiveJob *add = [ArchiveJob operation:SZAdd archive:protected paths:@[file]];
    add.properties = @[@"he=on"];
    run(add,@"test-only",YES);
    run([ArchiveJob operation:SZTest archive:protected paths:nil],@"invalid",NO);
    run([ArchiveJob operation:SZTest archive:protected paths:nil],@"test-only",YES);
    ArchiveJob *locked = [ArchiveJob operation:SZList archive:protected paths:nil];
    run(locked,nil,NO);
    NSCAssert(locked.result == SZPassword,@"Request password");
    run([ArchiveJob operation:SZList archive:protected paths:nil],@"test-only",YES);
    NSString *editable = [dir stringByAppendingPathComponent:@"formats.7z"];
    run([ArchiveJob operation:SZRename archive:editable paths:@[@"example.txt",@"renamed.txt"]],nil,YES);
    run([ArchiveJob operation:SZUpdate archive:editable paths:@[file]],nil,YES);
    run([ArchiveJob operation:SZDelete archive:editable paths:@[@"renamed.txt"]],nil,YES);
    NSArray *listing = run([ArchiveJob operation:SZList archive:editable paths:nil],nil,YES);
    NSCAssert(listing.count==1 && [listing[0][@"Path"] isEqual:@"example.txt"],@"Archive edits");
    NSString *name = @"equals = one\n\nPath = two.txt";
    NSString *odd = [dir stringByAppendingPathComponent:name];
    [@"test" writeToFile:odd atomically:YES encoding:4 error:NULL];
    run([ArchiveJob operation:SZAdd archive:editable paths:@[odd]],nil,YES);
    listing = run([ArchiveJob operation:SZList archive:editable paths:nil],nil,YES);
    NSCAssert([[listing valueForKey:@"Path"] containsObject:name],@"Lossless names");
    ArchiveJob *hash = [ArchiveJob operation:SZHash archive:nil paths:@[file]];
    hash.algorithm = @"*";
    NSCAssert(run(hash,nil,YES).count>2,@"Checksums");
    NSArray *formats = run([ArchiveJob operation:SZFormats archive:nil paths:nil],nil,YES);
    NSCAssert([formats containsObject:(@[@"Format",@"Rar5"])],@"Rar5");
    NSString *volumes = [dir stringByAppendingPathComponent:@"split.7z"];
    add = [ArchiveJob operation:SZAdd archive:volumes paths:@[file]];
    add.volume = 50;
    run(add,nil,YES);
    run([ArchiveJob operation:SZTest archive:[volumes stringByAppendingString:@".001"] paths:nil],nil,YES);
    NSLog(@"Formats, encryption, archive edits, checksums and volumes passed");
}

@interface ArchiveController (SettingsTest)
- (NSArray *)compressionProperties;
@end

static void choose(NSPopUpButton *menu, NSString *title) {
    [menu selectItemWithTitle:title];
    if (![[menu titleOfSelectedItem] isEqual:title]) abort();
    [menu sendAction:[menu action] to:[menu target]];
}

void checkSettings(ArchiveController *dialog, NSString *base) {
    NSPopUpButton *format = [dialog valueForKey:@"format"];
    NSPopUpButton *level = [dialog valueForKey:@"level"];
    NSPopUpButton *method = [dialog valueForKey:@"method"];
    NSPopUpButton *dict = [dialog valueForKey:@"dictionary"];
    NSPopUpButton *word = [dialog valueForKey:@"word"];
    NSPopUpButton *solid = [dialog valueForKey:@"solid"];
    NSCAssert([level selectedTag]==5 && [[method titleOfSelectedItem] isEqual:@"LZMA2"] &&
        [dict selectedTag]==(32<<20) && [word selectedTag]==32 && [solid selectedTag]==(8L<<30),@"7z defaults");
    choose(dict,@"1 MB");
    NSCAssert([solid selectedTag]==(256<<20),@"Dictionary drives solid block size");
    choose(level,@"9 - Ultra");
    NSCAssert([dict selectedTag]==(256<<20) && [word selectedTag]==64,@"Ultra");
    choose(level,@"0 - Store");
    NSCAssert(![dict isEnabled] && ![word isEnabled] && ![method numberOfItems],@"Store");
    choose(format,@"zip");
    choose(format,@"7z");
    NSCAssert([level selectedTag]==0,@"Keep separate settings per format");
    choose(level,@"5 - Normal");
    choose(method,@"PPMd");
    choose(level,@"7 - Maximum");
    NSCAssert([[method titleOfSelectedItem] isEqual:@"LZMA2"],@"Level resets codec defaults");
    choose(level,@"5 - Normal");
    NSString *dir = [base stringByAppendingPathComponent:@"options"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:NULL];
    for (NSString *type in [format itemTitles]) {
        choose(format,type);
        if ([type isEqual:@"zip"]) {
            NSCAssert([level numberOfItems]==6 && [dict selectedTag]==32768 && ![dict isEnabled],@"ZIP");
        }
        NSArray *methods = [method numberOfItems] ? [method itemTitles] : @[@"Store"];
        for (NSString *name in methods) {
            if ([method numberOfItems]) choose(method,name);
            NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@",name,type]];
            ArchiveJob *add = [ArchiveJob operation:SZAdd archive:path paths:@[[base stringByAppendingPathComponent:@"example.txt"]]];
            add.format = type;
            add.properties = [dialog compressionProperties];
            NSLog(@"Checking %@ %@ %@",type,name,add.properties);
            run(add,nil,YES);
            run([ArchiveJob operation:SZTest archive:path paths:nil],nil,YES);
        }
    }
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    choose(format,@"7z");
    choose(level,@"5 - Normal");
    NSLog(@"Dynamic compression settings passed");
}
