// One operation at a time. UI queries and pause/cancel run on the main thread.
#include "Progress.h"
#include "../../../Common/Lang.h"
#include <pthread.h>
#include <wchar.h>
#include "../../UI/Console/PercentPrinter.h"
static pthread_mutex_t gate = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t resumed = PTHREAD_COND_INITIALIZER;
static bool paused;
static SevenZipProgress current;

void WaitIfPaused() {
    pthread_mutex_lock(&gate);
    while (paused) pthread_cond_wait(&resumed, &gate);
    pthread_mutex_unlock(&gate);
}

void ReportSizes(uint64_t input, uint64_t output) {
    pthread_mutex_lock(&gate);
    if (input != UINT64_MAX) { current.inputSize = input; current.hasInput = 1; }
    if (output != UINT64_MAX) { current.outputSize = output; current.hasOutput = 1; }
    pthread_mutex_unlock(&gate);
}

void ReportProgress(uint64_t completed, uint64_t total, uint64_t files, const wchar_t *name) {
    pthread_mutex_lock(&gate);
    current.completed = completed;
    current.total = total;
    current.files = files;
    if (name && *name) {
        wcsncpy(current.name,name,511);
        current.name[511] = 0;
    }
    pthread_mutex_unlock(&gate);
}

extern "C" __attribute__((visibility("default")))
SevenZipProgress SevenZipStatus() {
    pthread_mutex_lock(&gate);
    SevenZipProgress result = current;
    pthread_mutex_unlock(&gate);
    return result;
}

extern "C" __attribute__((visibility("default")))
void SevenZipPause(int pause) {
    pthread_mutex_lock(&gate);
    paused = pause != 0;
    if (!paused) pthread_cond_broadcast(&resumed);
    pthread_mutex_unlock(&gate);
}

typedef void (*LanguageSink)(void *, unsigned, const wchar_t *);
extern "C" int SevenZipLanguage(const char *, void *, LanguageSink);
extern "C" __attribute__((visibility("default")))
int SevenZipLanguage(const char *path, void *context, LanguageSink sink) {
    try {
        CLang lang;
        if (!lang.Open(path, "7-Zip")) return 0;
        for (unsigned i = 0; i < lang._ids.Size(); ++i)
            sink(context, lang._ids[i], lang.Get_by_index(i));
        return 1;
    } catch (...) { return 0; }
}
#include "../../UI/Console/ConsoleClose.h"

extern "C" __attribute__((visibility("default")))
void SevenZipCancel(void) {
    __atomic_store_n(&NConsoleClose::g_BreakCounter, 1u, __ATOMIC_RELAXED);
    SevenZipPause(0);
}

// Reset while ArchiveJob still owns its lock, before exposing the next active job.
extern "C" __attribute__((visibility("default")))
void SevenZipPrepare(void) {
    __atomic_store_n(&NConsoleClose::g_BreakCounter,0u,__ATOMIC_RELAXED);
    pthread_mutex_lock(&gate);
    current = SevenZipProgress();
    pthread_mutex_unlock(&gate);
}

// The common update/extract callbacks populate this state even without log streams.
CPercentPrinter::~CPercentPrinter() {}
void CPercentPrinterState::ClearCurState() { *this = CPercentPrinterState(); }
void CPercentPrinter::ClosePrint(bool) {}
void CPercentPrinter::Print() { ReportProgress(Completed,Total,Files,FileName); }
