ARCHS = armv7
TARGET = iphone:clang:9.3:9.0

include $(THEOS)/makefiles/common.mk

TOOL_NAME = nsr-cc-watchdog
nsr-cc-watchdog_FILES = main.m
nsr-cc-watchdog_CFLAGS = -fobjc-arc -Wall -Werror
nsr-cc-watchdog_FRAMEWORKS = Foundation CoreTelephony AdSupport
nsr-cc-watchdog_INSTALL_PATH = /usr/libexec

include $(THEOS_MAKE_PATH)/tool.mk
