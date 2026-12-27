// Runs on the Mac itself: Tuya's own signature examples, the instruction codes, then the client against tuya_server.py.
// usage: tuya_test <port>
#import "../MXTuya.h"
#import "../MXCodes.h"
static int failures;
static void same(NSString *what, id got, id want) { if (![got isEqual:want]) { failures++; printf("FAILED %s: %s, expected %s\n", what.UTF8String, [got description].UTF8String, [want description].UTF8String); } }
static void waitFor(void (^start)(void (^done)(void))) {
    __block BOOL over = NO; start(^{ over = YES; });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!over && end.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    if (!over) { failures++; puts("FAILED: no answer"); }
}
int main(int argc, char **argv) { @autoreleasepool {
    if (argc < 2) return 2;
    NSString *key = @"1KAD46OrT9HafiKdsXeg", *secret = @"4OHBOnWOqaEC1mWXOpVL3yV50s0qGSRC", *t = @"1588925778000", *nonce = @"5138cc3a9033d69856923fd07b491173";
    NSString *headers = @"area_id:29a33e8796834b1efa6\ncall_id:8afdb70ab2ed11eb85290242ac130003\n";
    same(@"token signature", mx_tuya_sign(key, secret, nil, t, nonce, @"GET", nil, headers, @"/v1.0/token?grant_type=1"), @"9E48A3E93B302EEECC803C7241985D0A34EB944F40FB573C7B5C2A82158AF13E");
    same(@"business signature", mx_tuya_sign(key, secret, @"3f4eda2bdec17232f67c0b188af3eec1", t, nonce, @"GET", nil, headers, @"/v2.0/apps/schema/users?page_no=1&page_size=50"), @"AE4481C692AA80B25F3A7E12C3A5FD9BBF6251539DD78E565A1A72A508A88784");

    NSDictionary *lamp = @{ @"switch_led": @NO, @"work_mode": @"white", @"bright_value_v2": @505, @"temp_value_v2": @500, @"colour_data_v2": @"{\"h\":120,\"s\":1000,\"v\":500}" };
    same(@"switches", mx_switch_codes(@{ @"switch_2": @YES, @"switch_10": @NO, @"switch_1": @NO, @"switch_usb1": @YES, @"switch_backlight": @YES, @"switch_3": @5, @"child_lock": @NO }), (@[@"switch_1", @"switch_2", @"switch_10", @"switch_usb1"]));
    same(@"brightness", @(mx_brightness(lamp, @{})), @0.5);
    same(@"brightness of the device's own range", mx_brightness_commands(lamp, @{ @"bright_value_v2": @[@0, @200] }, 0.5), (@[@{ @"code": @"bright_value_v2", @"value": @100 }]));
    same(@"lowest white", mx_brightness_commands(lamp, nil, 0), (@[@{ @"code": @"bright_value_v2", @"value": @10 }]));
    same(@"old lamp", mx_brightness_commands(@{ @"bright_value": @25 }, nil, 1), (@[@{ @"code": @"bright_value", @"value": @255 }]));
    same(@"colour", mx_colour_commands(lamp, 2.0 / 3, 1, 0.5), (@[@{ @"code": @"work_mode", @"value": @"colour" }, @{ @"code": @"colour_data_v2", @"value": @"{\"h\":240,\"s\":1000,\"v\":500}" }]));
    NSMutableDictionary *green = [lamp mutableCopy]; green[@"work_mode"] = @"colour";
    same(@"brightness of a colour keeps it", mx_brightness_commands(green, nil, 0), (@[@{ @"code": @"work_mode", @"value": @"colour" }, @{ @"code": @"colour_data_v2", @"value": @"{\"h\":120,\"s\":1000,\"v\":10}" }]));
    same(@"a plug has no brightness", mx_brightness_commands(@{ @"switch_1": @YES }, nil, 1), @[]);

    [NSUserDefaults.standardUserDefaults setObject:[@"http://127.0.0.1:" stringByAppendingString:@(argv[1])] forKey:@"madeira-exe.tuya-test"];
    MXTuya *tuya = MXTuya.shared;
    [tuya useKey:@"testkey" secret:@"wrong" region:0];
    waitFor(^(void (^done)(void)) { [tuya devices:^(NSArray *d, NSString *p) { if (!p || ![p containsString:@"Access Secret"] || ![p containsString:@"1004"]) { failures++; printf("FAILED wrong secret: %s\n", p.UTF8String); } done(); }]; });
    [tuya useKey:@"testkey" secret:@"testsecret" region:0];
    waitFor(^(void (^done)(void)) { [tuya devices:^(NSArray *d, NSString *p) { same(@"devices over two pages, after a token that ran out", [d valueForKey:@"id"], (@[@"lamp1", @"strip1", @"plug1"])); done(); }]; });
    waitFor(^(void (^done)(void)) { [tuya send:@[@{ @"code": @"switch_led", @"value": @YES }] to:@"lamp1" done:^(NSString *p) { same(@"command", p ?: @"ok", @"ok"); done(); }]; });
    waitFor(^(void (^done)(void)) { [tuya send:@[@{ @"code": @"switch_usb1", @"value": @YES }] to:@"plug1" done:^(NSString *p) { same(@"refused command", p, @"Tuya : command or value not support (2008)"); done(); }]; });
    [tuya forget];
    if (!failures) puts("tuya ok");
    return failures != 0;
} }
