# Shortcuts for the vagrant commands. `make` lists them.

# Another image: make up IMAGE_URL=https://...
IMAGE_URL := https://dl.rockylinux.org/pub/rocky/9/images/x86_64/Rocky-9-WSL-Base.latest.x86_64.wsl

.DEFAULT_GOAL := help
.PHONY: help up halt reload provision ssh status test destroy image clean

help:
	@echo make image     - download custom.wsl, which make up does if it is missing
	@echo make up        - create or start the machine
	@echo make test      - open the web page, and run a command with vagrant ssh
	@echo make ssh       - open a shell in the machine
	@echo make provision - run the provisioner again
	@echo make reload    - restart the machine, with changes in the Vagrantfile
	@echo make status    - show whether the machine runs
	@echo make halt      - stop the machine
	@echo make destroy   - delete the machine, without asking
	@echo make clean     - delete the machine and custom.wsl

.DELETE_ON_ERROR:

up: custom.wsl

up halt reload provision ssh status:
	vagrant $@

destroy:
	vagrant destroy -f

test:
	curl --fail --silent --show-error http://localhost:8080
	vagrant ssh -c "uname -n"

image: custom.wsl

custom.wsl:
	curl --fail --location --output $@ "$(IMAGE_URL)"

clean: destroy
	powershell.exe -NoProfile -Command "Remove-Item custom.wsl -ErrorAction Ignore"
