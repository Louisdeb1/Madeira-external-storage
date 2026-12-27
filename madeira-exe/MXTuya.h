// SPDX-License-Identifier: GPL-3.0-or-later
// Tuya Cloud (LSC Smart Connect, Smart Life...): the person's own cloud project lists and switches their devices.
@import Foundation;

/// The signature of https://developer.tuya.com/en/docs/iot/new-singnature. `headers`: the "key:value\n" lines, or "".
NSString *mx_tuya_sign(NSString *key, NSString *secret, NSString *token, NSString *t, NSString *nonce,
                       NSString *method, NSData *body, NSString *headers, NSString *url);

@interface MXTuya : NSObject
@property (class, readonly) MXTuya *shared;
@property (class, readonly) NSArray<NSArray<NSString *> *> *regions;   // [name, host]
@property (readonly) BOOL ready;
@property (readonly) NSString *key;
@property (readonly) NSInteger region;
/// Kept in the Keychain. NO: only until the app closes. No `secret`: the one already there stays.
- (BOOL)useKey:(NSString *)key secret:(NSString *)secret region:(NSInteger)region;
- (void)forget;
// Every reply comes on the main queue; `problem` is nil when it went well.
- (void)devices:(void (^)(NSArray<NSDictionary *> *devices, NSString *problem))done;
- (void)functionsOf:(NSString *)device done:(void (^)(NSArray<NSDictionary *> *functions, NSString *problem))done;
- (void)send:(NSArray<NSDictionary *> *)commands to:(NSString *)device done:(void (^)(NSString *problem))done;
@end
