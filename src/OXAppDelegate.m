#import "OXAppDelegate.h"

#import "OXHomeController.h"

@implementation OXAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	(void)launchOptions;
	application.statusBarHidden = YES;
	UIWindow *window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	window.backgroundColor = [UIColor colorWithRed:21.0 / 255.0 green:21.0 / 255.0 blue:21.0 / 255.0 alpha:1.0];
	window.rootViewController = [[OXHomeController alloc] init];
	self.window = window;
	[window makeKeyAndVisible];
	return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application
{
	(void)application;
	OXHomeController *home = (OXHomeController *)self.window.rootViewController;
	[home viewWillDisappear:NO];
}

- (void)applicationWillEnterForeground:(UIApplication *)application
{
	(void)application;
	OXHomeController *home = (OXHomeController *)self.window.rootViewController;
	[home viewDidAppear:NO];
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication annotation:(id)annotation
{
	(void)application;
	(void)sourceApplication;
	(void)annotation;
	if ([url.host isEqualToString:@"snapshot"]) {
		OXHomeController *home = (OXHomeController *)self.window.rootViewController;
		[home saveSnapshot:@"/var/mobile/Library/Onyx/snapshot.png"];
	}
	return YES;
}

@end
