#import "OXKeyboardView.h"

static UIColor *OXK(int rgb)
{
	return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1.0];
}

@interface OXKey : NSObject
@property (nonatomic, assign) CGFloat units;
@property (nonatomic, assign) CGRect frame;
@property (nonatomic, assign) CGRect hit;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *alt;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, copy) NSString *fnSymbol;
@property (nonatomic, assign) int usage;
@property (nonatomic, assign) int modifier;
@property (nonatomic, assign) int fnUsage;
@property (nonatomic, assign) int fnConsumer;
@property (nonatomic, assign) BOOL fnKey;
@property (nonatomic, assign) BOOL touchID;
@property (nonatomic, assign) BOOL arrowUp;
@property (nonatomic, assign) BOOL arrowDown;
@property (nonatomic, assign) int down;
@end

@implementation OXKey
@end

@interface OXKeyboardView ()
@property (nonatomic, strong) NSMutableArray *keys;
@property (nonatomic, strong) NSMutableDictionary *touches;
@property (nonatomic, assign) BOOL fnDown;
@end

@implementation OXKeyboardView

- (instancetype)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (!self) return nil;
	_macLayout = YES;
	_keys = [NSMutableArray array];
	_touches = [NSMutableDictionary dictionary];
	self.backgroundColor = OXK(0x151515);
	self.multipleTouchEnabled = YES;
	return self;
}

- (void)setMacLayout:(BOOL)macLayout
{
	_macLayout = macLayout;
	[self setNeedsLayout];
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	[self rebuild];
	[self setNeedsDisplay];
}

- (OXKey *)key:(NSString *)title alt:(NSString *)alt w:(CGFloat)w usage:(int)usage mod:(int)mod
{
	OXKey *key = [[OXKey alloc] init];
	key.title = title;
	key.alt = alt;
	key.units = w;
	key.usage = usage;
	key.modifier = mod;
	return key;
}

- (void)rebuild
{
	CGFloat width = self.bounds.size.width;
	CGFloat height = self.bounds.size.height;
	if (width < 1 || height < 1) return;
	CGFloat u = width / 14.5;
	CGFloat rowH = MIN(0.94 * u, 0.7 * height / 6.0);
	CGFloat gap = u * 0.08;
	CGFloat y0 = height - rowH * 6.0;
	if (y0 < 0) y0 = 0;
	[self.keys removeAllObjects];

	NSArray *rows = @[
		@[
			[self key:@"esc" alt:nil w:1.5 usage:0x29 mod:0],
			[self fkey:1], [self fkey:2], [self fkey:3], [self fkey:4], [self fkey:5], [self fkey:6],
			[self fkey:7], [self fkey:8], [self fkey:9], [self fkey:10], [self fkey:11], [self fkey:12],
			[self touchKey]
		],
		@[
			[self key:@"`" alt:@"~" w:1 usage:0x35 mod:0],
			[self key:@"1" alt:@"!" w:1 usage:0x1e mod:0],
			[self key:@"2" alt:@"@" w:1 usage:0x1f mod:0],
			[self key:@"3" alt:@"#" w:1 usage:0x20 mod:0],
			[self key:@"4" alt:@"$" w:1 usage:0x21 mod:0],
			[self key:@"5" alt:@"%" w:1 usage:0x22 mod:0],
			[self key:@"6" alt:@"^" w:1 usage:0x23 mod:0],
			[self key:@"7" alt:@"&" w:1 usage:0x24 mod:0],
			[self key:@"8" alt:@"*" w:1 usage:0x25 mod:0],
			[self key:@"9" alt:@"(" w:1 usage:0x26 mod:0],
			[self key:@"0" alt:@")" w:1 usage:0x27 mod:0],
			[self key:@"-" alt:@"_" w:1 usage:0x2d mod:0],
			[self key:@"=" alt:@"+" w:1 usage:0x2e mod:0],
			[self deleteKey]
		],
		@[
			[self key:@"tab" alt:nil w:1.5 usage:0x2b mod:0],
			[self letter:@"Q" usage:0x14], [self letter:@"W" usage:0x1a], [self letter:@"E" usage:0x08],
			[self letter:@"R" usage:0x15], [self letter:@"T" usage:0x17], [self letter:@"Y" usage:0x1c],
			[self letter:@"U" usage:0x18], [self letter:@"I" usage:0x0c], [self letter:@"O" usage:0x12],
			[self letter:@"P" usage:0x13],
			[self key:@"[" alt:@"{" w:1 usage:0x2f mod:0],
			[self key:@"]" alt:@"}" w:1 usage:0x30 mod:0],
			[self key:@"\\" alt:@"|" w:1 usage:0x31 mod:0]
		],
		@[
			[self capsKey],
			[self letter:@"A" usage:0x04], [self letter:@"S" usage:0x16], [self letter:@"D" usage:0x07],
			[self letter:@"F" usage:0x09], [self letter:@"G" usage:0x0a], [self letter:@"H" usage:0x0b],
			[self letter:@"J" usage:0x0d], [self letter:@"K" usage:0x0e], [self letter:@"L" usage:0x0f],
			[self key:@";" alt:@":" w:1 usage:0x33 mod:0],
			[self key:@"'" alt:@"\"" w:1 usage:0x34 mod:0],
			[self key:@"return" alt:nil w:1.75 usage:0x28 mod:0]
		],
		@[
			[self shiftKey:0x02],
			[self letter:@"Z" usage:0x1d], [self letter:@"X" usage:0x1b], [self letter:@"C" usage:0x06],
			[self letter:@"V" usage:0x19], [self letter:@"B" usage:0x05], [self letter:@"N" usage:0x11],
			[self letter:@"M" usage:0x10],
			[self key:@"," alt:@"<" w:1 usage:0x36 mod:0],
			[self key:@"." alt:@">" w:1 usage:0x37 mod:0],
			[self key:@"/" alt:@"?" w:1 usage:0x38 mod:0],
			[self shiftKey:0x20]
		],
		[self bottomRow]
	];
	[self markFn:rows];

	CGFloat y = y0;
	for (NSArray *row in rows) {
		CGFloat x = 0;
		for (OXKey *key in row) {
			CGFloat units = key.units > 0 ? key.units : 1;
			CGRect box = CGRectMake(x, y, units * u, rowH);
			key.frame = CGRectInset(box, gap * 0.5, gap * 0.5);
			key.hit = box;
			x += units * u;
			[self.keys addObject:key];
		}
		y += rowH;
	}
	[self splitArrows:u rowH:rowH y:y0 + rowH * 5.0];
}

- (void)splitArrows:(CGFloat)u rowH:(CGFloat)rowH y:(CGFloat)y
{
	(void)y;
	NSMutableArray *extra = [NSMutableArray array];
	for (OXKey *key in self.keys) {
		if (!key.arrowUp) continue;
		CGRect box = key.hit;
		key.title = @"↑";
		key.usage = 0x52;
		key.fnUsage = 0x4b;
		key.frame = CGRectInset(CGRectMake(box.origin.x, box.origin.y, box.size.width, rowH * 0.5), u * 0.04, u * 0.04);
		key.hit = CGRectMake(box.origin.x, box.origin.y, box.size.width, rowH * 0.5);
		OXKey *down = [self key:@"" alt:nil w:1 usage:0x51 mod:0];
		down.symbol = @"arrow.down";
		down.fnSymbol = @"arrow.down.to.line";
		down.arrowDown = YES;
		down.fnUsage = 0x4e;
		down.frame = CGRectInset(CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5), u * 0.04, u * 0.04);
		down.hit = CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5);
		[extra addObject:down];
	}
	[self.keys addObjectsFromArray:extra];
}

- (OXKey *)letter:(NSString *)title usage:(int)usage
{
	return [self key:title alt:nil w:1 usage:usage mod:0];
}

- (OXKey *)fkey:(int)n
{
	OXKey *key = [self key:[NSString stringWithFormat:@"F%d", n] alt:nil w:1 usage:0x39 + n mod:0];
	if (n == 1) { key.fnConsumer = 0x70; key.fnSymbol = @"sun.min"; }
	if (n == 2) { key.fnConsumer = 0x6f; key.fnSymbol = @"sun.max"; }
	if (n == 7) { key.fnConsumer = 0xb6; key.fnSymbol = @"backward"; }
	if (n == 8) { key.fnConsumer = 0xcd; key.fnSymbol = @"playpause"; }
	if (n == 9) { key.fnConsumer = 0xb5; key.fnSymbol = @"forward"; }
	if (n == 10) { key.fnConsumer = 0xe2; key.fnSymbol = @"speaker"; }
	if (n == 11) { key.fnConsumer = 0xea; key.fnSymbol = @"speaker.wave.1"; }
	if (n == 12) { key.fnConsumer = 0xe9; key.fnSymbol = @"speaker.wave.3"; }
	return key;
}

- (OXKey *)touchKey
{
	OXKey *key = [self key:@"" alt:nil w:1 usage:0 mod:0];
	key.symbol = @"touchid";
	key.touchID = YES;
	return key;
}

- (OXKey *)deleteKey
{
	OXKey *key = [self key:@"" alt:nil w:1.5 usage:0x2a mod:0];
	key.symbol = @"delete.left";
	key.fnSymbol = @"delete.right";
	key.fnUsage = 0x4c;
	return key;
}

- (OXKey *)shiftKey:(int)bit
{
	OXKey *key = [self key:@"" alt:nil w:2.25 usage:0 mod:bit];
	key.symbol = @"shift";
	return key;
}

- (OXKey *)capsKey
{
	OXKey *key = [self key:@"" alt:nil w:1.75 usage:0x39 mod:0];
	key.symbol = @"capslock";
	return key;
}

- (NSArray *)bottomRow
{
	NSString *c1 = self.macLayout ? @"" : @"Ctrl";
	NSString *c2 = self.macLayout ? @"" : @"Win";
	NSString *c3 = self.macLayout ? @"" : @"Alt";
	NSString *c4 = self.macLayout ? @"" : @"Alt";
	NSString *c5 = self.macLayout ? @"" : @"Ctrl";
	OXKey *fn = [self key:@"" alt:nil w:1 usage:0 mod:0];
	fn.symbol = @"fn";
	fn.fnKey = YES;
	OXKey *stack = [self key:@"" alt:nil w:1 usage:0x52 mod:0];
	stack.symbol = @"arrow.up";
	stack.fnSymbol = @"arrow.up.to.line";
	stack.arrowUp = YES;
	OXKey *left = [self key:@"" alt:nil w:1 usage:0x50 mod:0];
	left.symbol = @"arrow.left";
	left.fnSymbol = @"arrow.left.to.line";
	left.fnUsage = 0x4a;
	OXKey *right = [self key:@"" alt:nil w:1 usage:0x4f mod:0];
	right.symbol = @"arrow.right";
	right.fnSymbol = @"arrow.right.to.line";
	right.fnUsage = 0x4d;
	return @[
		fn,
		[self mod:c1 symbol:self.macLayout ? @"control" : nil w:1 bit:0x01],
		[self mod:c2 symbol:self.macLayout ? @"option" : nil w:1 bit:self.macLayout ? 0x04 : 0x08],
		[self mod:c3 symbol:self.macLayout ? @"command" : nil w:1.25 bit:self.macLayout ? 0x08 : 0x04],
		[self key:@"" alt:nil w:5 usage:0x2c mod:0],
		[self mod:c4 symbol:self.macLayout ? @"command" : nil w:1.25 bit:self.macLayout ? 0x80 : 0x40],
		[self mod:c5 symbol:self.macLayout ? @"option" : nil w:1 bit:self.macLayout ? 0x40 : 0x10],
		left, stack, right
	];
}

- (OXKey *)mod:(NSString *)title symbol:(NSString *)symbol w:(CGFloat)w bit:(int)bit
{
	OXKey *key = [self key:title alt:nil w:w usage:0 mod:bit];
	key.symbol = symbol;
	return key;
}

- (void)markFn:(NSArray *)rows
{
	for (NSArray *row in rows) {
		for (OXKey *key in row) {
			if ([key.title isEqualToString:@"P"]) key.fnUsage = 0x46;
			if (key.usage == 0x28) key.fnUsage = 0x49;
		}
	}
}

+ (UIImage *)icon:(NSString *)name
{
	static NSMutableDictionary *cache;
	if (!cache) cache = [NSMutableDictionary dictionary];
	UIImage *image = cache[name];
	if (image) return image;
	NSString *file = [name stringByReplacingOccurrencesOfString:@"." withString:@"_"];
	NSString *path = [[NSBundle mainBundle] pathForResource:file ofType:@"png" inDirectory:@"keys"];
	image = [UIImage imageWithContentsOfFile:path];
	if (image) cache[name] = image;
	return image;
}

- (void)drawRect:(CGRect)rect
{
	(void)rect;
	for (OXKey *key in self.keys) {
		UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:key.frame cornerRadius:6.0];
		[(key.down ? OXK(0x303030) : OXK(0x202020)) setFill];
		[path fill];
		NSString *symbol = (self.fnDown && key.fnSymbol.length) ? key.fnSymbol : key.symbol;
		UIImage *icon = symbol.length ? [OXKeyboardView icon:symbol] : nil;
		if (icon) {
			CGFloat side = MIN(key.frame.size.width, key.frame.size.height) * 0.42;
			CGRect box = CGRectMake(CGRectGetMidX(key.frame) - side / 2.0, CGRectGetMidY(key.frame) - side / 2.0, side, side);
			[icon drawInRect:box];
		} else {
		NSString *text = key.title.length ? key.title : @" ";
		UIFont *font = [UIFont systemFontOfSize:MAX(10.0, key.frame.size.height * 0.34)];
		NSDictionary *attrs = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: OXK(0xCFCFCF) };
		CGSize size = [text sizeWithAttributes:attrs];
		CGRect box = CGRectMake(CGRectGetMidX(key.frame) - size.width / 2.0, CGRectGetMidY(key.frame) - size.height / 2.0, size.width, size.height);
		if (key.alt.length) box.origin.y += size.height * 0.15;
		[text drawInRect:box withAttributes:attrs];
		if (key.alt.length) {
			UIFont *small = [UIFont systemFontOfSize:MAX(8.0, font.pointSize * 0.62)];
			NSDictionary *altAttrs = @{ NSFontAttributeName: small, NSForegroundColorAttributeName: OXK(0xCFCFCF) };
			CGSize altSize = [key.alt sizeWithAttributes:altAttrs];
			[key.alt drawAtPoint:CGPointMake(CGRectGetMidX(key.frame) - altSize.width / 2.0, key.frame.origin.y + 3.0) withAttributes:altAttrs];
		}
		}
		if ([key.title isEqualToString:@"F"] || [key.title isEqualToString:@"J"]) {
			CGFloat bw = key.frame.size.width * 0.28;
			CGFloat bh = MAX(2.0, key.frame.size.height * 0.045);
			UIBezierPath *bump = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(CGRectGetMidX(key.frame) - bw / 2.0, CGRectGetMaxY(key.frame) - bh - 4.0, bw, bh) cornerRadius:bh / 2.0];
			[OXK(0xCFCFCF) setFill];
			[bump fill];
		}
	}
}

- (OXKey *)keyAt:(CGPoint)p
{
	OXKey *best = nil;
	CGFloat bestDist = 1e9;
	for (OXKey *key in self.keys) {
		if (CGRectContainsPoint(key.hit, p)) return key;
		CGFloat dx = MAX(key.hit.origin.x - p.x, MAX(0, p.x - CGRectGetMaxX(key.hit)));
		CGFloat dy = MAX(key.hit.origin.y - p.y, MAX(0, p.y - CGRectGetMaxY(key.hit)));
		CGFloat d = dx * dx + dy * dy;
		if (d < bestDist) {
			bestDist = d;
			best = key;
		}
	}
	return best;
}

- (void)emit
{
	int mod = 0;
	int usages[6] = {0, 0, 0, 0, 0, 0};
	int n = 0;
	self.fnDown = NO;
	for (OXKey *key in self.keys) {
		if (!key.down) continue;
		if (key.fnKey) self.fnDown = YES;
		mod |= key.modifier;
	}
	for (OXKey *key in self.keys) {
		if (!key.down || key.fnKey || key.touchID || key.modifier) continue;
		int usage = key.usage;
		if (self.fnDown && key.fnUsage) usage = key.fnUsage;
		if (self.fnDown && key.fnConsumer) continue;
		if (usage && n < 6) usages[n++] = usage;
	}
	if (self.sendKeyboard) self.sendKeyboard(mod, usages, 6);
	int consumer = 0;
	if (self.fnDown) {
		for (OXKey *key in self.keys) {
			if (key.down && key.fnConsumer) consumer = key.fnConsumer;
		}
	}
	if (self.sendConsumer) self.sendConsumer(consumer);
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	for (UITouch *touch in touches) {
		OXKey *key = [self keyAt:[touch locationInView:self]];
		if (!key) continue;
		self.touches[[NSValue valueWithNonretainedObject:touch]] = key;
		key.down++;
		if (key.touchID && key.down == 1 && self.touchIDTapped) self.touchIDTapped();
	}
	[self emit];
	[self setNeedsDisplay];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	for (UITouch *touch in touches) {
		NSValue *idv = [NSValue valueWithNonretainedObject:touch];
		OXKey *was = self.touches[idv];
		OXKey *now = [self keyAt:[touch locationInView:self]];
		if (was == now) continue;
		if (was) was.down = MAX(0, was.down - 1);
		if (now) {
			now.down++;
			self.touches[idv] = now;
		} else {
			[self.touches removeObjectForKey:idv];
		}
	}
	[self emit];
	[self setNeedsDisplay];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self end:touches event:event];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self end:touches event:event];
}

- (void)end:(NSSet *)touches event:(UIEvent *)event
{
	(void)event;
	for (UITouch *touch in touches) {
		NSValue *idv = [NSValue valueWithNonretainedObject:touch];
		OXKey *key = self.touches[idv];
		if (key) key.down = MAX(0, key.down - 1);
		[self.touches removeObjectForKey:idv];
	}
	[self emit];
	[self setNeedsDisplay];
}

- (void)tapUsage:(int)usage
{
	for (OXKey *key in self.keys) {
		if (key.usage == usage) {
			key.down = 1;
			[self emit];
			key.down = 0;
			[self emit];
			[self setNeedsDisplay];
			return;
		}
	}
}

@end
