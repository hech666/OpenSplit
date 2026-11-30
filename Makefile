include AxsOpenSplitBuild.mk
include $(THEOS)/makefiles/common.mk

# Target matches OpenSplit.plist; all custom classes use AxsOpenSplit.
TWEAK_NAME = OpenSplit
OpenSplit_FILES = $(sort $(wildcard Sources/*.m Hooks/*.xm))
OpenSplit_CFLAGS = $(AxsOpenSplit_FLAGS) -I$(AxsOpenSplit_ROOT)/Headers -I$(AxsOpenSplit_ROOT)/Sources
OpenSplit_FRAMEWORKS = UIKit Foundation QuartzCore CoreFoundation
# Config now shares the panel's official jbroot() canonical path.
OpenSplit_LIBRARIES = substrate roothide
OpenSplit_LDFLAGS = -Wl,-undefined,error
# Private app-scene frameworks are resolved by the backend at runtime.
# Do not add guessed -framework names here.
include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AxsOpenSplitPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
