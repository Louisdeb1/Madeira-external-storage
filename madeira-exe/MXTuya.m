// SPDX-License-Identifier: GPL-3.0-or-later
#import "MXTuya.h"
@import CommonCrypto;
@import Security;

static NSString *hex(const unsigned char *bytes, size_t count, BOOL upper) {
    NSMutableString *s = [NSMutableString stringWithCapacity:count * 2];
    for (size_t i = 0; i < count; i++) [s appendFormat:upper ? @"%02X" : @"%02x", bytes[i]];
    return s;
}
NSString *mx_tuya_sign(NSString *key, NSString *secret, NSString *token, NSString *t, NSString *nonce,
                       NSString *method, NSData *body, NSString *headers, NSString *url) {
    unsigned char d[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(body.bytes, (CC_LONG)body.length, d);
    NSString *text = [NSString stringWithFormat:@"%@%@%@%@%@\n%@\n%@\n%@", key, token ?: @"", t, nonce, method, hex(d, sizeof d, NO), headers, url];
    NSData *k = [secret dataUsingEncoding:NSUTF8StringEncoding], *m = [text dataUsingEncoding:NSUTF8StringEncoding];
    CCHmac(kCCHmacAlgSHA256, k.bytes, k.length, m.bytes, m.length, d);
    return hex(d, sizeof d, YES);
}

typedef void (^Reply)(id result, NSString *problem);

@implementation MXTuya {
    NSString *_key, *_secret, *_token;
    NSInteger _region;
    NSDate *_until;
    NSMutableArray<Reply> *_waiting;   // for a token on its way
    NSUInteger _generation;            // goes up with other keys: an answer for the old ones is dropped
}
+ (MXTuya *)shared { static MXTuya *s; static dispatch_once_t once; dispatch_once(&once, ^{ s = [MXTuya new]; }); return s; }
+ (NSArray *)regions {
    return @[@[@"Europe centrale", @"openapi.tuyaeu.com"], @[@"Europe de l'Ouest", @"openapi-weaz.tuyaeu.com"],
             @[@"Amérique (ouest)", @"openapi.tuyaus.com"], @[@"Amérique (est)", @"openapi-ueaz.tuyaus.com"],
             @[@"Inde", @"openapi.tuyain.com"], @[@"Singapour", @"openapi-sg.iotbing.com"], @[@"Chine", @"openapi.tuyacn.com"]];
}
- (NSString *)key { return _key; }
- (NSInteger)region { return _region; }
- (BOOL)ready { return _key.length && _secret.length; }

#pragma mark - Keychain

static NSMutableDictionary *item(void) {
    return [@{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: @"madeira-exe.tuya",
               (__bridge id)kSecAttrAccount: @"projet" } mutableCopy];
}
- (instancetype)init {
    if ((self = [super init])) {
        _waiting = [NSMutableArray array];
        NSMutableDictionary *q = item(); q[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef data = NULL;
        if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &data) == errSecSuccess) {
            NSDictionary *d = [NSJSONSerialization JSONObjectWithData:CFBridgingRelease(data) options:0 error:nil];
            if ([d isKindOfClass:NSDictionary.class]) {
                _key = d[@"key"]; _secret = d[@"secret"];
                _region = MIN(MAX([d[@"region"] integerValue], 0), (NSInteger)MXTuya.regions.count - 1);
            }
        }
    }
    return self;
}
- (void)reset { _generation++; _token = nil; _until = nil; NSArray *w = _waiting; _waiting = [NSMutableArray array]; for (Reply r in w) r(nil, @"Annulé."); }
- (BOOL)useKey:(NSString *)key secret:(NSString *)secret region:(NSInteger)region {
    [self reset];
    _key = [key copy]; if (secret) _secret = [secret copy];
    _region = region;
    SecItemDelete((__bridge CFDictionaryRef)item());
    NSMutableDictionary *add = item();
    add[(__bridge id)kSecValueData] = [NSJSONSerialization dataWithJSONObject:@{ @"key": key, @"secret": _secret ?: @"", @"region": @(region) } options:0 error:nil];
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)add, NULL) == errSecSuccess;
}
- (void)forget { [self reset]; _key = _secret = nil; SecItemDelete((__bridge CFDictionaryRef)item()); }

#pragma mark - Requests

- (NSString *)base {
#if TARGET_OS_SIMULATOR || TARGET_OS_OSX
    NSString *test = [NSUserDefaults.standardUserDefaults stringForKey:@"madeira-exe.tuya-test"];   // tests/tuya_server.py
    if (test) return test;
#endif
    return [@"https://" stringByAppendingString:MXTuya.regions[(NSUInteger)_region][1]];
}
/// What to do about the errors a new project meets, then Tuya's own words and number.
static NSString *explain(NSInteger code, NSString *message) {
    NSString *hint = nil;
    switch (code) {
        case 1004: hint = @"L'Access Secret ne correspond pas à l'Access ID."; break;
        case 1005: case 2009: hint = @"Access ID inconnu dans cette région."; break;
        case 1106: hint = @"Le projet Tuya n'a pas le droit d'utiliser cet appareil. Vérifie qu'il est lié à ton compte Smart Life, et la région."; break;
        case 1114: hint = @"Le projet Tuya n'accepte pas l'adresse de cet iPad (liste d'adresses autorisées du projet)."; break;
        case 28841002: hint = @"L'abonnement « IoT Core » du projet Tuya a expiré. Prolonge-le sur platform.tuya.com."; break;
        case 28841105: case 28841101: hint = @"Active le service « IoT Core » dans ton projet Tuya."; break;
        case 28841107: hint = @"Mauvaise région : choisis le centre de données de ton projet."; break;
        case 2001: hint = @"L'appareil est hors ligne."; break;
    }
    NSString *raw = [NSString stringWithFormat:@"Tuya : %@ (%ld)", message ?: @"erreur", (long)code];
    return hint ? [NSString stringWithFormat:@"%@\n%@", hint, raw] : raw;
}
static NSString *encoded(NSString *s) {
    NSMutableCharacterSet *plain = [NSMutableCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:plain];
}
- (void)call:(NSString *)method path:(NSString *)path query:(NSDictionary<NSString *, NSString *> *)query body:(id)body token:(NSString *)token
        done:(void (^)(id result, NSInteger code, NSString *problem))done {
    // Signed as it is, sorted by name; sent percent-encoded.
    NSMutableArray *plain = [NSMutableArray array], *sent = [NSMutableArray array];
    for (NSString *k in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [plain addObject:[NSString stringWithFormat:@"%@=%@", k, query[k]]];
        [sent addObject:[NSString stringWithFormat:@"%@=%@", k, encoded(query[k])]];
    }
    NSString *(^with)(NSArray *) = ^(NSArray *q) { return q.count ? [NSString stringWithFormat:@"%@?%@", path, [q componentsJoinedByString:@"&"]] : path; };
    NSData *data = body ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
    NSString *t = [NSString stringWithFormat:@"%lld", (long long)(NSDate.date.timeIntervalSince1970 * 1000)], *nonce = NSUUID.UUID.UUIDString;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[[self base] stringByAppendingString:with(sent)]]
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    r.HTTPMethod = method; r.HTTPBody = data;
    if (data) [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:_key forHTTPHeaderField:@"client_id"];
    [r setValue:mx_tuya_sign(_key, _secret, token, t, nonce, method, data, @"", with(plain)) forHTTPHeaderField:@"sign"];
    [r setValue:t forHTTPHeaderField:@"t"]; [r setValue:nonce forHTTPHeaderField:@"nonce"];
    [r setValue:@"HMAC-SHA256" forHTTPHeaderField:@"sign_method"];
    if (token) [r setValue:token forHTTPHeaderField:@"access_token"];
    NSUInteger generation = _generation;
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *answer, NSURLResponse *response, NSError *error) {
        NSDictionary *d = answer ? [NSJSONSerialization JSONObjectWithData:answer options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation) { done(nil, -1, @"Annulé."); return; }
            if (error) { done(nil, -1, [@"Pas de réponse de Tuya : " stringByAppendingString:error.localizedDescription]); return; }
            if (![d isKindOfClass:NSDictionary.class]) { done(nil, -1, [NSString stringWithFormat:@"Réponse illisible de Tuya (%ld).", (long)((NSHTTPURLResponse *)response).statusCode]); return; }
            if ([d[@"success"] isKindOfClass:NSNumber.class] && [d[@"success"] boolValue]) { done(d[@"result"], 0, nil); return; }
            NSInteger code = [d[@"code"] respondsToSelector:@selector(integerValue)] ? [d[@"code"] integerValue] : -1;
            done(nil, code, explain(code, [d[@"msg"] isKindOfClass:NSString.class] ? d[@"msg"] : nil));
        });
    }] resume];
}
- (void)token:(Reply)done {
    if (_token && _until.timeIntervalSinceNow > 60) { done(_token, nil); return; }
    [_waiting addObject:[done copy]];
    if (_waiting.count > 1) return;
    [self call:@"GET" path:@"/v1.0/token" query:@{ @"grant_type": @"1" } body:nil token:nil done:^(id result, NSInteger code, NSString *problem) {
        if (code == -1 && [problem isEqual:@"Annulé."]) return;   // reset has answered
        NSString *token = [result isKindOfClass:NSDictionary.class] ? result[@"access_token"] : nil;
        self->_token = token;
        self->_until = [NSDate dateWithTimeIntervalSinceNow:token ? [result[@"expire_time"] doubleValue] : 0];
        NSArray *waiting = self->_waiting; self->_waiting = [NSMutableArray array];
        for (Reply r in waiting) r(token, token ? nil : problem ?: @"Tuya n'a pas donné de jeton.");
    }];
}
- (void)request:(NSString *)method path:(NSString *)path query:(NSDictionary *)query body:(id)body again:(BOOL)again done:(Reply)done {
    if (!self.ready) { done(nil, @"Entre d'abord les clés de ton projet Tuya."); return; }
    [self token:^(NSString *token, NSString *problem) {
        if (!token) { done(nil, problem); return; }
        [self call:method path:path query:query body:body token:token done:^(id result, NSInteger code, NSString *wrong) {
            if ((code == 1010 || code == 1011) && !again) {   // the token ran out, or another client took a new one
                if ([self->_token isEqual:token]) self->_token = nil;
                [self request:method path:path query:query body:body again:YES done:done]; return;
            }
            done(result, wrong);
        }];
    }];
}

#pragma mark - Devices

- (void)page:(NSString *)row into:(NSMutableArray *)all left:(int)left done:(void (^)(NSArray *, NSString *))done {
    NSMutableDictionary *query = [@{ @"size": @"50" } mutableCopy];
    if (row.length) query[@"last_row_key"] = row;
    [self request:@"GET" path:@"/v1.0/iot-01/associated-users/devices" query:query body:nil again:NO done:^(NSDictionary *result, NSString *problem) {
        if (problem) { done(nil, problem); return; }
        if (![result isKindOfClass:NSDictionary.class]) { done(all, nil); return; }
        for (NSDictionary *d in [result[@"devices"] isKindOfClass:NSArray.class] ? result[@"devices"] : @[])
            if ([d isKindOfClass:NSDictionary.class] && [d[@"id"] isKindOfClass:NSString.class]) [all addObject:d];
        NSString *next = result[@"last_row_key"];
        if ([result[@"has_more"] boolValue] && [next isKindOfClass:NSString.class] && next.length && left > 1) [self page:next into:all left:left - 1 done:done];
        else done(all, nil);
    }];
}
- (void)devices:(void (^)(NSArray<NSDictionary *> *, NSString *))done { [self page:nil into:[NSMutableArray array] left:10 done:done]; }
- (void)functionsOf:(NSString *)device done:(void (^)(NSArray<NSDictionary *> *, NSString *))done {
    [self request:@"GET" path:[NSString stringWithFormat:@"/v1.0/iot-03/devices/%@/functions", encoded(device)] query:nil body:nil again:NO done:^(NSDictionary *result, NSString *problem) {
        id list = [result isKindOfClass:NSDictionary.class] ? result[@"functions"] : nil;
        done([list isKindOfClass:NSArray.class] ? list : nil, problem);
    }];
}
- (void)send:(NSArray<NSDictionary *> *)commands to:(NSString *)device done:(void (^)(NSString *))done {
    [self request:@"POST" path:[NSString stringWithFormat:@"/v1.0/iot-03/devices/%@/commands", encoded(device)] query:nil body:@{ @"commands": commands } again:NO done:^(id result, NSString *problem) {
        BOOL refused = !problem && [result isKindOfClass:NSNumber.class] && ![result boolValue];
        done(refused ? @"L'appareil a refusé la commande." : problem);
    }];
}
@end
