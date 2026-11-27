VERILATOR ?= verilator
.PHONY: check lint
check:
	sha256sum --check --quiet MANIFEST.sha256
	sha256sum --check --quiet asic.sha256
	python3 scripts/check_sources.py
lint: check
	python3 scripts/check_constraints.py
	env -u VERILATOR_ROOT $(VERILATOR) --lint-only -Wall -Wno-TIMESCALEMOD lint_waivers.vlt --top-module SCPUFrameDesign -f asic.f
