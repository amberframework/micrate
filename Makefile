PREFIX=/usr/local
# The compiler and dependency tool to build with; override on the command
# line, for example `make build CRYSTAL=crystal`.
CRYSTAL ?= crystal-alpha
SHARDS ?= minecart
INSTALL_DIR=$(PREFIX)/bin
MICRATE_SYSTEM=$(INSTALL_DIR)/micrate

OUT_DIR=$(CURDIR)/bin
MICRATE=$(OUT_DIR)/micrate
MICRATE_SOURCES=$(shell find src/ -type f -name '*.cr')

all: build

build: lib $(MICRATE)

# The database drivers are development dependencies, and the command-line tool
# compiles in each driver it finds under lib/, so every locked dependency is
# installed. Phony, so an empty or stale lib/ never passes for an installed one.
.PHONY: lib
lib:
	@$(SHARDS) install --frozen --skip-postinstall --skip-executables --skip-ai-docs --skip-ai-assistant

$(MICRATE): $(MICRATE_SOURCES) | $(OUT_DIR)
	@echo "Building micrate in $@"
	@$(CRYSTAL) build -o $@ src/micrate-cli.cr -p --no-debug

$(OUT_DIR) $(INSTALL_DIR):
	 @mkdir -p $@

run:
	$(MICRATE)

install: build | $(INSTALL_DIR)
	@rm -f $(MICRATE_SYSTEM)
	@cp $(MICRATE) $(MICRATE_SYSTEM)

link: build | $(INSTALL_DIR)
	@echo "Symlinking $(MICRATE) to $(MICRATE_SYSTEM)"
	@ln -s $(MICRATE) $(MICRATE_SYSTEM)

force_link: build | $(INSTALL_DIR)
	@echo "Symlinking $(MICRATE) to $(MICRATE_SYSTEM)"
	@ln -sf $(MICRATE) $(MICRATE_SYSTEM)

clean:
	rm -rf $(MICRATE)

distclean:
	rm -rf $(MICRATE) .crystal .shards libs lib
