# Shortcuts for development and releases. The development recipes only use
# commands that work the same in cmd.exe and sh, because GNU Make on Windows can
# use either. `make release` also needs bash, git and curl: on Windows, run it in
# MSYS2, or in PowerShell with the bash of WSL. The other release recipes need sh.

NAME := vagrant-wsl2
VERSION := $(shell ruby -r ./lib/$(NAME)/version -e "print VagrantPlugins::Wsl2::VERSION")
TAG := v$(VERSION)
GEM := pkg/$(NAME)-$(VERSION).gem
SOURCES := $(NAME).gemspec README.md LICENSE \
	$(wildcard lib/*.rb lib/*/*.rb lib/*/*/*.rb locales/*.yml)

# What the smoke tests create their machines from. BOX wins over IMAGE, then
# DISTRO. Only `make smoke` takes a BOX.
DISTRO ?= Debian
IMAGE ?=
BOX ?=

SMOKE_SOURCE = $(if $(BOX),-Box "$(BOX)",$(if $(IMAGE),-Image "$(IMAGE)",-Distro "$(DISTRO)"))
SMOKE_NO_BOX = $(if $(BOX),$(error BOX only works with `make smoke`, use IMAGE or DISTRO),$(SMOKE_SOURCE))

.DEFAULT_GOAL := help
.PHONY: help doctor test build install uninstall clean \
	smoke smoke-multi smoke-ports smoke-private smoke-all \
	check-release publish tag github-release release release-manual

help:
	@echo make doctor     - check the tools and setup on this computer
	@echo make test       - run the unit tests
	@echo make build      - build $(GEM)
	@echo make install    - build the gem and install it into Vagrant
	@echo make uninstall  - remove the plugin from Vagrant
	@echo make smoke      - test a real machine, Windows only: DISTRO=name, IMAGE=file or BOX=file
	@echo make smoke-multi   - the same with two machines in one project: DISTRO or IMAGE
	@echo make smoke-ports   - the same with two projects that both use port 80: DISTRO or IMAGE
	@echo make smoke-private - the same with machines on a private_network: DISTRO or IMAGE
	@echo make smoke-all     - all four smoke tests, until one fails: DISTRO or IMAGE
	@echo make clean      - delete the pkg folder
	@echo make check-release  - check that $(VERSION) can be released
	@echo make publish        - push $(GEM) to RubyGems
	@echo make tag            - create and push the $(TAG) tag
	@echo make github-release - create the $(TAG) GitHub release with the gem
	@echo make release        - check-release, test, tag: GitHub Actions publishes the tag
	@echo make release-manual - the same without GitHub Actions: publish, tag, github-release

doctor:
ifeq ($(OS),Windows_NT)
	@powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/doctor.ps1
else
	@sh scripts/doctor.sh
endif

test:
	rake test

build: $(GEM)

# Ruby drops the single quotes on Windows unless there is a space in the code
$(GEM): $(SOURCES)
	ruby -rfileutils -e "FileUtils.mkdir_p 'pkg'"
	gem build $(NAME).gemspec --strict --output $@

install: $(GEM)
	vagrant plugin install ./$(GEM)

uninstall:
	vagrant plugin uninstall $(NAME)

smoke:
	pwsh -NoProfile -File scripts/smoke.ps1 $(SMOKE_SOURCE)

smoke-multi smoke-ports smoke-private:
	pwsh -NoProfile -File scripts/$@.ps1 $(SMOKE_NO_BOX)

# One recipe, so that they run one at a time with `make -j` too
smoke-all:
	pwsh -NoProfile -File scripts/smoke.ps1 $(SMOKE_NO_BOX)
	pwsh -NoProfile -File scripts/smoke-multi.ps1 $(SMOKE_NO_BOX)
	pwsh -NoProfile -File scripts/smoke-ports.ps1 $(SMOKE_NO_BOX)
	pwsh -NoProfile -File scripts/smoke-private.ps1 $(SMOKE_NO_BOX)

clean:
	ruby -rfileutils -e "FileUtils.rm_rf 'pkg'"

# A release must come from a clean, pushed tree, and its version must not be on
# RubyGems or tagged yet: a pushed gem version can't be replaced, only yanked.
check-release:
	@bash scripts/check-release $(NAME) "$(VERSION)" $(TAG)

# gem push asks for an MFA code from your authenticator app
publish: $(GEM)
	gem push $(GEM)

tag:
	git tag -a $(TAG) -m "$(NAME) $(VERSION)"
	git push origin $(TAG)

github-release: $(GEM)
	gh release view $(TAG) >/dev/null 2>&1 || \
		gh release create $(TAG) $(GEM) --title $(TAG) --generate-notes --verify-tag

# The usual way: the tag starts .github/workflows/release.yml, which publishes
# to RubyGems and GitHub Releases
release: check-release test
	$(MAKE) tag

# The backup, for when GitHub Actions is down. If the workflow runs for the tag
# after all, it skips what is already published. If RubyGems is down, run
# `make tag github-release` now and `make publish` later.
release-manual: check-release test
	$(MAKE) publish
	$(MAKE) tag
	$(MAKE) github-release
