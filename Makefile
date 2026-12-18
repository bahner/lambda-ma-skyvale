IPFS ?= ipfs
MA ?= ma
LAMBDA_MA ?= ../lambda-ma
OUT ?= dist/skyvale.yaml
CID_DIR ?= dist/cids
BEHAVIOUR_DIR ?= dist/behaviours

SCHEME_ACTOR_DIR ?= $(LAMBDA_MA)/scheme-actor
SCHEME_ACTOR_WASM := $(SCHEME_ACTOR_DIR)/actor.wasm
SCHEME_STDLIB := $(SCHEME_ACTOR_DIR)/stdlib.ma
SCHEME_ACTOR_LIB := $(SCHEME_ACTOR_DIR)/actor.ma
SCHEME_STATE := $(SCHEME_ACTOR_DIR)/state.ma
SCHEME_NODE := $(SCHEME_ACTOR_DIR)/node.ma

BASE_ACTORS := root room passage agent thing container trigger faucet
BASE_ACTOR_CID_FILES := $(BASE_ACTORS:%=$(CID_DIR)/%.cid)
BASE_KIND_FILES := \
	$(LAMBDA_MA)/kinds/ma-scheme-actor.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-state.yaml \
	$(LAMBDA_MA)/kinds/ma-node.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-root.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-room.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-passage.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-agent.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-thing.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-container.yaml \
	$(LAMBDA_MA)/kinds/ma-scheme-trigger.yaml \
	$(LAMBDA_MA)/kinds/ma-faucet.yaml \
	$(LAMBDA_MA)/kinds/ma-scheduler.yaml
SKYVALE_KIND_FILES := \
	kinds/skyvale-room.yaml \
	kinds/skyvale-citizen.yaml \
	kinds/skyvale-oracle.yaml
BOOTSTRAP_KIND_FILES := $(BASE_KIND_FILES) $(SKYVALE_KIND_FILES)

SCHEME_ACTOR_CID_FILE := $(CID_DIR)/scheme-actor.cid
SCHEME_STDLIB_CID_FILE := $(CID_DIR)/scheme-stdlib.cid
SCHEME_ACTOR_LIB_CID_FILE := $(CID_DIR)/scheme-actor-lib.cid
SCHEME_STATE_CID_FILE := $(CID_DIR)/scheme-state.cid
SCHEME_NODE_CID_FILE := $(CID_DIR)/node.cid
SKYVALE_ROOM_CID_FILE := $(CID_DIR)/skyvale-room.cid
SKYVALE_CITIZEN_CID_FILE := $(CID_DIR)/skyvale-citizen.cid
SKYVALE_ORACLE_CID_FILE := $(CID_DIR)/skyvale-oracle.cid
SKYVALE_CID_FILES := $(SKYVALE_ROOM_CID_FILE) $(SKYVALE_CITIZEN_CID_FILE) $(SKYVALE_ORACLE_CID_FILE)
KINDS_CID_FILE := $(CID_DIR)/kinds.cid

.PHONY: all publish kinds-cid check test clean show-cids FORCE

all: $(OUT)

test:
	cargo test --manifest-path harness/Cargo.toml

check: test
	@test -f "$(LAMBDA_MA)/scheme-actor/actor.wasm" || \
		(echo "missing $(LAMBDA_MA)/scheme-actor/actor.wasm; build lambda-ma's scheme-actor first" >&2; exit 1)
	@echo "checks passed"

publish: $(SCHEME_ACTOR_CID_FILE) $(SCHEME_STDLIB_CID_FILE) $(SCHEME_ACTOR_LIB_CID_FILE) \
	$(SCHEME_STATE_CID_FILE) $(SCHEME_NODE_CID_FILE) $(BASE_ACTOR_CID_FILES) $(SKYVALE_CID_FILES) \
	$(KINDS_CID_FILE)

show-cids: publish
	@for f in $(CID_DIR)/*.cid; do printf '%s: %s\n' "$$(basename "$$f" .cid)" "$$(cat "$$f")"; done

$(CID_DIR):
	mkdir -p "$@"

$(BEHAVIOUR_DIR):
	mkdir -p "$@"

$(SCHEME_ACTOR_WASM):
	$(MAKE) -C "$(SCHEME_ACTOR_DIR)" actor.wasm

$(SCHEME_ACTOR_CID_FILE): $(SCHEME_ACTOR_WASM) | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(SCHEME_STDLIB_CID_FILE): $(SCHEME_STDLIB) | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(SCHEME_ACTOR_LIB_CID_FILE): $(SCHEME_STDLIB) $(SCHEME_ACTOR_LIB) | $(CID_DIR)
	tmp=$$(mktemp); \
		cat "$(SCHEME_STDLIB)" "$(SCHEME_ACTOR_LIB)" > "$$tmp"; \
		$(IPFS) add --quieter "$$tmp" > "$@"; \
		rm -f "$$tmp"
	test -s "$@"

$(SCHEME_STATE_CID_FILE): $(SCHEME_STATE) | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(SCHEME_NODE_CID_FILE): $(SCHEME_NODE) | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(CID_DIR)/%.cid: $(LAMBDA_MA)/actors/%.ma | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(BEHAVIOUR_DIR)/skyvale-room.ma: actors/skyvale-lib.ma actors/skyvale-room.ma | $(BEHAVIOUR_DIR)
	cat $(filter actors/%,$^) > "$@"

$(BEHAVIOUR_DIR)/skyvale-citizen.ma: actors/skyvale-lib.ma actors/skyvale-citizen.ma | $(BEHAVIOUR_DIR)
	cat $(filter actors/%,$^) > "$@"

$(BEHAVIOUR_DIR)/skyvale-oracle.ma: actors/skyvale-lib.ma actors/skyvale-oracle.ma | $(BEHAVIOUR_DIR)
	cat $(filter actors/%,$^) > "$@"

$(SKYVALE_ROOM_CID_FILE): $(BEHAVIOUR_DIR)/skyvale-room.ma | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(SKYVALE_CITIZEN_CID_FILE): $(BEHAVIOUR_DIR)/skyvale-citizen.ma | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(SKYVALE_ORACLE_CID_FILE): $(BEHAVIOUR_DIR)/skyvale-oracle.ma | $(CID_DIR)
	$(IPFS) add --quieter "$<" > "$@"
	test -s "$@"

$(OUT): skyvale.template.yaml Makefile $(BOOTSTRAP_KIND_FILES) $(SCHEME_ACTOR_CID_FILE) \
	$(SCHEME_STDLIB_CID_FILE) $(SCHEME_ACTOR_LIB_CID_FILE) $(SCHEME_STATE_CID_FILE) \
	$(SCHEME_NODE_CID_FILE) $(BASE_ACTOR_CID_FILES) $(SKYVALE_CID_FILES)
	mkdir -p "$(dir $@)"
	kind_defs=$$(mktemp); \
	for kind_file in $(BOOTSTRAP_KIND_FILES); do \
	  awk 'BEGIN { seen = 0 } /^protocol:[[:space:]]*/ { protocol = $$0; sub(/^protocol:[[:space:]]*/, "", protocol); print "    " protocol ":"; seen = 1; next } seen { if ($$0 == "") print ""; else print "      " $$0 }' "$$kind_file" >> "$$kind_defs"; \
	  printf '\n' >> "$$kind_defs"; \
	done; \
	scheme_actor_cid=$$(cat "$(SCHEME_ACTOR_CID_FILE)"); \
	scheme_stdlib_cid=$$(cat "$(SCHEME_STDLIB_CID_FILE)"); \
	scheme_actor_lib_cid=$$(cat "$(SCHEME_ACTOR_LIB_CID_FILE)"); \
	scheme_state_cid=$$(cat "$(SCHEME_STATE_CID_FILE)"); \
	node_cid=$$(cat "$(SCHEME_NODE_CID_FILE)"); \
	root_cid=$$(cat "$(CID_DIR)/root.cid"); \
	room_cid=$$(cat "$(CID_DIR)/room.cid"); \
	passage_cid=$$(cat "$(CID_DIR)/passage.cid"); \
	agent_cid=$$(cat "$(CID_DIR)/agent.cid"); \
	thing_cid=$$(cat "$(CID_DIR)/thing.cid"); \
	container_cid=$$(cat "$(CID_DIR)/container.cid"); \
	trigger_cid=$$(cat "$(CID_DIR)/trigger.cid"); \
	faucet_cid=$$(cat "$(CID_DIR)/faucet.cid"); \
	skyvale_room_cid=$$(cat "$(SKYVALE_ROOM_CID_FILE)"); \
	skyvale_citizen_cid=$$(cat "$(SKYVALE_CITIZEN_CID_FILE)"); \
	skyvale_oracle_cid=$$(cat "$(SKYVALE_ORACLE_CID_FILE)"); \
	sed \
	  -e '1s|.*|# Generated Skyvale bootstrap.|' \
	  -e '2s|.*|# Do not edit this file by hand; edit skyvale.template.yaml,|' \
	  -e '3s|.*|# Makefile, kinds/*.yaml, or actors/*.ma, then run `make`.|' \
	  "$<" | sed -e "/__KIND_DEFINITIONS__/r $$kind_defs" -e "/__KIND_DEFINITIONS__/d" | sed \
	  -e "s|__SCHEME_ACTOR_CID__|$$scheme_actor_cid|g" \
	  -e "s|__SCHEME_STDLIB_CID__|$$scheme_stdlib_cid|g" \
	  -e "s|__SCHEME_ACTOR_LIB_CID__|$$scheme_actor_lib_cid|g" \
	  -e "s|__SCHEME_STATE_CID__|$$scheme_state_cid|g" \
	  -e "s|__NODE_CID__|$$node_cid|g" \
	  -e "s|__ROOT_BEHAVIOUR_CID__|$$root_cid|g" \
	  -e "s|__ROOM_BEHAVIOUR_CID__|$$room_cid|g" \
	  -e "s|__PASSAGE_BEHAVIOUR_CID__|$$passage_cid|g" \
	  -e "s|__AGENT_BEHAVIOUR_CID__|$$agent_cid|g" \
	  -e "s|__THING_BEHAVIOUR_CID__|$$thing_cid|g" \
	  -e "s|__CONTAINER_BEHAVIOUR_CID__|$$container_cid|g" \
	  -e "s|__TRIGGER_BEHAVIOUR_CID__|$$trigger_cid|g" \
	  -e "s|__FAUCET_BEHAVIOUR_CID__|$$faucet_cid|g" \
	  -e "s|__SKYVALE_ROOM_BEHAVIOUR_CID__|$$skyvale_room_cid|g" \
	  -e "s|__SKYVALE_CITIZEN_BEHAVIOUR_CID__|$$skyvale_citizen_cid|g" \
	  -e "s|__SKYVALE_ORACLE_BEHAVIOUR_CID__|$$skyvale_oracle_cid|g" \
	  > "$@"; \
	rm -f "$$kind_defs"
	@if grep -q '__[A-Z0-9_]*__' "$@"; then \
	  echo "unresolved placeholder in $@" >&2; grep '__[A-Z0-9_]*__' "$@" >&2; exit 1; \
	fi

$(KINDS_CID_FILE): $(OUT) | $(CID_DIR)
	tmp="$@.tmp"; \
	$(MA) --gen-kinds-cid "$(OUT)" | awk '/^bafy/ { cid = $$0 } END { if (cid == "") exit 1; print cid }' > "$$tmp"; \
	test -s "$$tmp"; \
	mv "$$tmp" "$@"

kinds-cid: FORCE $(OUT) | $(CID_DIR)
	@tmp="$(KINDS_CID_FILE).tmp"; \
	$(MA) --gen-kinds-cid "$(OUT)" | awk '/^bafy/ { cid = $$0 } END { if (cid == "") exit 1; print cid }' > "$$tmp"; \
	test -s "$$tmp"; \
	mv "$$tmp" "$(KINDS_CID_FILE)"; \
	printf '%s\n' "$$(cat "$(KINDS_CID_FILE)")"

clean:
	rm -rf dist harness/target

FORCE:
