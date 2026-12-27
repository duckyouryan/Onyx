#import <UIKit/UIKit.h>

@interface OXTouchpadView : UIView
@property (nonatomic, copy) void (^sendPad)(int buttons, int dx, int dy, int wheel, int pan);
@property (nonatomic, copy) void (^zoomKey)(BOOL down);
@end
