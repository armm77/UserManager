/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/


#import <AppKit/AppKit.h>

/** A modal panel with some fields, perhaps a switch, and a note that says what is
 *  missing. The button of the right is only enabled when nothing is missing. */
@interface UMForm : NSObject <NSTextFieldDelegate>
/** The fields whose title starts with "*" hide what is typed, and those with "/" have a button to choose a folder. */
- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message fields:(NSArray<NSString *> *)fields
                       option:(NSString *)option action:(NSString *)action;
/** Returns what is wrong, or nil. It can change the other fields. */
@property (nonatomic, copy) NSString *(^check)(UMForm *form, NSInteger changed);
/** What to say when nothing is wrong. */
@property (nonatomic, copy) NSString *(^ready)(UMForm *form);
- (NSString *)valueAt:(NSUInteger)index;
- (void)setValue:(NSString *)value at:(NSUInteger)index;
@property (nonatomic) BOOL option;
/** For what cannot be undone: the Return key does not accept. */
- (void)needsClick;
- (BOOL)run;
/** A message with one button, or with up to two more: "Cancel" and other. Returns 1 for the
 *  action, 0 for "Cancel" and 2 for the other. */
+ (NSInteger)showTitle:(NSString *)title message:(NSString *)message action:(NSString *)action cancel:(BOOL)cancel other:(NSString *)other;
@end
