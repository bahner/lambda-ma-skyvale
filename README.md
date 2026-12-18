# skyvale

Skyvale is a small lambda-ma world: a public square with five citizens, public
notes, a work ledger, a task desk and a local question-answering oracle.

This repository is the spec-conformant replacement for the downloaded
`skyvale.orig.wasm` monolith. The original module is analysed in
[docs/original-wasm.md](docs/original-wasm.md); the original file is kept at
the repository root for comparison, and `zscheme/village.zscheme` is the
operator-side Skyvale room animation.

## Layout

```text
actors/skyvale-lib.ma       shared pure rules (tasks, sorting, oracle answers)
actors/skyvale-room.ma      /ma/skyvale/room/0.0.1 extends /ma/room/0.0.1
actors/skyvale-citizen.ma   /ma/skyvale/citizen/0.0.1 extends /ma/scheme/agent/0.0.1
actors/skyvale-oracle.ma    /ma/skyvale/oracle/0.0.1 extends /ma/scheme/state/0.0.1
kinds/*.yaml                derived kind definitions (behaviour CID placeholders)
skyvale.template.yaml       bootstrap template for the world
Makefile                    publishes behaviour and generates dist/skyvale.yaml
harness/                    Rust integration tests for the ma-scheme actors
docs/original-wasm.md       disassembly and ma-spec conformance analysis
```

The base lambda-ma actor library and scheme-actor host are read from the
sibling `lambda-ma` checkout (`LAMBDA_MA ?= ../lambda-ma`). Set `LAMBDA_MA` to
another path if the repositories are not siblings.

## Kinds and actors

The world uses ordinary lambda-ma kinds rather than one do-everything binary:

- `/ma/skyvale/room/0.0.1` — Skyvale square room. It extends
  `/ma/room/0.0.1` and keeps one authoritative `children` map. Citizens are
  child agents; visitors are bare-DID `h00man` children. `:say` requires
  visible presence, appends a public note prop, broadcasts the standard
  `[:event, :say, ctx, text]`, and replies with the public-square notice. The
  room ctx adds `notes` and `work-log` alongside the inherited room fields.
- `/ma/skyvale/citizen/0.0.1` — one movable free agent per citizen. Each has a
  `role` prop and answers `:ask` and `:task` directly. It also listens to room
  `:say` broadcasts: when a guest's say starts with the citizen's role, nick
  or name (case-insensitive, followed by whitespace or punctuation) and
  `upstream-url` is configured, it forwards the text to that upstream as
  `[:ask, <role>, <text>]` and speaks a plain-text answer back into its
  current room as `:say`.
- `/ma/skyvale/oracle/0.0.1` — a stateful service actor (not a spatial node)
  for `:ask`, `:question`, `:help`. It uses deterministic local rules; no
  hardcoded bare DID or external network dependency is required. The room
  receives its full DID-URL as the `oracle-url` init prop and relays
  `[:question, id, role, text]` to it, accepting `[:answer, id, text]` only
  from that configured DID-URL.

### Skyvale room commands

| Request | Reply |
| --- | --- |
| `:help`, `:app` | `[:ok, text]` |
| `:enter` | standard room entry: commits h00man child and replies `[:ok, ctx]` |
| `:leave` | standard room leave |
| `:say <text…>` | `[:ok, "Posted to the public square. Read with :look."]`; requires visible presence and non-empty text; broadcasts `[:event, :say, ctx, text]` |
| `:emote <text…>` | standard room emote broadcast `[:event, :emote, ctx, text]`; requires visible presence |
| `:look` | `[:ok, room-ctx]` with `children`, `exits`, `notes`, `work-log` |
| `:notes` | formatted note ledger text |
| `:work` | `[:ok, status-text]` from the work log |
| `:who` | `[:ok, "Kiri, Sol, Nell, Finn and Mira · N guest seats in use."]` |
| `:task sum <n…>` | `[:ok, "Finn · <sum>"]` |
| `:task count <w…>` | `[:ok, "Mira · N words, M characters"]` |
| `:task sort <w…>` | `[:ok, "Nell · <ASCII-sorted words>"]` |
| `:ask <citizen> <question…>` | With `oracle-url` configured: sends `[:question, id, citizen, text]` to it, stores the pending question in room state, and replies `[:ok, "<citizen> · question <id> queued."]`; the later `[:answer, id, text]` is forwarded to the asker as `[:answer, id, "<citizen> · <answer>"]`. Without it: immediate local `[:ok, "<citizen> · <answer>"]`. |
| `:solve <text…>` | As `:ask`, choosing the next citizen round-robin; replies or queues with the same form. |
| `:invite <did-url>` | sends `[:visit, <citizen>, <greeting>]` to the full DID-URL |
| `:visit <citizen> <text>` | welcome greeting |

Citizens answer `:help`, `:about`, `:ask <question>` and
`:task <sum|count|sort> <words…>`, and they react to a room `:say` that
starts with their name. The upstream reply is assumed to be a plain text
string from the configured `upstream-url` DID; an unanswered/empty reply or a
missing `upstream-url` is said into the room so it is visible while the
integration is new. The oracle answers `:ask <question>` and
`[:question, id, role, text] -> [:answer, id, answer]`, plus `:help`.

### Init props and room state

The bootstrap template seeds the presentation and service defaults at init
rather than in actor code:

- `app-text` — the `:app` reply text, including the optional external app URL.
- `oracle-url` — the full DID-URL of the question service
  (`<runtime>#oracle` by default); it must include a fragment so `ma-send!`
  targets are full DID-URLs.
- `upstream-url` (citizens) — optional full DID-URL of the AI gateway. When
  set, a citizen addressed at the start of a room `:say` forwards the text as
  `[:ask, <role>, <text>]` and turns a plain-text answer (or `:ok`/`:answer`
  term) from that DID into a room `:say`. Absent or invalid disables
  forwarding and says a visible error into the room.

Room-local state lives in entity props only: `notes`, `work-log`,
`solve-cursor`, `question-counter` and `pending-questions`.

## Build and test

The tests evaluate the ma-scheme actor layers against `ma-scheme-actor`
without requiring a running runtime:

```sh
make test
make check
```

Publishing the bootstrap needs a running Kubo/IPFS node and the sibling
`lambda-ma` checkout (including its built `scheme-actor/actor.wasm`):

```sh
make            # publishes behaviours and writes dist/skyvale.yaml
make show-cids
```

Generated `dist/` content and `harness/target/` are not meant to be committed.

## Differences from the original, on purpose

- The room's public notes and work log are persisted room props, not
  fixed-size static memory rings.
- `:look` returns the standard room ctx instead of formatted prose; `:notes`
  provides the prose ledger form.
- `:emote` is the standard room emote broadcast, not a public-note alias.
- `:ask`/`:solve` use a configured full-DID-URL oracle service prop seeded at
  init, with deterministic local rules as the fallback when no service is
  configured. Pending questions live in persisted room state rather than a
  static in-memory table, and no hardcoded bare-DID coordinator remains.
- The `:app` text (and its external website URL) is an init prop rather than
  a literal inside actor code; the URL is only prose and never called.
- `:say` no longer enforces the original 140-byte note limit; that limit
  belonged to the upstream web GUI, which this world does not interface.
- `:invite` takes an explicit full DID-URL rather than the literal string
  `skyvale`; no bare DID is ever a message target.
- Every publish carries the full DID-URL of the sending actor, and the room
  routes only by its own DID-URL through the runtime.
