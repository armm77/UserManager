/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "UMControls.h"

NSTextField *UMLabel(NSView *view, NSString *text, NSRect frame, NSTextAlignment alignment)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setAlignment:alignment];
    [label setFont:[NSFont systemFontOfSize:12]];
    [view addSubview:label];
    return label;
}

NSTextField *UMNote(NSView *view, NSString *text, NSRect frame)
{
    NSTextField *note = UMLabel(view, text, frame, NSLeftTextAlignment);
    [note setFont:[NSFont systemFontOfSize:10]];
    [note setTextColor:[NSColor darkGrayColor]];
    [[note cell] setWraps:YES];
    return note;
}

NSTextField *UMField(NSView *view, Class kind, NSRect frame)
{
    NSTextField *field = [[kind alloc] initWithFrame:frame];
    [field setFont:[NSFont systemFontOfSize:12]];
    [[field cell] setScrollable:YES];
    [view addSubview:field];
    return field;
}

NSButton *UMButton(NSView *view, NSString *title, NSRect frame, id target, SEL action)
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setFont:[NSFont systemFontOfSize:12]];
    [button setTarget:target];
    [button setAction:action];
    [view addSubview:button];
    return button;
}

NSButton *UMSwitch(NSView *view, NSString *title, NSRect frame, id target, SEL action)
{
    NSButton *button = UMButton(view, title, frame, target, action);
    [button setButtonType:NSSwitchButton];
    [button setBordered:NO];
    [button setImagePosition:NSImageLeft];
    [button setAlignment:NSLeftTextAlignment];
    return button;
}

NSTableView *UMTable(NSView *view, NSArray<NSString *> *columns, NSRect frame, id owner)
{
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    for (NSString *description in columns) {
        NSArray *parts = [description componentsSeparatedByString:@":"];
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:parts[0]];
        [[column headerCell] setStringValue:NSLocalizedString(parts[1], nil)];
        [column setWidth:[parts[2] doubleValue]];
        [column setMinWidth:20];
        [column setEditable:NO];
        [[column dataCell] setFont:[NSFont systemFontOfSize:12]];
        [table addTableColumn:column];
    }
    [table setRowHeight:18];
    [table setGridStyleMask:0];
    [table setDataSource:owner];
    [table setDelegate:owner];
    [scroll setDocumentView:table];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [view addSubview:scroll];
    return table;
}

void UMPlacePanel(NSWindow *panel)
{
    NSWindow *window = [NSApp mainWindow];
    [panel center];
    if (!window || window == panel) return;
    NSRect outer = [window frame], mine = [panel frame];
    CGFloat top = MIN(NSMaxY(outer) + 40, NSMaxY([[window screen] visibleFrame]));
    [panel setFrameOrigin:NSMakePoint(NSMidX(outer) - NSWidth(mine) / 2, top - NSHeight(mine))];
}

/* The panel to open files centers itself when it starts: it is placed after that. */
@interface UMPlacer : NSObject
+ (void)place:(NSWindow *)panel;
@end
@implementation UMPlacer
+ (void)place:(NSWindow *)panel { UMPlacePanel(panel); }
@end

NSString *UMChooseHome(NSString *home, NSString *login)
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories:YES];
    [panel setCanChooseFiles:NO];
    [panel setAllowsMultipleSelection:NO];
    [panel setTitle:NSLocalizedString(@"Home folder", nil)];
    NSString *name = [[home lastPathComponent] length] > 1 ? [home lastPathComponent] : login;
    [UMPlacer performSelector:@selector(place:) withObject:panel afterDelay:0 inModes:@[NSModalPanelRunLoopMode]];
    NSInteger answer = [panel runModalForDirectory:[home stringByDeletingLastPathComponent] file:nil types:nil];
    NSString *folder = answer == NSOKButton ? [[panel filenames] lastObject] : nil;
    /* The home itself may have been chosen, and not where it will be. */
    if (![name length] || [[folder lastPathComponent] isEqualToString:name] || [[folder lastPathComponent] isEqualToString:login]) return folder;
    return [folder stringByAppendingPathComponent:name];
}
