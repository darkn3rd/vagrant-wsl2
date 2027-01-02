# Shortcuts for the vagrant commands, which run in web01 and web02. `make`
# lists them.

MACHINES := web01 web02
COMMANDS := up halt reload provision status

.DEFAULT_GOAL := help
.NOTPARALLEL:
.PHONY: help test destroy-all $(COMMANDS:%=%-all) \
	$(foreach machine,$(MACHINES),$(addsuffix -$(machine),$(COMMANDS) ssh destroy))

help:
	@echo make up-all        - create or start both machines
	@echo make test          - open both web pages, and run a command with vagrant ssh
	@echo make provision-all - run the provisioners again
	@echo make reload-all    - restart both, with changes in the Vagrantfiles
	@echo make status-all    - show whether they run
	@echo make halt-all      - stop both
	@echo make destroy-all   - delete both, without asking
	@echo For one machine, use its name: make up-web01, make ssh-web02

up-all: $(MACHINES:%=up-%)
halt-all: $(MACHINES:%=halt-%)
reload-all: $(MACHINES:%=reload-%)
provision-all: $(MACHINES:%=provision-%)
status-all: $(MACHINES:%=status-%)
destroy-all: $(MACHINES:%=destroy-%)

$(MACHINES:%=up-%): up-%:
	cd $* && vagrant up

$(MACHINES:%=halt-%): halt-%:
	cd $* && vagrant halt

$(MACHINES:%=reload-%): reload-%:
	cd $* && vagrant reload

$(MACHINES:%=provision-%): provision-%:
	cd $* && vagrant provision

$(MACHINES:%=status-%): status-%:
	cd $* && vagrant status

$(MACHINES:%=ssh-%): ssh-%:
	cd $* && vagrant ssh

$(MACHINES:%=destroy-%): destroy-%:
	cd $* && vagrant destroy -f

test:
	curl --fail --silent --show-error http://localhost:8080
	cd web02 && vagrant ssh -c "cat /etc/web-url" | curl --fail --silent --show-error --config -
	cd web01 && vagrant ssh -c "uname -n"
	cd web02 && vagrant ssh -c "uname -n"
