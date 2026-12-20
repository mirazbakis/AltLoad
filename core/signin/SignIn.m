// A small library AltLoad adds to a store app it signs, when the user wants that app
// signed in with the Apple ID they just typed.
//
// AltStore and SideStore count as signed in when their Keychain has the Apple ID and
// their database has an active team, and only the app itself can write to either. Both
// clear the Keychain when they first open; SideStore's newer builds do it a moment after
// launch, more than once. So before the app's own code runs, this marks that cleaning as
// done, does it itself, and saves the sign-in AltLoad left in the app's Library folder.
// The team goes in as soon as the app has opened its database. Then it checks for a few
// seconds that everything stayed, and deletes the file. It does nothing when there is no
// file, sends nothing anywhere, and leaves an existing sign-in alone.
//
// Built by build.sh into AltLoadSignIn.dylib, which the core embeds (signin.rs).

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>

static NSString *const kFile = @"Library/altload-signin.json";
static NSString *const kEmail = @"appleIDEmailAddress";
static NSString *const kPassword = @"appleIDPassword";
static NSString *const kToken = @"appleIDXcodeToken";
static NSString *const kCertificate = @"signingCertificate";

/// SideStore's one-time cleanups up to this one either sign out, reset the anisette
/// settings, or move files a new install doesn't have.
static const NSInteger kCleanupsDone = 6;
/// Once a second after the database opened, which can itself take a while.
static const int kChecks = 20, kLongestWait = 120;

static NSDictionary *payload;
static NSPersistentStoreCoordinator *database;
static BOOL teamSaved;

static NSString *text(NSDictionary *from, NSString *key) {
    id value = [from isKindOfClass:NSDictionary.class] ? from[key] : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSString *filePath(void) { return [NSHomeDirectory() stringByAppendingPathComponent:kFile]; }

// MARK: - Keychain

/// The same item KeychainAccess makes for these apps. Every one of them without an account.
static NSMutableDictionary *item(NSString *account) {
    NSMutableDictionary *query = [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: text(payload, @"service"),
    } mutableCopy];
    if (account) query[(__bridge id)kSecAttrAccount] = account;
    return query;
}

static NSString *saved(NSString *account) {
    NSMutableDictionary *query = item(account);
    query[(__bridge id)kSecAttrSynchronizable] = (__bridge id)kSecAttrSynchronizableAny;
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef found = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &found) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(found);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

static void clear(NSString *account) {
    NSMutableDictionary *old = item(account);
    old[(__bridge id)kSecAttrSynchronizable] = (__bridge id)kSecAttrSynchronizableAny;
    SecItemDelete((__bridge CFDictionaryRef)old);
}

static BOOL save(NSString *account, NSData *value) {
    if (!value.length) return YES;
    clear(account);
    NSMutableDictionary *new = item(account);
    new[(__bridge id)kSecValueData] = value;
    new[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    new[(__bridge id)kSecAttrSynchronizable] = @YES;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)new, NULL);
    if (status != errSecSuccess) NSLog(@"[AltLoad] %@ couldn't be saved (%d)", account, (int)status);
    return status == errSecSuccess;
}

static NSData *utf8(NSString *key) { return [text(payload, key) dataUsingEncoding:NSUTF8StringEncoding]; }

static BOOL saveKeychain(void) {
    BOOL done = save(kEmail, utf8(@"email")) && save(kPassword, utf8(@"password"));
    // The token only works with the anisette identity it was made for, so they go together.
    if (done && text(payload, @"token") && text(payload, @"adiPb")) {
        done = save(@"identifier", utf8(@"identifier")) && save(@"adiPb", utf8(@"adiPb"))
            && save(@"appleIDAdsid", utf8(@"adsid")) && save(kToken, utf8(@"token"));
    }
    NSString *certificate = text(payload, @"certificate");
    if (done && certificate && !saved(kCertificate)) {
        done = save(kCertificate, [[NSData alloc] initWithBase64EncodedString:certificate options:0])
            && save(@"signingCertificatePassword", utf8(@"certificatePassword"));
    }
    return done;
}

static BOOL signedIn(void) {
    return saved(kEmail) && (saved(kToken) || (saved(kPassword) && (saved(@"adiPb") || !text(payload, @"adiPb"))));
}

// MARK: - Settings

static void saveSettings(void) {
    NSDictionary *settings = payload[@"settings"];
    if (![settings isKindOfClass:NSDictionary.class]) return;
    for (NSString *key in settings) [NSUserDefaults.standardUserDefaults setObject:settings[key] forKey:key];
}

/// The app groups the profile grants.
static NSArray *appGroups(void) {
    NSData *data = [NSData dataWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"embedded" withExtension:@"mobileprovision"]];
    NSRange start = [data rangeOfData:[@"<?xml" dataUsingEncoding:NSASCIIStringEncoding] options:0 range:NSMakeRange(0, data.length)];
    NSRange end = [data rangeOfData:[@"</plist>" dataUsingEncoding:NSASCIIStringEncoding] options:NSDataSearchBackwards range:NSMakeRange(0, data.length)];
    if (!data || start.location == NSNotFound || end.location == NSNotFound || end.location < start.location) return @[];
    NSData *xml = [data subdataWithRange:NSMakeRange(start.location, NSMaxRange(end) - start.location)];
    NSDictionary *profile = [NSPropertyListSerialization propertyListWithData:xml options:0 format:NULL error:nil];
    if (![profile isKindOfClass:NSDictionary.class] || ![profile[@"Entitlements"] isKindOfClass:NSDictionary.class]) return @[];
    id groups = profile[@"Entitlements"][@"com.apple.security.application-groups"];
    return [groups isKindOfClass:NSArray.class] ? groups : @[];
}

/// SideStore resets these in one of its cleanups.
static BOOL settingsGone(void) {
    NSDictionary *settings = payload[@"settings"];
    NSString *key = @"customAnisetteClientInfo";
    return [settings isKindOfClass:NSDictionary.class] && settings[key] && ![NSUserDefaults.standardUserDefaults objectForKey:key];
}

/// Tells SideStore its cleanups are done: newer builds look in the settings, older ones
/// only in a file in their app group.
static void skipCleanups(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults integerForKey:@"SideStore.maintenanceCounter"] < kCleanupsDone) {
        [defaults setInteger:kCleanupsDone forKey:@"SideStore.maintenanceCounter"];
    }
    NSString *counter = [NSString stringWithFormat:@"%ld", (long)kCleanupsDone];
    for (NSString *group in appGroups()) {
        if (![group isKindOfClass:NSString.class] || ![group containsString:@"SideStore"]) continue;
        NSURL *folder = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
        NSURL *file = [folder URLByAppendingPathComponent:@".maintenance_counter"];
        if (!file || [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil].integerValue >= kCleanupsDone) continue;
        [counter writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

// MARK: - Database

static NSManagedObject *find(NSManagedObjectContext *context, NSString *entity, NSString *format, id value) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:entity];
    request.predicate = [NSPredicate predicateWithFormat:format, value];
    request.fetchLimit = 1;
    return [context executeFetchRequest:request error:nil].firstObject;
}

/// The file has AltStore's numbers: 1 free, 2 individual, 3 organization. SideStore's
/// newer builds count the other way, and no longer have AltStore's ALTTeam class.
static NSNumber *teamType(NSDictionary *info) {
    NSInteger type = [info[@"type"] isKindOfClass:NSNumber.class] ? [info[@"type"] integerValue] : 0;
    return @(type > 0 && !NSClassFromString(@"ALTTeam") ? 4 - type : type);
}

/// Makes the team AltLoad signed with the active one, unless the app has one already.
static void saveTeam(void) {
    NSDictionary *info = payload[@"team"], *person = payload[@"person"];
    NSString *teamID = text(info, @"id"), *personID = text(person, @"id");
    NSPersistentStoreCoordinator *coordinator = database;
    if (!coordinator || !teamID || !personID) return;
    NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSPrivateQueueConcurrencyType];
    context.persistentStoreCoordinator = coordinator;
    context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy;
    [context performBlock:^{
        @try {
            if (find(context, @"Team", @"isActiveTeam == %@", @YES)) {
                teamSaved = YES;
                return;
            }
            NSManagedObject *account = find(context, @"Account", @"identifier == %@", personID)
                ?: [NSEntityDescription insertNewObjectForEntityForName:@"Account" inManagedObjectContext:context];
            [account setValuesForKeysWithDictionary:@{
                @"identifier": personID, @"appleID": text(payload, @"email"), @"isActiveAccount": @YES,
                @"firstName": text(person, @"firstName") ?: @"", @"lastName": text(person, @"lastName") ?: @"",
            }];
            NSManagedObject *team = find(context, @"Team", @"identifier == %@", teamID)
                ?: [NSEntityDescription insertNewObjectForEntityForName:@"Team" inManagedObjectContext:context];
            [team setValuesForKeysWithDictionary:@{
                @"identifier": teamID, @"name": text(info, @"name") ?: teamID, @"type": teamType(info),
                @"isActiveTeam": @YES, @"account": account,
            }];
            NSError *error = nil;
            teamSaved = [context save:&error];
            NSLog(@"[AltLoad] Team handed over: %@", teamSaved ? @"yes" : error);
        } @catch (NSException *e) {
            NSLog(@"[AltLoad] The team couldn't be saved: %@", e.reason);
        }
    }];
}

static void databaseOpened(NSNotification *note) {
    NSPersistentStoreCoordinator *coordinator = note.object;
    if (![coordinator isKindOfClass:NSPersistentStoreCoordinator.class] || !coordinator.persistentStores.count) return;
    NSDictionary<NSString *, NSEntityDescription *> *entities = coordinator.managedObjectModel.entitiesByName;
    if (!entities[@"Team"].attributesByName[@"isActiveTeam"] || !entities[@"Account"].attributesByName[@"isActiveAccount"]) return;
    database = coordinator;
    saveTeam();
}

// MARK: - Taking it

/// The app's own code can still sign out just after launch. Puts the sign-in back when
/// that happens, and deletes the file once everything has stayed.
static void check(int left, int wait) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (!saved(kEmail)) {
            NSLog(@"[AltLoad] The app signed out while opening; signing it in again");
            saveKeychain();
            teamSaved = NO;
        }
        if (settingsGone()) saveSettings();
        if (!teamSaved) saveTeam();
        if (!database && wait > 1) return check(left, wait - 1);
        if (left > 1) return check(left - 1, wait);
        [NSFileManager.defaultManager removeItemAtPath:filePath() error:nil];
        payload = nil;
    });
}

static void takeSignIn(void) {
    if (payload) return;
    NSString *path = filePath();
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;
    // A file that can't be used goes: it holds a password.
    NSDate *written = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!text(json, @"service") || !text(json, @"email") || -written.timeIntervalSinceNow > 24 * 60 * 60) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        return;
    }
    payload = json;

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL first = ![defaults objectForKey:@"firstLaunch"];
    NSString *email = saved(kEmail);
    BOOL another = email && [email caseInsensitiveCompare:text(json, @"email")] != NSOrderedSame;
    if (!first && signedIn() && another) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        payload = nil;
        return;
    }
    if (first) clear(nil); // Left by a copy that was deleted.
    if (first || !signedIn()) {
        // Before the first unlock the Keychain refuses, so that is tried again next time.
        if (!saveKeychain()) {
            payload = nil;
            return;
        }
        saveSettings();
    }
    if (first) {
        [defaults setObject:NSDate.date forKey:@"firstLaunch"];
        if (text(json, @"token")) skipCleanups();
        if ([json[@"team"] isKindOfClass:NSDictionary.class] && [json[@"team"][@"type"] isEqual:@1]) {
            [defaults setObject:@3 forKey:@"activeAppsLimit"]; // What both set for a free Apple ID.
        }
    }
    NSLog(@"[AltLoad] Sign-in handed over");
    check(kChecks, kLongestWait);
}

__attribute__((constructor)) static void start(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:NSPersistentStoreCoordinatorStoresDidChangeNotification object:nil queue:nil
                    usingBlock:^(NSNotification *note) { if (payload) databaseOpened(note); }];
    takeSignIn();
    // UIKit's name for it, without linking UIKit. For when the file wasn't readable yet.
    [center addObserverForName:@"UIApplicationDidFinishLaunchingNotification" object:nil queue:nil
                    usingBlock:^(NSNotification *note) { takeSignIn(); }];
}
