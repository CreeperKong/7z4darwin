#include "../../../Common/MyInitGuid.h"
#include "Progress.h"
#include "../../../Common/UTFConvert.h"
#include "../../../Windows/PropVariant.h"
#include "../../Common/RegisterCodec.h"
#include "../../UI/Common/Bench.h"
#include "../../UI/Common/Extract.h"
#include "../../UI/Common/HashCalc.h"
#include "../../UI/Common/PropIDUtils.h"
#include "../../UI/Console/ConsoleClose.h"
#include "../../UI/Console/ExtractCallbackConsole.h"
#include "../../UI/Console/UpdateCallbackConsole.h"

extern unsigned g_NumCodecs;
extern const CCodecInfo *g_Codecs[];
extern CStdOutStream *g_StdStream, *g_ErrStream;
CStdOutStream *g_StdStream = NULL, *g_ErrStream = NULL;

static UString unicode(const char *s) {
    UString v;
    if (s && !ConvertUTF8ToUnicode(AString(s),v)) throw E_INVALIDARG;
    return v;
}
static HRESULT check() { return NConsoleClose::TestBreakSignal() ? E_ABORT : S_OK; }

struct Results final: IHashCallbackUI, IBenchCallback {
    void *context;
    SZResult emit;
    UString file;
    UInt64 total, files;
    Results(void *c, SZResult e): context(c), emit(e), total(0), files(0) {}
    HRESULT ScanError(const FString &, DWORD) override { return E_FAIL; }
    HRESULT ScanProgress(const CDirItemsStat &, const FString &, bool) override { return check(); }
    HRESULT StartScanning() override { return check(); }
    HRESULT FinishScanning(const CDirItemsStat &) override { return check(); }
    HRESULT SetNumFiles(UInt64) override { return check(); }
    HRESULT SetTotal(UInt64 size) override { total = size; return check(); }
    HRESULT SetCompleted(const UInt64 *n) override {
        if (n) ReportProgress(*n,total,files,file);
        return check();
    }
    HRESULT CheckBreak() override { return check(); }
    HRESULT BeforeFirstFile(const CHashBundle &) override { return check(); }
    HRESULT GetStream(const wchar_t *name, bool) override { file = name; return check(); }
    HRESULT OpenFileError(const FString &, DWORD) override { return E_FAIL; }
    HRESULT SetOperationResult(UInt64, const CHashBundle &hb, bool show) override {
        if (show) {
            ++files;
            emit(context,"File",file);
            FOR_VECTOR(i,hb.Hashers) {
                const CHasherState &hash = hb.Hashers[i];
                char digest[256];
                hash.WriteToString(k_HashCalc_Index_Current,digest);
                emit(context,hash.Name,unicode(digest));
            }
        }
        return check();
    }
    HRESULT AfterLastFile(CHashBundle &) override { ReportProgress(total,total,files); return check(); }
    HRESULT score(const char *name, const CBenchInfo &info, UInt64 rating) {
        char value[96];
        snprintf(value,sizeof(value),"%llu KiB/s    %llu MIPS",
            (unsigned long long)(info.GetUnpackSizeSpeed()/1024),(unsigned long long)(rating/1000000));
        emit(context,name,unicode(value));
        return check();
    }
    HRESULT SetEncodeResult(const CBenchInfo &info, bool done) override {
        return done ? score("Compression",info,info.GetRating_LzmaEnc(1 << 22)) : check();
    }
    HRESULT SetDecodeResult(const CBenchInfo &info, bool done) override {
        return done ? score("Decompression",info,info.GetRating_LzmaDec()) : check();
    }
};

static HRESULT perform(const SZRequest &r, Results &out, SZRow row, bool &passwordNeeded) {
    RINOK(check())
    CREATE_CODECS_OBJECT
    RINOK(codecs->Load())
    Codecs_AddHashArcHandler(codecs);
    CObjectVector<COpenType> types;
    CIntVector excluded;
    if (!ParseOpenTypes(*codecs,unicode(r.format),types)) return E_INVALIDARG;
    if (r.operation == SZFormats) {
        FOR_VECTOR(i,codecs->Formats) out.emit(out.context,"Format",codecs->Formats[i].Name);
        for (unsigned i=0;i<g_NumCodecs;++i) out.emit(out.context,"Codec",unicode(g_Codecs[i]->Name));
        return S_OK;
    }
    if (r.operation == SZBenchmark) {
        CObjectVector<CProperty> props;
        CProperty &p = props.AddNew();
        p.Name = "d"; p.Value = "22";
        return Bench(NULL,&out,props,1,false);
    }
    const UString path = unicode(r.archive);
    COpenCallbackConsole open;
    open.Init(NULL,NULL,NULL,true);
    open.Password = unicode(r.password);
    open.PasswordIsDefined = !open.Password.IsEmpty();
    if (r.operation == SZList) {
        CArchiveLink link;
        COpenOptions options;
        CObjectVector<CProperty> props;
        options.props = &props;
        options.codecs = codecs;
        options.types = &types;
        options.excludedFormats = &excluded;
        options.filePath = path;
        options.stdInMode = false;
        options.stream = NULL;
        HRESULT hr = link.Open_Strict(options,&open);
        passwordNeeded = hr != S_OK && (link.PasswordWasAsked || hr == E_ABORT);
        RINOK(hr)
        UInt32 count;
        IInArchive *arc = link.GetArchive();
        RINOK(arc->GetNumberOfItems(&count))
        const PROPID keys[] = {kpidSize,kpidPackSize,kpidMTime,kpidAttrib,kpidIsDir,kpidEncrypted};
        for (UInt32 i=0;i<count;++i) {
            RINOK(check())
            UString name, values[4];
            bool flags[2] = {};
            RINOK(link.GetArc()->GetItem_Path2(i,name))
            for (unsigned j=0;j<6;++j) {
                NWindows::NCOM::CPropVariant v;
                RINOK(arc->GetProperty(i,keys[j],&v))
                if (j<4) ConvertPropertyToString2(values[j],v,keys[j]);
                else flags[j-4] = v.vt == VT_BOOL && v.boolVal != 0;
            }
            row(out.context,name,values[0],values[1],values[2],values[3],flags[0],flags[1]);
        }
        return S_OK;
    }
    NWildcard::CCensor filter;
    const bool extract = r.operation == SZExtract || r.operation == SZTest;
    const bool internal = extract || r.operation == SZDelete || r.operation == SZRename;
    if (!r.count || r.operation == SZRename) filter.AddPreItem_Wildcard();
    else for (unsigned i=0;i<r.count;i++) filter.AddPreItem_NoWildcard(unicode(r.paths[i]));
    filter.AddPathsToCensor(internal || r.absolute ? NWildcard::k_AbsPath : NWildcard::k_RelatPath);
    filter.ExtendExclude();
    if (r.operation == SZHash) {
        CHashOptions options;
        options.Methods.Add(unicode(r.algorithm));
        AString error;
        return HashCalc(filter,options,error,&out);
    }
    if (extract) {
        CExtractOptions options;
        options.TestMode = r.operation == SZTest;
        options.OutputDir = r.destination ? r.destination : "";
        options.OutDirMode = NExtractOutDirMode::k_Direct;
        options.ElimDup.SetVal_as_Defined(r.deduplicate != 0);
        if (r.flat) options.PathMode = NExtract::NPathMode::kNoPaths;
        using namespace NExtract::NOverwriteMode;
        const EEnum overwrite[] = {kRename,kSkip,kRenameExisting,kOverwrite};
        if ((unsigned)r.overwrite >= 4) return E_INVALIDARG;
        options.OverwriteMode = overwrite[r.overwrite];
        UStringVector paths,full;
        paths.Add(path); full.Add(path);
        CExtractCallbackConsole *cb = new CExtractCallbackConsole;
        CMyComPtr<IFolderArchiveExtractCallback> ref = cb;
        cb->Init(NULL,NULL,&g_StdOut,false);
        cb->PasswordIsDefined = open.PasswordIsDefined;
        cb->Password = open.Password;
        UString error;
        CDecompressStat stats;
        stats.Clear();
        HRESULT hr = Extract(codecs,types,excluded,paths,full,filter.Pairs.Front().Head,
            options,cb,cb,cb,NULL,error,stats);
        if (!error.IsEmpty()) out.emit(out.context,"Error",error);
        if (cb->NumCantOpenArcs || cb->NumArcsWithError || cb->NumFileErrors || cb->NumOpenArcErrors) hr = E_FAIL;
        if (hr == S_OK) {
            ReportProgress(stats.UnpackSize,stats.UnpackSize,stats.NumFiles);
            ReportSizes(stats.PackSize,stats.UnpackSize);
        }
        return hr;
    }
    if (!r.count) return E_INVALIDARG;
    CUpdateOptions options;
    options.SetActionCommand_Add();
    using namespace NUpdateArchive;
    CActionSet &actions = options.Commands[0].ActionSet;
    if (r.operation == SZUpdate) actions = k_ActionSet_Update;
    if (r.operation == SZFreshen) actions = k_ActionSet_Fresh;
    if (r.operation == SZDelete) actions = k_ActionSet_Delete;
    if (r.operation == SZRename) {
        if (r.count != 2) return E_INVALIDARG;
        options.RenameMode = true;
        CRenamePair &pair = options.RenamePairs.AddNew();
        pair.WildcardParsing = false;
        pair.OldName = unicode(r.paths[0]); pair.NewName = unicode(r.paths[1]);
        if (!pair.Prepare()) return E_INVALIDARG;
    }
    if (r.absolute) options.PathMode = NWildcard::k_AbsPath;
    options.OpenShareForWrite = r.shared != 0;
    options.DeleteAfterCompressing = r.removeSource != 0;
    if (r.sfx) { options.SfxMode = true; options.SfxModule = r.sfx; }
    if (r.volume) options.VolumesSizes.Add(r.volume);
    for (unsigned i=0;i<r.propertyCount;i++) {
        UString setting = unicode(r.properties[i]);
        int pos = setting.Find(L'=');
        CProperty &p = options.MethodMode.Properties.AddNew();
        p.Name = pos < 0 ? setting : setting.Left((unsigned)pos);
        if (pos >= 0) p.Value = setting.Ptr((unsigned)pos+1);
    }
    CUpdateCallbackConsole cb;
    cb.Init(NULL,NULL,&g_StdOut,false);
    cb.PasswordIsDefined = open.PasswordIsDefined;
    cb.Password = open.Password;
    CUpdateErrorInfo error;
    HRESULT hr = UpdateArchive(codecs,types,path,filter,options,error,&open,&cb,true);
    if (!error.Message.IsEmpty()) out.emit(out.context,"Error",unicode(error.Message));
    if (!cb.FailedFiles.Paths.IsEmpty() || !cb.ScanErrors.Paths.IsEmpty()) return E_FAIL;
    return hr;
}

extern "C" __attribute__((visibility("default")))
int SevenZipPerform(const SZRequest *request, void *ctx, SZRow row, SZResult emit) {
    ReportProgress(0,0,0);
    bool passwordNeeded = false;
    HRESULT hr = E_FAIL;
    Results out(ctx,emit);
    try { hr = perform(*request,out,row,passwordNeeded); }
    catch (...) { hr = E_FAIL; }
    if (__atomic_exchange_n(&NConsoleClose::g_BreakCounter,0u,__ATOMIC_RELAXED)) return SZStopped;
    return hr == S_OK ? SZOK : passwordNeeded ? SZPassword : SZFailed;
}

// UpdateArchive calls this only for relative SFX stubs. AppKit supplies an absolute bundle path.
namespace NWindows { namespace NDLL {
FString GetModuleDirPrefix();
FString GetModuleDirPrefix() { return FString("./"); }
}}
