# Shared by the SpringBoard tweak and its own PreferenceBundle.
AxsOpenSplit_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
THEOS_PACKAGE_SCHEME ?= roothide
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error OpenSplit currently supports native RootHide builds only)
endif
ARCHS := arm64e
TARGET := iphone:clang:16.5:16.0
DEBUG ?= 0
FINALPACKAGE ?= 1
AxsOpenSplit_FLAGS := -fobjc-arc -fblocks -Wall -Wextra
