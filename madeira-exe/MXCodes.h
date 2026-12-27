// SPDX-License-Identifier: GPL-3.0-or-later
// Tuya's instruction codes (https://developer.tuya.com/en/docs/iot/dj?id=K9i5ql3v98hn3), apart from the screen so the
// tests can check them. `status`: code -> value; `ranges`: code -> @[min, max], as the device gives them.
@import Foundation;
/// The on/off codes of a device: "switch_led" for a light, "switch_1"... for a plug or a power strip.
NSArray<NSString *> *mx_switch_codes(NSDictionary *status);
NSString *mx_colour_code(NSDictionary *status);
NSString *mx_white_code(NSDictionary *status);
NSString *mx_warmth_code(NSDictionary *status);
NSDictionary *mx_colour(NSDictionary *status);                                   // h, s, v as numbers; nil: none
double mx_top(NSString *colour_code);                                            // the largest s and v
double mx_part(NSDictionary *status, NSDictionary *ranges, NSString *code);      // 0...1; -1: it has none
double mx_brightness(NSDictionary *status, NSDictionary *ranges);                // the same, of the white or the colour
NSDictionary *mx_number(NSDictionary *ranges, NSString *code, double level);     // the command for a part
NSArray<NSDictionary *> *mx_brightness_commands(NSDictionary *status, NSDictionary *ranges, double level);
NSArray<NSDictionary *> *mx_colour_commands(NSDictionary *status, double hue, double saturation, double value);
