/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/


#import "UMService.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

@implementation UMService
{
    NSString *_path;
    int _socket;
}

- (instancetype)initWithPath:(NSString *)path
{
    if ((self = [super init])) {
#ifdef __linux__
        _path = [path copy] ?: @"/run/usermanager.sock";
#else
        _path = [path copy] ?: @"/var/run/usermanager.sock";
#endif
        _socket = -1;
    }
    return self;
}

- (void)dealloc { [self close]; }

- (void)close
{
    if (_socket >= 0) close(_socket);
    _socket = -1;
}

- (BOOL)open
{
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    if (_socket >= 0) return YES;
    if (strlen([_path fileSystemRepresentation]) >= sizeof address.sun_path) return NO;
    strcpy(address.sun_path, [_path fileSystemRepresentation]);
    _socket = socket(AF_UNIX, SOCK_STREAM, 0);
    if (_socket >= 0 && !connect(_socket, (struct sockaddr *)&address, sizeof address)) return YES;
    [self close];
    return NO;
}

- (NSString *)exchange:(NSData *)data
{
    const char *bytes = [data bytes];
    size_t left = [data length];
    NSMutableData *answer = [NSMutableData data];
    char c;
    while (left > 0) {
        ssize_t n = write(_socket, bytes, left);
        if (n <= 0) return nil;
        bytes += n;
        left -= (size_t)n;
    }
    while (read(_socket, &c, 1) == 1) {
        NSUInteger n = [answer length];
        if (c == '\n' && n > 0 && ((const char *)[answer bytes])[n - 1] == '\n')
            return [[NSString alloc] initWithData:answer encoding:NSUTF8StringEncoding];
        [answer appendBytes:&c length:1];
    }
    return nil;
}

- (NSArray<NSString *> *)ask:(NSArray<NSString *> *)request error:(NSString **)code detail:(NSString **)detail
{
    NSMutableString *text = [NSMutableString string];
    for (NSUInteger i = 0; i + 1 < [request count]; i += 2) {
        if ([request[i + 1] rangeOfString:@"\n"].location != NSNotFound) { *code = @"bad-request"; return nil; }
        [text appendFormat:@"%@ %@\n", request[i], request[i + 1]];
    }
    [text appendString:@"\n"];
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];

    /* The service hangs up after a while without use: that is noticed here, before
       it has read anything, and it is called again. */
    BOOL reused = _socket >= 0;
    char c;
    if (reused && recv(_socket, &c, 1, MSG_PEEK | MSG_DONTWAIT) == 0) [self close];
    if (![self open]) { *code = @"no-service"; return nil; }
    NSString *answer = [self exchange:data];
    if (!answer) { [self close]; *code = @"no-answer"; return nil; }
    NSMutableArray *lines = [[answer componentsSeparatedByString:@"\n"] mutableCopy];
    [lines removeObject:@""];
    NSString *first = [lines count] ? lines[0] : @"";
    if ([lines count]) [lines removeObjectAtIndex:0];
    if ([first isEqualToString:@"ok"]) return lines;
    *code = [first hasPrefix:@"error "] ? [first substringFromIndex:6] : @"no-answer";
    if (detail) *detail = [lines count] ? lines[0] : nil;
    return nil;
}

+ (NSString *)textOfError:(NSString *)code
{
    NSDictionary *texts = @{
        @"no-service": NSLocalizedString(@"The service that changes the accounts is not running.", nil),
        @"no-answer": NSLocalizedString(@"The service did not answer. Look at the list to see whether the change was made.", nil),
        @"not-allowed": NSLocalizedString(@"Only the members of the group \"useradmin\" can change the accounts.", nil),
        @"wrong-password": NSLocalizedString(@"The password is not right.", nil),
        @"bad-login": NSLocalizedString(@"Use only lowercase letters without accents, numbers, \"-\" and \"_\".", nil),
        @"login-exists": NSLocalizedString(@"There is already a user or a group with that name.", nil),
        @"group-exists": NSLocalizedString(@"There is already a user or a group with that name.", nil),
        @"bad-name": NSLocalizedString(@"The full name cannot be empty nor have any of these: : , & = \\ \"", nil),
        @"weak-password": NSLocalizedString(@"The password needs at least 8 characters.", nil),
        @"bad-shell": NSLocalizedString(@"That shell is not in /etc/shells.", nil),
        @"no-such-user": NSLocalizedString(@"That user no longer exists.", nil),
        @"no-such-group": NSLocalizedString(@"That group no longer exists.", nil),
        @"system-account": NSLocalizedString(@"The system needs that account: it is not changed.", nil),
        @"own-account": NSLocalizedString(@"You cannot delete, disable or stop administering with your own account. Another administrator can.", nil),
        @"last-administrator": NSLocalizedString(@"This is the only administrator. Make someone else an administrator first.", nil),
        @"group-in-use": NSLocalizedString(@"It is the main group of a user: it cannot be deleted.", nil),
        @"home-exists": NSLocalizedString(@"There is already a home folder with that name. Rename or delete it first.", nil),
        @"bad-home": NSLocalizedString(@"The home folder has to be inside a folder that exists and that only the system can change, such as /Users or /home, and its name cannot have spaces nor accents.", nil),
        @"home-mounted": NSLocalizedString(@"The home folder is a disk of its own: it cannot be moved from here.", nil),
        @"home-unsafe": NSLocalizedString(@"The home folder is not only of this user: it is not moved nor deleted.", nil),
        @"user-busy": NSLocalizedString(@"This user has programs running. The user must log out first.", nil),
        @"user-disabled": NSLocalizedString(@"This user cannot log in. Allow it before changing the password.", nil),
        @"tool-failed": NSLocalizedString(@"The system did not accept the change:", nil) };
    return texts[code] ?: [NSString stringWithFormat:NSLocalizedString(@"The change was not made (%@).", nil), code];
}
@end
