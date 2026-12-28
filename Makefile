ARCHS = armv7
TARGET = iphone:clang:9.3:9.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NSURLSessionRecovery
NSURLSessionRecovery_FILES = Tweak.x
NSURLSessionRecovery_CFLAGS = -fobjc-arc -Wall -Werror
NSURLSessionRecovery_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += watchdog
include $(THEOS_MAKE_PATH)/aggregate.mk
