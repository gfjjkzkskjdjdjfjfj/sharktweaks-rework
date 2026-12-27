#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    const char *identifier;
    const char *machine;
    const char *build;
    // Runtime-sealed public API surface for this exact profile.
    uint64_t capabilities;

    // The disclosure validates its exact kernelcache against the running
    // build, then this profile independently seals the expected static base.
    uint64_t staticKernelBase;
    uint64_t imageSize;
    uint64_t traceRingBase;
    uint64_t traceRingCounter;
    uint64_t scratchBase;
    uint64_t scratchSize;
    uint64_t textExecBase;
    uint64_t textExecProbeSize;
    uint64_t hostVMInfo64ControlBase;
    uint64_t hostVMInfo64DataBase;
    size_t hostVMInfo64Size;
    // Exact-build host_statistics64 cache record used for bounded bulk
    // copyout. Zero disables the cache-pointer backend for that profile.
    uint64_t bulkReadControlBase;
    uint64_t bulkReadDataBase;
    uint32_t bulkReadFlavor;
    uint32_t bulkReadCount;
    // A second frozen cache observes bulkReadControlBase+0x18 as data. This
    // acknowledges each primary-pointer store before it can be dereferenced.
    uint64_t bulkReadAckControlBase;
    uint64_t bulkReadAckDataBase;
    uint32_t bulkReadAckFlavor;
    uint32_t bulkReadAckCount;
    // Optional base of the post-parser {auxiliary, read-envelope} pointer
    // pair.  Zero means the target's caller uses the legacy pair below.
    uint32_t readPostObjectLinkOffset;
    uint32_t readSinkLowPlane;
    uint32_t readSinkHighPlane;
    uint32_t hwxCPUSubtype;

    const char *readTemplate;
    size_t readTemplateSize;
    const char *readTemplateSHA256;
    const char *writeTemplate;
    size_t writeTemplateSize;
    const char *writeTemplateSHA256;
    uint32_t writeLowPlane;
    uint32_t writeHighPlane;
    uint32_t exactBindVectorOffset;
    const char *exactWriteTemplate;
    size_t exactWriteTemplateSize;
    const char *exactWriteTemplateSHA256;
    const char *zeroTemplate;
    size_t zeroTemplateSize;
    const char *zeroTemplateSHA256;
    uint32_t zeroMapCount;
    // Low plane of the traverse frame's spilled procedure pointer used by
    // the exact-write carrier. Zero selects the value implied by
    // zeroMapCount (163 for the two-map carrier, otherwise 165).
    uint32_t callerProcedureLowPlane;

    // Optional static process/sandbox layout fallback. Used when a kernelcache
    // patchfinder result is unavailable; zero disables the fallback.
    uint64_t allprocFallback;
    uint32_t procPidOffsetFallback;
    uint32_t procROOffsetFallback;
    uint32_t procROCredOffsetFallback;
    uint32_t credLabelOffsetFallback;
    uint32_t labelSandboxOffsetFallback;
} KRWTargetProfile;

FOUNDATION_EXPORT const KRWTargetProfile *_Nullable
KRWTargetProfileFind(NSString *machine, NSString *build);

FOUNDATION_EXPORT NSString *KRWTargetProfileName(const KRWTargetProfile *profile);

// "ipad17,2-24A437": the identifier convention shared by static rows,
// kernelcache cache files and patchfinder-derived profiles.
FOUNDATION_EXPORT NSString *KRWTargetIdentifier(NSString *machine,
                                                NSString *build);

// Carrier family used when a profile is derived by the patchfinder.
typedef NS_ENUM(NSInteger, KRWCarrierFamily) {
    KRWCarrierFamilyAutomatic = 0,
    KRWCarrierFamilyH12,  // native H12 read/zero carriers
    KRWCarrierFamilyH16,  // generic read carrier, single-map zero carrier
    KRWCarrierFamilyH18,  // generic read carrier, two-map zero carrier
};

struct KPFResult;

// Builds a profile from patchfinder output for a build that has no static
// row. The returned profile lives for the rest of the process. Returns NULL
// and sets `reason` when the derived geometry cannot drive the bundled
// carriers.
FOUNDATION_EXPORT const KRWTargetProfile *_Nullable
KRWTargetProfileFromPatchfinder(NSString *machine, NSString *build,
                                const void *patchfinderResult,
                                uint32_t hwxCPUSubtype,
                                KRWCarrierFamily family,
                                NSString *_Nullable *_Nullable reason);

// Field-by-field comparison of a static row against patchfinder output.
// Returns the number of mismatching fields and describes them in `report`.
FOUNDATION_EXPORT NSUInteger
KRWTargetProfileCompareWithPatchfinder(const KRWTargetProfile *profile,
                                       const void *patchfinderResult,
                                       NSString *_Nullable *_Nullable report);

NS_ASSUME_NONNULL_END
