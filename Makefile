ARCHS = armv7
TARGET := iphone:clang:9.3:7.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LockScreen18

LockScreen18_FILES = Tweak.xm
LockScreen18_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -fno-optimize-sibling-calls
LockScreen18_FRAMEWORKS = UIKit CoreGraphics QuartzCore
LockScreen18_USE_MODULES = 0

include $(THEOS_MAKE_PATH)/tweak.mk
