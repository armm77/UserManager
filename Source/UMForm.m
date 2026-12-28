/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/


#import "UMForm.h"
#import "UMControls.h"

@implementation UMForm
{
    NSPanel *_panel;
    NSMutableArray<NSTextField *> *_fields;
    NSButton *_switch, *_action, *_cancel;
    NSTextField *_note, *_folder;
}

- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message fields:(NSArray<NSString *> *)fields
                       option:(NSString *)option action:(NSString *)action
{
    if ((self = [super init])) {
        const CGFloat width = 430, left = 156;
        /* The message takes the lines it needs. */
        CGFloat tall = 0;
        for (NSString *line in [message componentsSeparatedByString:@"\n"])
            tall += 16 * ceil(([line sizeWithAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:12] }].width + 1) / (width - 60));
        CGFloat y = 64 + 34 + (option ? 26 : 0) + 30.0 * [fields count] + (message ? tall + 14 : 6);
        _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, y)
                                            styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
        [_panel setReleasedWhenClosed:NO];
        [_panel setTitle:title];
        NSView *v = [_panel contentView];
        if (message) {
            [[UMLabel(v, message, NSMakeRect(12, y - tall - 10, width - 24, tall + 2), NSLeftTextAlignment) cell] setWraps:YES];
            y -= tall + 14;
        } else y -= 6;
        _fields = [NSMutableArray array];
        for (NSString *name in fields) {
            BOOL secret = [name hasPrefix:@"*"], folder = [name hasPrefix:@"/"];
            y -= 30;
            UMLabel(v, secret || folder ? [name substringFromIndex:1] : name, NSMakeRect(8, y + 1, left - 14, 18), NSRightTextAlignment);
            NSTextField *field = UMField(v, secret ? [NSSecureTextField class] : [NSTextField class], NSMakeRect(left, y, width - left - (folder ? 98 : 14), 21));
            if (folder) {
                _folder = field;
                UMButton(v, NSLocalizedString(@"Choose...", nil), NSMakeRect(width - 94, y - 2, 80, 24), self, @selector(chooseFolder:));
            }
            [field setDelegate:self];
            [[_fields lastObject] setNextKeyView:field];
            [_fields addObject:field];
        }
        [[_fields lastObject] setNextKeyView:[_fields firstObject]];
        if (option) {
            y -= 26;
            CGFloat x = [fields count] ? left - 2 : 10;
            _switch = UMSwitch(v, option, NSMakeRect(x, y, width - x - 10, 20), nil, NULL);
        }
        CGFloat x = [fields count] ? left - 2 : 10;
        _note = UMNote(v, @"", NSMakeRect(x, y - 36, width - x - 10, 32));
        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, 46, width, 2)];
        [line setBoxType:NSBoxSeparator];
        [v addSubview:line];
        _cancel = UMButton(v, NSLocalizedString(@"Cancel", nil), NSMakeRect(width - 206, 10, 94, 26), self, @selector(cancel:));
        [_cancel setKeyEquivalent:@"\e"];
        _action = UMButton(v, action, NSMakeRect(width - 108, 10, 94, 26), self, @selector(accept:));
        [_action setKeyEquivalent:@"\r"];
        [_action setImage:[NSImage imageNamed:@"common_ret"]];
        [_action setAlternateImage:[NSImage imageNamed:@"common_retH"]];
        [_action setImagePosition:NSImageRight];
    }
    return self;
}

- (NSString *)valueAt:(NSUInteger)index { return [_fields[index] stringValue]; }
- (void)setValue:(NSString *)value at:(NSUInteger)index { [_fields[index] setStringValue:value]; }
- (BOOL)option { return [_switch state] == NSOnState; }
- (void)setOption:(BOOL)on { [_switch setState:on ? NSOnState : NSOffState]; }

- (void)look:(NSInteger)changed
{
    NSString *problem = self.check ? self.check(self, changed) : nil;
    [_action setEnabled:problem == nil];
    [_note setStringValue:problem ? problem : self.ready ? self.ready(self) : @""];
}

- (void)controlTextDidChange:(NSNotification *)note
{
    [self look:(NSInteger)[_fields indexOfObjectIdenticalTo:[note object]]];
}

- (void)chooseFolder:(id)sender
{
    NSString *path = UMChooseHome([_folder stringValue], @"");
    [_panel makeKeyAndOrderFront:nil];
    if (!path) return;
    [_folder setStringValue:path];
    [self look:(NSInteger)[_fields indexOfObjectIdenticalTo:_folder]];
}

- (void)needsClick
{
    [_action setKeyEquivalent:@""];
    [_action setImagePosition:NSNoImage];
}

- (BOOL)run { return [self answer] == 1; }

- (NSInteger)answer
{
    [self look:-1];
    UMPlacePanel(_panel);
    [_panel makeKeyAndOrderFront:nil];
    if ([_fields count]) [_panel makeFirstResponder:_fields[0]];
    NSInteger answer = [NSApp runModalForWindow:_panel];
    [_panel orderOut:nil];
    return answer;
}

+ (NSInteger)showTitle:(NSString *)title message:(NSString *)message action:(NSString *)action cancel:(BOOL)cancel other:(NSString *)other
{
    UMForm *form = [[UMForm alloc] initWithTitle:title message:message fields:@[] option:nil action:action];
    if (other) UMButton([form->_panel contentView], other, NSMakeRect(14, 10, 110, 26), form, @selector(other:));
    if (!cancel) [form->_cancel removeFromSuperview];
    return [form answer];
}

- (void)other:(id)sender { [NSApp stopModalWithCode:2]; }
- (void)cancel:(id)sender { [NSApp stopModalWithCode:0]; }
- (void)accept:(id)sender { if ([_action isEnabled]) [NSApp stopModalWithCode:1]; }
@end
