/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/


#import <Foundation/Foundation.h>

/** Talks with usermanagerd, which makes the changes as root. */
@interface UMService : NSObject
- (instancetype)initWithPath:(NSString *)path;
/** Sends FIELD, VALUE, FIELD, VALUE... Returns the lines of the answer, or nil and
 *  the code of the error: "no-service", "need-password", "not-allowed"... */
- (NSArray<NSString *> *)ask:(NSArray<NSString *> *)request error:(NSString **)code detail:(NSString **)detail;
/** The text of an error, to show. */
+ (NSString *)textOfError:(NSString *)code;
@end
