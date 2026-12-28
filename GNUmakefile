GNUSTEP_INSTALLATION_DOMAIN = LOCAL


# When running targets through sudo, sudo commonly clears GNUSTEP_MAKEFILES.
# If that happens, the include below expands to /common.make and make fails
# before reaching targets such as install-helper. Try common GNUstep/NEXTSPACE
# locations first.
ifeq ($(strip $(GNUSTEP_MAKEFILES)),)
GNUSTEP_MAKEFILES := $(firstword $(wildcard \
  /usr/NextSpace/System/Library/Makefiles \
  /usr/NextSpace/Library/Makefiles \
  /Developer/Makefiles \
  /usr/GNUstep/System/Library/Makefiles \
  /usr/local/share/GNUstep/Makefiles \
  /usr/share/GNUstep/Makefiles))
endif

ifeq ($(strip $(GNUSTEP_MAKEFILES)),)
$(error GNUSTEP_MAKEFILES is not set and common.make was not found. Source your GNUstep/NEXTSPACE environment first or run: sudo make)
endif

# Nor does sudo keep the PATH of NEXTSPACE, which a terminal may also lack, and
# gnustep-make needs its tools, such as pl2link.
ifeq ($(shell command -v pl2link 2>/dev/null),)
empty :=
export PATH := $(PATH):$(subst $(empty) $(empty),:,$(wildcard \
  /usr/NextSpace/bin /usr/local/NextSpace/bin /Library/bin))
endif

include $(GNUSTEP_MAKEFILES)/common.make

VERSION      = 0.1
PACKAGE_NAME = UserManager
APP_NAME     = UserManager

UserManager_APPLICATION_ICON = UserManager.app.tiff
UserManager_OBJC_FILES = $(wildcard Source/*.m)
UserManager_RESOURCE_FILES = Resources/UserManager.app.tiff
UserManager_LOCALIZED_RESOURCE_FILES = Localizable.strings
UserManager_LANGUAGES = English Spanish

CC = clang
OBJC = clang
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter -fobjc-runtime=gnustep-2.0 -fobjc-arc

include $(GNUSTEP_MAKEFILES)/application.make
