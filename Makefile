# Shortcuts for development. Recipes only use commands that work the same in
# cmd.exe and sh, because GNU Make on Windows can use either.

GEM := vagrant-wsl2.gem

# What `make smoke` creates its machine from. BOX wins over IMAGE, then DISTRO.
DISTRO ?= Debian
IMAGE ?=
BOX ?=

SMOKE_SOURCE = $(if $(BOX),-Box "$(BOX)",$(if $(IMAGE),-Image "$(IMAGE)",-Distro "$(DISTRO)"))

.DEFAULT_GOAL := help
.PHONY: help test build install uninstall smoke clean

help:
	@echo make test       - run the unit tests
	@echo make build      - build $(GEM)
	@echo make install    - build the gem and install it into Vagrant
	@echo make uninstall  - remove the plugin from Vagrant
	@echo make smoke      - test a real machine, Windows only: DISTRO=name, IMAGE=file or BOX=file
	@echo make clean      - delete built gems

test:
	rake test

build:
	gem build vagrant-wsl2.gemspec --strict --output $(GEM)

install: build
	vagrant plugin install ./$(GEM)

uninstall:
	vagrant plugin uninstall vagrant-wsl2

smoke:
	pwsh -NoProfile -File scripts/smoke.ps1 $(SMOKE_SOURCE)

clean:
	ruby -rfileutils -e "FileUtils.rm_f(Dir['*.gem'])"
