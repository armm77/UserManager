/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

/* Controls of the size and font of the application, added to a view. */
NSTextField *UMLabel(NSView *view, NSString *text, NSRect frame, NSTextAlignment alignment);
NSTextField *UMNote(NSView *view, NSString *text, NSRect frame);
NSTextField *UMField(NSView *view, Class kind, NSRect frame);
NSButton *UMButton(NSView *view, NSString *title, NSRect frame, id target, SEL action);
NSButton *UMSwitch(NSView *view, NSString *title, NSRect frame, id target, SEL action);
/** Puts a panel over the top edge of the main window, not wholly inside it: Workspace
 *  leaves black a new window that is inside another until it is moved. */
void UMPlacePanel(NSWindow *panel);
/** Asks for the folder where a home will be. Returns the whole path of the home, which
 *  keeps its name, or nil. */
NSString *UMChooseHome(NSString *home, NSString *login);
/** A table inside its scroll view, with the columns "identifier:title:width". */
NSTableView *UMTable(NSView *view, NSArray<NSString *> *columns, NSRect frame, id owner);
