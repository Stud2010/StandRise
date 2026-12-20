TARGET := iphone:clang:latest:13.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = SRESP
SRESP_FILES = src/main.mm src/game.mm src/il2cpp_api.mm src/esp.mm src/stealth.mm src/skins.mm src/skinmenu.mm
SRESP_FRAMEWORKS = UIKit Foundation QuartzCore AudioToolbox
SRESP_CFLAGS = -fobjc-arc -std=c++17 -O2 -fvisibility=hidden
SRESP_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/library.mk
