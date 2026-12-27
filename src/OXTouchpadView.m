#import "OXTouchpadView.h"

#import <QuartzCore/QuartzCore.h>

@interface OXFinger : NSObject
@property (nonatomic, assign) CGPoint start;
@property (nonatomic, assign) CGPoint last;
@property (nonatomic, assign) CGPoint point;
@property (nonatomic, assign) NSTimeInterval began;
@property (nonatomic, assign) BOOL moved;
@property (nonatomic, strong) UIView *dot;
@end

@implementation OXFinger
@end

@interface OXTouchpadView ()
@property (nonatomic, strong) NSMutableDictionary *fingers;
@property (nonatomic, assign) int peak;
@property (nonatomic, assign) CGFloat moveX;
@property (nonatomic, assign) CGFloat moveY;
@property (nonatomic, assign) CGFloat scrollX;
@property (nonatomic, assign) CGFloat scrollY;
@property (nonatomic, assign) CGFloat span;
@property (nonatomic, assign) CGFloat spread;
@property (nonatomic, assign) CGFloat travelX;
@property (nonatomic, assign) CGFloat travelY;
@property (nonatomic, assign) CGFloat zoom;
@property (nonatomic, assign) int gesture;
@property (nonatomic, assign) CGFloat velocityX;
@property (nonatomic, assign) CGFloat velocityY;
@property (nonatomic, assign) NSTimeInterval scrolled;
@property (nonatomic, strong) CADisplayLink *momentum;
@end

@implementation OXTouchpadView

- (instancetype)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (!self) return nil;
	_fingers = [NSMutableDictionary dictionary];
	self.backgroundColor = [UIColor colorWithRed:21.0 / 255.0 green:21.0 / 255.0 blue:21.0 / 255.0 alpha:1.0];
	self.multipleTouchEnabled = YES;
	return self;
}

- (UIView *)dotAt:(CGPoint)point
{
	CGSize screen = [UIScreen mainScreen].bounds.size;
	CGFloat r = MAX(18.0, MIN(screen.width, screen.height) * 0.036);
	UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, r * 2, r * 2)];
	dot.backgroundColor = [UIColor colorWithRed:216.0 / 255.0 green:210.0 / 255.0 blue:196.0 / 255.0 alpha:1.0];
	dot.layer.cornerRadius = r;
	dot.userInteractionEnabled = NO;
	dot.center = point;
	[self addSubview:dot];
	return dot;
}

- (CGFloat)currentSpan
{
	NSArray *alive = self.fingers.allValues;
	if (alive.count < 2) return 0;
	OXFinger *a = alive[0];
	OXFinger *b = alive[1];
	return hypot(a.point.x - b.point.x, a.point.y - b.point.y);
}

- (void)endGesture
{
	if (self.gesture == 2 && self.zoomKey) self.zoomKey(NO);
	self.gesture = 0;
}

- (void)emitScroll
{
	CGFloat notch = 24.0;
	int pan = [self clamp:self.scrollX / notch];
	int steps = [self clamp:self.scrollY / notch];
	self.scrollX -= pan * notch;
	self.scrollY -= steps * notch;
	if (pan || steps) [self emitButtons:0 dx:0 dy:0 wheel:steps pan:-pan];
}

- (void)stopMomentum
{
	[self.momentum invalidate];
	self.momentum = nil;
}

- (void)startMomentum
{
	[self stopMomentum];
	self.momentum = [CADisplayLink displayLinkWithTarget:self selector:@selector(glide:)];
	[self.momentum addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)glide:(CADisplayLink *)link
{
	CGFloat dt = link.duration;
	self.scrollX += self.velocityX * dt;
	self.scrollY += self.velocityY * dt;
	[self emitScroll];
	CGFloat decay = pow(0.95, dt * 60.0);
	self.velocityX *= decay;
	self.velocityY *= decay;
	if (hypot(self.velocityX, self.velocityY) < 40.0) [self stopMomentum];
}

- (void)setHidden:(BOOL)hidden
{
	[super setHidden:hidden];
	if (hidden) [self stopMomentum];
}

- (OXFinger *)finger:(UITouch *)touch
{
	return self.fingers[[NSValue valueWithNonretainedObject:touch]];
}

- (void)emitButtons:(int)buttons dx:(int)dx dy:(int)dy wheel:(int)wheel pan:(int)pan
{
	if (self.sendPad) self.sendPad(buttons, dx, dy, wheel, pan);
}

- (int)clamp:(CGFloat)v
{
	if (v > 127) return 127;
	if (v < -127) return -127;
	return (int)v;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	BOOL gliding = self.momentum != nil;
	[self stopMomentum];
	for (UITouch *touch in touches) {
		OXFinger *finger = [[OXFinger alloc] init];
		finger.moved = gliding;
		finger.start = [touch locationInView:self];
		finger.last = finger.start;
		finger.point = finger.start;
		finger.began = touch.timestamp;
		finger.dot = [self dotAt:finger.start];
		if (self.fingers.count == 0) self.moveX = self.moveY = self.scrollX = self.scrollY = 0;
		self.fingers[[NSValue valueWithNonretainedObject:touch]] = finger;
	}
	if ((int)self.fingers.count > self.peak) self.peak = (int)self.fingers.count;
	if (self.fingers.count >= 2) {
		[self endGesture];
		self.span = [self currentSpan];
		self.spread = self.travelX = self.travelY = self.zoom = self.scrollX = self.scrollY = 0;
		self.velocityX = self.velocityY = 0;
		self.scrolled = 0;
	}
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
	CGFloat cursor = 1.8;
	for (UITouch *touch in touches) {
		OXFinger *finger = [self finger:touch];
		if (!finger) continue;
		CGPoint p = [touch locationInView:self];
		if (hypot(p.x - finger.start.x, p.y - finger.start.y) > 8) finger.moved = YES;
		finger.point = p;
		finger.dot.center = p;
	}
	NSArray *alive = self.fingers.allValues;
	if (alive.count == 0) return;
	CGFloat dx = 0, dy = 0;
	for (OXFinger *finger in alive) {
		dx += finger.point.x - finger.last.x;
		dy += finger.point.y - finger.last.y;
		finger.last = finger.point;
	}
	if (alive.count == 1 && self.peak == 1) {
		self.moveX += dx * cursor;
		self.moveY += dy * cursor;
		int x = [self clamp:self.moveX];
		int y = [self clamp:self.moveY];
		self.moveX -= x;
		self.moveY -= y;
		if (x || y) [self emitButtons:0 dx:x dy:y wheel:0 pan:0];
	} else if (alive.count >= 2) {
		CGFloat span = [self currentSpan];
		CGFloat delta = span - self.span;
		self.span = span;
		self.spread += delta;
		self.travelX += dx / alive.count;
		self.travelY += dy / alive.count;
		self.scrollX += dx / alive.count;
		self.scrollY += dy / alive.count;
		NSTimeInterval dt = event.timestamp - self.scrolled;
		if (dt > 0.001) {
			BOOL fresh = dt < 0.1;
			self.velocityX = fresh ? 0.6 * (dx / alive.count / dt) + 0.4 * self.velocityX : 0;
			self.velocityY = fresh ? 0.6 * (dy / alive.count / dt) + 0.4 * self.velocityY : 0;
			self.scrolled = event.timestamp;
		}
		if (self.gesture == 0) {
			CGFloat travel = hypot(self.travelX, self.travelY);
			if (fabs(self.spread) > 24 && fabs(self.spread) > travel * 1.5) {
				self.gesture = 2;
				self.zoom = self.spread;
				delta = 0;
				if (self.zoomKey) self.zoomKey(YES);
			} else if (travel > 16) {
				self.gesture = 1;
			}
		}
		if (self.gesture == 1) {
			[self emitScroll];
		} else if (self.gesture == 2) {
			self.zoom += delta;
			int steps = [self clamp:self.zoom / 30.0];
			self.zoom -= steps * 30.0;
			if (steps) [self emitButtons:0 dx:0 dy:0 wheel:steps pan:0];
		}
	}
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self finish:touches event:event];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self finish:touches event:event];
	[self stopMomentum];
}

- (void)finish:(NSSet *)touches event:(UIEvent *)event
{
	BOOL tap = YES;
	for (UITouch *touch in touches) {
		OXFinger *finger = [self finger:touch];
		if (!finger || finger.moved || touch.timestamp - finger.began > 0.3) tap = NO;
		[finger.dot removeFromSuperview];
		[self.fingers removeObjectForKey:[NSValue valueWithNonretainedObject:touch]];
	}
	if (tap && self.fingers.count == 0) {
		int button = self.peak >= 2 ? 2 : 1;
		[self emitButtons:button dx:0 dy:0 wheel:0 pan:0];
		[self emitButtons:0 dx:0 dy:0 wheel:0 pan:0];
	}
	if (self.fingers.count < 2 && self.gesture == 1 && event.timestamp - self.scrolled < 0.1
		&& hypot(self.velocityX, self.velocityY) > 150.0) [self startMomentum];
	if (self.fingers.count < 2) [self endGesture];
	if (self.fingers.count == 0) self.peak = 0;
}

@end
