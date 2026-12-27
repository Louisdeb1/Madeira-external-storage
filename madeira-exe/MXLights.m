// SPDX-License-Identifier: GPL-3.0-or-later
#import "MXLights.h"
#import "MXStage.h"
#import "MXTuya.h"
#import "MXCodes.h"

static NSString *const kHidden = @"madeira-exe.lights-hidden";
static NSString *const kPlace = @"madeira-exe.lights-place";
static NSString *const kShortcuts = @"madeira-exe.shortcuts";
static NSString *const kRanges = @"madeira-exe.ranges";

#pragma mark - A device

@interface MXDevice : NSObject
@property NSString *identifier, *name;
@property BOOL online;
@property NSMutableDictionary *status;   // code -> value
@property NSDictionary *ranges;
@property (readonly) BOOL adjustable;
- (instancetype)initWith:(NSDictionary *)d;
- (void)learnRanges:(void (^)(void))done;
- (void)send:(NSArray<NSDictionary *> *)commands done:(void (^)(NSString *problem))done;
@end
@implementation MXDevice
- (instancetype)initWith:(NSDictionary *)d {
    if ((self = [super init])) {
        _identifier = d[@"id"];
        _name = [d[@"name"] isKindOfClass:NSString.class] && [d[@"name"] length] ? d[@"name"] : @"Appareil";
        _online = [d[@"online"] respondsToSelector:@selector(boolValue)] && [d[@"online"] boolValue];
        _status = [NSMutableDictionary dictionary];
        for (NSDictionary *s in [d[@"status"] isKindOfClass:NSArray.class] ? d[@"status"] : @[])
            if ([s isKindOfClass:NSDictionary.class] && [s[@"code"] isKindOfClass:NSString.class] && s[@"value"]) _status[s[@"code"]] = s[@"value"];
        _ranges = [NSUserDefaults.standardUserDefaults dictionaryForKey:kRanges][_identifier];
    }
    return self;
}
- (BOOL)adjustable { return mx_white_code(_status) || mx_colour_code(_status); }
- (void)learnRanges:(void (^)(void))done {
    if (_ranges) { done(); return; }
    [MXTuya.shared functionsOf:_identifier done:^(NSArray *functions, NSString *problem) {
        if (!problem) {
            NSMutableDictionary *r = [NSMutableDictionary dictionary];
            for (NSDictionary *f in functions) {
                if (![f isKindOfClass:NSDictionary.class] || ![f[@"code"] isKindOfClass:NSString.class] || ![f[@"values"] isKindOfClass:NSString.class]) continue;
                NSDictionary *v = [NSJSONSerialization JSONObjectWithData:[f[@"values"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                if ([v isKindOfClass:NSDictionary.class] && [v[@"min"] isKindOfClass:NSNumber.class] && [v[@"max"] isKindOfClass:NSNumber.class]) r[f[@"code"]] = @[v[@"min"], v[@"max"]];
            }
            self.ranges = r;
            NSMutableDictionary *all = [([NSUserDefaults.standardUserDefaults dictionaryForKey:kRanges] ?: @{}) mutableCopy];
            all[self.identifier] = r;
            [NSUserDefaults.standardUserDefaults setObject:all forKey:kRanges];
        }
        done();
    }];
}
/// Shown at once, taken back when Tuya says no.
- (void)send:(NSArray<NSDictionary *> *)commands done:(void (^)(NSString *problem))done {
    if (!commands.count) return;
    NSDictionary *old = [_status copy];
    for (NSDictionary *c in commands) _status[c[@"code"]] = c[@"value"];
    [MXTuya.shared send:commands to:_identifier done:^(NSString *problem) {
        if (problem) self.status = [old mutableCopy];
        mxlog(@"lights: %lu command(s) %@", (unsigned long)commands.count, problem ? @"refused" : @"sent");
        done(problem);
    }];
}
@end

static void complain(UIViewController *vc, NSString *message) {
    if (vc.presentedViewController || !vc.viewIfLoaded.window) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Lumières et prises" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}

#pragma mark - One light

@interface MXLightPage : UITableViewController
@property MXDevice *device;
@end
@implementation MXLightPage { UISlider *_level, *_warmth; UIColorWell *_well; NSArray<NSArray *> *_rows; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _device.name;
    self.tableView.allowsSelection = NO;
    _level = [UISlider new]; _level.accessibilityIdentifier = @"mx.level";
    _warmth = [UISlider new]; _warmth.accessibilityIdentifier = @"mx.warmth";
    // One command when the finger lifts: Tuya's free plan counts them.
    for (UISlider *s in @[_level, _warmth]) { s.continuous = NO; [s addTarget:self action:@selector(slid:) forControlEvents:UIControlEventValueChanged]; }
    _well = [UIColorWell new]; _well.supportsAlpha = NO; _well.accessibilityIdentifier = @"mx.colour";
    [_well addTarget:self action:@selector(coloured) forControlEvents:UIControlEventValueChanged];
    [self refresh];
    [_device learnRanges:^{ [self refresh]; }];
}
- (void)refresh {
    NSDictionary *s = _device.status;
    NSMutableArray *rows = [NSMutableArray array];
    double level = mx_brightness(s, _device.ranges), warmth = mx_part(s, _device.ranges, mx_warmth_code(s));
    if (level >= 0) { _level.value = (float)level; [rows addObject:@[@"Luminosité", _level]]; }
    if (warmth >= 0) { _warmth.value = (float)warmth; [rows addObject:@[@"Blanc chaud → froid", _warmth]]; }
    if (mx_colour_code(s)) {
        NSDictionary *c = mx_colour(s);
        if (c) _well.selectedColor = [UIColor colorWithHue:[c[@"h"] doubleValue] / 360 saturation:[c[@"s"] doubleValue] / mx_top(mx_colour_code(s)) brightness:1 alpha:1];
        [rows addObject:@[@"Couleur", _well]];
    }
    _rows = rows;
    [self.tableView reloadData];
}
- (void)send:(NSArray *)commands {
    NSMutableArray *all = [commands mutableCopy];
    if ([_device.status[@"switch_led"] isEqual:@NO]) [all insertObject:@{ @"code": @"switch_led", @"value": @YES } atIndex:0];
    __weak MXLightPage *me = self;
    [_device send:all done:^(NSString *problem) { [me refresh]; if (problem && me) complain(me, problem); }];
}
- (void)slid:(UISlider *)slider {
    if (slider == _level) { [self send:mx_brightness_commands(_device.status, _device.ranges, slider.value)]; return; }
    NSMutableArray *all = [NSMutableArray array];
    if (_device.status[@"work_mode"]) [all addObject:@{ @"code": @"work_mode", @"value": @"white" }];
    [all addObject:mx_number(_device.ranges, mx_warmth_code(_device.status), slider.value)];
    [self send:all];
}
- (void)coloured {
    CGFloat h = 0, s = 0, v = 0;
    [_well.selectedColor getHue:&h saturation:&s brightness:&v alpha:NULL];
    double level = mx_brightness(_device.status, _device.ranges);
    [self send:mx_colour_commands(_device.status, h, s, level > 0 ? level : 1)];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section { return (NSInteger)_rows.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSArray *row = _rows[(NSUInteger)at.row];
    cell.textLabel.text = row[0];
    UIView *control = row[1];
    control.frame = [control isKindOfClass:UISlider.class] ? CGRectMake(0, 0, 220, 34) : CGRectMake(0, 0, 34, 34);
    control.accessibilityLabel = row[0];
    cell.accessoryView = control;
    return cell;
}
@end

#pragma mark - Keys

@interface MXKeysPage : UITableViewController
@property (copy) void (^saved)(void);
@end
@implementation MXKeysPage { UITextField *_key, *_secret; UIButton *_region; NSInteger _chosen; UISwitch *_button; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Connexion";
    self.tableView.allowsSelection = NO;
    _key = [self field:@"Access ID" identifier:@"mx.key"]; _key.text = MXTuya.shared.key;
    _secret = [self field:@"Access Secret" identifier:@"mx.secret"]; _secret.secureTextEntry = YES;
    if (MXTuya.shared.ready) _secret.placeholder = @"Enregistré";
    _chosen = MXTuya.shared.region;
    _region = [UIButton buttonWithType:UIButtonTypeSystem];
    _region.showsMenuAsPrimaryAction = YES; _region.changesSelectionAsPrimaryAction = YES;
    NSMutableArray *choices = [NSMutableArray array];
    [MXTuya.regions enumerateObjectsUsingBlock:^(NSArray *r, NSUInteger i, BOOL *stop) {
        __weak MXKeysPage *me = self;
        UIAction *a = [UIAction actionWithTitle:r[0] image:nil identifier:nil handler:^(UIAction *_) { MXKeysPage *p = me; if (p) p->_chosen = (NSInteger)i; }];
        if ((NSInteger)i == self->_chosen) a.state = UIMenuElementStateOn;
        [choices addObject:a];
    }];
    _region.menu = [UIMenu menuWithChildren:choices];
    _button = [UISwitch new]; _button.on = ![NSUserDefaults.standardUserDefaults boolForKey:kHidden];
    [_button addTarget:self action:@selector(toggled) forControlEvents:UIControlEventValueChanged];
    UIBarButtonItem *ok = [[UIBarButtonItem alloc] initWithTitle:@"Enregistrer" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.navigationItem.rightBarButtonItem = ok;
}
- (UITextField *)field:(NSString *)name identifier:(NSString *)identifier {
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 260, 34)];
    f.placeholder = name; f.accessibilityLabel = name; f.accessibilityIdentifier = identifier; f.textAlignment = NSTextAlignmentRight;
    f.autocorrectionType = UITextAutocorrectionTypeNo; f.autocapitalizationType = UITextAutocapitalizationTypeNone; f.spellCheckingType = UITextSpellCheckingTypeNo;
    f.textContentType = nil; f.clearButtonMode = UITextFieldViewModeWhileEditing;
    return f;
}
- (void)toggled { [NSUserDefaults.standardUserDefaults setBool:!_button.on forKey:kHidden]; mx_lights_button(mx_scene()); }
- (void)save {
    NSCharacterSet *blank = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *key = [_key.text stringByTrimmingCharactersInSet:blank], *secret = [_secret.text stringByTrimmingCharactersInSet:blank];
    if (!key.length || (!secret.length && ![key isEqual:MXTuya.shared.key])) { complain(self, @"Il faut l'Access ID et l'Access Secret du projet Tuya."); return; }
    BOOL kept = [MXTuya.shared useKey:key secret:secret.length ? secret : nil region:_chosen];
    mxlog(@"lights: keys %@", kept ? @"saved" : @"not saved");
    _saved();
    [self.navigationController popViewControllerAnimated:YES];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return MXTuya.shared.ready ? 3 : 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section { return section == 0 ? 3 : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"Projet Tuya" : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"1. Dans l'app Smart Life, ajoute tes appareils LSC (retire-les d'abord de LSC Smart Connect).\n"
        "2. Sur platform.tuya.com, crée un projet Cloud : centre de données « Central Europe », service « IoT Core ».\n"
        "3. Dans le projet : Devices › Link Tuya App Account › Add App Account, puis scanne le code avec Smart Life.\n"
        "4. Recopie ici l'Access ID et l'Access Secret (onglet Overview). Ils restent dans le trousseau de cet iPad.";
    return section == 1 ? @"Sans le bouton, l'adresse madeira://lumieres ouvre ce panneau (Safari ou Raccourcis)." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (at.section == 0) {
        cell.textLabel.text = @[@"Access ID", @"Access Secret", @"Région"][(NSUInteger)at.row];
        _region.frame = CGRectMake(0, 0, 200, 34);
        cell.accessoryView = @[_key, _secret, _region][(NSUInteger)at.row];
    } else if (at.section == 1) { cell.textLabel.text = @"Bouton ampoule à l'écran"; cell.accessoryView = _button; }
    else {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:@"Effacer les clés de cet iPad" forState:UIControlStateNormal]; [b setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
        [b addTarget:self action:@selector(forget) forControlEvents:UIControlEventTouchUpInside];
        b.frame = CGRectInset(cell.contentView.bounds, 16, 0); b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [cell.contentView addSubview:b];
    }
    return cell;
}
- (void)forget { [MXTuya.shared forget]; _saved(); [self.navigationController popViewControllerAnimated:YES]; }
@end

#pragma mark - The list

@interface MXLightsPage : UITableViewController
@end
@implementation MXLightsPage { NSArray<MXDevice *> *_devices; NSArray<NSArray *> *_rows; NSString *_problem; BOOL _loading; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Lumières et prises";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    UIBarButtonItem *keys = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(keys)];
    keys.accessibilityLabel = @"Connexion";
    self.navigationItem.rightBarButtonItem = keys;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(load) forControlEvents:UIControlEventValueChanged];
    [self load];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)keys {
    MXKeysPage *p = [[MXKeysPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak MXLightsPage *me = self;
    p.saved = ^{ [me load]; };
    [self.navigationController pushViewController:p animated:YES];
}
- (void)show:(NSArray<MXDevice *> *)devices {
    _devices = devices;
    NSMutableArray *rows = [NSMutableArray array];
    for (MXDevice *d in devices) for (NSString *code in mx_switch_codes(d.status)) [rows addObject:@[d, code]];
    _rows = rows;
}
- (void)load {
    if (!MXTuya.shared.ready) { _problem = nil; _loading = NO; [self show:@[]]; [self.refreshControl endRefreshing]; [self.tableView reloadData]; return; }
    _loading = YES; [self.tableView reloadData];
    __weak MXLightsPage *me = self;
    [MXTuya.shared devices:^(NSArray<NSDictionary *> *found, NSString *problem) {
        MXLightsPage *p = me; if (!p) return;
        p->_loading = NO; p->_problem = problem;
        NSMutableArray *all = [NSMutableArray array];
        for (NSDictionary *d in found) [all addObject:[[MXDevice alloc] initWith:d]];
        [all sortUsingComparator:^(MXDevice *a, MXDevice *b) { return [a.name localizedStandardCompare:b.name]; }];
        if (!problem) [p show:all];
        mxlog(@"lights: %lu device(s), %lu switch(es)%@", (unsigned long)all.count, (unsigned long)p->_rows.count, problem ? @", not loaded" : @"");
        [p.refreshControl endRefreshing]; [p.tableView reloadData];
    }];
}
- (NSArray<NSString *> *)shortcuts { return [NSUserDefaults.standardUserDefaults stringArrayForKey:kShortcuts] ?: @[]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return MAX((NSInteger)_rows.count, 1);
    if (section == 1) return _rows.count > 1 ? 2 : 0;
    return (NSInteger)[self shortcuts].count + 1;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"LSC Smart Connect, Smart Life (Tuya)" : section == 2 ? @"Autres marques : Raccourcis" : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)section {
    if (section == 0) return _rows.count ? _problem : nil;
    return section == 2 ? @"Philips Hue, IKEA, Maison d'Apple… : crée un raccourci dans l'app Raccourcis (par exemple « Chambre »), puis ajoute son nom ici." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (at.section == 0 && !_rows.count) {
        BOOL ready = MXTuya.shared.ready;
        cell.textLabel.text = !ready ? @"Connecter mes appareils…" : _loading ? @"Recherche des appareils…" : _problem ? @"Appareils non chargés" : @"Aucun appareil";
        cell.detailTextLabel.text = !ready ? @"Il faut une clé gratuite de Tuya, une seule fois." : _loading ? nil
            : [NSString stringWithFormat:@"%@\nTouche ici pour réessayer.", _problem ?: @"Vérifie que ton compte Smart Life est lié au projet Tuya."];
        cell.accessoryType = ready ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
    } else if (at.section == 0) {
        MXDevice *d = _rows[(NSUInteger)at.row][0]; NSString *code = _rows[(NSUInteger)at.row][1];
        NSUInteger several = mx_switch_codes(d.status).count;
        BOOL light = [code isEqual:@"switch_led"], on = [d.status[code] boolValue];
        NSString *end = [code componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].lastObject;
        cell.textLabel.text = several > 1 && end.length ? [NSString stringWithFormat:@"%@ · %@%@", d.name, [code containsString:@"usb"] ? @"USB " : @"prise ", end] : d.name;
        double level = light ? mx_brightness(d.status, d.ranges) : -1;
        cell.detailTextLabel.text = !d.online ? @"Hors ligne" : !on ? @"Éteint" : level >= 0 ? [NSString stringWithFormat:@"Allumé · %ld %%", MAX(lround(level * 100), 1)] : @"Allumé";
        cell.imageView.image = [UIImage systemImageNamed:light ? (on ? @"lightbulb.fill" : @"lightbulb") : @"powerplug"];
        cell.imageView.tintColor = on && d.online ? UIColor.systemYellowColor : UIColor.secondaryLabelColor;
        UISwitch *s = [UISwitch new];
        s.on = on; s.enabled = d.online; s.accessibilityLabel = cell.textLabel.text; s.accessibilityIdentifier = [@"mx.switch." stringByAppendingString:code];
        __weak MXLightsPage *me = self;
        [s addAction:[UIAction actionWithHandler:^(UIAction *a) { [me set:@[@[d, code]] on:((UISwitch *)a.sender).on]; }] forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = s;
        cell.selectionStyle = light && d.adjustable && d.online ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    } else if (at.section == 1) {
        cell.textLabel.text = at.row ? @"Tout éteindre" : @"Tout allumer"; cell.textLabel.textColor = self.view.tintColor;
    } else if ((NSUInteger)at.row < [self shortcuts].count) {
        cell.textLabel.text = [self shortcuts][(NSUInteger)at.row]; cell.imageView.image = [UIImage systemImageNamed:@"play.circle"];
    } else { cell.textLabel.text = @"Ajouter un raccourci…"; cell.textLabel.textColor = self.view.tintColor; }
    return cell;
}
- (void)set:(NSArray<NSArray *> *)rows on:(BOOL)on {
    __weak MXLightsPage *me = self;
    NSMutableDictionary<NSString *, NSMutableArray *> *each = [NSMutableDictionary dictionary]; NSMutableDictionary *devices = [NSMutableDictionary dictionary];
    for (NSArray *r in rows) {   // one request for each device, whatever its number of sockets
        MXDevice *d = r[0];
        if (!d.online) continue;
        devices[d.identifier] = d;
        each[d.identifier] = each[d.identifier] ?: [NSMutableArray array];
        [each[d.identifier] addObject:@{ @"code": r[1], @"value": @(on) }];
    }
    for (NSString *i in each) [(MXDevice *)devices[i] send:each[i] done:^(NSString *problem) { [me.tableView reloadData]; if (problem && me) complain(me, problem); }];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)at {
    [t deselectRowAtIndexPath:at animated:YES];
    if (at.section == 0 && !_rows.count) { if (!MXTuya.shared.ready) [self keys]; else if (!_loading) [self load]; return; }
    if (at.section == 0) {
        MXDevice *d = _rows[(NSUInteger)at.row][0];
        if (![_rows[(NSUInteger)at.row][1] isEqual:@"switch_led"] || !d.adjustable || !d.online) return;
        MXLightPage *p = [[MXLightPage alloc] initWithStyle:UITableViewStyleInsetGrouped]; p.device = d;
        [self.navigationController pushViewController:p animated:YES];
    } else if (at.section == 1) [self set:_rows on:at.row == 0];
    else if ((NSUInteger)at.row < [self shortcuts].count) [self run:[self shortcuts][(NSUInteger)at.row]];
    else [self add];
}
- (void)run:(NSString *)name {
    NSURLComponents *link = [NSURLComponents componentsWithString:@"shortcuts://x-callback-url/run-shortcut"];
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"name" value:name], [NSURLQueryItem queryItemWithName:@"x-success" value:@"madeira://lumieres"], [NSURLQueryItem queryItemWithName:@"x-cancel" value:@"madeira://lumieres"]];
    __weak MXLightsPage *me = self;
    [UIApplication.sharedApplication openURL:link.URL options:@{} completionHandler:^(BOOL ok) { if (!ok && me) complain(me, @"L'app Raccourcis n'a pas pu s'ouvrir."); }];
}
- (void)add {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ajouter un raccourci" message:@"Son nom exact dans l'app Raccourcis." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"Chambre"; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weak = a; __weak MXLightsPage *me = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Ajouter" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
        NSString *name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!name.length || !me || [[me shortcuts] containsObject:name]) return;
        [NSUserDefaults.standardUserDefaults setObject:[[me shortcuts] arrayByAddingObject:name] forKey:kShortcuts];
        [me.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)at { return at.section == 2 && (NSUInteger)at.row < [self shortcuts].count; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)at {
    NSMutableArray *all = [[self shortcuts] mutableCopy]; [all removeObjectAtIndex:(NSUInteger)at.row];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kShortcuts]; [t reloadData];
}
@end

static void openPanel(int tries) {
    static __weak UINavigationController *shown;
    if (shown.presentingViewController && !shown.isBeingDismissed) return;   // back from Raccourcis: still there
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:[[MXLightsPage alloc] initWithStyle:UITableViewStyleInsetGrouped]];
    n.modalPresentationStyle = UIModalPresentationFormSheet;
    if (mx_stage_present(n, YES)) { shown = n; return; }
    if (tries > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ openPanel(tries - 1); });
}
void mx_lights_open(void) { mxlog(@"lights: panel asked for"); openPanel(60); }

#pragma mark - The button

/// As small as its button, and never the key window: Madeira finds its own window by that.
@interface MXButtonWindow : UIWindow
@end
@implementation MXButtonWindow
- (BOOL)canBecomeKeyWindow { return NO; }
@end
@interface MXButtonRoot : UIViewController
@end
@implementation MXButtonRoot { CGPoint _from; }
- (void)loadView {
    UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
    look.image = [UIImage systemImageNamed:@"lightbulb.fill"]; look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.baseBackgroundColor = [UIColor colorWithWhite:0.1 alpha:0.55]; look.baseForegroundColor = UIColor.systemYellowColor;
    UIButton *b = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *_) { mx_lights_open(); }]];
    b.accessibilityLabel = @"Lumières et prises"; b.accessibilityIdentifier = @"mx.bulb";
    [b addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    self.view = b;
}
- (void)drag:(UIPanGestureRecognizer *)g {
    UIWindow *w = self.view.window; CGSize all = w.windowScene.keyWindow.bounds.size;
    if (all.width <= 0 || all.height <= 0) return;
    // In the scene's coordinates: the window itself moves under the finger.
    CGPoint finger = [w convertPoint:[g locationInView:w] toCoordinateSpace:w.windowScene.coordinateSpace];
    if (g.state == UIGestureRecognizerStateBegan) _from = CGPointMake(w.center.x - finger.x, w.center.y - finger.y);
    w.center = CGPointMake(MIN(MAX(finger.x + _from.x, 24), all.width - 24), MIN(MAX(finger.y + _from.y, 40), all.height - 40));
    if (g.state == UIGestureRecognizerStateEnded) [NSUserDefaults.standardUserDefaults setObject:@[@(w.center.x / all.width), @(w.center.y / all.height)] forKey:kPlace];
}
@end

static MXButtonWindow *button;
static CGSize placedFor;
static void place(void) {
    NSArray *p = [NSUserDefaults.standardUserDefaults arrayForKey:kPlace];
    CGSize all = button.windowScene.keyWindow.bounds.size;
    if (all.width <= 0 || all.height <= 0) return;
    double x = p.count == 2 ? [p[0] doubleValue] : 1, y = p.count == 2 ? [p[1] doubleValue] : 0.62;
    placedFor = all;
    button.bounds = CGRectMake(0, 0, 44, 44);
    button.center = CGPointMake(MIN(MAX(x * all.width, 24), all.width - 24), MIN(MAX(y * all.height, 40), all.height - 40));
}
void mx_lights_button(UIWindowScene *scene) {
    static NSTimer *follow;
    if ([NSUserDefaults.standardUserDefaults boolForKey:kHidden] || !scene) { button.hidden = YES; button = nil; [follow invalidate]; follow = nil; return; }
    if (button.windowScene != scene) {
        button.hidden = YES;
        button = [[MXButtonWindow alloc] initWithWindowScene:scene];
        button.windowLevel = UIWindowLevelNormal + 140; button.backgroundColor = UIColor.clearColor;
        button.rootViewController = [MXButtonRoot new];
        button.hidden = NO;
    }
    place();
    if (follow) return;
    // Turned, or resized in Stage Manager: a window this small is told nothing about it.
    follow = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) {
        if (!CGSizeEqualToSize(button.windowScene.keyWindow.bounds.size, placedFor)) place();
    }];
    follow.tolerance = 0.5;
}
