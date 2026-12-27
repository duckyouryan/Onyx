#import "OXHomeController.h"

#import "OXKeyboardView.h"
#import "OXTouchpadView.h"

#import <string.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <sys/un.h>
#import <unistd.h>

static UIColor *OXColor(int rgb)
{
	return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1.0];
}

static NSString *OXLoc(NSString *en, NSString *ru)
{
	NSString *lang = [[NSLocale preferredLanguages] firstObject];
	return [lang hasPrefix:@"ru"] ? ru : en;
}

@interface OXHomeController () <UITextFieldDelegate>
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UITextField *nameField;
@property (nonatomic, strong) UIButton *keyboardButton;
@property (nonatomic, strong) UIButton *trackpadButton;
@property (nonatomic, strong) UIButton *bothButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) int sock;
@property (nonatomic, assign) BOOL readerStop;
@property (nonatomic, copy) NSString *mode;
@property (nonatomic, strong) OXKeyboardView *keyboard;
@property (nonatomic, strong) OXTouchpadView *touchpad;
@property (nonatomic, strong) UIButton *menuButton;
@property (nonatomic, strong) UIControl *menu;
@property (nonatomic, assign) BOOL forceKeyboard;
@property (nonatomic, assign) BOOL connected;
@end

@implementation OXHomeController

- (instancetype)init
{
	self = [super init];
	if (!self) return nil;
	_sock = -1;
	_mode = [[NSUserDefaults standardUserDefaults] stringForKey:@"mode"];
	if (_mode.length == 0) _mode = @"both";
	return self;
}

- (void)dealloc
{
	[self closeDaemon];
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = OXColor(0x151515);

	self.titleLabel = [self labelWithSize:22];
	self.titleLabel.text = @"Onyx";
	[self.view addSubview:self.titleLabel];

	self.nameField = [[UITextField alloc] initWithFrame:CGRectZero];
	self.nameField.backgroundColor = OXColor(0x202020);
	self.nameField.textColor = OXColor(0xCFCFCF);
	self.nameField.delegate = self;
	self.nameField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
	self.nameField.autocorrectionType = UITextAutocorrectionTypeNo;
	self.nameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
	self.nameField.returnKeyType = UIReturnKeyDone;
	self.nameField.text = [[NSUserDefaults standardUserDefaults] stringForKey:@"deviceName"];
	if (self.nameField.text.length == 0) self.nameField.text = @"Onyx";
	[self.view addSubview:self.nameField];

	self.keyboardButton = [self modeButton:OXLoc(@"Keyboard", @"Клавиатура") value:@"keyboard"];
	self.trackpadButton = [self modeButton:OXLoc(@"Trackpad", @"Тачпад") value:@"trackpad"];
	self.bothButton = [self modeButton:OXLoc(@"Both", @"Оба") value:@"both"];
	[self.view addSubview:self.keyboardButton];
	[self.view addSubview:self.trackpadButton];
	[self.view addSubview:self.bothButton];
	[self refreshModes];

	self.statusLabel = [self labelWithSize:18];
	self.statusLabel.numberOfLines = 0;
	self.statusLabel.text = OXLoc(@"Starting", @"Запуск");
	[self.view addSubview:self.statusLabel];

	self.keyboard = [[OXKeyboardView alloc] initWithFrame:CGRectZero];
	self.keyboard.hidden = YES;
	__weak OXHomeController *weakSelf = self;
	self.keyboard.sendKeyboard = ^(int modifier, const int *usages, int count) {
		[weakSelf sendKeyboard:modifier usages:usages count:count];
	};
	self.keyboard.sendConsumer = ^(int usage) {
		[weakSelf sendLine:[NSString stringWithFormat:@"cons %d", usage]];
	};
	self.keyboard.touchIDTapped = ^(CGRect frame) {
		[weakSelf toggleMenuAt:[weakSelf.keyboard convertRect:frame toView:weakSelf.view]];
	};
	[self.view addSubview:self.keyboard];

	self.touchpad = [[OXTouchpadView alloc] initWithFrame:CGRectZero];
	self.touchpad.hidden = YES;
	self.touchpad.sendPad = ^(int buttons, int dx, int dy, int wheel, int pan) {
		[weakSelf sendLine:[NSString stringWithFormat:@"pad %d %d %d %d %d", buttons, dx, dy, wheel, pan]];
	};
	self.touchpad.zoomKey = ^(BOOL down) {
		weakSelf.keyboard.extraModifier = down ? 1 : 0;
	};
	[self.view addSubview:self.touchpad];

	self.menuButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.menuButton.hidden = YES;
	self.menuButton.backgroundColor = OXColor(0x202020);
	self.menuButton.layer.borderColor = [UIColor whiteColor].CGColor;
	self.menuButton.layer.borderWidth = 2.0;
	[self.menuButton addTarget:self action:@selector(menuButtonTapped) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.menuButton];
}

- (UILabel *)labelWithSize:(CGFloat)size
{
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
	label.backgroundColor = [UIColor clearColor];
	label.textColor = OXColor(0xCFCFCF);
	label.font = [UIFont systemFontOfSize:size];
	return label;
}

- (UIButton *)modeButton:(NSString *)title value:(NSString *)value
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:OXColor(0xCFCFCF) forState:UIControlStateNormal];
	button.backgroundColor = OXColor(0x202020);
	button.layer.cornerRadius = 6.0;
	button.accessibilityLabel = value;
	[button addTarget:self action:@selector(modeTapped:) forControlEvents:UIControlEventTouchUpInside];
	return button;
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	CGRect b = self.view.bounds;
	CGFloat pad = MIN(b.size.width, b.size.height) * 0.05;
	CGFloat w = b.size.width - pad * 2.0;
	CGFloat y = pad + 8.0;
	CGFloat titleSize = MAX(18.0, b.size.width / 22.0);
	CGFloat bodySize = MAX(15.0, b.size.width / 28.0);
	self.titleLabel.font = [UIFont systemFontOfSize:titleSize];
	self.titleLabel.frame = CGRectMake(pad, y, w, titleSize + 8.0);
	y += titleSize + pad;
	self.nameField.font = [UIFont systemFontOfSize:bodySize];
	self.nameField.frame = CGRectMake(pad, y, w, bodySize + 22.0);
	CGFloat inset = (bodySize + 22.0 - self.nameField.font.lineHeight) / 2.0;
	self.nameField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, inset, bodySize + 22.0)];
	self.nameField.leftViewMode = UITextFieldViewModeAlways;
	self.nameField.rightView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, inset, bodySize + 22.0)];
	self.nameField.rightViewMode = UITextFieldViewModeAlways;
	y += bodySize + 22.0 + pad;
	CGFloat gap = pad * 0.4;
	CGFloat bw = (w - gap * 2.0) / 3.0;
	CGFloat bh = bodySize + 20.0;
	self.keyboardButton.frame = CGRectMake(pad, y, bw, bh);
	self.trackpadButton.frame = CGRectMake(pad + bw + gap, y, bw, bh);
	self.bothButton.frame = CGRectMake(pad + (bw + gap) * 2.0, y, bw, bh);
	self.keyboardButton.titleLabel.font = [UIFont systemFontOfSize:bodySize * 0.85];
	self.trackpadButton.titleLabel.font = [UIFont systemFontOfSize:bodySize * 0.85];
	self.bothButton.titleLabel.font = [UIFont systemFontOfSize:bodySize * 0.85];
	y += bh + pad;
	self.statusLabel.font = [UIFont systemFontOfSize:bodySize];
	self.statusLabel.frame = CGRectMake(pad, y, w, b.size.height - y - pad);
	BOOL session = self.forceKeyboard || self.connected;
	for (UIView *view in @[ self.titleLabel, self.nameField, self.keyboardButton, self.trackpadButton, self.bothButton, self.statusLabel ]) view.hidden = session;
	if (session) [self.nameField resignFirstResponder];
	if (!session || (self.menu && !CGRectEqualToRect(self.menu.frame, b))) {
		[self.menu removeFromSuperview];
		self.menu = nil;
	}
	BOOL keys = session && ![self.mode isEqualToString:@"trackpad"];
	BOOL track = session && ![self.mode isEqualToString:@"keyboard"];
	CGFloat kh = keys ? [OXKeyboardView heightForWidth:b.size.width screenHeight:b.size.height] : 0;
	if (!keys) [self.keyboard releaseAll];
	self.keyboard.hidden = !keys;
	self.keyboard.frame = CGRectMake(0, b.size.height - kh, b.size.width, kh);
	self.touchpad.hidden = !track;
	self.touchpad.frame = CGRectMake(0, 0, b.size.width, track ? b.size.height - kh : 0);
	CGFloat side = MAX(36.0, b.size.width / 16.0);
	self.menuButton.hidden = !session || keys;
	self.menuButton.frame = CGRectMake(b.size.width - side - 12.0, b.size.height - side - 12.0, side, side);
	self.menuButton.layer.cornerRadius = side / 2.0;
	if (session) {
		[self.view bringSubviewToFront:self.touchpad];
		[self.view bringSubviewToFront:self.keyboard];
		[self.view bringSubviewToFront:self.menuButton];
		if (self.menu) [self.view bringSubviewToFront:self.menu];
	}
}

- (void)viewDidAppear:(BOOL)animated
{
	[super viewDidAppear:animated];
	[self openDaemon];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self closeDaemon];
}

- (BOOL)prefersStatusBarHidden
{
	return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
	return UIInterfaceOrientationMaskAll;
}

- (void)modeTapped:(UIButton *)button
{
	self.mode = button.accessibilityLabel;
	[[NSUserDefaults standardUserDefaults] setObject:self.mode forKey:@"mode"];
	[self refreshModes];
	[self sendLine:[NSString stringWithFormat:@"mode %@", self.mode]];
}

- (void)refreshModes
{
	[self paint:self.keyboardButton on:[self.mode isEqualToString:@"keyboard"]];
	[self paint:self.trackpadButton on:[self.mode isEqualToString:@"trackpad"]];
	[self paint:self.bothButton on:[self.mode isEqualToString:@"both"]];
}

- (void)paint:(UIButton *)button on:(BOOL)on
{
	button.backgroundColor = on ? OXColor(0x303030) : OXColor(0x202020);
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
	[textField resignFirstResponder];
	NSString *name = textField.text.length ? textField.text : @"Onyx";
	[[NSUserDefaults standardUserDefaults] setObject:name forKey:@"deviceName"];
	[self sendLine:[NSString stringWithFormat:@"name %@", name]];
	return YES;
}

- (void)openDaemon
{
	[self closeDaemon];
	int fd = socket(AF_UNIX, SOCK_STREAM, 0);
	struct sockaddr_un addr;
	memset(&addr, 0, sizeof(addr));
	addr.sun_family = AF_UNIX;
	strncpy(addr.sun_path, "/var/run/onyx.sock", sizeof(addr.sun_path) - 1);
	if (fd < 0 || connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
		if (fd >= 0) close(fd);
		self.statusLabel.text = OXLoc(@"Bluetooth error: daemon not running", @"Ошибка Bluetooth: демон не запущен");
		return;
	}
	self.sock = fd;
	NSString *name = self.nameField.text.length ? self.nameField.text : @"Onyx";
	[self sendLine:[NSString stringWithFormat:@"name %@", name]];
	[self sendLine:[NSString stringWithFormat:@"mode %@", self.mode]];
	self.readerStop = NO;
	[NSThread detachNewThreadSelector:@selector(readLoop) toTarget:self withObject:nil];
}

- (void)closeDaemon
{
	self.readerStop = YES;
	self.connected = NO;
	if (self.sock >= 0) {
		shutdown(self.sock, SHUT_RDWR);
		close(self.sock);
		self.sock = -1;
	}
}

- (void)sendLine:(NSString *)line
{
	if (self.sock < 0) return;
	NSString *out = [line stringByAppendingString:@"\n"];
	const char *bytes = out.UTF8String;
	write(self.sock, bytes, strlen(bytes));
}

- (void)readLoop
{
	char buf[256];
	NSMutableString *acc = [NSMutableString string];
	while (!self.readerStop && self.sock >= 0) {
		ssize_t n = read(self.sock, buf, sizeof(buf));
		if (n <= 0) break;
		[acc appendString:[[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSUTF8StringEncoding]];
		NSRange nl;
		while ((nl = [acc rangeOfString:@"\n"]).location != NSNotFound) {
			NSString *line = [acc substringToIndex:nl.location];
			[acc deleteCharactersInRange:NSMakeRange(0, nl.location + 1)];
			[self performSelectorOnMainThread:@selector(applyStatus:) withObject:line waitUntilDone:NO];
		}
	}
}

- (void)applyStatus:(NSString *)line
{
	if ([line isEqualToString:@"state starting"]) self.statusLabel.text = OXLoc(@"Starting", @"Запуск");
	else if ([line isEqualToString:@"state waiting"]) {
		self.statusLabel.text = OXLoc(@"Waiting for connection", @"Ожидание подключения");
		self.connected = NO;
		self.forceKeyboard = NO;
		[self.view setNeedsLayout];
	}
	else if ([line isEqualToString:@"state pairing"]) self.statusLabel.text = OXLoc(@"Pairing", @"Сопряжение");
	else if ([line isEqualToString:@"state connected"]) {
		self.statusLabel.text = OXLoc(@"Connected", @"Подключено");
		self.connected = YES;
		[self showKeyboard:YES];
	}
	else if ([line isEqualToString:@"state idle"]) {
		self.statusLabel.text = OXLoc(@"Disconnected", @"Отключено");
		self.connected = NO;
		self.forceKeyboard = NO;
		[self.view setNeedsLayout];
	}
	else if ([line hasPrefix:@"state error"]) self.statusLabel.text = [NSString stringWithFormat:OXLoc(@"Bluetooth error: %@", @"Ошибка Bluetooth: %@"), [line substringFromIndex:MIN(12, line.length)]];
}

- (void)showKeyboard:(BOOL)show
{
	self.forceKeyboard = show;
	self.keyboard.macLayout = ![[[NSUserDefaults standardUserDefaults] stringForKey:@"layout"] isEqualToString:@"windows"];
	[self.view setNeedsLayout];
}

- (void)menuButtonTapped
{
	[self toggleMenuAt:self.menuButton.frame];
}

- (void)closeMenu
{
	[self.menu removeFromSuperview];
	self.menu = nil;
}

- (void)toggleMenuAt:(CGRect)anchor
{
	if (self.menu) {
		[self closeMenu];
		return;
	}
	CGRect b = self.view.bounds;
	CGFloat cell = MAX(48.0, MIN(b.size.width, b.size.height) / 13.0);
	CGFloat pad = 10.0;
	CGFloat inner = 5.0;
	CGFloat width = cell * 5.0 + pad * 2.0;
	CGFloat pickerHeight = cell + inner * 2.0;
	CGFloat height = pickerHeight + cell + pad * 3.0;
	CGFloat x = MAX(8.0, CGRectGetMaxX(anchor) - width);
	CGFloat y = MAX(8.0, CGRectGetMinY(anchor) - height - 8.0);

	UIControl *overlay = [[UIControl alloc] initWithFrame:b];
	[overlay addTarget:self action:@selector(closeMenu) forControlEvents:UIControlEventTouchUpInside];

	UIControl *panel = [[UIControl alloc] initWithFrame:CGRectMake(x, y, width, height)];
	panel.backgroundColor = OXColor(0x222222);
	panel.layer.cornerRadius = 14.0;
	panel.layer.shadowColor = [UIColor blackColor].CGColor;
	panel.layer.shadowOpacity = 0.6;
	panel.layer.shadowRadius = 12.0;
	panel.layer.shadowOffset = CGSizeMake(0, 3.0);
	panel.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:panel.bounds cornerRadius:14.0].CGPath;
	[overlay addSubview:panel];

	UIControl *picker = [[UIControl alloc] initWithFrame:CGRectMake(pad, pad, cell * 5.0, pickerHeight)];
	picker.backgroundColor = OXColor(0x303030);
	picker.layer.cornerRadius = 10.0;
	[panel addSubview:picker];

	NSArray *modes = @[ @[@"trackpad"], @[@"keyboard"], @[@"trackpad", @"keyboard"] ];
	NSArray *values = @[ @"trackpad", @"keyboard", @"both" ];
	CGFloat segment = (picker.bounds.size.width - inner * 2.0) / 3.0;
	for (NSUInteger i = 0; i < modes.count; i++) {
		CGRect frame = CGRectMake(inner + segment * i, inner, segment, cell);
		UIButton *button = [self menuItem:frame icons:modes[i] value:values[i]];
		button.layer.cornerRadius = 7.0;
		if ([self.mode isEqualToString:values[i]]) button.backgroundColor = OXColor(0x505050);
		[picker addSubview:button];
	}

	NSArray *icons = @[ @"power", @"restart", @"moon", @"lock", @"xmark.circle" ];
	NSArray *actions = @[ @"power", @"restart", @"sleep", @"lock", @"stop" ];
	for (NSUInteger i = 0; i < icons.count; i++) {
		CGRect frame = CGRectMake(pad + cell * i, pad * 2.0 + pickerHeight, cell, cell);
		[panel addSubview:[self menuItem:frame icons:@[ icons[i] ] value:actions[i]]];
	}

	[self.view addSubview:overlay];
	self.menu = overlay;
}

- (UIButton *)menuItem:(CGRect)frame icons:(NSArray *)icons value:(NSString *)value
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = frame;
	button.accessibilityLabel = value;
	[button addTarget:self action:@selector(menuTapped:) forControlEvents:UIControlEventTouchUpInside];
	CGFloat side = frame.size.height * 0.48;
	CGFloat slash = icons.count > 1 ? side * 0.5 : 0;
	CGFloat x = (frame.size.width - side * icons.count - slash) / 2.0;
	CGFloat y = (frame.size.height - side) / 2.0;
	for (NSUInteger i = 0; i < icons.count; i++) {
		UIImageView *image = [[UIImageView alloc] initWithImage:[OXKeyboardView icon:icons[i]]];
		image.frame = CGRectMake(x + (side + slash) * i, y, side, side);
		image.contentMode = UIViewContentModeScaleAspectFit;
		[button addSubview:image];
	}
	if (icons.count > 1) {
		UILabel *label = [self labelWithSize:side * 0.9];
		label.text = @"/";
		label.textAlignment = NSTextAlignmentCenter;
		label.frame = CGRectMake(x + side, y, slash, side);
		[button addSubview:label];
	}
	return button;
}

- (void)sendConsumer:(int)usage
{
	[self sendLine:[NSString stringWithFormat:@"cons %d", usage]];
	[self sendLine:@"cons 0"];
}

- (void)menuTapped:(UIButton *)button
{
	NSString *value = button.accessibilityLabel;
	[self closeMenu];
	if ([value isEqualToString:@"stop"]) {
		[self sendLine:@"stop"];
		return;
	}
	if ([value isEqualToString:@"sleep"]) {
		[self sendLine:@"sleep"];
		return;
	}
	if ([value isEqualToString:@"lock"]) {
		const int q[6] = { 0x14, 0, 0, 0, 0, 0 };
		const int none[6] = { 0, 0, 0, 0, 0, 0 };
		[self sendKeyboard:0x09 usages:q count:6];
		[self sendKeyboard:0 usages:none count:6];
		[self sendConsumer:0x19e];
		return;
	}
	if ([value isEqualToString:@"power"] || [value isEqualToString:@"restart"]) {
		[self sendConsumer:[value isEqualToString:@"power"] ? 0x30 : 0x31];
		return;
	}
	[self modeTapped:button];
	[self.view setNeedsLayout];
}

- (void)saveLayoutShots
{
	mkdir("/var/mobile/Library/Onyx", 0755);
	[self renderKeyboard:CGSizeMake(1024, 768) path:@"/var/mobile/Library/Onyx/keyboard-land.png"];
	[self renderKeyboard:CGSizeMake(768, 1024) path:@"/var/mobile/Library/Onyx/keyboard-port.png"];
}

- (void)renderKeyboard:(CGSize)size path:(NSString *)path
{
	OXKeyboardView *board = [[OXKeyboardView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
	board.macLayout = self.keyboard.macLayout;
	[board layoutIfNeeded];
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	[board.layer renderInContext:UIGraphicsGetCurrentContext()];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	[UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
}

- (void)tapUsage:(int)usage
{
	[self showKeyboard:YES];
	[self.keyboard tapUsage:usage];
}

- (void)sendKeyboard:(int)modifier usages:(const int *)usages count:(int)count
{
	(void)count;
	[self sendLine:[NSString stringWithFormat:@"kbd %d %d %d %d %d %d %d",
		modifier, usages[0], usages[1], usages[2], usages[3], usages[4], usages[5]]];
}

- (void)saveSnapshot:(NSString *)path
{
	UIGraphicsBeginImageContextWithOptions(self.view.bounds.size, YES, 0);
	mkdir("/var/mobile/Library/Onyx", 0755);
	[self.view.layer renderInContext:UIGraphicsGetCurrentContext()];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	[UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
}

@end
