export ARCHS = arm64 arm64e
export TARGET = iphone:clang:latest:15.0
export DEBUG = 0

LIBRARY_NAME = BeRealCam
BeRealCam_FILES = BRMain.m BRUtil.m BRMediaSource.m BRMovieWriter.m BRHooks.m BRBlurKiller.m BRUI.m
BeRealCam_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia CoreVideo CoreImage ImageIO PhotosUI UniformTypeIdentifiers
BeRealCam_CFLAGS = -fobjc-arc
BeRealCam_LDFLAGS = -Wl,-undefined,dynamic_lookup

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/library.mk
