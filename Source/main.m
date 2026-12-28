/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "UMController.h"
#include <signal.h>

int main(int argc, const char **argv)
{
    @autoreleasepool {
        signal(SIGPIPE, SIG_IGN);
        UMController *controller = [UMController new];
        [[NSApplication sharedApplication] setDelegate:controller];
        [NSApp run];
    }
    return 0;
}
