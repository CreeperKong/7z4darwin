#import "SevenZip.h"
#include <wchar.h>

// Operations share upstream cancellation state and run one at a time.
@implementation ArchiveJob
static NSOperationQueue *engineQueue;

+ (void)initialize {
    if (self == [ArchiveJob class]) {
        engineQueue = [[NSOperationQueue alloc] init];
        [engineQueue setMaxConcurrentOperationCount:1];
    }
}

+ (instancetype)operation:(SZOperation)op archive:(NSString *)path paths:(NSArray *)paths {
    ArchiveJob *job = [[[self alloc] init] autorelease];
    job.operation = op;
    job.archive = path;
    job.paths = paths;
    return job;
}

- (void)dealloc {
    [_archive release]; [_destination release]; [_format release]; [_password release];
    [_sfx release]; [_algorithm release]; [_paths release]; [_properties release]; [_items release];
    [super dealloc];
}

- (BOOL)isActive { @synchronized(self) { return active; } }
- (void)setPaused:(BOOL)value {
    @synchronized(self) {
        suspended = value;
        if (active && !stopped) SevenZipPause(value);
    }
}
- (void)stop {
    @synchronized(self) {
        stopped = YES;
        if (active) SevenZipCancel();
    }
}

static NSString *string(const wchar_t *s) {
    return [[[NSString alloc] initWithBytes:s length:wcslen(s)*sizeof(*s)
        encoding:NSUTF32LittleEndianStringEncoding] autorelease] ?: @"";
}
static void item(void *context, const wchar_t *path, const wchar_t *size, const wchar_t *packed,
                 const wchar_t *date, const wchar_t *attributes, int folder, int encrypted) {
    @autoreleasepool {
        [(NSMutableArray *)context addObject:@{@"Path":string(path), @"Size":string(size),
            @"Packed Size":string(packed), @"Modified":string(date), @"Attributes":string(attributes),
            @"Folder":folder ? @"+" : @"-", @"Encrypted":@(encrypted)}];
    }
}
static void resultValue(void *context, const char *label, const wchar_t *value) {
    @synchronized((id)context) {
        @autoreleasepool {
            [(NSMutableArray *)context addObject:@[@(label),string(value)]];
        }
    }
}

- (void)run:(id<JobDelegate>)owner {
    _items = [[NSMutableArray alloc] init];
    [engineQueue addOperationWithBlock:^{
        @autoreleasepool {
            SZRequest r = {.operation = _operation, .archive = [_archive UTF8String],
                .destination = [_destination UTF8String], .password = [_password UTF8String],
                .format = [_format UTF8String], .algorithm = [_algorithm UTF8String], .sfx = [_sfx UTF8String],
                .volume = _volume, .overwrite = (int)_overwrite, .flat = _flat, .deduplicate = _deduplicate,
                .absolute = _absolute, .shared = _shared, .removeSource = _removeSource};
            r.count = (unsigned)[_paths count];
            r.propertyCount = (unsigned)[_properties count];
            NSMutableData *storage = [NSMutableData dataWithLength:(1UL+r.count+r.propertyCount)*sizeof(char *)];
            r.paths = [storage mutableBytes];
            r.properties = r.paths + r.count;
            for (unsigned i=0;i<r.count;i++) r.paths[i] = [_paths[i] UTF8String];
            for (unsigned i=0;i<r.propertyCount;i++) r.properties[i] = [_properties[i] UTF8String];
            BOOL run;
            @synchronized(self) {
                run = active = !stopped;
                if (run) { SevenZipPrepare(); SevenZipPause(suspended); }
            }
            _result = run ? SevenZipPerform(&r,_items,item,resultValue) : SZStopped;
            @synchronized(self) {
                active = NO;
                if (stopped) _result = SZStopped;
                SevenZipPause(0);
                _stats = SevenZipStatus();
            }
            self.password = nil;
            [[NSOperationQueue mainQueue] addOperationWithBlock:^{
                NSString *message = _result == SZStopped ? @"Operation canceled." :
                    _result == SZPassword ? @"Password required or incorrect." :
                    _operation == SZList ? @"Cannot open file as an archive." :
                    @"Operation failed. Check the file, password and destination.";
                if (_result == SZFailed && _operation != SZList && [_items count] &&
                    [[_items.lastObject firstObject] isEqual:@"Error"]) message = [_items.lastObject lastObject];
                [owner finished:_result == SZOK ? @"" : message success:_result == SZOK];
            }];
        }
    }];
}
@end
