// SPDX-License-Identifier: GPL-3.0-or-later
// A window of our own above Madeira's (its game view and touch controls are windows at +100 to +150), so what we
// show is seen while a program runs too. It is there only as long as something is shown in it.
@import UIKit;
/// Shows `vc`, in place of what the stage showed. NO: the app has no window yet.
BOOL mx_stage_present(UIViewController *vc, BOOL animated);
UIWindowScene *mx_scene(void);
void mxlog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
