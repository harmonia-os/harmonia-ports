#!/usr/bin/env python3
"""Turn a device tree's device.mk and BoardConfig.mk into releasetools' misc_info.txt.

Android writes misc_info.txt from GNU make code in build/make/core/Makefile.
This script does not reimplement that code: it cuts the misc_info rule and the
defines it calls out of the upstream Makefile and runs them with GNU make,
after the device's makefiles and the few variables that board_config.mk and
the rest of the build would have derived.

usage: board-misc-info.py <upstream core/Makefile> <top> <device dir> <out misc_info> <out vars>
"""
import os
import re
import subprocess
import sys
import tempfile

DEFINES = [
    "add-common-flags-to-image-props",
    "add-common-ro-flags-to-image-props",
    "generate-image-prop-dictionary",
    "generate-userimage-prop-dictionary",
    "filter-out-missing-vendor",
    "filter-out-missing-vendor_dlkm",
    "filter-out-missing-odm",
    "filter-out-missing-odm_dlkm",
    "filter-out-missing-system_dlkm",
    "filter-out-missing-partitions",
    "dump-dynamic-partitions-info",
]
CONDITIONAL = re.compile(r"^(ifeq|ifneq|ifdef|ifndef|else|endif)\b")

# Partitions a device can ship as stock images (BOARD_PREBUILT_<P>IMAGE).
PREBUILT = ["boot", "init_boot", "vendor_boot", "vendor_kernel_boot", "dtbo",
            "vendor", "odm", "vendor_dlkm", "odm_dlkm", "system_dlkm", "product",
            "system_ext"]

PRELUDE = r"""
hide := @
pretty :=
empty :=
space := $(empty) $(empty)
comma := ,
define newline


endef
to-upper = $(shell echo '$(1)' | tr a-z A-Z)
to-lower = $(shell echo '$(1)' | tr A-Z a-z)
my-dir = $(patsubst %/,%,$(dir $(lastword $(filter-out %/harmonia_misc_info.mk,$(MAKEFILE_LIST)))))
inherit-product = $(if $(wildcard $(1)),$(eval include $(1)))
inherit-product-if-exists = $(call inherit-product,$(1))
all-makefiles-under = $(wildcard $(1)/*/Android.mk)
SRC_TARGET_DIR := build/make/target
TARGET_COPY_OUT_SYSTEM := system
TARGET_COPY_OUT_VENDOR := vendor
TARGET_COPY_OUT_ODM := odm
TARGET_COPY_OUT_PRODUCT := product
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
TARGET_COPY_OUT_ODM_DLKM := odm_dlkm
TARGET_COPY_OUT_SYSTEM_DLKM := system_dlkm
TARGET_BUILD_VARIANT ?= userdebug
RECOVERY_API_VERSION := 3
RECOVERY_FSTAB_VERSION := 2
MKEXTUSERIMG := mkuserimg_mke2fs
AVBTOOL := avbtool
LPMAKE := lpmake
"""

# What board_config.mk and the image rules derive from the board variables.
DERIVED = r"""
$(foreach p,%(prebuilt)s,$(eval _P := $(call to-upper,$(p))) \
  $(if $(BOARD_PREBUILT_$(_P)IMAGE),$(eval INSTALLED_$(_P)IMAGE_TARGET := $(p).img) \
                                    $(eval BOARD_USES_$(_P)IMAGE := true)))
INSTALLED_BOOTIMAGE_TARGET := $(if $(or $(BOARD_PREBUILT_BOOTIMAGE),$(BOARD_BOOTIMAGE_PARTITION_SIZE)),boot.img)
INSTALLED_INIT_BOOT_IMAGE_TARGET := $(if $(BOARD_INIT_BOOT_IMAGE_PARTITION_SIZE),init_boot.img)
INSTALLED_VENDOR_BOOTIMAGE_TARGET := $(if $(or $(BOARD_PREBUILT_VENDOR_BOOTIMAGE),$(BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE)),vendor_boot.img)
INSTALLED_VENDOR_KERNEL_BOOTIMAGE_TARGET := $(if $(BOARD_PREBUILT_VENDOR_KERNEL_BOOTIMAGE),vendor_kernel_boot.img)
INSTALLED_RECOVERYIMAGE_TARGET :=
BUILDING_SYSTEM_IMAGE := true
BUILDING_USERDATA_IMAGE := $(if $(BOARD_USERDATAIMAGE_PARTITION_SIZE),true)
BUILDING_VBMETA_IMAGE := $(if $(filter true,$(BOARD_AVB_ENABLE)),true)
BOARD_USES_VENDORIMAGE := $(if $(INSTALLED_VENDORIMAGE_TARGET),true)
PROP_DICTIONARY_IMAGES := system $(if $(BUILDING_USERDATA_IMAGE),userdata) \
  $(foreach p,vendor odm vendor_dlkm odm_dlkm system_dlkm product system_ext,$(if $(INSTALLED_$(call to-upper,$(p))IMAGE_TARGET),$(p)))
PRODUCT_BUILD_SUPER_PARTITION ?= $(PRODUCT_USE_DYNAMIC_PARTITIONS)
BOARD_SUPER_PARTITION_METADATA_DEVICE ?= super
BOARD_SUPER_PARTITION_BLOCK_DEVICES ?= $(if $(BOARD_SUPER_PARTITION_SIZE),super)
BOARD_SUPER_PARTITION_SUPER_DEVICE_SIZE ?= $(BOARD_SUPER_PARTITION_SIZE)
BOARD_SUPER_PARTITION_PARTITION_LIST ?= $(foreach g,$(call to-upper,$(BOARD_SUPER_PARTITION_GROUPS)),$(BOARD_$(g)_PARTITION_LIST))
ifeq ($(BOARD_AVB_ENABLE),true)
ifndef BOARD_AVB_KEY_PATH
BOARD_AVB_ALGORITHM := SHA256_RSA4096
BOARD_AVB_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
endif
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --padding_size 4096
BOARD_AVB_MAKE_VBMETA_SYSTEM_IMAGE_ARGS += --padding_size 4096
BOARD_AVB_MAKE_VBMETA_VENDOR_IMAGE_ARGS += --padding_size 4096
$(foreach p,$(call to-upper,$(BOARD_AVB_VBMETA_CUSTOM_PARTITIONS)), \
  $(eval BOARD_AVB_MAKE_VBMETA_$(p)_IMAGE_ARGS += --padding_size 4096))
endif
"""


def extract_define(text, name):
    m = re.search(r"^define %s\n.*?^endef\n" % re.escape(name), text, re.M | re.S)
    if not m:
        sys.exit("define %s not found in core/Makefile" % name)
    return m.group(0)


def extract_misc_info_rule(text):
    """From 'INSTALLED_MISC_INFO_TARGET :=' to the end of its recipe."""
    lines = text.splitlines(keepends=True)
    start = next(i for i, l in enumerate(lines) if l.startswith("INSTALLED_MISC_INFO_TARGET :="))
    rule = next(i for i in range(start, len(lines)) if lines[i].startswith("$(INSTALLED_MISC_INFO_TARGET):"))
    end = rule + 1
    while end < len(lines):
        l = lines[end]
        if l.startswith("\t") or CONDITIONAL.match(l) or l.startswith("#") or not l.strip():
            if not l.strip() and end + 1 < len(lines) and not lines[end + 1].startswith("\t") \
                    and not CONDITIONAL.match(lines[end + 1]):
                break
            end += 1
            continue
        break
    return "".join(lines[start:end])


def main():
    makefile, top, device_dir, out_misc, out_vars = sys.argv[1:6]
    text = open(makefile).read()
    if os.path.basename(out_misc) != "misc_info.txt":
        sys.exit("the output must be named misc_info.txt")
    rel = os.path.relpath(device_dir, top)
    parts = [PRELUDE, "PRODUCT_OUT := %s\nTARGET_DEVICE_DIR := %s\n" % (
        os.path.dirname(os.path.abspath(out_misc)), rel)]
    for mk in ("device.mk", "BoardConfig.mk"):
        if os.path.exists(os.path.join(device_dir, mk)):
            parts.append("include %s/%s\n" % (rel, mk))
    parts.append(DERIVED % {"prebuilt": " ".join(PREBUILT)})
    parts += [extract_define(text, d) for d in DEFINES]
    parts.append(extract_misc_info_rule(text))
    parts.append("vars:\n" + "".join(
        "\t@echo '%s=$(BOARD_PREBUILT_%sIMAGE)' >> %s\n" % (p, p.upper(), os.path.abspath(out_vars))
        for p in PREBUILT) + "\t@echo 'board_info=$(TARGET_BOARD_INFO_FILE)' >> %s\n" % os.path.abspath(out_vars))
    with tempfile.NamedTemporaryFile("w", suffix="harmonia_misc_info.mk", delete=False) as f:
        f.write("".join(parts))
        gen = f.name
    try:
        for p in (out_misc, out_vars):
            if os.path.exists(p):
                os.unlink(p)
        target = os.path.abspath(out_misc)
        subprocess.run(["make", "-s", "--no-print-directory", "-r", "-C", top, "-f", gen,
                        target, "vars"], check=True)
    finally:
        os.unlink(gen)


if __name__ == "__main__":
    main()
