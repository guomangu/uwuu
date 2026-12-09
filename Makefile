.PHONY: help install start stop status logs test inventory

help:
	@printf '%s\n' \
	  'install   Install Fedora prerequisites and project dependencies' \
	  'start     Start the local E2EE development profile' \
	  'stop      Stop local services without uninstalling them' \
	  'status    Show local service status' \
	  'logs      Follow local service logs' \
	  'test      Run the bounded project validation suite' \
	  'inventory Generate the local workspace inventory'

install:
	./install.sh

start:
	./start.sh

stop:
	./stop.sh

status:
	./start.sh status

logs:
	./start.sh logs

test:
	./start.sh test

inventory:
	python3 scripts/generate_workspace_inventory.py
