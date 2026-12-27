#import "OXTouchpadView.h"

@interface OXFinger : NSObject
@property (nonatomic, assign) CGPoint start;
@property (nonatomic, assign) CGPoint last;
@property (nonatomic, assign) CGPoint point;
@property (nonatomic, assign) NSTimeInterval began;
@property (nonatomic, assign) BOOL moved;
@end

@implementation OXFinger
@end

@interface OXTouchpadView ()
@property (nonatomic, strong) NSMutableDictionary *fingers;
@property (nonatomic, assign) int peak;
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

- (void)drawRect:(CGRect)rect
{
	(void)rect;
	[[UIColor colorWithRed:216.0 / 255.0 green:210.0 / 255.0 blue:196.0 / 255.0 alpha:1.0] setFill];
	CGFloat r = MIN(self.bounds.size.width, self.bounds.size.height) * 0.028;
	if (r < 10) r = 10;
	for (OXFinger *finger in self.fingers.allValues) {
		[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(finger.point.x - r, finger.point.y - r, r * 2, r * 2)] fill];
	}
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
	for (UITouch *touch in touches) {
		OXFinger *finger = [[OXFinger alloc] init];
		finger.start = [touch locationInView:self];
		finger.last = finger.start;
		finger.point = finger.start;
		finger.began = touch.timestamp;
		self.fingers[[NSValue valueWithNonretainedObject:touch]] = finger;
	}
	if ((int)self.fingers.count > self.peak) self.peak = (int)self.fingers.count;
	[self setNeedsDisplay];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	CGFloat cursor = 1.8;
	CGFloat scroll = 0.35;
	for (UITouch *touch in touches) {
		OXFinger *finger = [self finger:touch];
		if (!finger) continue;
		CGPoint p = [touch locationInView:self];
		if (hypot(p.x - finger.start.x, p.y - finger.start.y) > 8) finger.moved = YES;
		finger.point = p;
	}
	NSArray *alive = self.fingers.allValues;
	if (alive.count == 1) {
		OXFinger *finger = alive[0];
		CGFloat dx = (finger.point.x - finger.last.x) * cursor;
		CGFloat dy = (finger.point.y - finger.last.y) * cursor;
		if (fabs(dx) >= 1 || fabs(dy) >= 1) [self emitButtons:0 dx:[self clamp:dx] dy:[self clamp:dy] wheel:0 pan:0];
		finger.last = finger.point;
	} else if (alive.count >= 2) {
		CGFloat dx = 0, dy = 0;
		for (OXFinger *finger in alive) {
			dx += finger.point.x - finger.last.x;
			dy += finger.point.y - finger.last.y;
			finger.last = finger.point;
			finger.moved = YES;
		}
		dx /= alive.count;
		dy /= alive.count;
		int wheel = [self clamp:(-dy) * scroll];
		int pan = [self clamp:dx * scroll];
		if (wheel || pan) [self emitButtons:0 dx:0 dy:0 wheel:wheel pan:pan];
	}
	[self setNeedsDisplay];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self finish:touches event:event];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self finish:touches event:event];
}

- (void)finish:(NSSet *)touches event:(UIEvent *)event
{
	(void)event;
	BOOL tap = YES;
	for (UITouch *touch in touches) {
		OXFinger *finger = [self finger:touch];
		if (!finger || finger.moved || touch.timestamp - finger.began > 0.3) tap = NO;
		[self.fingers removeObjectForKey:[NSValue valueWithNonretainedObject:touch]];
	}
	if (tap && self.fingers.count == 0) {
		int button = self.peak >= 2 ? 2 : 1;
		[self emitButtons:button dx:0 dy:0 wheel:0 pan:0];
		[self emitButtons:0 dx:0 dy:0 wheel:0 pan:0];
	}
	if (self.fingers.count == 0) self.peak = 0;
	[self setNeedsDisplay];
}

@end
