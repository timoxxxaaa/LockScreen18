ARCHS = armv7 arm64
TARGET := iphone:clang:latest:7.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LockScreen18

LockScreen18_FILES = Tweak.xm
LockScreen18_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
LockScreen18_FRAMEWORKS = UIKit CoreGraphics QuartzCore

include $(THEOS)/makefiles/tweak.mk
