// SPDX-License-Identifier: GPL-3.0-or-later
#import "MXStage.h"

UIWindowScene *mx_scene(void) {
    UIWindowScene *found = nil;
    for (UIScene *any in UIApplication.sharedApplication.connectedScenes) {
        if (![any isKindOfClass:UIWindowScene.class] || ![any.session.role isEqual:UIWindowSceneSessionRoleApplication]) continue;
        UIWindowScene *s = (UIWindowScene *)any;
        if (s.activationState == UISceneActivationStateForegroundActive) return s;
        found = found ?: s;
    }
    return found;
}

@interface MXStageRoot : UIViewController
@end
@implementation MXStageRoot
- (void)loadView { self.view = [UIView new]; self.view.backgroundColor = UIColor.clearColor; }
@end

static UIWindow *stage;
static __weak UIWindow *before;   // the key window to give back
static NSTimer *watch;

static void leave(void) {
    [watch invalidate]; watch = nil;
    stage.hidden = YES; stage = nil;
    [before makeKeyWindow];
}
static void present(UIViewController *vc, BOOL animated) {
    [stage.rootViewController presentViewController:vc animated:animated completion:nil];
    if (watch) return;
    // An alert's own buttons dismiss it without a call we could rely on: look whether it is gone.
    // Twice in a row, so that a button's own action, which comes after, can show something in its place.
    __block int gone = 0;
    watch = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
        gone = stage.rootViewController.presentedViewController ? 0 : gone + 1;
        if (gone > 1) leave();
    }];
}
BOOL mx_stage_present(UIViewController *vc, BOOL animated) {
    UIWindowScene *scene = mx_scene();
    if (scene.activationState != UISceneActivationStateForegroundActive) return NO;
    if (stage && stage.windowScene != scene) leave();
    if (!stage) {
        if (!scene.keyWindow.rootViewController.viewIfLoaded) return NO;
        before = scene.keyWindow;
        stage = [[UIWindow alloc] initWithWindowScene:scene];
        stage.windowLevel = UIWindowLevelNormal + 160;
        stage.rootViewController = [MXStageRoot new];
        [stage makeKeyAndVisible];
    }
    if (stage.rootViewController.presentedViewController) {
        [stage.rootViewController dismissViewControllerAnimated:NO completion:^{ if (stage) present(vc, animated); }];
    } else present(vc, animated);
    return YES;
}
