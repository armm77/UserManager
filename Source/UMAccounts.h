/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

@interface UMGroup : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) unsigned long gid;
@property (nonatomic, copy) NSSet<NSString *> *members;
@property (nonatomic) BOOL system;
/** The one that each user has for itself, with its own name. */
@property (nonatomic) BOOL personal;
@end

@interface UMUser : NSObject
@property (nonatomic, copy) NSString *login, *fullName, *home, *shell;
@property (nonatomic) unsigned long uid, gid;
@property (nonatomic) BOOL system, administrator, loggedIn, disabled;
/** Its shell is a real one, and it has not been disabled. */
@property (nonatomic, readonly) BOOL hasShell, canLogIn;
@end

/** The accounts of this computer. It only reads. */
@interface UMAccounts : NSObject
@property (nonatomic, readonly, copy) NSArray<UMUser *> *users;
@property (nonatomic, readonly, copy) NSArray<UMGroup *> *groups;
/** The groups whose members administer the computer, those that exist. */
@property (nonatomic, readonly, copy) NSArray<NSString *> *administratorGroups;

/** Reads "passwd" and "group" of that folder, or the system if it is nil. */
- (instancetype)initWithFolder:(NSString *)folder;
- (void)reload;
/** The logins that cannot enter, which only the service can read. */
- (void)setDisabledLogins:(NSArray<NSString *> *)logins;
- (NSArray<UMGroup *> *)groupsOfUser:(UMUser *)user;
- (NSArray<UMUser *> *)usersOfGroup:(UMGroup *)group;
- (UMUser *)userWithLogin:(NSString *)login;

/** The home folder for a new user: in /Users if NEXTSPACE has it. */
- (NSString *)homeForLogin:(NSString *)login;
/** A free login name made from a full name: "Ana López" gives "alopez". */
- (NSString *)suggestedLoginForName:(NSString *)name;
/** Why a login name is not valid, or nil if it is. */
- (NSString *)problemWithLogin:(NSString *)login;
@end
