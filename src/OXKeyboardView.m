#import "OXKeyboardView.h"

#import <CoreText/CoreText.h>
#import <stdio.h>
#import <time.h>
#import <sys/stat.h>

static UIColor *OXK(int rgb)
{
	return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1.0];
}

static UIFont *OXFont(CGFloat size)
{
	UIFont *font = [UIFont fontWithName:@"SFCompactText-Regular" size:size];
	return font ?: [UIFont systemFontOfSize:size];
}

static NSAttributedString *OXText(NSString *text, NSDictionary *attrs)
{
	return [[NSAttributedString alloc] initWithString:text attributes:attrs];
}

static CGRect OXInk(NSString *text, NSDictionary *attrs)
{
	UIFont *font = attrs[NSFontAttributeName];
	CTFontRef ct = CTFontCreateWithName((__bridge CFStringRef)font.fontName, font.pointSize, NULL);
	NSDictionary *coreAttrs = @{ (__bridge NSString *)kCTFontAttributeName: (__bridge id)ct };
	CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)OXText(text, coreAttrs));
	CGRect ink = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
	CFRelease(line);
	CFRelease(ct);
	return ink;
}

static FILE *OXLogFile(void)
{
	static FILE *fp;
	static int ready;
	if (!ready) {
		ready = 1;
		mkdir("/var/mobile/Library/Onyx", 0755);
		fp = fopen("/var/mobile/Library/Onyx/app.log", "a");
	}
	return fp;
}

static void OXLog(NSString *line)
{
	FILE *fp = OXLogFile();
	if (!fp || !line) return;
	const char *utf = [line UTF8String];
	if (!utf) return;
	time_t now = time(NULL);
	struct tm tm;
	localtime_r(&now, &tm);
	fprintf(fp, "%02d:%02d:%02d %s\n", tm.tm_hour, tm.tm_min, tm.tm_sec, utf);
	fflush(fp);
}

static void OXUncaught(NSException *ex)
{
	OXLog([NSString stringWithFormat:@"UNCAUGHT name=%@ reason=%@ stack=%@ addrs=%@",
		ex.name, ex.reason, [ex callStackSymbols], [ex callStackReturnAddresses]]);
}

static BOOL OXModSymbol(NSString *symbol)
{
	return [symbol isEqualToString:@"control"] || [symbol isEqualToString:@"option"] || [symbol isEqualToString:@"command"];
}

@interface OXKey : NSObject
@property (nonatomic, assign) CGFloat units;
@property (nonatomic, assign) CGRect frame;
@property (nonatomic, assign) CGRect hit;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *alt;
@property (nonatomic, copy) NSString *rus;
@property (nonatomic, copy) NSString *altRus;
@property (nonatomic, assign) BOOL digit;
@property (nonatomic, assign) CGFloat extraPad;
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
@property (nonatomic, assign) BOOL arrowSide;
@property (nonatomic, assign) BOOL letter;
@property (nonatomic, assign) BOOL caps;
@property (nonatomic, assign) int down;
@property (nonatomic, assign) BOOL latched;
@property (nonatomic, assign) int corner;
- (BOOL)active;
@end

@implementation OXKey
- (BOOL)active
{
	return self.down > 0 || self.latched;
}
@end

static NSString *OXKeyDesc(OXKey *key)
{
	if (!key) return @"nil";
	return [NSString stringWithFormat:@"title=%@ alt=%@ rus=%@ altRus=%@ digit=%d sym=%@ fnSym=%@ usage=%d mod=%d fnUsage=%d fnCons=%d fnKey=%d touch=%d caps=%d letter=%d side=%d down=%d",
		key.title, key.alt, key.rus, key.altRus, key.digit, key.symbol, key.fnSymbol, key.usage, key.modifier, key.fnUsage, key.fnConsumer,
		key.fnKey, key.touchID, key.caps, key.letter, key.arrowSide, key.down];
}

@interface OXKeyboardView ()
@property (nonatomic, strong) NSMutableArray *keys;
@property (nonatomic, strong) NSMutableDictionary *touches;
@property (nonatomic, assign) BOOL fnDown;
@property (nonatomic, assign) BOOL capsLock;
@end

@implementation OXKeyboardView

+ (void)load
{
	NSSetUncaughtExceptionHandler(&OXUncaught);
	OXLog(@"exception handler installed");
}

+ (CGFloat)heightForWidth:(CGFloat)width screenHeight:(CGFloat)screenHeight
{
	if (width < 1 || screenHeight < 1) return 0;
	CGFloat u = width / 14.5;
	CGFloat rowH = MIN(0.94 * u, 0.7 * screenHeight / 6.0);
	return rowH * 6.0;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (!self) return nil;
	_macLayout = YES;
	_keys = [NSMutableArray array];
	_touches = [NSMutableDictionary dictionary];
	self.backgroundColor = OXK(0x151515);
	self.multipleTouchEnabled = YES;
	OXLog(@"keyboard init");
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
	CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
	CGFloat u = width / 14.5;
	CGFloat rowH = MIN(0.94 * u, 0.7 * screenH / 6.0);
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
			[self letter:@"Q" usage:0x14 rus:@"Й"], [self letter:@"W" usage:0x1a rus:@"Ц"], [self letter:@"E" usage:0x08 rus:@"У"],
			[self letter:@"R" usage:0x15 rus:@"К"], [self letter:@"T" usage:0x17 rus:@"Е"], [self letter:@"Y" usage:0x1c rus:@"Н"],
			[self letter:@"U" usage:0x18 rus:@"Г"], [self letter:@"I" usage:0x0c rus:@"Ш"], [self letter:@"O" usage:0x12 rus:@"Щ"],
			[self letter:@"P" usage:0x13 rus:@"З"],
			[self key:@"[" alt:@"{" w:1 usage:0x2f mod:0],
			[self key:@"]" alt:@"}" w:1 usage:0x30 mod:0],
			[self key:@"\\" alt:@"|" w:1 usage:0x31 mod:0]
		],
		@[
			[self capsKey],
			[self letter:@"A" usage:0x04 rus:@"Ф"], [self letter:@"S" usage:0x16 rus:@"Ы"], [self letter:@"D" usage:0x07 rus:@"В"],
			[self letter:@"F" usage:0x09 rus:@"А"], [self letter:@"G" usage:0x0a rus:@"П"], [self letter:@"H" usage:0x0b rus:@"Р"],
			[self letter:@"J" usage:0x0d rus:@"О"], [self letter:@"K" usage:0x0e rus:@"Л"], [self letter:@"L" usage:0x0f rus:@"Д"],
			[self key:@";" alt:@":" w:1 usage:0x33 mod:0],
			[self key:@"'" alt:@"\"" w:1 usage:0x34 mod:0],
			[self key:@"return" alt:nil w:1.75 usage:0x28 mod:0]
		],
		@[
			[self shiftKey:0x02],
			[self letter:@"Z" usage:0x1d rus:@"Я"], [self letter:@"X" usage:0x1b rus:@"Ч"], [self letter:@"C" usage:0x06 rus:@"С"],
			[self letter:@"V" usage:0x19 rus:@"М"], [self letter:@"B" usage:0x05 rus:@"И"], [self letter:@"N" usage:0x11 rus:@"Т"],
			[self letter:@"M" usage:0x10 rus:@"Ь"],
			[self key:@"," alt:@"<" w:1 usage:0x36 mod:0],
			[self key:@"." alt:@">" w:1 usage:0x37 mod:0],
			[self key:@"/" alt:@"?" w:1 usage:0x38 mod:0],
			[self shiftKey:0x20]
		],
		[self bottomRow]
	];
	[self markFn:rows];
	[self markCorners:rows];
	[self markRussian:rows];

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
		if (key.arrowUp) {
			CGRect box = key.hit;
			key.usage = 0x52;
			key.fnUsage = 0x4b;
			key.frame = CGRectInset(CGRectMake(box.origin.x, box.origin.y, box.size.width, rowH * 0.5), u * 0.04, u * 0.04);
			key.hit = CGRectMake(box.origin.x, box.origin.y, box.size.width, rowH * 0.5);
			OXKey *down = [self key:@"" alt:nil w:1 usage:0x51 mod:0];
			// No arrowtriangle.down.fill in sf-symbols/regular; PNG is the outer contour of arrowtriangle.down.
			down.symbol = @"arrowtriangle.down";
			down.fnSymbol = @"arrow.down.to.line";
			down.arrowDown = YES;
			down.fnUsage = 0x4e;
			down.frame = CGRectInset(CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5), u * 0.04, u * 0.04);
			down.hit = CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5);
			[extra addObject:down];
		} else if (key.arrowSide) {
			CGRect box = key.hit;
			key.frame = CGRectInset(CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5), u * 0.04, u * 0.04);
			key.hit = CGRectMake(box.origin.x, box.origin.y + rowH * 0.5, box.size.width, rowH * 0.5);
		}
	}
	[self.keys addObjectsFromArray:extra];
}

- (OXKey *)letter:(NSString *)title usage:(int)usage rus:(NSString *)rus
{
	OXKey *key = [self key:title alt:nil w:1 usage:usage mod:0];
	key.letter = YES;
	key.rus = rus;
	return key;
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
	key.caps = YES;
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
	fn.symbol = @"globe";
	fn.fnKey = YES;
	OXKey *stack = [self key:@"" alt:nil w:1 usage:0x52 mod:0];
	// No arrowtriangle.up.fill; PNG is the outer contour of arrowtriangle.up.
	stack.symbol = @"arrowtriangle.up";
	stack.fnSymbol = @"arrow.up.to.line";
	stack.arrowUp = YES;
	OXKey *left = [self key:@"" alt:nil w:1 usage:0x50 mod:0];
	left.symbol = @"arrowtriangle.left";
	left.fnSymbol = @"arrow.left.to.line";
	left.fnUsage = 0x4a;
	left.arrowSide = YES;
	OXKey *right = [self key:@"" alt:nil w:1 usage:0x4f mod:0];
	right.symbol = @"arrowtriangle.right";
	right.fnSymbol = @"arrow.right.to.line";
	right.fnUsage = 0x4d;
	right.arrowSide = YES;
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

- (void)markRussian:(NSArray *)rows
{
	// Standard ЙЦУКЕН on a US board: the Cyrillic letters that live on
	// punctuation keys, plus the period on the slash key.
	for (NSArray *row in rows) {
		for (OXKey *key in row) {
			if (key.usage == 0x35) key.rus = @"Ё"; // `
			if (key.usage == 0x35) key.altRus = @"Ё"; // ` RU shifted
			if (key.usage == 0x35 || (key.usage >= 0x1e && key.usage <= 0x27)) key.digit = YES;
			if (key.usage == 0x1f) key.altRus = @"\""; // 2 RU shifted
			if (key.usage == 0x20) key.altRus = @"№"; // 3 RU shifted
			if (key.usage == 0x21) key.altRus = @";"; // 4 RU shifted
			if (key.usage == 0x23) key.altRus = @":"; // 6 RU shifted
			if (key.usage == 0x24) key.altRus = @"?"; // 7 RU shifted
			if (key.usage == 0x31) { key.altRus = @"/"; key.extraPad = 4.0; } // \ RU shifted, wider insets
			if (key.usage == 0x38) key.altRus = @","; // / RU shifted
			if (key.usage == 0x2f) key.rus = @"Х"; // [
			if (key.usage == 0x30) key.rus = @"Ъ"; // ]
			if (key.usage == 0x33) key.rus = @"Ж"; // ;
			if (key.usage == 0x34) key.rus = @"Э"; // '
			if (key.usage == 0x36) key.rus = @"Б"; // ,
			if (key.usage == 0x37) key.rus = @"Ю"; // .
			if (key.usage == 0x38) key.rus = @"."; // /
		}
	}
}

- (void)markCorners:(NSArray *)rows
{
	for (NSArray *row in rows) {
		for (OXKey *key in row) {
			if (key.usage == 0x29 || key.caps || key.modifier == 0x02) key.corner = 1;
			if (key.modifier == 0x20 || key.usage == 0x2a) key.corner = 2;
			if (key.usage == 0x2b) {
				key.symbol = @"arrow.right.to.line";
				key.corner = 1;
			}
			if (key.usage == 0x28) {
				key.symbol = @"arrow.turn.down.left";
				key.corner = 2;
			}
		}
	}
}

+ (UIImage *)icon:(NSString *)name
{
	if (!name.length) return nil;
	static NSMutableDictionary *cache;
	if (!cache) cache = [NSMutableDictionary dictionary];
	id cached = cache[name];
	if (cached == [NSNull null]) return nil;
	if (cached) return cached;
	NSString *file = [name stringByReplacingOccurrencesOfString:@"." withString:@"_"];
	NSString *path = [[NSBundle mainBundle] pathForResource:file ofType:@"png" inDirectory:@"keys"];
	UIImage *image = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
	cache[name] = image ?: [NSNull null];
	if (!image) OXLog([NSString stringWithFormat:@"missing icon %@ path=%@", name, path]);
	return image;
}

- (void)drawCentered:(NSString *)text inRect:(CGRect)rect attrs:(NSDictionary *)attrs
{
	if (!text.length) return;
	CGSize size = [OXText(text, attrs) size];
	CGPoint origin = CGPointMake(CGRectGetMidX(rect) - size.width / 2.0, CGRectGetMidY(rect) - size.height / 2.0);
	[OXText(text, attrs) drawAtPoint:origin];
}

- (UIFont *)fontOfSize:(CGFloat)size fitting:(NSString *)text width:(CGFloat)width
{
	UIFont *font = OXFont(MAX(7.0, size));
	while (size > 7.0 && text.length) {
		font = OXFont(size);
		if ([OXText(text, @{ NSFontAttributeName: font }) size].width <= width) return font;
		size -= 0.5;
	}
	return font;
}

- (void)drawMenu:(OXKey *)key
{
	CGFloat d = MIN(key.frame.size.width, key.frame.size.height) * 0.55;
	CGRect circle = CGRectMake(CGRectGetMidX(key.frame) - d / 2.0, CGRectGetMidY(key.frame) - d / 2.0, d, d);
	UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:circle];
	path.lineWidth = 2.0;
	[[UIColor whiteColor] setStroke];
	[path stroke];
}

- (CGFloat)padding:(OXKey *)key
{
	return MAX(3.0, key.frame.size.height * 0.08) + 2.0 + key.extraPad;
}

- (void)drawCornerIcon:(NSString *)symbol key:(OXKey *)key right:(BOOL)right top:(BOOL)top
{
	UIImage *icon = [OXKeyboardView icon:symbol];
	if (!icon) return;
	CGFloat pad = [self padding:key];
	CGFloat side = MIN(key.frame.size.width, key.frame.size.height) * 0.30;
	CGFloat x = right ? CGRectGetMaxX(key.frame) - pad - side : key.frame.origin.x + pad;
	CGFloat y = top ? key.frame.origin.y + pad : CGRectGetMaxY(key.frame) - pad - side;
	[icon drawInRect:CGRectMake(x, y, side, side)];
}

- (void)drawCornerText:(NSString *)text key:(OXKey *)key right:(BOOL)right top:(BOOL)top
{
	[self drawCornerText:text key:key right:right top:top size:0];
}

- (void)drawCornerText:(NSString *)text key:(OXKey *)key right:(BOOL)right top:(BOOL)top size:(CGFloat)size
{
	if (!text.length) return;
	CGFloat pad = [self padding:key];
	CGFloat maxW = MAX(1.0, key.frame.size.width - pad * 2.0);
	CGFloat want = size > 0 ? size : MAX(9.0, key.frame.size.height * 0.26);
	UIFont *font = [self fontOfSize:want fitting:text width:maxW];
	NSDictionary *attrs = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: OXK(0xCFCFCF) };
	CGRect ink = OXInk(text, attrs);
	CGFloat x = right ? CGRectGetMaxX(key.frame) - pad - CGRectGetMaxX(ink) : key.frame.origin.x + pad - ink.origin.x;
	CGFloat baseline = top ? key.frame.origin.y + pad + CGRectGetMaxY(ink) : CGRectGetMaxY(key.frame) - pad - 2.0;
	[OXText(text, attrs) drawAtPoint:CGPointMake(x, baseline - font.ascender)];
}

- (void)drawMod:(OXKey *)key symbol:(NSString *)symbol
{
	BOOL rightSide = key.modifier == 0x40 || key.modifier == 0x80;
	[self drawCornerIcon:symbol key:key right:!rightSide top:YES];
	[self drawCornerText:symbol key:key right:YES top:NO];
}

- (void)drawGlyph:(NSString *)text at:(CGPoint)center attrs:(NSDictionary *)attrs
{
	if (!text.length) return;
	UIFont *font = attrs[NSFontAttributeName];
	CGRect ink = OXInk(text, attrs);
	CGPoint origin = CGPointMake(center.x - CGRectGetMidX(ink), center.y + CGRectGetMidY(ink) - font.ascender);
	[OXText(text, attrs) drawAtPoint:origin];
}

- (void)drawPair:(OXKey *)key
{
	CGFloat height = key.frame.size.height;
	NSDictionary *attrs = @{ NSFontAttributeName: OXFont(MAX(8.0, height * 0.30)), NSForegroundColorAttributeName: OXK(0xCFCFCF) };
	CGFloat x = CGRectGetMidX(key.frame);
	[self drawGlyph:key.alt at:CGPointMake(x, key.frame.origin.y + height * 0.30) attrs:attrs];
	[self drawGlyph:key.title at:CGPointMake(x, key.frame.origin.y + height * 0.70) attrs:attrs];
}

- (void)drawSingle:(OXKey *)key
{
	NSString *text = key.title.length ? key.title : @" ";
	UIFont *font = OXFont(MAX(10.0, key.frame.size.height * 0.34));
	NSDictionary *attrs = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: OXK(0xCFCFCF) };
	CGSize size = [OXText(text, attrs) size];
	CGRect box = CGRectMake(CGRectGetMidX(key.frame) - size.width / 2.0, CGRectGetMidY(key.frame) - size.height / 2.0, size.width, size.height);
	[OXText(text, attrs) drawInRect:box];
}

- (void)drawLetter:(OXKey *)key
{
	NSString *en = key.title;
	NSString *ru = key.rus;
	CGFloat size = MAX(10.0, key.frame.size.height * 0.34);
	[self drawCornerText:en key:key right:NO top:YES size:size];
	[self drawCornerText:ru key:key right:YES top:NO size:size];
}

- (void)drawRusPair:(OXKey *)key
{
	NSString *ru = key.rus;
	CGFloat size = MAX(10.0, key.frame.size.height * 0.34);
	CGFloat altSize = MAX(8.0, key.frame.size.height * 0.30);
	[self drawCornerText:key.title key:key right:NO top:YES size:size];
	if (key.alt.length) [self drawCornerText:key.alt key:key right:YES top:YES size:altSize];
	[self drawCornerText:ru key:key right:YES top:NO size:size];
}

- (void)drawDigit:(OXKey *)key
{
	CGFloat size = MAX(8.0, key.frame.size.height * 0.30);
	if (key.alt.length) [self drawCornerText:key.alt key:key right:NO top:YES size:size];
	if (key.altRus.length) [self drawCornerText:key.altRus key:key right:YES top:YES size:size];
	[self drawCornerText:key.title key:key right:NO top:NO size:size];
}

- (void)drawShiftPair:(OXKey *)key
{
	CGFloat size = MAX(8.0, key.frame.size.height * 0.30);
	if (key.alt.length) [self drawCornerText:key.alt key:key right:NO top:YES size:size];
	if (key.altRus.length) [self drawCornerText:key.altRus key:key right:YES top:YES size:size];
	[self drawCornerText:key.title key:key right:NO top:NO size:size];
	if (key.rus.length) [self drawCornerText:key.rus key:key right:YES top:NO size:size];
}

- (void)drawIcon:(NSString *)symbol inRect:(CGRect)frame
{
	UIImage *icon = [OXKeyboardView icon:symbol];
	if (!icon) return;
	CGFloat scale = [symbol hasPrefix:@"arrowtriangle."] ? 0.45 : 0.42;
	CGFloat side = MIN(frame.size.width, frame.size.height) * scale;
	CGRect box = CGRectMake(CGRectGetMidX(frame) - side / 2.0, CGRectGetMidY(frame) - side / 2.0, side, side);
	[icon drawInRect:box];
}

- (void)drawCapsDot:(OXKey *)key
{
	CGFloat dot = MAX(4.0, key.frame.size.height * 0.09);
	CGFloat inset = [self padding:key];
	UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(key.frame.origin.x + inset, key.frame.origin.y + inset, dot, dot)];
	[(self.capsLock ? OXK(0x3DDC6A) : OXK(0x6A6A6A)) setFill];
	[path fill];
}

- (void)drawBump:(OXKey *)key
{
	CGFloat bw = key.frame.size.width * 0.28;
	CGFloat bh = MAX(2.0, key.frame.size.height * 0.045);
	UIBezierPath *bump = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(CGRectGetMidX(key.frame) - bw / 2.0, CGRectGetMaxY(key.frame) - bh - 4.0, bw, bh) cornerRadius:bh / 2.0];
	[OXK(0x404040) setFill];
	[bump fill];
}

- (void)drawRect:(CGRect)rect
{
	(void)rect;
	NSArray *keys = [self.keys copy];
	@try {
		for (OXKey *key in keys) {
			UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:key.frame cornerRadius:6.0];
			[([key active] ? OXK(0x303030) : OXK(0x202020)) setFill];
			[path fill];
			if (key.latched) {
				path.lineWidth = 1.5;
				[OXK(0xCFCFCF) setStroke];
				[path stroke];
			}
			NSString *symbol = (self.fnDown && key.fnSymbol.length) ? key.fnSymbol : key.symbol;
			if (key.touchID) {
				[self drawMenu:key];
			} else if (key.fnKey) {
				[self drawCornerText:@"fn" key:key right:YES top:YES];
				[self drawCornerIcon:symbol key:key right:NO top:NO];
			} else if (OXModSymbol(symbol)) {
				[self drawMod:key symbol:symbol];
			} else if (symbol.length && key.corner) {
				[self drawCornerIcon:symbol key:key right:key.corner == 2 top:NO];
			} else if (key.corner) {
				[self drawCornerText:key.title key:key right:key.corner == 2 top:NO];
			} else if (key.digit) {
				[self drawDigit:key];
			} else if (key.altRus.length) {
				[self drawShiftPair:key];
			} else if (key.rus.length) {
				if (key.letter) [self drawLetter:key];
				else [self drawRusPair:key];
			} else if (symbol.length) {
				[self drawIcon:symbol inRect:key.frame];
			} else if (key.alt.length) {
				[self drawPair:key];
			} else {
				[self drawSingle:key];
			}
			if (key.caps) [self drawCapsDot:key];
			if ([key.title isEqualToString:@"F"] || [key.title isEqualToString:@"J"]) [self drawBump:key];
		}
	} @catch (NSException *ex) {
		OXLog([NSString stringWithFormat:@"exception drawRect %@: %@ stack=%@", ex.name, ex.reason, [ex callStackSymbols]]);
		@throw;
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
	int mod = self.extraModifier;
	int usages[6] = {0, 0, 0, 0, 0, 0};
	int n = 0;
	self.fnDown = NO;
	for (OXKey *key in self.keys) {
		if (![key active]) continue;
		if (key.fnKey) self.fnDown = YES;
		mod |= key.modifier;
	}
	for (OXKey *key in self.keys) {
		if (![key active] || key.fnKey || key.touchID || key.modifier || key.caps) continue;
		int usage = key.usage;
		if (self.fnDown && key.fnUsage) usage = key.fnUsage;
		if (self.fnDown && key.fnConsumer) continue;
		if (usage && n < 6) usages[n++] = usage;
	}
	OXLog([NSString stringWithFormat:@"emit mod=%d n=%d usages=%d,%d,%d,%d,%d,%d fn=%d",
		mod, n, usages[0], usages[1], usages[2], usages[3], usages[4], usages[5], self.fnDown]);
	if (self.sendKeyboard) self.sendKeyboard(mod, usages, 6);
	int consumer = 0;
	if (self.fnDown) {
		for (OXKey *key in self.keys) {
			if ([key active] && key.fnConsumer) consumer = key.fnConsumer;
		}
	}
	if (self.sendConsumer) self.sendConsumer(consumer);
}

- (void)pulseCaps
{
	int mod = self.extraModifier;
	int usages[6] = {0, 0, 0, 0, 0, 0};
	int n = 1;
	usages[0] = 0x39;
	BOOL fn = NO;
	for (OXKey *key in self.keys) {
		if (![key active]) continue;
		if (key.fnKey) fn = YES;
		mod |= key.modifier;
	}
	for (OXKey *key in self.keys) {
		if (![key active] || key.fnKey || key.touchID || key.modifier || key.caps) continue;
		int usage = key.usage;
		if (fn && key.fnUsage) usage = key.fnUsage;
		if (fn && key.fnConsumer) continue;
		if (usage && n < 6) usages[n++] = usage;
	}
	OXLog([NSString stringWithFormat:@"caps pulse on=%d mod=%d", self.capsLock, mod]);
	if (self.sendKeyboard) self.sendKeyboard(mod, usages, 6);
	[self emit];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	OXLog([NSString stringWithFormat:@"touchesBegan count=%lu", (unsigned long)touches.count]);
	@try {
		BOOL capsEdge = NO;
		for (UITouch *touch in touches) {
			CGPoint p = [touch locationInView:self];
			OXKey *key = [self keyAt:p];
			OXLog([NSString stringWithFormat:@"began p=%@ %@", NSStringFromCGPoint(p), OXKeyDesc(key)]);
			if (!key) continue;
			self.touches[[NSValue valueWithNonretainedObject:touch]] = key;
			key.down++;
			if (key.down == 1 && key.latched) key.latched = NO;
			else if (key.down == 2 && !key.caps && !key.touchID) key.latched = YES;
			if (key.touchID && key.down == 1 && self.touchIDTapped) self.touchIDTapped(key.frame);
			if (key.caps && key.down == 1) {
				self.capsLock = !self.capsLock;
				capsEdge = YES;
			}
		}
		if (capsEdge) [self pulseCaps];
		else [self emit];
		[self setNeedsDisplay];
	} @catch (NSException *ex) {
		OXLog([NSString stringWithFormat:@"exception touchesBegan %@: %@ stack=%@", ex.name, ex.reason, [ex callStackSymbols]]);
		@throw;
	}
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
	(void)event;
	BOOL changed = NO;
	@try {
		for (UITouch *touch in touches) {
			NSValue *idv = [NSValue valueWithNonretainedObject:touch];
			OXKey *was = self.touches[idv];
			CGPoint p = [touch locationInView:self];
			OXKey *now = [self keyAt:p];
			if (was == now) continue;
			changed = YES;
			if (was) was.down = MAX(0, was.down - 1);
			if (now) {
				now.down++;
				self.touches[idv] = now;
			} else {
				[self.touches removeObjectForKey:idv];
			}
		}
		if (changed) {
			[self emit];
			[self setNeedsDisplay];
		}
	} @catch (NSException *ex) {
		OXLog([NSString stringWithFormat:@"exception touchesMoved %@: %@ stack=%@", ex.name, ex.reason, [ex callStackSymbols]]);
		@throw;
	}
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self end:touches event:event phase:@"ended"];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event
{
	[self end:touches event:event phase:@"cancelled"];
}

- (void)end:(NSSet *)touches event:(UIEvent *)event phase:(NSString *)phase
{
	(void)event;
	OXLog([NSString stringWithFormat:@"touches%@ count=%lu", phase, (unsigned long)touches.count]);
	@try {
		for (UITouch *touch in touches) {
			NSValue *idv = [NSValue valueWithNonretainedObject:touch];
			OXKey *key = self.touches[idv];
			OXLog([NSString stringWithFormat:@"%@ %@", phase, OXKeyDesc(key)]);
			if (key) key.down = MAX(0, key.down - 1);
			[self.touches removeObjectForKey:idv];
		}
		[self emit];
		[self setNeedsDisplay];
	} @catch (NSException *ex) {
		OXLog([NSString stringWithFormat:@"exception touches%@ %@: %@ stack=%@", phase, ex.name, ex.reason, [ex callStackSymbols]]);
		@throw;
	}
}

- (void)setExtraModifier:(int)extraModifier
{
	_extraModifier = extraModifier;
	[self emit];
}

- (void)releaseAll
{
	BOOL any = NO;
	for (OXKey *key in self.keys) {
		if ([key active]) any = YES;
		key.down = 0;
		key.latched = NO;
	}
	[self.touches removeAllObjects];
	if (!any) return;
	[self emit];
	[self setNeedsDisplay];
}

- (void)tapUsage:(int)usage
{
	OXLog([NSString stringWithFormat:@"tapUsage %d", usage]);
	for (OXKey *key in self.keys) {
		if (key.usage == usage && !key.caps) {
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
