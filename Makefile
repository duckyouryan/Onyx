TARGET = iphone:clang:11.4:9.0
ARCHS = armv7 arm64
INSTALL_TARGET_PROCESSES = Onyx

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Onyx

Onyx_FILES = src/main.m src/OXAppDelegate.m
Onyx_FRAMEWORKS = UIKit Foundation
Onyx_CFLAGS = -fobjc-arc
ifeq ($(THEOS_CURRENT_ARCH),armv7)
Onyx_CFLAGS += -marm -miphoneos-version-min=9.0
else
Onyx_CFLAGS += -miphoneos-version-min=9.0
endif

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache"
