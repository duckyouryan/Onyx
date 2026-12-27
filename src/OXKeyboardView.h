#import <UIKit/UIKit.h>

@interface OXKeyboardView : UIView
@property (nonatomic, assign) BOOL macLayout;
@property (nonatomic, copy) void (^sendKeyboard)(int modifier, const int *usages, int count);
@property (nonatomic, copy) void (^sendConsumer)(int usage);
@property (nonatomic, copy) void (^touchIDTapped)(CGRect frame);
+ (UIImage *)icon:(NSString *)name;
- (void)tapUsage:(int)usage;
- (void)releaseAll;
@property (nonatomic, assign) int extraModifier;
+ (CGFloat)heightForWidth:(CGFloat)width screenHeight:(CGFloat)screenHeight;
@end
