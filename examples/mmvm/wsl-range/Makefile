# Shortcuts for the vagrant commands. `make` lists them.

MACHINES := web01 web02 web03 lb
COMMANDS := up halt reload provision status

.DEFAULT_GOAL := help
.PHONY: help test destroy-all $(COMMANDS:%=%-all) \
	$(foreach machine,$(MACHINES),$(addsuffix -$(machine),$(COMMANDS) ssh destroy))

help:
	@echo make up-all        - create or start all machines
	@echo make test          - open the web pages, and run a command with vagrant ssh
	@echo make provision-all - run the provisioners again
	@echo make reload-all    - restart all, with changes in the Vagrantfile
	@echo make status-all    - show whether they run
	@echo make halt-all      - stop all
	@echo make destroy-all   - delete all, without asking
	@echo For one machine, use its name: make up-web01, make ssh-lb

$(COMMANDS:%=%-all): %-all:
	vagrant $*

destroy-all:
	vagrant destroy -f

$(MACHINES:%=up-%): up-%:
	vagrant up $*

$(MACHINES:%=halt-%): halt-%:
	vagrant halt $*

$(MACHINES:%=reload-%): reload-%:
	vagrant reload $*

$(MACHINES:%=provision-%): provision-%:
	vagrant provision $*

$(MACHINES:%=status-%): status-%:
	vagrant status $*

$(MACHINES:%=ssh-%): ssh-%:
	vagrant ssh $*

$(MACHINES:%=destroy-%): destroy-%:
	vagrant destroy -f $*

test:
	vagrant ssh lb -c "cat /etc/web-urls" | curl --fail --silent --show-error --config -
	vagrant ssh web01 -c "uname -n"
	vagrant ssh web02 -c "uname -n"
	vagrant ssh web03 -c "uname -n"
	vagrant ssh lb -c "uname -n"
