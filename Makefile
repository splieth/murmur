# Managed by splieth/repo-manager, don't edit. Repo-specific settings go in project.mk.
#
# Every repo has the same targets. Each one runs the command in the variable of
# the same name (SETUP, LINT, TEST, BUILD, SMOKE, E2E, DEPLOY). Defaults come
# from the language detected below. project.mk can set any of them, and an
# empty value turns the step off, so CI skips it.
#
#   make lint test                local checks
#   make deploy STAGE=prod        deploy to a stage
#   make smoke STAGE=prod         smoke tests against that stage (default: local)

STAGE ?= local
SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c

-include project.mk

ifneq ($(wildcard go.mod),)
  DEFAULT_SETUP = go mod download
  DEFAULT_LINT = go vet ./... && test -z "$$(gofmt -l .)"
  DEFAULT_TEST = go test ./...
  DEFAULT_BUILD = go build ./...
else ifneq ($(wildcard Cargo.toml),)
  DEFAULT_LINT = cargo fmt --check && cargo clippy --all-targets -- -D warnings
  DEFAULT_TEST = cargo test
  DEFAULT_BUILD = cargo build --release
else ifneq ($(wildcard pyproject.toml),)
  DEFAULT_SETUP = uv sync
  DEFAULT_LINT = uvx ruff check . && uvx ruff format --check .
  DEFAULT_TEST = $(if $(wildcard tests test),uv run pytest)
else ifneq ($(wildcard package.json),)
  DEFAULT_SETUP = $(if $(wildcard package-lock.json),npm ci,npm install)
  DEFAULT_LINT = npm run --if-present lint
  DEFAULT_TEST = npm run --if-present test
  DEFAULT_BUILD = npm run --if-present build
else ifneq ($(wildcard Gemfile),)
  DEFAULT_SETUP = bundle install
  DEFAULT_TEST = $(if $(wildcard Rakefile),bundle exec rake)
else ifneq ($(wildcard gradlew),)
  DEFAULT_TEST = ./gradlew check
  DEFAULT_BUILD = ./gradlew assemble
else ifneq ($(wildcard pom.xml),)
  DEFAULT_TEST = mvn -B verify
endif

STEPS := setup lint test build smoke e2e deploy
VAR_setup := SETUP
VAR_lint := LINT
VAR_test := TEST
VAR_build := BUILD
VAR_smoke := SMOKE
VAR_e2e := E2E
VAR_deploy := DEPLOY

# Make has built-in variables like LINT, so a value only counts when a makefile
# or the command line set it. Otherwise the language default applies.
is_set = $(filter file command override,$(firstword $(origin $(1))))
step_cmd = $(strip $(if $(call is_set,$(VAR_$(1))),$($(VAR_$(1))),$(DEFAULT_$(VAR_$(1)))))

.PHONY: help steps $(STEPS)

help:
	@echo "Targets: $(STEPS)"
	@echo "Configured here: $(foreach s,$(STEPS),$(if $(call step_cmd,$(s)),$(s)))"

# CI reads this to decide which steps to run.
steps:
	@echo $(foreach s,$(STEPS),$(if $(call step_cmd,$(s)),$(s)))

$(filter-out deploy,$(STEPS)):
	$(or $(call step_cmd,$@),@echo "$@: not configured")

deploy:
	@if [ "$(STAGE)" = local ]; then echo "usage: make deploy STAGE=<stage>"; exit 1; fi
	$(or $(call step_cmd,$@),@echo "$@: not configured")
