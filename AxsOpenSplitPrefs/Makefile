include ../AxsOpenSplitBuild.mk
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = AxsOpenSplitPrefs
AxsOpenSplitPrefs_FILES = $(sort $(wildcard *.m))
AxsOpenSplitPrefs_CFLAGS = $(AxsOpenSplit_FLAGS)
AxsOpenSplitPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsOpenSplitPrefs_PRIVATE_FRAMEWORKS = Preferences
AxsOpenSplitPrefs_LIBRARIES = roothide
AxsOpenSplitPrefs_LDFLAGS = -Wl,-undefined,error
AxsOpenSplitPrefs_INSTALL_PATH = /Library/PreferenceBundles
AxsOpenSplitPrefs_RESOURCE_DIRS = Resources
include $(THEOS_MAKE_PATH)/bundle.mk
