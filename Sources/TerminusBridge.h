#import <Foundation/Foundation.h>
#include <sys/types.h>

NS_ASSUME_NONNULL_BEGIN

/// True when machine/build is in the iOS 27 Terminus range. The exact target
/// geometry is validated by Terminus's kernelcache patchfinder before any
/// kernel write.
FOUNDATION_EXPORT BOOL FFTerminusDeviceSupported(NSString *machine,
                                                 NSString *build);
FOUNDATION_EXPORT NSString *FFTerminusTargetName(NSString *machine,
                                                 NSString *build);

/// Issues and consumes read-write sandbox extension tokens for the paths
/// FlagFlipper needs, or consumes tokens cached for this boot. The Terminus
/// KRW session is torn down before this returns.
FOUNDATION_EXPORT int FFTerminusPrepare(void (^ _Nullable logger)(NSString *line));
FOUNDATION_EXPORT NSString *FFTerminusLastError(void);
FOUNDATION_EXPORT void FFTerminusCleanup(void);

/// Groups ownership changes so a single temporary Terminus session serves
/// all APFS ownership writes in one flag update. Lazy: no kernel work happens
/// until FFFileSetOwner actually needs it.
FOUNDATION_EXPORT int FFTerminusWriteSessionBegin(void);
FOUNDATION_EXPORT int FFTerminusWriteSessionEnd(void);

/// Sets a file's owner through the active kernel backend. DarkSword calls
/// Lara's APFS helper directly; Terminus activates only for this action and
/// tears down the KRW session when the surrounding write session ends.
FOUNDATION_EXPORT int FFFileSetOwner(const char *path, uid_t uid, gid_t gid);

/// Kernel read/write hooks used by the vendored Lara helper code when the
/// Terminus backend is active.
FOUNDATION_EXPORT BOOL FFTerminusIsActive(void);
FOUNDATION_EXPORT int FFTerminusKRead(uint64_t address, void *buffer,
                                      size_t size);
FOUNDATION_EXPORT int FFTerminusKWrite(uint64_t address, const void *buffer,
                                       size_t size);
FOUNDATION_EXPORT uint64_t FFTerminusOurProc(void);
FOUNDATION_EXPORT uint64_t FFTerminusOurTask(void);
FOUNDATION_EXPORT uint64_t FFTerminusKernelBase(void);
FOUNDATION_EXPORT uint64_t FFTerminusKernelSlide(void);

NS_ASSUME_NONNULL_END
