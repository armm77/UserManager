/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "UMController.h"
#import "UMAccounts.h"
#import "UMControls.h"
#import "UMForm.h"
#import "UMService.h"

#define T(s) NSLocalizedString(s, nil)

@implementation UMController
{
    UMAccounts *_accounts;
    UMService *_service;
    BOOL _canChange, _edited;
    NSMutableSet<NSString *> *_marked;      /* the groups of the user shown, as marked */
    NSWindow *_window;
    NSArray *_shownUsers, *_shownGroups;
    NSTableView *_userTable, *_groupTable, *_membershipTable, *_memberTable;
    NSTextField *_userSearch, *_groupSearch, *_status;
    NSButton *_userSystem, *_groupSystem, *_newUser, *_newGroup;
    /* the user chosen */
    NSTextField *_title, *_state, *_fullName, *_login, *_typeNote, *_number, *_home, *_shell;
    NSPopUpButton *_type;
    NSButton *_canLogIn, *_password, *_chooseHome, *_deleteUser, *_save, *_revert;
    /* the group chosen */
    NSTextField *_groupTitle, *_groupState;
    NSButton *_deleteGroup;
    NSPanel *_info;
}

#pragma mark Windows

- (void)applicationWillFinishLaunching:(NSNotification *)note
{
    NSMenu *menu = [NSMenu new], *sub;
    sub = [self menu:T(@"Info") in:menu];
    [[sub addItemWithTitle:T(@"Info Panel...") action:@selector(showInfo:) keyEquivalent:@""] setTarget:self];
    sub = [self menu:T(@"User") in:menu];
    [[sub addItemWithTitle:T(@"New User...") action:@selector(newUser:) keyEquivalent:@"n"] setTarget:self];
    [[sub addItemWithTitle:T(@"New Group...") action:@selector(newGroup:) keyEquivalent:@"N"] setTarget:self];
    [[sub addItemWithTitle:T(@"Save") action:@selector(save:) keyEquivalent:@"s"] setTarget:self];
    [[sub addItemWithTitle:T(@"Update") action:@selector(update:) keyEquivalent:@"u"] setTarget:self];
    sub = [self menu:T(@"Edit") in:menu];
    [sub addItemWithTitle:T(@"Cut") action:@selector(cut:) keyEquivalent:@"x"];
    [sub addItemWithTitle:T(@"Copy") action:@selector(copy:) keyEquivalent:@"c"];
    [sub addItemWithTitle:T(@"Paste") action:@selector(paste:) keyEquivalent:@"v"];
    [sub addItemWithTitle:T(@"Select All") action:@selector(selectAll:) keyEquivalent:@"a"];
    sub = [self menu:T(@"Windows") in:menu];
    [NSApp setWindowsMenu:sub];
    [menu addItemWithTitle:T(@"Hide") action:@selector(hide:) keyEquivalent:@"h"];
    [menu addItemWithTitle:T(@"Quit") action:@selector(terminate:) keyEquivalent:@"q"];
    [menu setTitle:@"UserManager"];
    [NSApp setMainMenu:menu];
}

/* After the panel of the UserManager of 2020. */
- (void)showInfo:(id)sender
{
    if (!_info) {
        NSDictionary *about = [[NSBundle mainBundle] infoDictionary];
        _info = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 402, 130)
            styleMask:NSTitledWindowMask | NSClosableWindowMask backing:NSBackingStoreBuffered defer:NO];
        [_info setReleasedWhenClosed:NO];
        [_info setTitle:T(@"Info")];
        NSView *v = [_info contentView];
        NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(18, 69, 60, 55)];
        [icon setImage:[NSApp applicationIconImage]];
        [v addSubview:icon];
        /* The name in relief: white, and the same in gray one point to the right and down. */
        for (int i = 0; i < 2; i++) {
            NSTextField *name = UMLabel(v, @"UserManager", NSMakeRect(103 + i, 73 - i, 254, 44), NSCenterTextAlignment);
            [name setFont:[NSFont boldSystemFontOfSize:36]];
            [name setTextColor:i ? [NSColor darkGrayColor] : [NSColor whiteColor]];
        }
        NSTextField *author = UMLabel(v, [NSString stringWithFormat:T(@"by %@"), [about[@"Authors"] lastObject]],
                                      NSMakeRect(103, 50, 254, 20), NSCenterTextAlignment);
        [author setFont:[NSFont systemFontOfSize:14]];
        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, 23, 402, 2)];
        [line setBoxType:NSBoxSeparator];
        [v addSubview:line];
        UMNote(v, [NSString stringWithFormat:T(@"Release %@"), about[@"ApplicationRelease"]], NSMakeRect(10, 4, 100, 14));
        [UMNote(v, [about[@"Copyright"] stringByAppendingString:@". GNU GPL."], NSMakeRect(110, 4, 282, 14))
            setAlignment:NSRightTextAlignment];
    }
    if (![_info isVisible]) UMPlacePanel(_info);
    [_info makeKeyAndOrderFront:nil];
}

- (NSMenu *)menu:(NSString *)title in:(NSMenu *)menu
{
    NSMenu *sub = [[NSMenu alloc] initWithTitle:title];
    [menu setSubmenu:sub forItem:[menu addItemWithTitle:title action:NULL keyEquivalent:@""]];
    return sub;
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    /* For the tests: -UMAccountFiles folder shows the accounts of its files, and
       -UMSocket path uses another service. */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *folder = [defaults stringForKey:@"UMAccountFiles"], *path = [defaults stringForKey:@"UMSocket"];
    _accounts = [[UMAccounts alloc] initWithFolder:folder];
    if (!folder || path) _service = [[UMService alloc] initWithPath:path];

    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 660, 500)
        styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
          backing:NSBackingStoreBuffered defer:NO];
    [_window setReleasedWhenClosed:NO];
    [_window setTitle:T(@"Users and Groups")];
    [_window setDelegate:self];
    NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(8, 28, 644, 464)];
    for (NSString *name in @[@"Users", @"Groups"]) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:name];
        [item setLabel:T(name)];
        NSView *page = [[NSView alloc] initWithFrame:[tabs contentRect]];
        [item setView:page];
        if ([name isEqualToString:@"Users"]) [self buildUsers:page]; else [self buildGroups:page];
        [tabs addTabViewItem:item];
    }
    [[_window contentView] addSubview:tabs];
    _status = UMNote([_window contentView], @"", NSMakeRect(10, 5, 640, 16));
    [self reload];
    [_window center];
    [_window makeKeyAndOrderFront:nil];
}

/* Both pages have the list on the left: search, table, system accounts, buttons. */
- (NSTableView *)buildList:(NSView *)v columns:(NSArray *)columns search:(NSTextField **)search system:(NSButton **)system
{
    CGFloat top = NSHeight([v frame]);
    UMLabel(v, T(@"Search"), NSMakeRect(8, top - 31, 48, 18), NSLeftTextAlignment);
    *search = UMField(v, [NSTextField class], NSMakeRect(60, top - 32, 192, 21));
    [*search setDelegate:self];
    *system = UMSwitch(v, T(@"Show those of the system"), NSMakeRect(6, 42, 246, 20), self, @selector(filter:));
    return UMTable(v, columns, NSMakeRect(8, 68, 244, top - 108), self);
}

- (void)buildUsers:(NSView *)v
{
    CGFloat top = NSHeight([v frame]), width = NSWidth([v frame]), x = 384, w = width - x - 14;
    NSTextField *search;
    NSButton *system;
    _userTable = [self buildList:v columns:@[@"name:Name:136", @"login:Login:84"] search:&search system:&system];
    _userSearch = search;
    _userSystem = system;
    _newUser = UMButton(v, T(@"New User..."), NSMakeRect(8, 10, 118, 26), self, @selector(newUser:));
    _deleteUser = UMButton(v, T(@"Delete..."), NSMakeRect(134, 10, 118, 26), self, @selector(deleteUser:));

    _title = UMLabel(v, @"", NSMakeRect(270, top - 36, 350, 24), NSLeftTextAlignment);
    [_title setFont:[NSFont boldSystemFontOfSize:18]];
    _state = UMLabel(v, @"", NSMakeRect(270, top - 56, 350, 18), NSLeftTextAlignment);
    [_state setTextColor:[NSColor darkGrayColor]];

    void (^name)(NSString *, CGFloat) = ^(NSString *title, CGFloat y) {
        UMLabel(v, T(title), NSMakeRect(256, y + 1, 122, 18), NSRightTextAlignment);
    };
    name(@"Full name", top - 86);
    _fullName = UMField(v, [NSTextField class], NSMakeRect(x, top - 86, w, 21));
    name(@"Login name", top - 110);
    _login = UMLabel(v, @"", NSMakeRect(x, top - 109, w, 18), NSLeftTextAlignment);
    name(@"Password", top - 137);
    _password = UMButton(v, T(@"Change..."), NSMakeRect(x, top - 139, 100, 24), self, @selector(changePassword:));
    _canLogIn = UMSwitch(v, T(@"Can log in"), NSMakeRect(x + 110, top - 137, w - 110, 20), self, @selector(edited:));
    name(@"Type of user", top - 167);
    _type = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, top - 168, w, 22) pullsDown:NO];
    [_type setFont:[NSFont systemFontOfSize:12]];
    [_type addItemsWithTitles:@[T(@"Standard"), T(@"Administrator")]];
    [_type setTarget:self];
    [_type setAction:@selector(chooseType:)];
    [v addSubview:_type];
    _typeNote = UMNote(v, @"", NSMakeRect(x - 2, top - 198, w + 4, 28));
    name(@"Groups", top - 218);
    _membershipTable = UMTable(v, @[@"member::24", @"group::172"], NSMakeRect(x, top - 288, w, 86), self);
    [_membershipTable setHeaderView:nil];
    [[_membershipTable enclosingScrollView] tile];
    [_membershipTable setTarget:self];
    [_membershipTable setAction:@selector(markGroup:)];
    NSButtonCell *check = [NSButtonCell new];
    [check setButtonType:NSSwitchButton];
    [check setImagePosition:NSImageOnly];
    [check setTitle:@""];
    [[_membershipTable tableColumnWithIdentifier:@"member"] setDataCell:check];

    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(262, 42, width - 270, top - 338)];
    [box setTitle:T(@"Advanced")];
    [box setTitleFont:[NSFont systemFontOfSize:12]];
    [v addSubview:box];
    NSView *b = [box contentView];
    CGFloat bh = NSHeight([b frame]), bx = x - 262 - NSMinX([b frame]), bw = NSWidth([b frame]) - bx - 4;
    NSArray *names = @[@"Shell", @"Home folder", @"User number"];
    for (NSUInteger i = 0; i < 3; i++)
        UMLabel(b, T(names[i]), NSMakeRect(0, bh - 21 - 23.0 * i, bx - 6, 18), NSRightTextAlignment);
    _shell = UMField(b, [NSTextField class], NSMakeRect(bx, bh - 21, bw, 20));
    _home = UMField(b, [NSTextField class], NSMakeRect(bx, bh - 44, bw - 82, 20));
    _chooseHome = UMButton(b, T(@"Choose..."), NSMakeRect(bx + bw - 78, bh - 45, 78, 22), self, @selector(chooseHome:));
    _number = UMLabel(b, @"", NSMakeRect(bx, bh - 67, bw, 18), NSLeftTextAlignment);
    [_fullName setDelegate:self];
    [_shell setDelegate:self];
    [_home setDelegate:self];
    [_fullName setNextKeyView:_shell];
    [_shell setNextKeyView:_home];
    [_home setNextKeyView:_fullName];
    _revert = UMButton(v, T(@"Revert"), NSMakeRect(width - 222, 10, 100, 26), self, @selector(revert:));
    _save = UMButton(v, T(@"Save"), NSMakeRect(width - 114, 10, 100, 26), self, @selector(save:));
}

- (void)buildGroups:(NSView *)v
{
    CGFloat top = NSHeight([v frame]);
    NSTextField *search;
    NSButton *system;
    _groupTable = [self buildList:v columns:@[@"name:Name:136", @"count:Users:84"] search:&search system:&system];
    _groupSearch = search;
    _groupSystem = system;
    _newGroup = UMButton(v, T(@"New Group..."), NSMakeRect(8, 10, 118, 26), self, @selector(newGroup:));
    _deleteGroup = UMButton(v, T(@"Delete..."), NSMakeRect(134, 10, 118, 26), self, @selector(deleteGroup:));
    _groupTitle = UMLabel(v, @"", NSMakeRect(270, top - 36, 350, 24), NSLeftTextAlignment);
    [_groupTitle setFont:[NSFont boldSystemFontOfSize:18]];
    _groupState = UMLabel(v, @"", NSMakeRect(270, top - 56, 350, 18), NSLeftTextAlignment);
    [_groupState setTextColor:[NSColor darkGrayColor]];
    UMLabel(v, T(@"Users in this group"), NSMakeRect(270, top - 86, 350, 18), NSLeftTextAlignment);
    _memberTable = UMTable(v, @[@"name:Name:200", @"login:Login:130"], NSMakeRect(272, 32, NSWidth([v frame]) - 286, top - 122), self);
    UMNote(v, T(@"To add or take out users, mark the group in the page of each user."), NSMakeRect(270, 10, 350, 16));
}

#pragma mark Data

- (UMUser *)user
{
    NSInteger row = [_userTable selectedRow];
    return row >= 0 && row < (NSInteger)[_shownUsers count] ? _shownUsers[(NSUInteger)row] : nil;
}

- (UMGroup *)group
{
    NSInteger row = [_groupTable selectedRow];
    return row >= 0 && row < (NSInteger)[_shownGroups count] ? _shownGroups[(NSUInteger)row] : nil;
}

/* Reads the accounts again, and asks the service for what only root can read. */
- (void)reload
{
    NSString *code = nil, *text = T(@"Sample accounts: they are only shown.");
    [_accounts reload];
    _canChange = _edited = NO;
    if (_service) {
        NSArray *disabled = [_service ask:@[@"op", @"disabled"] error:&code detail:NULL];
        _canChange = disabled != nil;
        [_accounts setDisabledLogins:disabled];
        text = disabled ? @"" : [[UMService textOfError:code] stringByAppendingFormat:@" %@", T(@"The accounts are only shown.")];
    }
    [_status setStringValue:text];
    [_newUser setEnabled:_canChange];
    [_newGroup setEnabled:_canChange];
    [self showLists];
}

- (void)update:(id)sender { if ([self finishEditing]) [self reload]; }

- (void)controlTextDidChange:(NSNotification *)note
{
    if ([note object] == _fullName || [note object] == _shell || [note object] == _home) [self edited:nil];
    else [self filter:nil];
}

- (void)filter:(id)sender { if ([self finishEditing]) [self showLists]; }

static BOOL Matches(NSString *text, NSTextField *search)
{
    NSString *find = [search stringValue];
    return ![find length] || [text rangeOfString:find options:NSCaseInsensitiveSearch].location != NSNotFound;
}

- (void)showLists
{
    NSString *login = [[self user] login] ?: NSUserName(), *name = [[self group] name] ?: @"";
    [self showListsWithLogin:login group:name];
}

- (void)showListsWithLogin:(NSString *)login group:(NSString *)name
{
    NSMutableArray *users = [NSMutableArray array], *groups = [NSMutableArray array];
    for (UMUser *u in _accounts.users)
        if ((!u.system || [_userSystem state]) && (Matches(u.fullName, _userSearch) || Matches(u.login, _userSearch)))
            [users addObject:u];
    for (UMGroup *g in _accounts.groups)
        if (((!g.system && !g.personal) || [_groupSystem state] || [_accounts.administratorGroups containsObject:g.name])
            && Matches(g.name, _groupSearch)) [groups addObject:g];
    _shownUsers = users;
    _shownGroups = groups;
    [_userTable reloadData];
    [_groupTable reloadData];
    [self select:[[users valueForKey:@"login"] indexOfObject:login] in:_userTable];
    [self select:[[groups valueForKey:@"name"] indexOfObject:name] in:_groupTable];
    [self showUser];
    [self showGroup];
}

- (void)select:(NSUInteger)row in:(NSTableView *)table
{
    if (row == NSNotFound) row = 0;
    if ((NSInteger)row >= [table numberOfRows]) { [table deselectAll:nil]; return; }
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [table scrollRowToVisible:(NSInteger)row];
}

- (void)showUser
{
    UMUser *u = [self user];
    BOOL me = [u.login isEqualToString:NSUserName()], change = _canChange && u && !u.system;
    NSMutableArray *facts = [NSMutableArray array];
    if (me) [facts addObject:T(@"This is you")];
    else if (u.loggedIn) [facts addObject:T(@"Logged in now")];
    if (u.system) [facts addObject:T(@"Account of the system")];
    if (u && !u.canLogIn) [facts addObject:T(@"Cannot log in")];
    if (u && ![facts count]) [facts addObject:T(@"Not logged in")];
    [_title setStringValue:u.fullName ?: T(@"No user selected")];
    [_state setStringValue:[facts componentsJoinedByString:@", "]];
    [_fullName setStringValue:u.fullName ?: @""];
    [_login setStringValue:u.login ?: @""];
    [_home setStringValue:u.home ?: @""];
    [_shell setStringValue:u.shell ?: @""];
    [_number setStringValue:u ? [NSString stringWithFormat:@"%lu", u.uid] : @""];
    [_canLogIn setState:u.canLogIn ? NSOnState : NSOffState];
    _marked = [NSMutableSet set];
    for (UMGroup *g in _accounts.groups) if (u && [g.members containsObject:u.login]) [_marked addObject:g.name];
    _edited = NO;

    for (NSTextField *field in @[_fullName, _shell]) [field setEditable:change];
    [_password setEnabled:change && !u.disabled];
    /* Nobody deletes, disables or demotes the account being used. */
    [_canLogIn setEnabled:change && !me && u.hasShell];
    [_type setEnabled:change && !me];
    [_deleteUser setEnabled:change && !me];
    /* Nor moves the home that is being used. */
    [_home setEditable:change && !me];
    [_chooseHome setEnabled:change && !me];
    [self showMarks];
    if (u.uid == 0 && u) [_type selectItemAtIndex:1];
}

/* The type of user is no more than belonging to certain groups. */
- (void)showMarks
{
    BOOL administrator = NO;
    for (NSString *name in _accounts.administratorGroups) administrator |= [_marked containsObject:name];
    [_type selectItemAtIndex:administrator ? 1 : 0];
    [_typeNote setStringValue:![self user] ? @"" : administrator ? T(@"Can change the computer and the accounts of others.")
                                                                 : T(@"Uses the programs and its own files.")];
    [_save setEnabled:_edited];
    [_revert setEnabled:_edited];
    [_window setDocumentEdited:_edited];
    [_membershipTable reloadData];
}

- (void)showGroup
{
    UMGroup *g = [self group];
    BOOL administrators = g && [_accounts.administratorGroups containsObject:g.name];
    [_groupTitle setStringValue:g.name ?: T(@"No group selected")];
    NSString *kind = administrators ? T(@"Its users administer this computer")
        : g.system ? T(@"Group of the system") : T(@"Group of this computer");
    [_groupState setStringValue:g ? [NSString stringWithFormat:T(@"%@, number %lu"), kind, g.gid] : @""];
    [_deleteGroup setEnabled:_canChange && g && !g.system && !g.personal && !administrators];
    [_memberTable reloadData];
}

#pragma mark Tables

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    if (table == _userTable) return (NSInteger)[_shownUsers count];
    if (table == _groupTable) return (NSInteger)[_shownGroups count];
    if (table == _membershipTable) return [self user] ? (NSInteger)[[self memberships] count] : 0;
    return [self group] ? (NSInteger)[[_accounts usersOfGroup:[self group]] count] : 0;
}

/* First those of the user, then the others that can be chosen. They do not move
   when marking them. */
- (NSArray *)memberships
{
    NSArray *own = [_accounts groupsOfUser:[self user]];
    NSMutableArray *list = [own mutableCopy];
    for (UMGroup *g in _accounts.groups)
        if (![own containsObject:g] && !g.personal && (!g.system || [_accounts.administratorGroups containsObject:g.name]))
            [list addObject:g];
    return list;
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSUInteger i = (NSUInteger)row;
    NSString *key = [column identifier];
    if (table == _membershipTable) {
        UMGroup *g = [self memberships][i];
        BOOL main = g.gid == [self user].gid;
        if ([key isEqualToString:@"member"]) return @(main || [_marked containsObject:g.name]);
        return main ? [NSString stringWithFormat:T(@"%@ (main group)"), g.name] : g.name;
    }
    if (table == _groupTable) {
        UMGroup *g = _shownGroups[i];
        return [key isEqualToString:@"name"] ? g.name : [NSString stringWithFormat:@"%lu", (unsigned long)[[_accounts usersOfGroup:g] count]];
    }
    UMUser *u = table == _userTable ? _shownUsers[i] : [_accounts usersOfGroup:[self group]][i];
    return [key isEqualToString:@"name"] ? u.fullName : u.login;
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
    if ([note object] == _userTable) [self showUser];
    if ([note object] == _groupTable) [self showGroup];
}

- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row
{
    if (table != _userTable) return table == _groupTable;
    if (!_edited || row == [_userTable selectedRow]) return YES;
    /* The table is following the mouse: the question waits until it has finished. */
    NSString *login = [_shownUsers[(NSUInteger)row] login];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self performSelector:@selector(goToUser:) withObject:login afterDelay:0 inModes:@[NSDefaultRunLoopMode]];
    return NO;
}

- (void)goToUser:(NSString *)login
{
    if ([self finishEditing]) [self showListsWithLogin:login group:[[self group] name] ?: @""];
}

- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row { return NO; }

#pragma mark Editing a user

- (void)edited:(id)sender
{
    _edited = YES;
    [self showMarks];
}

- (void)chooseType:(id)sender
{
    BOOL administrator = [_type indexOfSelectedItem] == 1;
    for (NSString *name in _accounts.administratorGroups)
        if (administrator) [_marked addObject:name]; else [_marked removeObject:name];
    [self edited:nil];
}

- (void)markGroup:(id)sender
{
    NSInteger row = [_membershipTable clickedRow];
    UMUser *u = [self user];
    if (row < 0 || !_canChange || !u || u.system) return;
    UMGroup *g = [self memberships][(NSUInteger)row];
    BOOL administrators = [_accounts.administratorGroups containsObject:g.name];
    if (g.gid == u.gid || (administrators && [u.login isEqualToString:NSUserName()])) { NSBeep(); return; }
    if ([_marked containsObject:g.name]) [_marked removeObject:g.name]; else [_marked addObject:g.name];
    [self edited:nil];
}

- (void)chooseHome:(id)sender
{
    NSString *path = UMChooseHome([_home stringValue], [self user].login);
    if (!path || [path isEqualToString:[_home stringValue]]) return;
    [_home setStringValue:path];
    [self edited:nil];
}

- (void)revert:(id)sender { [self showUser]; }

- (void)save:(id)sender { if (_edited) [self saveUser]; }

- (BOOL)saveUser
{
    UMUser *u = [self user];
    NSMutableArray *request = [@[@"op", @"modify-user", @"login", u.login] mutableCopy];
    NSString *name = [[_fullName stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (![name isEqualToString:u.fullName]) [request addObjectsFromArray:@[@"name", name]];
    if (![[_shell stringValue] isEqualToString:u.shell]) [request addObjectsFromArray:@[@"shell", [_shell stringValue]]];
    NSMutableSet *before = [NSMutableSet set];
    for (UMGroup *g in _accounts.groups) if ([g.members containsObject:u.login]) [before addObject:g.name];
    if (![_marked isEqualToSet:before])
        [request addObjectsFromArray:@[@"groups", [[_marked allObjects] componentsJoinedByString:@","]]];
    if (u.hasShell && ([_canLogIn state] == NSOnState) != u.canLogIn)
        [request addObjectsFromArray:@[@"enabled", [_canLogIn state] == NSOnState ? @"1" : @"0"]];
    NSString *home = [_home stringValue];
    if (![home isEqualToString:u.home]) {
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *text = nil;
        if ([files fileExistsAtPath:home])
            text = [NSString stringWithFormat:T(@"%@ already exists: it will be used as it is, and %@ stays where it is."), home, u.home];
        else if ([files fileExistsAtPath:u.home])
            text = [NSString stringWithFormat:T(@"Move %@ to %@? All its files go with it. If it is in another disk it can take a while."), u.home, home];
        if (text && [UMForm showTitle:T(@"Home folder") message:text action:T(@"Continue") cancel:YES other:nil] != 1) return NO;
        [request addObjectsFromArray:@[@"home", home]];
    }
    if ([request count] == 4) { [self showUser]; return YES; }
    return [self change:request];
}

/* What to do with the changes not saved. NO if the user wants to go on with them. */
- (BOOL)finishEditing
{
    if (!_edited) return YES;
    NSInteger answer = [UMForm showTitle:T(@"Save") message:[NSString stringWithFormat:T(@"Save the changes of \"%@\"?"), [self user].fullName]
                                   action:T(@"Save") cancel:YES other:T(@"Don't Save")];
    if (answer == 1) return [self saveUser];
    if (answer != 2) return NO;
    [self showUser];
    return YES;
}

- (BOOL)windowShouldClose:(id)sender { return [self finishEditing]; }

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app
{
    return [self finishEditing] ? NSTerminateNow : NSTerminateCancel;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }

#pragma mark Changes

/* Asks the service for a change. The first one needs the password of who asks. */
- (BOOL)change:(NSArray<NSString *> *)request
{
    NSString *code = nil, *detail = nil, *message = T(@"To change the accounts, type your own password.");
    BOOL done = NO;
    while (!(done = [_service ask:request error:&code detail:&detail] != nil) && [code isEqualToString:@"need-password"]) {
        UMForm *form = [[UMForm alloc] initWithTitle:T(@"Your Password") message:message
            fields:@[[@"*" stringByAppendingFormat:T(@"Password of %@"), NSUserName()]] option:nil action:T(@"OK")];
        form.check = ^NSString *(UMForm *f, NSInteger changed) { return [[f valueAt:0] length] ? nil : @""; };
        if (![form run]) return NO;
        if ([_service ask:@[@"op", @"authenticate", @"password", [form valueAt:0]] error:&code detail:NULL]) continue;
        if ([code isEqualToString:@"no-service"] || [code isEqualToString:@"not-allowed"]) break;
        message = T(@"The password is not right. Try again.");
    }
    if (!done) {
        NSString *text = [UMService textOfError:code];
        if ([detail length]) text = [text stringByAppendingFormat:@"\n%@", detail];
        [UMForm showTitle:T(@"The change was not made") message:text action:T(@"OK") cancel:NO other:nil];
        /* What is typed stays, to correct it, unless the account may have changed. */
        if (![@[@"tool-failed", @"no-answer", @"no-such-user", @"no-such-group"] containsObject:code]) return NO;
    }
    [self reload];
    return done;
}

static NSString *PasswordProblem(NSString *password, NSString *again)
{
    if ([password length] < 8) return T(@"The password needs at least 8 characters.");
    return [password isEqualToString:again] ? nil : T(@"The two passwords are not the same.");
}

- (void)newUser:(id)sender
{
    if (!_canChange || ![self finishEditing]) return;
    UMAccounts *accounts = _accounts;
    __block BOOL ownHome = NO;
    __block NSString *base = [[accounts homeForLogin:@"x"] stringByDeletingLastPathComponent];
    __block BOOL own = NO;                  /* the login was typed: it is no longer suggested */
    UMForm *form = [[UMForm alloc] initWithTitle:T(@"New User") message:nil
        fields:@[T(@"Full name"), T(@"Login name"), [@"*" stringByAppendingString:T(@"Password")], [@"*" stringByAppendingString:T(@"Repeat password")], [@"/" stringByAppendingString:T(@"Home folder")]]
        option:T(@"Can administer this computer") action:T(@"Create")];
    form.check = ^NSString *(UMForm *f, NSInteger changed) {
        if (changed == 1) own = [[f valueAt:1] length] > 0;
        if (changed == 0 && !own) [f setValue:[accounts suggestedLoginForName:[f valueAt:0]] at:1];
        /* The home has the name of the login, until another is typed. */
        NSString *login = [f valueAt:1], *home = [f valueAt:4];
        if (changed == 4) {
            ownHome = [home length] && ![[home lastPathComponent] isEqualToString:login];
            if ([home length] && !ownHome) base = [home stringByDeletingLastPathComponent];
        } else if (!ownHome) [f setValue:[base stringByAppendingPathComponent:login] at:4];
        if (![[f valueAt:0] length]) return T(@"Type the name of the person. The login name is suggested from it.");
        return [accounts problemWithLogin:[f valueAt:1]] ?: PasswordProblem([f valueAt:2], [f valueAt:3])
            ?: [[f valueAt:4] hasPrefix:@"/"] ? nil : T(@"Choose a home folder.");
    };
    form.ready = ^NSString *(UMForm *f) { return [NSString stringWithFormat:T(@"The folder %@ will be created."), [f valueAt:4]]; };
    while ([form run]) {
        NSString *login = [form valueAt:1];
        NSMutableArray *request = [@[@"op", @"create-user", @"login", login, @"name", [form valueAt:0], @"password", [form valueAt:2], @"home", [form valueAt:4]] mutableCopy];
        if (form.option) [request addObjectsFromArray:@[@"groups", [_accounts.administratorGroups componentsJoinedByString:@","]]];
        if (![self change:request]) continue;
        [_userSearch setStringValue:@""];
        [self showListsWithLogin:login group:[[self group] name] ?: @""];
        return;
    }
}

- (void)changePassword:(id)sender
{
    UMUser *u = [self user];
    if (![self finishEditing]) return;
    UMForm *form = [[UMForm alloc] initWithTitle:T(@"Change Password") message:[NSString stringWithFormat:T(@"New password for %@ (%@)."), u.fullName, u.login]
        fields:@[[@"*" stringByAppendingString:T(@"Password")], [@"*" stringByAppendingString:T(@"Repeat password")]] option:nil action:T(@"Change")];
    form.check = ^NSString *(UMForm *f, NSInteger changed) { return PasswordProblem([f valueAt:0], [f valueAt:1]); };
    while ([form run])
        if ([self change:@[@"op", @"set-password", @"login", u.login, @"password", [form valueAt:0]]]) return;
}

- (void)deleteUser:(id)sender
{
    UMUser *u = [self user];
    if (![self finishEditing]) return;
    UMForm *form = [[UMForm alloc] initWithTitle:T(@"Delete User")
        message:[NSString stringWithFormat:T(@"Delete %@ (%@)? This cannot be undone."), u.fullName, u.login]
        fields:@[] option:[NSString stringWithFormat:T(@"Delete also the folder %@ and all its files"), u.home] action:T(@"Delete")];
    form.ready = ^NSString *(UMForm *f) { return T(@"To keep the account but not let it in, unmark \"Can log in\" instead."); };
    [form needsClick];
    if ([form run]) [self change:@[@"op", @"delete-user", @"login", u.login, @"delete-home", form.option ? @"1" : @"0"]];
}

- (void)newGroup:(id)sender
{
    if (!_canChange || ![self finishEditing]) return;
    UMAccounts *accounts = _accounts;
    UMForm *form = [[UMForm alloc] initWithTitle:T(@"New Group") message:nil fields:@[T(@"Name of the group")] option:nil action:T(@"Create")];
    form.check = ^NSString *(UMForm *f, NSInteger changed) { return [accounts problemWithLogin:[f valueAt:0]]; };
    while ([form run]) {
        NSString *name = [form valueAt:0];
        if (![self change:@[@"op", @"create-group", @"group", name]]) continue;
        [_groupSearch setStringValue:@""];
        [self showListsWithLogin:[[self user] login] ?: @"" group:name];
        return;
    }
}

- (void)deleteGroup:(id)sender
{
    UMGroup *g = [self group];
    if (![self finishEditing]) return;
    UMForm *form = [[UMForm alloc] initWithTitle:T(@"Delete Group")
        message:[NSString stringWithFormat:T(@"Delete the group %@? Its users are not deleted."), g.name]
        fields:@[] option:nil action:T(@"Delete")];
    [form needsClick];
    if ([form run]) [self change:@[@"op", @"delete-group", @"group", g.name]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if (sel_isEqual([item action], @selector(save:))) return _edited;
    if (sel_isEqual([item action], @selector(newUser:)) || sel_isEqual([item action], @selector(newGroup:))) return _canChange;
    return YES;
}
@end
