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

TOOL_NAME = onyxd
onyxd_FILES = daemon/onyxd.c tools/hid_probe.c
onyxd_FRAMEWORKS = CoreFoundation IOKit
onyxd_INSTALL_PATH = /usr/sbin
onyxd_CFLAGS = -DOXY_LIB
onyxd_CODESIGN_FLAGS = -S
ifeq ($(THEOS_CURRENT_ARCH),armv7)
onyxd_CFLAGS += -marm -miphoneos-version-min=6.0
else
onyxd_CFLAGS += -miphoneos-version-min=7.0
endif
onyxd_CFLAGS += -Werror=unguarded-availability

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/application.mk

PATCH_MIN = python3 scripts/patch_min_version.py
PATCH_ARGS = 6.0 --sdk 14.0 armv7=6.0 arm64=7.0

after-Onyx-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/Onyx.app/Onyx $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/Onyx.app/Onyx

after-onyxd-all::
	$(PATCH_MIN) $(THEOS_OBJ_DIR)/onyxd $(PATCH_ARGS)
	ldid -S $(THEOS_OBJ_DIR)/onyxd

after-install::
	install.exec "su mobile -c uicache"
