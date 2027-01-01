# Shortcuts for the vagrant commands. `make` lists them.

.DEFAULT_GOAL := help
.PHONY: help up halt reload provision ssh status test destroy

help:
	@echo make up        - create or start the machine
	@echo make test      - open the web page, and run a command with vagrant ssh
	@echo make ssh       - open a shell in the machine
	@echo make provision - run the provisioner again
	@echo make reload    - restart the machine, with changes in the Vagrantfile
	@echo make status    - show whether the machine runs
	@echo make halt      - stop the machine
	@echo make destroy   - delete the machine, without asking

up halt reload provision ssh status:
	vagrant $@

destroy:
	vagrant destroy -f

test:
	curl --fail --silent --show-error http://localhost:8080
	vagrant ssh -c "uname -n"
