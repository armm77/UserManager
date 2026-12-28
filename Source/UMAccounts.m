/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "UMAccounts.h"
#include <sys/types.h>
#include <grp.h>
#include <pwd.h>
#include <stdio.h>
#include <utmpx.h>

@implementation UMGroup
@end

@implementation UMUser
- (BOOL)canLogIn { return self.hasShell && !self.disabled; }
- (BOOL)hasShell
{
    NSString *program = [self.shell lastPathComponent];
    return ![@[@"nologin", @"false", @"sync", @"halt", @"shutdown"] containsObject:program ?: @""];
}
@end

static NSString *Text(const char *s)
{
    if (!s) return @"";
    return [NSString stringWithUTF8String:s] ?: [NSString stringWithCString:s encoding:NSISOLatin1StringEncoding];
}

@implementation UMAccounts
{
    NSString *_folder;
    unsigned long _first, _last;            /* numbers of the accounts of people */
}

- (instancetype)initWithFolder:(NSString *)folder
{
    if ((self = [super init])) {
        _folder = [folder copy];
        [self readLimits];
        [self reload];
    }
    return self;
}

- (void)readLimits
{
#ifdef __linux__
    _first = 1000;
    _last = 60000;
    NSString *text = [NSString stringWithContentsOfFile:@"/etc/login.defs" encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSScanner *scan = [NSScanner scannerWithString:line];
        NSString *key = nil;
        long long value = 0;
        if ([scan scanUpToCharactersFromSet:[NSCharacterSet whitespaceCharacterSet] intoString:&key]
            && [scan scanLongLong:&value] && value > 0) {
            if ([key isEqualToString:@"UID_MIN"]) _first = (unsigned long)value;
            if ([key isEqualToString:@"UID_MAX"]) _last = (unsigned long)value;
        }
    }
#else
    _first = 1000;
    _last = 60000;
#endif
}

- (void)addUser:(struct passwd *)p to:(NSMutableArray *)list
{
    UMUser *user = [UMUser new];
    user.login = Text(p->pw_name);
    user.uid = p->pw_uid;
    user.gid = p->pw_gid;
    user.home = Text(p->pw_dir);
    user.shell = Text(p->pw_shell);
    /* The comment has the name, and after commas the office and telephones. */
    NSString *name = [[Text(p->pw_gecos) componentsSeparatedByString:@","] objectAtIndex:0];
    name = [name stringByReplacingOccurrencesOfString:@"&" withString:[user.login capitalizedString]];
    user.fullName = [name length] ? name : user.login;
    user.system = p->pw_uid < _first || p->pw_uid > _last;
    [list addObject:user];
}

- (void)addGroup:(struct group *)g to:(NSMutableArray *)list
{
    UMGroup *group = [UMGroup new];
    NSMutableSet *members = [NSMutableSet set];
    for (char **m = g->gr_mem; m && *m; m++) [members addObject:Text(*m)];
    group.name = Text(g->gr_name);
    group.gid = g->gr_gid;
    group.members = members;
    group.system = g->gr_gid < _first || g->gr_gid > _last;
    [list addObject:group];
}

- (void)reload
{
    NSMutableArray *users = [NSMutableArray array], *groups = [NSMutableArray array];
    struct passwd *p;
    struct group *g;

    if (_folder) {
        [self readFile:@"passwd" fields:7 using:^(NSArray<NSString *> *f) {
            struct passwd one = {
                .pw_name = (char *)[f[0] UTF8String], .pw_uid = (uid_t)[f[2] longLongValue],
                .pw_gid = (gid_t)[f[3] longLongValue], .pw_gecos = (char *)[f[4] UTF8String],
                .pw_dir = (char *)[f[5] UTF8String], .pw_shell = (char *)[f[6] UTF8String] };
            [self addUser:&one to:users];
        }];
        [self readFile:@"group" fields:4 using:^(NSArray<NSString *> *f) {
            UMGroup *group;
            struct group one = { .gr_name = (char *)[f[0] UTF8String], .gr_gid = (gid_t)[f[2] longLongValue] };
            [self addGroup:&one to:groups];
            group = [groups lastObject];
            if ([f[3] length]) group.members = [NSSet setWithArray:[f[3] componentsSeparatedByString:@","]];
        }];
    } else {
        setpwent();
        while ((p = getpwent())) [self addUser:p to:users];
        endpwent();
        setgrent();
        while ((g = getgrent())) [self addGroup:g to:groups];
        endgrent();
    }

    NSMutableArray *administrators = [NSMutableArray array];
    for (UMGroup *group in groups)
        if ([@[@"wheel", @"sudo", @"useradmin"] containsObject:group.name]) [administrators addObject:group.name];
    _administratorGroups = administrators;
    _groups = [groups sortedArrayUsingDescriptors:
        @[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)]]];

    NSSet *present = [self loginsInSession];
    NSSet *logins = [NSSet setWithArray:[users valueForKey:@"login"]];
    for (UMGroup *group in groups) group.personal = !group.system && [logins containsObject:group.name];
    for (UMUser *user in users) {
        user.loggedIn = [present containsObject:user.login];
        user.administrator = user.uid == 0;
        for (UMGroup *group in _groups)
            if ([administrators containsObject:group.name]
                && (group.gid == user.gid || [group.members containsObject:user.login])) user.administrator = YES;
    }
    _users = [users sortedArrayUsingDescriptors:
        @[[NSSortDescriptor sortDescriptorWithKey:@"fullName" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)]]];
}

- (void)setDisabledLogins:(NSArray<NSString *> *)logins
{
    for (UMUser *user in _users) user.disabled = [logins containsObject:user.login];
}

- (void)readFile:(NSString *)name fields:(NSUInteger)count using:(void (^)(NSArray<NSString *> *))block
{
    NSString *text = [NSString stringWithContentsOfFile:[_folder stringByAppendingPathComponent:name]
                                               encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@":"];
        if (![line hasPrefix:@"#"] && [fields count] == count) block(fields);
    }
}

- (NSSet *)loginsInSession
{
    NSMutableSet *logins = [NSMutableSet set];
    struct utmpx *u;
    setutxent();
    while ((u = getutxent()))
        if (u->ut_type == USER_PROCESS)
            [logins addObject:Text([[NSString stringWithFormat:@"%.*s", (int)sizeof u->ut_user, u->ut_user] UTF8String])];
    endutxent();
    return logins;
}

- (NSArray<UMGroup *> *)groupsOfUser:(UMUser *)user
{
    NSMutableArray *list = [NSMutableArray array];
    for (UMGroup *group in _groups)
        if (group.gid == user.gid || [group.members containsObject:user.login]) [list addObject:group];
    return list;
}

- (NSArray<UMUser *> *)usersOfGroup:(UMGroup *)group
{
    NSMutableArray *list = [NSMutableArray array];
    for (UMUser *user in _users)
        if (group.gid == user.gid || [group.members containsObject:user.login]) [list addObject:user];
    return list;
}

- (UMUser *)userWithLogin:(NSString *)login
{
    for (UMUser *user in _users) if ([user.login isEqualToString:login]) return user;
    return nil;
}

- (NSString *)homeForLogin:(NSString *)login
{
    NSString *base = @"/home";
    BOOL folder = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/Users" isDirectory:&folder] && folder) base = @"/Users";
#ifdef __linux__
    else {
        NSString *text = [NSString stringWithContentsOfFile:@"/etc/default/useradd" encoding:NSUTF8StringEncoding error:NULL];
        for (NSString *line in [text componentsSeparatedByString:@"\n"])
            if ([line hasPrefix:@"HOME=/"]) base = [line substringFromIndex:5];
    }
#endif
    return [base stringByAppendingPathComponent:login];
}

- (NSString *)suggestedLoginForName:(NSString *)name
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [[name lowercaseString] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
        /* Without accents: they come apart from the letter, and only a-z is kept. */
        NSMutableString *clean = [NSMutableString string];
        NSString *apart = [word decomposedStringWithCanonicalMapping];
        for (NSUInteger i = 0; i < [apart length]; i++) {
            unichar c = [apart characterAtIndex:i];
            if (c >= 'a' && c <= 'z') [clean appendFormat:@"%C", c];
        }
        if ([clean length]) [words addObject:clean];
    }
    if (![words count]) return @"";
    NSString *base = words[0];
    if ([words count] > 1) base = [[base substringToIndex:1] stringByAppendingString:words[1]];
    if ([base length] > 16) base = [base substringToIndex:16];
    NSString *login = base;
    for (int n = 2; [self userWithLogin:login] || [[_groups valueForKey:@"name"] containsObject:login]; n++) login = [NSString stringWithFormat:@"%@%d", base, n];
    return login;
}

- (NSString *)problemWithLogin:(NSString *)login
{
    NSCharacterSet *others = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet];
    if (![login length]) return NSLocalizedString(@"Type a name.", nil);
    if ([login length] > 32) return NSLocalizedString(@"The name is too long.", nil);
    unichar c = [login characterAtIndex:0];
    if (!((c >= 'a' && c <= 'z') || c == '_')) return NSLocalizedString(@"The name must start with a lowercase letter.", nil);
    if ([login rangeOfCharacterFromSet:others].location != NSNotFound)
        return NSLocalizedString(@"Use only lowercase letters without accents, numbers, \"-\" and \"_\".", nil);
    if ([self userWithLogin:login] || [[_groups valueForKey:@"name"] containsObject:login])
        return NSLocalizedString(@"There is already a user or a group with that name.", nil);
    return nil;
}
@end
