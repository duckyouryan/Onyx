TARGET = iphone:clang:11.4:6.0
ARCHS = armv7 arm64
INSTALL_TARGET_PROCESSES = Onyx

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Onyx

Onyx_FILES = src/main.m src/OXAppDelegate.m src/OXHomeController.m src/OXKeyboardView.m src/OXTouchpadView.m
Onyx_FRAMEWORKS = UIKit Foundation CoreText CoreGraphics QuartzCore
Onyx_CFLAGS = -fobjc-arc
Onyx_CFLAGS += -Werror=unguarded-availability
ifeq ($(THEOS_CURRENT_ARCH),armv7)
Onyx_CFLAGS += -marm -miphoneos-version-min=6.0
else
Onyx_CFLAGS += -miphoneos-version-min=7.0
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
onyx-btinfo_CFLAGS += -marm -miphoneos-version-min=6.0
onyx-hci_CFLAGS += -marm -miphoneos-version-min=6.0
onyx-hid_CFLAGS += -marm -miphoneos-version-min=6.0
onyxd_CFLAGS += -marm -miphoneos-version-min=6.0
else
onyx-btinfo_CFLAGS += -miphoneos-version-min=7.0
onyx-hci_CFLAGS += -miphoneos-version-min=7.0
onyx-hid_CFLAGS += -miphoneos-version-min=7.0
onyxd_CFLAGS += -miphoneos-version-min=7.0
endif
onyx-btinfo_CFLAGS += -Werror=unguarded-availability
onyx-hci_CFLAGS += -Werror=unguarded-availability
onyx-hid_CFLAGS += -Werror=unguarded-availability
onyxd_CFLAGS += -Werror=unguarded-availability

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/application.mk

PATCH_MIN = python3 scripts/patch_min_version.py
PATCH_ARGS = 6.0 --sdk 14.0 armv7=6.0 arm64=7.0

after-Onyx-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/Onyx.app/Onyx $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/Onyx.app/Onyx

after-onyx-btinfo-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/onyx-btinfo $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/onyx-btinfo

after-onyx-hci-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/onyx-hci $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/onyx-hci

after-onyx-hid-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/onyx-hid $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/onyx-hid

after-onyxd-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/onyxd $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/onyxd

after-install::
	install.exec "su mobile -c uicache"
