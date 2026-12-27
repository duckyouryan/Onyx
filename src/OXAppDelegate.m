#import "OXAppDelegate.h"

@interface OXRootViewController : UIViewController
@end

@implementation OXRootViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor colorWithRed:21.0 / 255.0 green:21.0 / 255.0 blue:21.0 / 255.0 alpha:1.0];
}

- (BOOL)prefersStatusBarHidden
{
	return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
	return UIInterfaceOrientationMaskAll;
}

@end

@implementation OXAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	(void)launchOptions;
	application.statusBarHidden = YES;

	UIWindow *window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	window.backgroundColor = [UIColor colorWithRed:21.0 / 255.0 green:21.0 / 255.0 blue:21.0 / 255.0 alpha:1.0];
	window.rootViewController = [[OXRootViewController alloc] init];
	self.window = window;
	[window makeKeyAndVisible];
	return YES;
}

@end
