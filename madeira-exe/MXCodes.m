// SPDX-License-Identifier: GPL-3.0-or-later
#import "MXCodes.h"

NSArray<NSString *> *mx_switch_codes(NSDictionary *status) {
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *code in status) {
        BOOL number = [code isEqual:@"switch"] || [code isEqual:@"switch_led"]
            || [code rangeOfString:@"^switch(_usb)?_?[0-9]+$" options:NSRegularExpressionSearch].location != NSNotFound;
        if (number && CFGetTypeID((__bridge CFTypeRef)status[code]) == CFBooleanGetTypeID()) [found addObject:code];
    }
    return [found sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}
static NSString *first(NSDictionary *status, NSArray *codes) { for (NSString *c in codes) if (status[c]) return c; return nil; }
NSString *mx_colour_code(NSDictionary *status) { return first(status, @[@"colour_data_v2", @"colour_data"]); }
NSString *mx_white_code(NSDictionary *status) { return first(status, @[@"bright_value_v2", @"bright_value"]); }
NSString *mx_warmth_code(NSDictionary *status) { return first(status, @[@"temp_value_v2", @"temp_value"]); }
double mx_top(NSString *colour) { return [colour hasSuffix:@"_v2"] ? 1000 : 255; }
/// {"h":0-360,"s":...,"v":...}: a string in Tuya's answers.
NSDictionary *mx_colour(NSDictionary *status) {
    id v = status[mx_colour_code(status) ?: @""];
    if ([v isKindOfClass:NSString.class]) v = [NSJSONSerialization JSONObjectWithData:[v dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    return [v isKindOfClass:NSDictionary.class] && v[@"h"] && v[@"s"] && v[@"v"] ? v : nil;
}
static BOOL coloured(NSDictionary *status) { return [status[@"work_mode"] isEqual:@"colour"] && mx_colour(status); }
/// What the device says; else what Tuya's instruction set gives for the code.
static void range(NSDictionary *ranges, NSString *code, double *low, double *high) {
    NSArray *r = ranges[code];
    if (r.count == 2 && [r[1] doubleValue] > [r[0] doubleValue]) { *low = [r[0] doubleValue]; *high = [r[1] doubleValue]; return; }
    BOOL v2 = [code hasSuffix:@"_v2"], bright = [code hasPrefix:@"bright"];
    *low = bright ? (v2 ? 10 : 25) : 0; *high = v2 ? 1000 : 255;
}
double mx_part(NSDictionary *status, NSDictionary *ranges, NSString *code) {
    if (!code || ![status[code] isKindOfClass:NSNumber.class]) return -1;
    double low, high; range(ranges, code, &low, &high);
    return MIN(MAX(([status[code] doubleValue] - low) / (high - low), 0), 1);
}
NSDictionary *mx_number(NSDictionary *ranges, NSString *code, double level) {
    double low, high; range(ranges, code, &low, &high);
    return @{ @"code": code, @"value": @(lround(low + (high - low) * MIN(MAX(level, 0), 1))) };
}
double mx_brightness(NSDictionary *status, NSDictionary *ranges) {
    if (coloured(status)) return MIN(MAX([mx_colour(status)[@"v"] doubleValue] / mx_top(mx_colour_code(status)), 0), 1);
    return mx_part(status, ranges, mx_white_code(status));
}
NSArray<NSDictionary *> *mx_colour_commands(NSDictionary *status, double h, double s, double v) {
    NSString *code = mx_colour_code(status);
    if (!code) return @[];
    NSString *value = [NSString stringWithFormat:@"{\"h\":%ld,\"s\":%ld,\"v\":%ld}", lround(MIN(MAX(h, 0), 1) * 360), lround(MIN(MAX(s, 0), 1) * mx_top(code)),
                       MAX(lround(MIN(v, 1) * mx_top(code)), lround(mx_top(code) / 100))];   // never so dark that it looks off
    NSMutableArray *all = [NSMutableArray array];
    if (status[@"work_mode"]) [all addObject:@{ @"code": @"work_mode", @"value": @"colour" }];
    [all addObject:@{ @"code": code, @"value": value }];
    return all;
}
NSArray<NSDictionary *> *mx_brightness_commands(NSDictionary *status, NSDictionary *ranges, double level) {
    if (coloured(status)) { NSDictionary *c = mx_colour(status); return mx_colour_commands(status, [c[@"h"] doubleValue] / 360, [c[@"s"] doubleValue] / mx_top(mx_colour_code(status)), level); }
    NSString *code = mx_white_code(status);
    return code ? @[mx_number(ranges, code, level)] : @[];
}
