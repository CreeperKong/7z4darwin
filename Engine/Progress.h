#pragma once
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct { uint64_t completed, total, files, inputSize, outputSize; int hasInput, hasOutput; wchar_t name[512]; } SevenZipProgress;
typedef enum { SZList, SZAdd, SZUpdate, SZFreshen, SZDelete, SZRename, SZExtract, SZTest, SZHash, SZFormats, SZBenchmark } SZOperation;
typedef struct {
    SZOperation operation;
    const char *archive, *destination, *format, *password, *sfx, *algorithm;
    const char **paths, **properties;
    unsigned count, propertyCount;
    uint64_t volume;
    int overwrite, flat, deduplicate, absolute, shared, removeSource;
} SZRequest;
typedef void (*SZRow)(void *, const wchar_t *, const wchar_t *, const wchar_t *, const wchar_t *, const wchar_t *, int, int);
typedef void (*SZResult)(void *, const char *, const wchar_t *);
enum { SZOK, SZFailed, SZPassword, SZStopped };
int SevenZipPerform(const SZRequest *, void *, SZRow, SZResult);
void SevenZipPrepare(void);
void SevenZipCancel(void);
void SevenZipPause(int pause);
SevenZipProgress SevenZipStatus(void);
#ifdef __cplusplus
}
void ReportProgress(uint64_t completed, uint64_t total, uint64_t files, const wchar_t *name = NULL);
void ReportSizes(uint64_t input, uint64_t output);
void WaitIfPaused();
#endif
