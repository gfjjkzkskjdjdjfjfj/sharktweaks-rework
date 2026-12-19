#ifndef SharkBite_h
#define SharkBite_h

#import <Foundation/Foundation.h>

/// Research probes ("SharkBite Lab").
NSDictionary *sharkbiteProbeParentGrants(void);
NSDictionary *sharkbiteProbeMCMVariants(void);
NSDictionary *sharkbiteProbeDirectPrefs(void);
NSDictionary *sharkbiteProbeSymlink(void);
NSDictionary *sharkbiteProbeFIDParent(void);
NSDictionary *sharkbiteProbeSystemGroups(void);
NSDictionary *sharkbiteProbeLibraryAncestor(void);
BOOL sharkbiteTryLibraryAncestorGrant(NSString *targetDir, NSString **outMethod);

/// Tries to reach targetDir by granting one of its parent directories with
/// hotd0g Photos traversal (in case the directory token covers descendants).
BOOL sharkbiteTryParentGrant(NSString *targetDir, NSString **outMethod);

/// Tries to grant a symlink inside the app's own container pointing at targetDir.
BOOL sharkbiteTrySymlinkGrant(NSString *targetDir, NSString **outMethod);

#endif /* SharkBite_h */
