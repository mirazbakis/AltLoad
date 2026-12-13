// A small library AltLoad adds to a store app it signs, when the user wants that app
// signed in with the Apple ID they just typed.
//
// AltStore and SideStore keep their Apple ID in the Keychain, which only the app
// itself can write to, and clear it the first time they open. So this waits until the
// app has finished launching, moves the sign-in from the file AltLoad left in the app's
// own Library folder into the app's Keychain, and deletes the file. It does nothing
// when there is no file, sends nothing anywhere, and leaves an existing sign-in alone.
//
// Built by build.sh into AltLoadSignIn.dylib, which the core embeds (signin.rs).

#import <Foundation/Foundation.h>
#import <Security/Security.h>

static NSString *const kFile = @"Library/altload-signin.json";

/// The same item KeychainAccess makes for these apps.
static NSMutableDictionary *item(NSString *service, NSString *account) {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: service,
        (__bridge id)kSecAttrAccount: account,
    } mutableCopy];
}

static BOOL exists(NSString *service, NSString *account) {
    NSMutableDictionary *query = item(service, account);
    query[(__bridge id)kSecAttrSynchronizable] = (__bridge id)kSecAttrSynchronizableAny;
    return SecItemCopyMatching((__bridge CFDictionaryRef)query, NULL) == errSecSuccess;
}

static BOOL save(NSString *service, NSString *account, NSString *value) {
    NSMutableDictionary *old = item(service, account);
    old[(__bridge id)kSecAttrSynchronizable] = (__bridge id)kSecAttrSynchronizableAny;
    SecItemDelete((__bridge CFDictionaryRef)old);

    NSMutableDictionary *new = item(service, account);
    new[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    new[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    new[(__bridge id)kSecAttrSynchronizable] = @YES;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)new, NULL);
    if (status != errSecSuccess) NSLog(@"[AltLoad] The sign-in couldn't be saved (%d)", (int)status);
    return status == errSecSuccess;
}

static void takeSignIn(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:kFile];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSString *service = nil, *email = nil, *password = nil;
    if ([json isKindOfClass:NSDictionary.class]) {
        service = json[@"service"];
        email = json[@"email"];
        password = json[@"password"];
    }
    BOOL done = YES;
    if ([service isKindOfClass:NSString.class] && [email isKindOfClass:NSString.class] &&
        [password isKindOfClass:NSString.class] && !exists(service, @"appleIDPassword")) {
        done = save(service, @"appleIDEmailAddress", email) && save(service, @"appleIDPassword", password);
        NSLog(@"[AltLoad] Sign-in handed over: %@", done ? @"yes" : @"no");
    }
    // Before the first unlock the Keychain refuses, so that is tried again next time.
    // A file that can't ever be used goes too: it holds a password.
    if (done || [NSDate.date timeIntervalSinceDate:[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate] > 24 * 60 * 60) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }
}

__attribute__((constructor)) static void start(void) {
    // UIKit's name for it, without linking UIKit. Posted after the app's own launch code.
    [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidFinishLaunchingNotification"
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) { takeSignIn(); }];
}
