TARGET := iphone:latest
ARCHS = arm64
DEBUG = 0
FINALPACKAGE = 1
include $(THEOS)/makefiles/common.mk
LIBRARY_NAME = FFVN1135
FFVN1135_FILES = antiban/Fishhook.c antiban/Antiban.mm Esp_Full.mm menu.mm AppLanguage.cpp AppLanguage.mm \
 load/load.mm load/imguiload.mm load/StreamerModeProtect.mm \
 RequireESP/AddressResolver.mm RequireESP/Runtime.mm PanelIdentity.cpp PanelChannel.mm \
 LIB/IMGUI/imgui.cpp LIB/IMGUI/imgui_draw.cpp LIB/IMGUI/imgui_tables.cpp \
 LIB/IMGUI/imgui_widgets.cpp LIB/IMGUI/imgui_impl_metal.mm
FFVN1135_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics CoreText Metal MetalKit
FFVN1135_CCFLAGS = -std=c++17 -fno-rtti -fvisibility=hidden -fstack-protector-strong -DNDEBUG
FFVN1135_CFLAGS = -fobjc-arc -I. -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-value -Wno-unused-function
FFVN1135_LDFLAGS = -Wl,-install_name,@rpath/FFVN1135.dylib
include $(THEOS_MAKE_PATH)/library.mk
