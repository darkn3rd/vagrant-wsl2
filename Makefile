# Shortcuts for development and releases. The development recipes only use
# commands that work the same in cmd.exe and sh, because GNU Make on Windows can
# use either. The release ones need bash and curl: run them on macOS or Linux.

NAME := vagrant-wsl2
VERSION := $(shell ruby -r ./lib/$(NAME)/version -e "print VagrantPlugins::Wsl2::VERSION")
TAG := v$(VERSION)
GEM := pkg/$(NAME)-$(VERSION).gem
SOURCES := $(NAME).gemspec README.md LICENSE \
	$(wildcard lib/*.rb lib/*/*.rb lib/*/*/*.rb locales/*.yml)

# What `make smoke` creates its machine from. BOX wins over IMAGE, then DISTRO.
DISTRO ?= Debian
IMAGE ?=
BOX ?=

SMOKE_SOURCE = $(if $(BOX),-Box "$(BOX)",$(if $(IMAGE),-Image "$(IMAGE)",-Distro "$(DISTRO)"))

.DEFAULT_GOAL := help
.PHONY: help doctor test build install uninstall smoke clean \
	check-release publish tag github-release release release-manual

help:
	@echo make doctor     - check the tools and setup on this computer
	@echo make test       - run the unit tests
	@echo make build      - build $(GEM)
	@echo make install    - build the gem and install it into Vagrant
	@echo make uninstall  - remove the plugin from Vagrant
	@echo make smoke      - test a real machine, Windows only: DISTRO=name, IMAGE=file or BOX=file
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

clean:
	ruby -rfileutils -e "FileUtils.rm_rf 'pkg'"

# A release must come from a clean, pushed tree, and its version must not be on
# RubyGems or tagged yet: a pushed gem version can't be replaced, only yanked.
check-release:
	@scripts/check-release $(NAME) "$(VERSION)" $(TAG)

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
