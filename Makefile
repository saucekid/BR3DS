#---------------------------------------------------------------------------------
# BR3DS: native New 3DS port of Buckshot Roulette (bring your own game files).
#
# Build from devkitPro MSYS2 so DEVKITARM is set:
#   C:\devkitPro\msys2\usr\bin\bash.exe -lc "cd /c/Projects/3ds/BR && make assets && make && make cia"
#   make dev=1   -> build with the developer menu and test hooks (BR3DS_DEV)
#---------------------------------------------------------------------------------
.SUFFIXES:
MAKEFLAGS += -j$(shell nproc 2>/dev/null || echo 4)

ifeq ($(strip $(DEVKITARM)),)
$(error "Please set DEVKITARM in your environment. export DEVKITARM=<path to>devkitARM")
endif

TOPDIR ?= $(CURDIR)
include $(DEVKITARM)/3ds_rules

dev		?=	1
TARGET		:=	br3ds
BUILD		:=	obj
SOURCES		:=	src src/engine src/gfx src/audio src/game src/ui src/platform src/dev
DATA		:=	data
INCLUDES	:=	src
GRAPHICS	:=	gfx
ROMFS		:=	$(if $(wildcard $(CURDIR)/romfs/scenes/main.bsc),romfs,)

GAME_DIR	?=	Game Files
PYTHON		?=	tools/.venv/Scripts/python.exe
GODOT		?=	/c/Users/$(notdir $(HOME))/AppData/Local/Programs/godot/Godot_v4.1.4-stable_win64_console.exe

APP_TITLE		:=	Buckshot Roulette
APP_DESCRIPTION	:=	Buckshot Roulette
APP_AUTHOR		:=	br3ds

MAKEROM	?=	/c/Users/$(notdir $(HOME))/AppData/Local/Programs/makerom/makerom.exe
BANNERTOOL	?=	/c/Users/$(notdir $(HOME))/AppData/Local/Programs/bannertool/bannertool.exe
RSF		:=	meta/br3ds.rsf

ARCH	:=	-march=armv6k -mtune=mpcore -mfloat-abi=hard -mtp=soft
CFLAGS	:=	-g -Wall -O2 -mword-relocations -ffunction-sections -fdata-sections $(ARCH)
CFLAGS	+=	$(INCLUDE) -D__3DS__ $(if $(filter 1,$(dev)),-DBR3DS_DEV=1,)
CXXFLAGS	:= $(CFLAGS) -fno-rtti -fno-exceptions -std=gnu++20 -Wno-psabi
ASFLAGS	:=	-g $(ARCH)
LDFLAGS	=	-specs=3dsx.specs -g $(ARCH) -Wl,-Map,$(notdir $*.map) -Wl,--gc-sections

LIBS	:= -lcitro2d -lcitro3d -lvorbisidec -logg -lctru -lm
LIBDIRS	:= $(CTRULIB) $(PORTLIBS)

ifneq ($(BUILD),$(notdir $(CURDIR)))

export OUTPUT	:=	$(CURDIR)/$(TARGET)
export TOPDIR	:=	$(CURDIR)
export VPATH	:=	$(foreach dir,$(SOURCES),$(CURDIR)/$(dir)) $(foreach dir,$(DATA),$(CURDIR)/$(dir))
export DEPSDIR	:=	$(CURDIR)/$(BUILD)

CFILES		:=	$(foreach dir,$(SOURCES),$(notdir $(wildcard $(dir)/*.c)))
CPPFILES	:=	$(foreach dir,$(SOURCES),$(notdir $(wildcard $(dir)/*.cpp)))
PICAFILES	:=	$(foreach dir,$(SOURCES),$(notdir $(wildcard $(dir)/*.v.pica)))
BINFILES	:=	$(foreach dir,$(DATA),$(notdir $(wildcard $(dir)/*.*)))

export LD	:=	$(CXX)
export OFILES_SOURCES 	:=	$(CPPFILES:.cpp=.o) $(CFILES:.c=.o)
export OFILES_BIN	:=	$(addsuffix .o,$(BINFILES)) $(PICAFILES:.v.pica=.shbin.o)
export OFILES := $(OFILES_BIN) $(OFILES_SOURCES)
export HFILES	:=	$(PICAFILES:.v.pica=_shbin.h) $(addsuffix .h,$(subst .,_,$(BINFILES)))
export INCLUDE	:=	$(foreach dir,$(INCLUDES),-I$(CURDIR)/$(dir)) $(foreach dir,$(LIBDIRS),-I$(dir)/include) -I$(CURDIR)/$(BUILD)
export LIBPATHS	:=	$(foreach dir,$(LIBDIRS),-L$(dir)/lib)
export _3DSXDEPS	:=	$(OUTPUT).smdh
export APP_ICON		:=	$(if $(wildcard $(TOPDIR)/build/meta/icon.png),$(TOPDIR)/build/meta/icon.png,$(CTRULIB)/default_icon.png)
export _3DSXFLAGS	+=	--smdh=$(CURDIR)/$(TARGET).smdh
ifneq ($(ROMFS),)
	export _3DSXFLAGS += --romfs=$(CURDIR)/$(ROMFS)
endif

.PHONY: all clean cia assets dump pack host test banner

all: $(BUILD) $(DEPSDIR)
	@$(MAKE) --no-print-directory -C $(BUILD) -f $(CURDIR)/Makefile

cia: all
	@echo building $(TARGET).cia
	@"$(MAKEROM)" -f cia -o $(TARGET).cia -elf $(TARGET).elf -rsf $(RSF) \
		-icon $(TARGET).smdh $(if $(wildcard build/meta/banner.bnr),-banner build/meta/banner.bnr,) -exefslogo -target t \
		-DAPP_TITLE="BR3DS" -DAPP_PRODUCT_CODE=CTR-H-BRDS -DAPP_UNIQUE_ID=0xB7D53

# 1) copy the user's Godot project to build/gproj (never touch the original), 2) dump scenes headless,
# 3) pack to romfs/. See docs/formats.md.
dump:
	@bash tools/dump.sh "$(GAME_DIR)" "$(GODOT)"
pack:
	@rm -rf romfs/scenes
	@"$(PYTHON)" -I tools/pack.py build/dump/scenes "$(GAME_DIR)" romfs main menu heaven shell "shell ejection_player" \
		item_adrenaline "item_beer can" "item_burner phone" item_cigarettes "item_expired medicine" \
		item_handcuffs item_handsaw item_inverter "item_magnifying glass"
assets: dump pack banner

# HOME Menu icon and banner from the user's own game (tools/make_banner.py, into the git-ignored build/meta): the
# desktop icon, and a 3D banner (the title logo behind, the shotgun hovering in front) converted to CGFX with pycgfx.
# pycgfx and a Python with gltflib are taken from the HM port beside this one unless given.
PYCGFX		?=	../HM/local/pycgfx/main.py
CGFX_PYTHON	?=	../HM/tools/.venv/Scripts/python.exe
banner:
	@"$(PYTHON)" -I tools/make_banner.py build/dump/scenes "$(GAME_DIR)" build/meta
	@if [ ! -x "$(BANNERTOOL)" ]; then echo "bannertool not found: CIA builds without a banner"; \
	elif [ "$(BANNER3D)" = "0" ]; then \
		"$(BANNERTOOL)" makebanner -i build/meta/banner.png -a build/meta/banner.wav -o build/meta/banner.bnr && \
		echo "banner: 2D (BANNER3D=0)"; \
	elif [ -f "$(PYCGFX)" ] && [ -f "$(CGFX_PYTHON)" ]; then \
		(cd $(dir $(PYCGFX)) && "$(abspath $(CGFX_PYTHON))" "$(CURDIR)/tools/banner_cgfx.py" "$(CURDIR)/build/meta/banner.gltf" \
			"$(CURDIR)/build/meta/banner.cgfx") && \
		"$(BANNERTOOL)" makebanner -ci build/meta/banner.cgfx -a build/meta/banner.wav -o build/meta/banner.bnr && \
		echo "banner: 3D (flat logo, racking shotgun; BANNER3D=0 for the 2D one)"; \
	else "$(BANNERTOOL)" makebanner -i build/meta/banner.png -a build/meta/banner.wav -o build/meta/banner.bnr; fi

# Host (PC) tests for the game rules, built with MSVC (tools/host_build.cmd). Usage: make test [only=name]
test:
	@cmd.exe //c "tools\\host_build.cmd build\\host\\test_rules.exe tests\\host\\test_rules.cpp src\\game\\rules.cpp src\\game\\dealer_ai.cpp" >/dev/null
	@./build/host/test_rules.exe $(only)

$(BUILD):
	@mkdir -p $@

clean:
	@echo clean ...
	@rm -fr $(BUILD) $(TARGET).3dsx $(TARGET).cia $(OUTPUT).smdh $(TARGET).elf

else

$(OUTPUT).3dsx	:	$(OUTPUT).elf $(_3DSXDEPS)
$(OFILES_SOURCES) : $(HFILES)
$(OUTPUT).elf	:	$(OFILES)

%.bin.o	%_bin.h :	%.bin
	@echo $(notdir $<)
	@$(bin2o)

.PRECIOUS	:	%.shbin
%.shbin.o %_shbin.h : %.shbin
	$(SILENTMSG) $(notdir $<)
	$(bin2o)

-include $(DEPSDIR)/*.d

endif
