#import <UIKit/UIKit.h>

@interface OXKeyboardView : UIView
@property (nonatomic, assign) BOOL macLayout;
@property (nonatomic, copy) void (^sendKeyboard)(int modifier, const int *usages, int count);
@property (nonatomic, copy) void (^sendConsumer)(int usage);
@property (nonatomic, copy) void (^touchIDTapped)(void);
- (void)tapUsage:(int)usage;
@end
