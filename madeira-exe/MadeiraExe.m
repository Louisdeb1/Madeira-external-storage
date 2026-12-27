// SPDX-License-Identifier: GPL-3.0-or-later
//
// Add-on for Madeira (https://github.com/willfaust/Madeira, GPL-3.0-or-later), loaded as a framework by a
// modified copy of its app: a .exe, .msi, .bat or .cmd tapped in Files (or shared) opens in Madeira.
//
//  * A program outside Madeira is copied to C:\Programmes\<name>\. One already under drive_c starts where it
//    is, beside its DLLs.
//  * Madeira only starts programs of its library, by a madeira://play link. The library always holds one entry
//    for C:\madeira-exe\run.bat, and that batch is rewritten for each program (mx_core.c).
//  * The program also gets an entry of its own, written at Madeira's next start: the library file is read once,
//    so it is only touched before Madeira's own code runs. A copy is kept (madeira-library.avant-exe.json), and a
//    file that is not the format of 0.3.19 is left alone.
@import UIKit;
@import Foundation;
@import ObjectiveC;
@import Darwin;
@import QuartzCore;
#import "mx_core.h"

static NSString *const kRunner = @"madeira-exe/run.bat";
static NSString *const kQueue = @"madeira-exe.queue";
static NSString *const kSize = @"madeira-exe.size";

static NSString *documents(void) { return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject; }
static void mxlog(NSString *format, ...) {
    va_list a; va_start(a, format);
    NSString *s = [[NSString alloc] initWithFormat:format arguments:a]; va_end(a);
    fprintf(stderr, "[madeira-exe] %s\n", s.UTF8String);
    // Documents/madeira-exe-journal.txt, readable in Files; starts over past 64 KB.
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("madeira-exe.journal", DISPATCH_QUEUE_SERIAL); });
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", NSDate.date.description, s];
    dispatch_async(queue, ^{
        FILE *f = fopen([documents() stringByAppendingPathComponent:@"madeira-exe-journal.txt"].fileSystemRepresentation, "a");
        if (!f) return;
        if (ftell(f) > 64 * 1024) f = freopen(NULL, "w", f);
        if (f) { fputs(line.UTF8String, f); fclose(f); }
    });
}
static NSString *drive(void) { return [documents() stringByAppendingPathComponent:@"wine/drive_c"]; }
static NSString *windowsPath(NSString *relative) {
    return [@"C:\\" stringByAppendingString:[relative stringByReplacingOccurrencesOfString:@"/" withString:@"\\"]];
}
/// The path below drive_c, nil when `path` is not in it. realpath: Files hands over /private/var, the app sees /var.
static NSString *relativeToDrive(NSString *path) {
    char a[PATH_MAX], b[PATH_MAX];
    if (!realpath(path.fileSystemRepresentation, a) || !realpath(drive().fileSystemRepresentation, b)) return nil;
    NSString *file = @(a), *root = [@(b) stringByAppendingString:@"/"];
    return [file hasPrefix:root] ? [file substringFromIndex:root.length] : nil;
}

#pragma mark - Library file

static NSDictionary *entry(NSString *title, NSString *relative, int bits) {
    NSString *size = [NSUserDefaults.standardUserDefaults stringForKey:kSize] ?: @"1280x896";
    // Every field Madeira 0.3.19 needs to decode an entry (Library.swift, LibraryEntry), and the Wine desktop, where all windows show.
    return @{ @"id": NSUUID.UUID.UUIDString, @"title": title, @"relativePath": relative, @"bits": @(bits), @"arguments": @"",
              @"resolution": size, @"fpsMode": @1, @"reducedX87": @NO, @"liveLogs": @NO, @"performance": @NO,
              @"touchControls": @NO, @"launchMode": @"desktop" };
}

/// Adds the runner and the queued programs. Only called before Madeira reads the file.
void mx_update_library(void) {
    NSString *file = [documents() stringByAppendingPathComponent:@"madeira-library.json"];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *queue = [defaults arrayForKey:kQueue] ?: @[];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableDictionary *doc = [@{ @"version": @1, @"entries": @[] } mutableCopy];
    NSData *old = nil;
    if ([fm fileExistsAtPath:file]) {
        old = [NSData dataWithContentsOfFile:file];
        id read = old ? [NSJSONSerialization JSONObjectWithData:old options:0 error:nil] : nil;
        if (![read isKindOfClass:NSDictionary.class] || ![read[@"version"] isEqual:@1] || ![read[@"entries"] isKindOfClass:NSArray.class]) {
            mxlog(@"library file not in a known format: left alone"); return;
        }
        doc = [read mutableCopy];
    }
    NSMutableArray *entries = [doc[@"entries"] mutableCopy];
    NSMutableSet *known = [NSMutableSet set];
    for (id e in entries) {
        id path = [e isKindOfClass:NSDictionary.class] ? e[@"relativePath"] : nil;
        if ([path isKindOfClass:NSString.class]) [known addObject:[path lowercaseString]];
    }
    NSUInteger before = entries.count;
    if (![known containsObject:kRunner]) [entries addObject:entry(@"Dernier .exe ouvert", kRunner, 0)];
    for (NSDictionary *q in queue) {
        NSString *path = q[@"path"];
        if (!path || [known containsObject:path.lowercaseString] || ![fm fileExistsAtPath:[drive() stringByAppendingPathComponent:path]]) continue;
        [known addObject:path.lowercaseString];
        [entries addObject:entry(q[@"title"], path, [q[@"bits"] intValue])];
    }
    if (entries.count != before) {
        doc[@"entries"] = entries;
        NSData *new = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:nil];
        if (old) [old writeToFile:[documents() stringByAppendingPathComponent:@"madeira-library.avant-exe.json"] atomically:YES];
        [fm createDirectoryAtPath:documents() withIntermediateDirectories:YES attributes:nil error:nil];
        if (![new writeToFile:file atomically:YES]) { mxlog(@"library file could not be written"); return; }
        mxlog(@"library: %lu added", (unsigned long)(entries.count - before));
    }
    [defaults removeObjectForKey:kQueue];
}

#pragma mark - Opening

static UIViewController *top(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class] || ![s.session.role isEqual:UIWindowSceneSessionRoleApplication]) continue;
        UIWindow *w = ((UIWindowScene *)s).keyWindow ?: ((UIWindowScene *)s).windows.firstObject;
        UIViewController *vc = w.rootViewController;
        while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
        if (vc) return vc;
    }
    return nil;
}
/// Presents once the app has a window (a cold start opens the file before there is one). A question about an
/// earlier file still on screen makes way for the new one.
static void show(UIAlertController *alert, int tries) {
    static __weak UIAlertController *current;
    UIAlertController *old = current;
    if (old.presentingViewController && !old.isBeingDismissed) {
        [old.presentingViewController dismissViewControllerAnimated:NO completion:^{ show(alert, tries); }];
        return;
    }
    UIViewController *vc = top();
    if (!old.isBeingDismissed && vc.viewIfLoaded.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        current = alert;
        [vc presentViewController:alert animated:YES completion:nil];
        return;
    }
    if (tries <= 0) { mxlog(@"no window to ask in"); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ show(alert, tries - 1); });
}
static void tell(NSString *title, NSString *message) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    show(a, 60);
}

static NSString *problem(mx_pe pe) {
    switch (pe.status) {
        case MX_PE_OK: return nil;
        case MX_PE_UNREADABLE: return @"Le fichier est illisible. S'il est dans iCloud, télécharge-le d'abord dans Fichiers.";
        case MX_PE_NOT_WINDOWS: return @"Ce fichier n'est pas un programme Windows.";
        case MX_PE_16BIT: return @"C'est un programme DOS ou Windows 16 bits. Madeira ne lance que les programmes 32 et 64 bits.";
        case MX_PE_DLL: return @"C'est une bibliothèque (DLL), pas un programme.";
        case MX_PE_DRIVER: return @"C'est un pilote Windows. Il ne peut pas fonctionner sur iPad.";
        case MX_PE_MACHINE: return @"Ce programme est fait pour un processeur que Madeira ne gère pas.";
    }
    return nil;
}

/// Writes the batch. nil, or what went wrong.
NSString *mx_prepare(NSString *relative, mx_kind kind, BOOL console) {
    char *text = mx_batch(windowsPath(relative).UTF8String, kind, console);
    if (!text) return @"Le chemin contient des accents ou des symboles. Renomme le dossier et le fichier avec des lettres simples.";
    NSString *runner = [drive() stringByAppendingPathComponent:kRunner];
    NSError *error = nil;
    [NSFileManager.defaultManager createDirectoryAtPath:runner.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error];
    BOOL ok = !error && [[NSData dataWithBytesNoCopy:text length:strlen(text) freeWhenDone:YES] writeToFile:runner options:NSDataWritingAtomic error:&error];
    return ok ? nil : error.localizedDescription ?: @"Écriture impossible.";
}

/// Copies a program from outside into C:\Programmes. Returns its path below drive_c, or nil and what went wrong.
/// The copy is checked before it takes the place of an older one.
NSString *mx_import(NSURL *source, mx_kind kind, NSString **wrong) {
    char safe[128];
    mx_safe_name(source.lastPathComponent.UTF8String, safe, sizeof safe);
    NSString *name = @(safe), *folder = [@"Programmes" stringByAppendingPathComponent:name.stringByDeletingPathExtension];
    NSString *relative = [folder stringByAppendingPathComponent:name], *target = [drive() stringByAppendingPathComponent:relative];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *folderError = nil;
    if (![fm createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&folderError]) { *wrong = folderError.localizedDescription; return nil; }
    NSString *part = [target stringByAppendingString:@".part"];
    [fm removeItemAtPath:part error:nil];
    __block BOOL ok = NO; __block NSError *failed = nil; NSError *coordination = nil;
    [[NSFileCoordinator new] coordinateReadingItemAtURL:source options:0 error:&coordination byAccessor:^(NSURL *url) {
        NSError *e = nil; ok = [fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:part] error:&e]; failed = e;
    }];
    *wrong = ok ? (kind == MX_KIND_EXE ? problem(mx_read_pe(part.fileSystemRepresentation)) : nil) : (failed ?: coordination).localizedDescription ?: @"Copie impossible.";
    // rename() puts the new version over an older one in one step; the program's saves beside it stay.
    if (!*wrong && rename(part.fileSystemRepresentation, target.fileSystemRepresentation) != 0) *wrong = @(strerror(errno));
    if (*wrong) {
        [fm removeItemAtPath:part error:nil];
        rmdir(target.stringByDeletingLastPathComponent.fileSystemRepresentation);   // only when it is empty
        return nil;
    }
    return relative;
}

static void start(void) {
    NSURLComponents *link = [NSURLComponents new];
    link.scheme = @"madeira"; link.host = @"play";
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"exe" value:windowsPath(kRunner)]];
    [UIApplication.sharedApplication openURL:link.URL options:@{} completionHandler:^(BOOL ok) { mxlog(@"start link opened=%d", ok); }];
}

static void ask(NSString *relative, mx_kind kind, mx_pe pe, BOOL copied) {
    NSString *name = relative.lastPathComponent;
    NSString *what = kind == MX_KIND_MSI ? @"Installateur Windows (.msi)" : kind == MX_KIND_BATCH ? @"Script Windows"
        : [NSString stringWithFormat:@"Programme %@%@%@", pe.machine == 0x14c ? @"32 bits" : pe.machine == 0xaa64 ? @"ARM64" : @"64 bits",
           pe.dotnet ? @", .NET" : @"", pe.subsystem == 3 ? @", console" : @""];
    NSMutableString *text = [NSMutableString stringWithFormat:@"%@\n%@", what, windowsPath(relative)];
    if (pe.dotnet) [text appendString:@"\n\nIl a besoin de .NET : Réglages › Runtimes › .NET Framework."];
    if (copied && kind == MX_KIND_EXE) [text appendString:@"\n\nSeul ce fichier a été copié. S'il a besoin d'autres fichiers (DLL, données), copie tout son dossier dans Madeira › wine › drive_c et ouvre-le de là."];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:name message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *go = [UIAlertAction actionWithTitle:@"Lancer" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
        NSString *wrong = mx_prepare(relative, kind, pe.subsystem == 3);
        if (wrong) { tell(@"Lancement impossible", wrong); return; }
        if (kind != MX_KIND_MSI) {
            NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
            NSArray *queue = [d arrayForKey:kQueue] ?: @[];
            [d setObject:[queue arrayByAddingObject:@{ @"path": relative, @"title": name.stringByDeletingPathExtension, @"bits": @(kind != MX_KIND_EXE ? 0 : pe.machine == 0x14c ? 32 : 64) }] forKey:kQueue];
        }
        start();
    }];
    [a addAction:go]; a.preferredAction = go;
    show(a, 60);
}

/// YES when the file is one of ours. On the main thread.
BOOL mx_open(NSURL *url) {
    mx_kind kind = url.isFileURL ? mx_kind_of(url.lastPathComponent.UTF8String) : MX_KIND_UNSUPPORTED;
    if (kind == MX_KIND_UNSUPPORTED) return NO;
    // One tap can come by both hooks below.
    static NSString *last; static CFTimeInterval at;
    CFTimeInterval now = CACurrentMediaTime();
    if ([last isEqual:url.path] && now - at < 2) return YES;
    last = url.path; at = now;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *relative = relativeToDrive(url.path);
        BOOL copied = relative == nil;
        NSString *wrong = nil;
        if (copied) relative = mx_import(url, kind, &wrong);
        if (scoped) [url stopAccessingSecurityScopedResource];
        mx_pe pe = { 0 };
        if (relative && kind == MX_KIND_EXE) {
            pe = mx_read_pe([drive() stringByAppendingPathComponent:relative].fileSystemRepresentation);
            wrong = problem(pe);
        }
        mxlog(@"opened kind=%d copied=%d status=%d machine=%x ok=%d", kind, copied, pe.status, pe.machine, wrong == nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (wrong) tell(url.lastPathComponent, wrong); else ask(relative, kind, pe, copied);
        });
    });
    return YES;
}

#pragma mark - Hooks

static void take(NSSet<UIOpenURLContext *> *contexts, NSString *when) {
    for (UIOpenURLContext *c in contexts) if (mx_open(c.URL)) { mxlog(@"file received (%@)", when); return; }
}
/// Files opened while the app runs: wraps the scene delegate's method. Madeira's own handling goes on as before.
static void hook(Class cls) {
    static NSMutableSet *done; if (!done) done = [NSMutableSet set];
    if (!cls || [done containsObject:NSStringFromClass(cls)]) return;
    [done addObject:NSStringFromClass(cls)];
    SEL opened = @selector(scene:openURLContexts:);
    Method m = class_getInstanceMethod(cls, opened);
    void (*old)(id, SEL, id, id) = m ? (void *)method_getImplementation(m) : NULL;
    class_replaceMethod(cls, opened, imp_implementationWithBlock(^(id me, UIScene *scene, NSSet *contexts) {
        if (old) old(me, opened, scene, contexts);
        take(contexts, @"running");
    }), "v@:@@");
    mxlog(@"hooked %@", NSStringFromClass(cls));
}
/// The file the app is started with: iOS puts it in the scene's connection options, which SwiftUI reads before
/// anything of ours could wrap its delegate. So the options themselves are watched.
static void watchStart(void) {
    Method m = class_getInstanceMethod(UISceneConnectionOptions.class, @selector(URLContexts));
    if (!m) { mxlog(@"no URLContexts"); return; }
    NSSet *(*old)(id, SEL) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^NSSet *(UISceneConnectionOptions *me) {
        NSSet *contexts = old(me, @selector(URLContexts));
        static char taken;   // once for each start, however often the options are read
        if (contexts.count && !objc_getAssociatedObject(me, &taken)) {
            objc_setAssociatedObject(me, &taken, @YES, OBJC_ASSOCIATION_RETAIN);
            if (NSThread.isMainThread) take(contexts, @"start");
            else dispatch_async(dispatch_get_main_queue(), ^{ take(contexts, @"start"); });
        }
        return contexts;
    }));
}

__attribute__((constructor)) static void load(void) {
    @autoreleasepool {
        mx_update_library();
        watchStart();
        hook(NSClassFromString(@"SwiftUI.AppSceneDelegate"));   // else at the first activation, below
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UISceneDidActivateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            UIWindowScene *s = n.object;
            if (![s isKindOfClass:UIWindowScene.class] || ![s.session.role isEqual:UIWindowSceneSessionRoleApplication]) return;
            hook(object_getClass(s.delegate));
            // This screen's shape at 896 lines, for the entries made at the next start.
            CGSize b = s.screen.bounds.size; double wide = MAX(b.width, b.height), high = MIN(b.width, b.height);
            if (high > 0) [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithFormat:@"%dx%d", (int)lround(896 * wide / high / 8) * 8, 896] forKey:kSize];
        }];
    }
}
