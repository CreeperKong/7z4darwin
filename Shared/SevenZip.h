#import <Foundation/Foundation.h>
#import "../Engine/Progress.h"
#import <AppKit/AppKit.h>

NSString *L7(unsigned key);
NSString *T7(NSString *name);
NSDictionary *SevenCatalog(NSString *file);
void PopulateLanguages(NSPopUpButton *languages);
void ApplyLanguage(NSPopUpButton *languages);
void ShowPreferences(void);
void LoadLanguage(void);
void TranslateMenu(NSMenu *menu);

@protocol JobDelegate
- (void)finished:(NSString *)text success:(BOOL)success;
@end

@interface ArchiveJob : NSObject {
    BOOL active, stopped, suspended;
}
@property SZOperation operation;
@property(copy) NSString *archive, *destination, *format, *password, *sfx, *algorithm;
@property(copy) NSArray *paths, *properties;
@property(readonly) NSMutableArray *items;
@property(readonly) int result;
@property(readonly) SevenZipProgress stats;
@property uint64_t volume;
@property NSInteger overwrite;
@property BOOL flat, deduplicate, absolute, shared, removeSource;
+ (instancetype)operation:(SZOperation)op archive:(NSString *)path paths:(NSArray *)paths;
- (void)run:(id<JobDelegate>)owner;
- (void)stop;
- (BOOL)isActive;
- (void)setPaused:(BOOL)value;
@end

@interface OptionMenu : NSPopUpButton
@end
@interface JobOutput : NSScrollView
@end
@interface FileList : NSScrollView
@end

@class MeasuredProgress;
@interface ArchiveController : NSWindowController <JobDelegate, NSWindowDelegate> {
    IBOutlet NSTextField *source, *sourceLabel, *destination, *destinationLabel;
    IBOutlet NSButton *sourcePick, *destinationPick, *start, *cancel;
    IBOutlet OptionMenu *format, *level;
    IBOutlet NSTextField *formatLabel, *levelLabel;
    IBOutlet JobOutput *output;
    IBOutlet OptionMenu *method, *dictionary, *solid, *threads, *updateMode, *volumes, *encryption, *word, *pathMode;
    IBOutlet NSButton *sfx, *pause, *sharedFiles, *removeSource, *showKey, *hideNames, *deduplicate;
    IBOutlet NSTextField *wordLabel, *pathModeLabel, *parameters, *parametersLabel, *optionsTitle, *encryptionTitle;
    NSTimer *timer;
    IBOutlet NSProgressIndicator *meter;
    MeasuredProgress *measured;
    NSView *configuration;
    IBOutlet NSView *progressView;
    IBOutlet NSTextField *jobPath, *label0, *label1, *label2, *label4, *label5;
    IBOutlet NSTextField *inputSizeLabel, *outputSizeLabel, *ratioLabel, *inputSize, *outputSize, *ratio;
    BOOL unpacking;
    IBOutlet NSTextField *value0, *value1, *value2, *value4, *value5;
    IBOutlet NSButton *pauseJob, *stopJob;
    IBOutlet NSTextField *jobTitle;
    NSString *temporaryPath;
    NSTimeInterval started, pausedAt;
    BOOL paused;
    IBOutlet NSTextField *methodLabel, *dictionaryLabel, *solidLabel, *threadsLabel;
    IBOutlet NSTextField *updateModeLabel, *volumesLabel, *encryptionLabel;
    IBOutlet NSSecureTextField *password, *confirm;
    IBOutlet NSTextField *passwordLabel, *confirmLabel, *progress;
    NSArray *inputs, *members;
    NSString *mode;
    NSString *activeFormat;
    NSMutableDictionary *formatSettings;
    ArchiveJob *job;
}
@property(copy) NSString *openType, *memberType;
- (void)present:(NSString *)operation paths:(NSArray *)paths members:(NSArray *)names parent:(NSWindow *)parent;
- (void)runTool:(NSString *)title job:(ArchiveJob *)request parent:(NSWindow *)parent;
- (void)openMember:(NSString *)member archive:(NSString *)path directory:(NSString *)dir parent:(NSWindow *)parent;
- (void)setArchivePassword:(NSString *)value;
- (void)updateArchive:(NSString *)path;
- (IBAction)togglePassword:(id)sender;
- (IBAction)pause:(id)sender;
- (IBAction)start:(id)sender;
- (IBAction)cancel:(id)sender;
- (IBAction)sourcePick:(id)sender;
- (IBAction)destinationPick:(id)sender;
@end

@interface FileController : NSWindowController <NSApplicationDelegate, NSToolbarDelegate, NSTableViewDataSource, NSTableViewDelegate, JobDelegate> {
    IBOutlet NSTextField *address, *status;
    IBOutlet FileList *files;
    NSTableView *table;
    NSString *folder, *archive, *prefix;
    NSMutableArray *rows, *entries;
    ArchiveController *dialog;
    ArchiveJob *listing;
    NSString *sortKey, *archivePassword, *openType;
    BOOL flat, reverse, showHidden;
    FileController *otherPanel;
    NSRect singleFrame;
    NSTimer *refreshTimer;
    NSDate *lastChange;
}
- (IBAction)navigate:(id)sender;
- (IBAction)up:(id)sender;
- (IBAction)refresh:(id)sender;
- (IBAction)addItem:(id)sender;
- (IBAction)extractItem:(id)sender;
- (IBAction)testItem:(id)sender;
- (IBAction)copyItem:(id)sender;
- (IBAction)moveItem:(id)sender;
- (IBAction)deleteItem:(id)sender;
- (IBAction)infoItem:(id)sender;
- (void)openPath:(NSString *)path;
- (NSString *)prompt:(NSString *)title value:(NSString *)value secret:(BOOL)secret;
- (void)applyPreferences;
- (void)localize;
- (void)options:(id)sender;
- (void)autoRefresh:(id)sender;
- (void)largeIcons:(id)sender;
- (void)smallIcons:(id)sender;
- (void)toolbarOption:(NSMenuItem *)sender;
- (void)openRow:(id)sender;
- (void)openPanel:(id)sender;
- (void)benchmark:(id)sender;
- (void)formats:(id)sender;
- (void)documentation:(id)sender;
- (void)hashFiles:(NSMenuItem *)sender;
+ (NSArray *)openTypes;
+ (NSMenuItem *)openTypesMenuForTarget:(FileController *)target;
- (void)openWithType:(NSMenuItem *)sender;
- (void)openPath:(NSString *)path type:(NSString *)type;
- (void)openSelected:(id)sender;
- (void)openOutside:(id)sender;
- (void)viewFile:(id)sender;
- (void)editFile:(id)sender;
- (void)renameItem:(id)sender;
- (void)newFolder:(id)sender;
- (void)newFile:(id)sender;
- (void)newLink:(id)sender;
- (void)compareFiles:(id)sender;
- (void)clearSelection:(id)sender;
- (void)invertSelection:(id)sender;
- (void)selectPattern:(id)sender;
- (void)deselectPattern:(id)sender;
- (void)selectType:(id)sender;
- (void)deselectType:(id)sender;
- (void)rootFolder:(id)sender;
- (void)folderHistory:(id)sender;
- (void)addFavorite:(id)sender;
- (void)openFavorite:(id)sender;
- (void)removeFavorite:(id)sender;
- (void)toggleHidden:(id)sender;
- (void)flatView:(id)sender;
- (void)listMode:(id)sender;
- (void)detailsMode:(id)sender;
- (void)sortBy:(id)sender;
- (void)twoPanels:(id)sender;
- (void)splitFile:(id)sender;
- (void)combineFiles:(id)sender;
@end
@interface FileController (Languages)
- (void)chooseLanguage:(id)sender;
@end


@interface FileController (Integration)
- (void)openTemporaryURL:(NSURL *)url;
- (void)openMember:(NSString *)member;
- (void)openMember:(NSString *)member type:(NSString *)type;
- (void)openTemporaryURL:(NSURL *)url type:(NSString *)type;
- (void)receivePaths:(NSArray *)paths action:(NSString *)action;
- (void)finderAction:(NSPasteboard *)board userData:(NSString *)action error:(NSString **)error;
@end
