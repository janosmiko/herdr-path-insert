.DEFAULT_GOAL := help

.PHONY: help test lint check hooks link

help: ## Show this help
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-10s %s\n", $$1, $$2}'

test: ## Run the bats tests
	bats test

lint: ## Run shellcheck on the scripts
	shellcheck bin/*.sh .githooks/pre-commit

check: lint test ## Run lint and tests

hooks: ## Use the repo git hooks (runs make check before each commit)
	git config core.hooksPath .githooks

link: ## Link this checkout into herdr
	herdr plugin link "$(CURDIR)"
