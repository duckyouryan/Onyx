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
@property (nonatomic, strong) UIView *menu;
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
	self.nameField.autocorrectionType = UITextAutocorrectionTypeNo;
	self.nameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
	self.nameField.returnKeyType = UIReturnKeyDone;
	self.nameField.text = [[NSUserDefaults standardUserDefaults] stringForKey:@"deviceName"];
	if (self.nameField.text.length == 0) self.nameField.text = @"Onyx";
	[self.view addSubview:self.nameField];

	self.keyboardButton = [self modeButton:@"Клавиатура" value:@"keyboard"];
	self.trackpadButton = [self modeButton:@"Тачпад" value:@"trackpad"];
	self.bothButton = [self modeButton:@"Оба" value:@"both"];
	[self.view addSubview:self.keyboardButton];
	[self.view addSubview:self.trackpadButton];
	[self.view addSubview:self.bothButton];
	[self refreshModes];

	self.statusLabel = [self labelWithSize:18];
	self.statusLabel.numberOfLines = 0;
	self.statusLabel.text = @"Запуск";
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
	self.keyboard.touchIDTapped = ^{
		[weakSelf toggleMenu];
	};
	[self.view addSubview:self.keyboard];

	self.touchpad = [[OXTouchpadView alloc] initWithFrame:CGRectZero];
	self.touchpad.hidden = YES;
	self.touchpad.sendPad = ^(int buttons, int dx, int dy, int wheel, int pan) {
		[weakSelf sendLine:[NSString stringWithFormat:@"pad %d %d %d %d %d", buttons, dx, dy, wheel, pan]];
	};
	[self.view addSubview:self.touchpad];

	self.menuButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.menuButton.hidden = YES;
	self.menuButton.backgroundColor = OXColor(0x202020);
	self.menuButton.layer.borderColor = [UIColor whiteColor].CGColor;
	self.menuButton.layer.borderWidth = 2.0;
	[self.menuButton addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.menuButton];
}

- (UILabel *)labelWithSize:(CGFloat)size
{
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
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
	BOOL keys = session && ![self.mode isEqualToString:@"trackpad"];
	BOOL track = session && ![self.mode isEqualToString:@"keyboard"];
	CGFloat kh = keys ? [OXKeyboardView heightForWidth:b.size.width screenHeight:b.size.height] : 0;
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
		self.statusLabel.text = @"Ошибка Bluetooth: демон не запущен";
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
	if (self.sock >= 0) {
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
	if ([line isEqualToString:@"state starting"]) self.statusLabel.text = @"Запуск";
	else if ([line isEqualToString:@"state waiting"]) self.statusLabel.text = @"Ожидание подключения";
	else if ([line isEqualToString:@"state pairing"]) self.statusLabel.text = @"Сопряжение";
	else if ([line isEqualToString:@"state connected"]) {
		self.statusLabel.text = @"Подключено";
		self.connected = YES;
		[self showKeyboard:YES];
	}
	else if ([line isEqualToString:@"state idle"]) {
		self.statusLabel.text = @"Отключено";
		self.connected = NO;
		self.forceKeyboard = NO;
		self.keyboard.hidden = YES;
		self.touchpad.hidden = YES;
		self.menuButton.hidden = YES;
	}
	else if ([line hasPrefix:@"state error"]) self.statusLabel.text = [NSString stringWithFormat:@"Ошибка Bluetooth: %@", [line substringFromIndex:MIN(12, line.length)]];
}

- (void)showKeyboard:(BOOL)show
{
	self.forceKeyboard = show;
	self.keyboard.macLayout = ![[[NSUserDefaults standardUserDefaults] stringForKey:@"layout"] isEqualToString:@"windows"];
	[self.view setNeedsLayout];
}

- (void)toggleMenu
{
	if (self.menu) {
		[self.menu removeFromSuperview];
		self.menu = nil;
		return;
	}
	CGRect b = self.view.bounds;
	UIView *menu = [[UIView alloc] initWithFrame:CGRectMake(b.size.width * 0.2, b.size.height * 0.3, b.size.width * 0.6, b.size.height * 0.4)];
	menu.backgroundColor = OXColor(0x202020);
	menu.layer.cornerRadius = 8.0;
	NSArray *items = @[ @[@"Клавиатура", @"keyboard"], @[@"Тачпад", @"trackpad"], @[@"Оба", @"both"], @[@"Отключиться", @"stop"] ];
	CGFloat h = menu.bounds.size.height / items.count;
	for (NSUInteger i = 0; i < items.count; i++) {
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.frame = CGRectMake(0, h * i, menu.bounds.size.width, h);
		[button setTitle:items[i][0] forState:UIControlStateNormal];
		[button setTitleColor:OXColor(0xCFCFCF) forState:UIControlStateNormal];
		button.accessibilityLabel = items[i][1];
		[button addTarget:self action:@selector(menuTapped:) forControlEvents:UIControlEventTouchUpInside];
		[menu addSubview:button];
	}
	[self.view addSubview:menu];
	self.menu = menu;
}

- (void)menuTapped:(UIButton *)button
{
	[self.menu removeFromSuperview];
	self.menu = nil;
	if ([button.accessibilityLabel isEqualToString:@"stop"]) {
		[self sendLine:@"stop"];
		return;
	}
	self.mode = button.accessibilityLabel;
	[[NSUserDefaults standardUserDefaults] setObject:self.mode forKey:@"mode"];
	[self refreshModes];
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
