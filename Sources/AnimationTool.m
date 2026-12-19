#import "AnimationTool.h"
#import "worse_query.h"
#import "Hotd0gShim.h"
#import "SharkBite.h"

#import <Foundation/Foundation.h>
#include <math.h>

static NSString *const kHDAnimationKey = @"UIAnimationDragCoefficient";

static NSString *HDAnimationUserDir(void) {
    return @"/private/var/mobile/Library/Preferences";
}

static NSString *HDAnimationManagedDir(void) {
    return @"/private/var/Managed Preferences/mobile";
}

static NSString *HDAnimationBackupDir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!docs.length) return nil;
    NSString *dir = [docs stringByAppendingPathComponent:@"AnimationSpeedBackups"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return dir;
}

// MARK: - granting access to a directory

static int64_t HDWorseQueryGrant(NSString *dir, NSString **outError) {
    NSString *group = @"group.io.kitik.worsequery";
    NSString *raw = worse_query_get_app_group();
    if (raw.length) {
        group = [raw containsString:@"/"] ? (raw.lastPathComponent ?: group) : raw;
    }
    BOOL isAppGroup = [dir containsString:@"/var/mobile/Containers/Shared/AppGroup"];
    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    BOOL altFlags = (major == 26) && isAppGroup;

    int64_t handle = worse_query(dir, group, altFlags, false);
    if (handle == -255) {
        // lstat can be denied by the sandbox even though the directory exists;
        // create_dir=YES skips the existence check.
        handle = worse_query(dir, group, altFlags, true);
    }
    if (handle <= 0 && outError) {
        NSString *reason = @"unknown error";
        switch (handle) {
            case -1: reason = @"failed to access group"; break;
            case -2: reason = @"failed to resolve functions"; break;
            case -3: reason = @"failed to create query"; break;
            case -4: reason = @"failed to create symlink"; break;
            case -5: reason = @"query rejected"; break;
            case -6: reason = @"kernel refused extension"; break;
            case -255: reason = @"target doesn't exist"; break;
            default: break;
        }
        *outError = [NSString stringWithFormat:@"worse_query %lld (%@)", (long long)handle, reason];
    }
    return handle;
}

/// Tries the preferred route first, then the other. Returns method name or nil.
static NSString *HDGrantDirectory(NSString *dir, NSString *preferredExploit,
                                  int64_t *outWorseHandle, NSString **outError) {
    if (outWorseHandle) *outWorseHandle = 0;
    NSMutableArray<NSString *> *errors = [NSMutableArray array];
    BOOL preferWorseQuery = [preferredExploit isEqualToString:@"worse_query"];

    if (preferWorseQuery) {
        NSString *wqErr = nil;
        int64_t h = HDWorseQueryGrant(dir, &wqErr);
        if (h > 0) {
            if (outWorseHandle) *outWorseHandle = h;
            return @"worse_query";
        }
        if (wqErr.length) [errors addObject:wqErr];

        NSDictionary *p = hd_photos_grant(dir) ?: @{};
        if ([p[@"ok"] boolValue]) return @"hotd0g/photos";
        NSString *perr = p[@"error"] ?: p[@"detail"] ?: p[@"state"] ?: @"photos grant failed";
        NSDictionary *pc = [p[@"connect"] isKindOfClass:NSDictionary.class] ? p[@"connect"] : nil;
        if (pc) {
            NSString *detail = pc[@"detail"] ?: @"";
            NSString *problem = pc[@"identityProblem"] ?: @"";
            if (detail.length) perr = [perr stringByAppendingFormat:@" (%@)", detail];
            if (problem.length) perr = [perr stringByAppendingFormat:@" identity: %@", problem];
        }
        [errors addObject:[@"hotd0g/photos: " stringByAppendingString:perr]];
    } else {
        // hotd0g photos first (fast, no inode sweep)
        NSDictionary *p = hd_photos_grant(dir) ?: @{};
        if ([p[@"ok"] boolValue]) return @"hotd0g/photos";
        NSString *perr = p[@"error"] ?: p[@"detail"] ?: p[@"state"] ?: @"photos grant failed";
        NSDictionary *pc = [p[@"connect"] isKindOfClass:NSDictionary.class] ? p[@"connect"] : nil;
        if (pc) {
            NSString *detail = pc[@"detail"] ?: @"";
            NSString *problem = pc[@"identityProblem"] ?: @"";
            if (detail.length) perr = [perr stringByAppendingFormat:@" (%@)", detail];
            if (problem.length) perr = [perr stringByAppendingFormat:@" identity: %@", problem];
        }
        [errors addObject:[@"hotd0g/photos: " stringByAppendingString:perr]];

        NSString *wqErr = nil;
        int64_t h = HDWorseQueryGrant(dir, &wqErr);
        if (h > 0) {
            if (outWorseHandle) *outWorseHandle = h;
            return @"worse_query";
        }
        if (wqErr.length) [errors addObject:wqErr];
    }

    // On iOS 27.2 requesting Library/Preferences directly is refused. Try the
    // Library ancestor token (plain bookmark / fid / symlink) first, then the
    // generic parent-directory grants.
    if ([dir hasPrefix:@"/private/var/mobile/Library"]) {
        NSString *libMethod = nil;
        if (sharkbiteTryLibraryAncestorGrant(dir, &libMethod)) return libMethod;
    }
    NSString *symlinkMethod = nil;
    if (sharkbiteTrySymlinkGrant(dir, &symlinkMethod)) return symlinkMethod;
    NSString *parentMethod = nil;
    if (sharkbiteTryParentGrant(dir, &parentMethod)) return parentMethod;

    // LocalStorage fid fallback is skipped here on purpose: on iOS 27.2 Apple
    // refuses Library/Preferences on both hotd0g routes, and the inode sweep
    // takes ~10 s before failing. The profile fallback handles that case.
    if (outError) *outError = [errors componentsJoinedByString:@"; "];
    return nil;
}

// MARK: - plist read/write

static NSData *HDSerializePlist(NSDictionary *dict, NSPropertyListFormat format, NSString **outError) {
    NSError *err = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                              format:format
                                                             options:0
                                                               error:&err];
    if (!data && outError) {
        *outError = [NSString stringWithFormat:@"serialize failed: %@", err.localizedDescription ?: @"unknown"];
    }
    return data;
}

static BOOL HDWriteData(NSString *path, NSData *data, NSString **outError) {
    NSError *err = nil;
    BOOL wrote = [data writeToFile:path options:NSDataWritingAtomic error:&err];
    if (!wrote) {
        // Atomic write needs directory write permission; in-place overwrite
        // works when only the file itself is mobile-writable.
        NSError *err2 = nil;
        wrote = [data writeToFile:path options:0 error:&err2];
        if (!wrote && outError) {
            *outError = [NSString stringWithFormat:@"write failed: %@", err2.localizedDescription ?: err.localizedDescription ?: @"unknown"];
        }
    }
    return wrote;
}

static NSMutableDictionary *HDReadPlist(NSString *path, BOOL *outExists,
                                        NSPropertyListFormat *outFormat, NSString **outError) {
    NSFileManager *fm = NSFileManager.defaultManager;
    *outExists = [fm fileExistsAtPath:path];
    if (outFormat) *outFormat = NSPropertyListXMLFormat_v1_0;
    if (!*outExists) return [NSMutableDictionary dictionary];

    NSError *err = nil;
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&err];
    if (!data) {
        if (outError) *outError = [NSString stringWithFormat:@"read failed: %@", err.localizedDescription ?: @"unknown"];
        return nil;
    }
    if (!data.length) return [NSMutableDictionary dictionary];

    NSPropertyListFormat fmt = NSPropertyListXMLFormat_v1_0;
    NSError *perr = nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListMutableContainersAndLeaves
                                                          format:&fmt
                                                           error:&perr];
    if (![plist isKindOfClass:NSDictionary.class]) {
        if (outError) *outError = [NSString stringWithFormat:@"plist parse failed: %@", perr.localizedDescription ?: @"not a dictionary"];
        return nil;
    }
    if (outFormat) *outFormat = fmt;
    return [plist mutableCopy];
}

static NSDictionary *HDApplyToTarget(NSString *dir, NSString *backupStem,
                                     double value, BOOL reset, NSString *preferredExploit) {
    NSString *path = [dir stringByAppendingPathComponent:@"com.apple.UIKit.plist"];
    int64_t worseHandle = 0;
    NSString *grantError = nil;
    NSString *method = HDGrantDirectory(dir, preferredExploit, &worseHandle, &grantError);
    if (!method) {
        return @{ @"path": path, @"ok": @NO, @"stage": @"grant",
                  @"error": grantError ?: @"sandbox escape failed" };
    }

    NSDictionary *result = nil;
    @try {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *backupDir = HDAnimationBackupDir();
        NSString *backupPath = [backupDir stringByAppendingPathComponent:
                                [backupStem stringByAppendingString:@".orig.plist"]];
        NSString *missingMarker = [backupDir stringByAppendingPathComponent:
                                   [backupStem stringByAppendingString:@".missing"]];

        BOOL exists = NO;
        NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
        NSString *err = nil;
        NSMutableDictionary *dict = HDReadPlist(path, &exists, &format, &err);
        if (!dict) {
            result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": err ?: @"read failed" };
            return result;
        }

        // Save the earliest known state once.
        if (backupDir && ![fm fileExistsAtPath:backupPath] && ![fm fileExistsAtPath:missingMarker]) {
            if (exists) {
                NSData *orig = [NSData dataWithContentsOfFile:path];
                if (orig.length) [orig writeToFile:backupPath atomically:YES];
            } else {
                [@"missing" writeToFile:missingMarker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
            }
        }

        BOOL hasBackup = backupDir && [fm fileExistsAtPath:backupPath];

        if (reset) {
            if (hasBackup) {
                NSData *orig = [NSData dataWithContentsOfFile:backupPath];
                if (!orig.length) {
                    result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": @"backup is empty" };
                    return result;
                }
                NSString *werr = nil;
                if (!HDWriteData(path, orig, &werr)) {
                    result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": werr ?: @"write failed" };
                    return result;
                }
                NSData *check = [NSData dataWithContentsOfFile:path];
                BOOL ok = [check isEqualToData:orig];
                result = @{ @"path": path, @"ok": @(ok), @"method": method, @"action": @"restored",
                            @"error": ok ? @"" : @"verification failed" };
                return result;
            }

            // No backup: remove the key (or delete a file we created).
            BOOL originallyMissing = backupDir && [fm fileExistsAtPath:missingMarker];
            [dict removeObjectForKey:kHDAnimationKey];
            if (originallyMissing && dict.count == 0) {
                NSError *rerr = nil;
                if (exists && ![fm removeItemAtPath:path error:&rerr]) {
                    result = @{ @"path": path, @"ok": @NO, @"method": method,
                                @"error": rerr.localizedDescription ?: @"remove failed" };
                    return result;
                }
                result = @{ @"path": path, @"ok": @YES, @"method": method, @"action": @"removed" };
                return result;
            }
            if (!exists && dict.count == 0) {
                result = @{ @"path": path, @"ok": @YES, @"method": method, @"action": @"noop" };
                return result;
            }
            NSString *serr = nil;
            NSData *out = HDSerializePlist(dict, format, &serr);
            if (!out) {
                result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": serr ?: @"serialize failed" };
                return result;
            }
            NSString *werr = nil;
            if (!HDWriteData(path, out, &werr)) {
                result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": werr ?: @"write failed" };
                return result;
            }
            result = @{ @"path": path, @"ok": @YES, @"method": method, @"action": @"cleared" };
            return result;
        }

        dict[kHDAnimationKey] = @(value);
        NSString *serr = nil;
        NSPropertyListFormat outFormat = exists ? format : NSPropertyListBinaryFormat_v1_0;
        NSData *out = HDSerializePlist(dict, outFormat, &serr);
        if (!out) {
            result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": serr ?: @"serialize failed" };
            return result;
        }
        NSString *werr = nil;
        if (!HDWriteData(path, out, &werr)) {
            result = @{ @"path": path, @"ok": @NO, @"method": method, @"error": werr ?: @"write failed" };
            return result;
        }

        // Read back and confirm the value landed on disk.
        BOOL verifyExists = NO;
        NSPropertyListFormat vfmt = NSPropertyListXMLFormat_v1_0;
        NSString *verr = nil;
        NSMutableDictionary *v = HDReadPlist(path, &verifyExists, &vfmt, &verr);
        NSNumber *stored = v[kHDAnimationKey];
        BOOL ok = [stored isKindOfClass:NSNumber.class] && fabs(stored.doubleValue - value) < 0.0001;
        result = @{ @"path": path, @"ok": @(ok), @"method": method, @"action": @"applied",
                    @"value": @(value), @"error": ok ? @"" : (verr ?: @"verification failed") };
    } @finally {
        if (worseHandle > 0) worse_query_release(worseHandle);
    }
    return result;
}

NSDictionary *sharkSetAnimationCoefficient(double value, BOOL reset, NSString *preferredExploit) {
    NSArray<NSArray<NSString *> *> *targets = @[
        @[HDAnimationUserDir(), @"user"],
        @[HDAnimationManagedDir(), @"managed"],
    ];

    NSMutableArray<NSDictionary *> *results = [NSMutableArray array];
    BOOL anyOK = NO;
    for (NSArray<NSString *> *target in targets) {
        NSDictionary *r = HDApplyToTarget(target[0], target[1], value, reset, preferredExploit ?: @"hotd0g");
        [results addObject:r];
        if ([r[@"ok"] boolValue]) anyOK = YES;
    }

    return @{ @"ok": @(anyOK), @"results": results };
}
