#ifndef AnimationTool_h
#define AnimationTool_h

#import <Foundation/Foundation.h>

/// Writes (or resets) UIAnimationDragCoefficient in com.apple.UIKit.plist.
/// preferredExploit is "hotd0g" or "worse_query"; the other route is used as fallback.
NSDictionary *sharkSetAnimationCoefficient(double value, BOOL reset, NSString *preferredExploit);

#endif /* AnimationTool_h */
