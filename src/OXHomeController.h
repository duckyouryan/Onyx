#import <UIKit/UIKit.h>

@interface OXHomeController : UIViewController
- (void)saveSnapshot:(NSString *)path;
- (void)showKeyboard:(BOOL)show;
- (void)tapUsage:(int)usage;
- (void)saveLayoutShots;
@end
