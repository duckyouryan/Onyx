TARGET = iphone:clang:11.4:9.0
ARCHS = armv7 arm64
INSTALL_TARGET_PROCESSES = Onyx

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Onyx

Onyx_FILES = src/main.m src/OXAppDelegate.m src/OXHomeController.m src/OXKeyboardView.m src/OXTouchpadView.m
Onyx_FRAMEWORKS = UIKit Foundation
Onyx_CFLAGS = -fobjc-arc
ifeq ($(THEOS_CURRENT_ARCH),armv7)
Onyx_CFLAGS += -marm -miphoneos-version-min=9.0
else
Onyx_CFLAGS += -miphoneos-version-min=9.0
endif

TOOL_NAME = onyx-btinfo onyx-hci onyx-hid onyxd
onyx-btinfo_FILES = tools/btinfo.c
onyx-btinfo_FRAMEWORKS = CoreFoundation IOKit
onyx-btinfo_CODESIGN_FLAGS = -S
onyx-hci_FILES = tools/hci_probe.c
onyx-hci_FRAMEWORKS = CoreFoundation IOKit
onyx-hci_CODESIGN_FLAGS = -S
onyx-hid_FILES = tools/hid_probe.c
onyx-hid_FRAMEWORKS = CoreFoundation IOKit
onyx-hid_CODESIGN_FLAGS = -S
onyxd_FILES = daemon/onyxd.c tools/hid_probe.c
onyxd_FRAMEWORKS = CoreFoundation IOKit
onyxd_INSTALL_PATH = /usr/sbin
onyxd_CFLAGS = -DOXY_LIB
onyxd_CODESIGN_FLAGS = -S
ifeq ($(THEOS_CURRENT_ARCH),armv7)
onyx-btinfo_CFLAGS += -marm -miphoneos-version-min=9.0
onyx-hci_CFLAGS += -marm -miphoneos-version-min=9.0
onyx-hid_CFLAGS += -marm -miphoneos-version-min=9.0
onyxd_CFLAGS += -marm -miphoneos-version-min=9.0 -DOXY_LIB
else
onyx-btinfo_CFLAGS += -miphoneos-version-min=9.0
onyx-hci_CFLAGS += -miphoneos-version-min=9.0
onyx-hid_CFLAGS += -miphoneos-version-min=9.0
onyxd_CFLAGS += -miphoneos-version-min=9.0 -DOXY_LIB
endif

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache"
