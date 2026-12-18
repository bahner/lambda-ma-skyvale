# Analysis of `skyvale.orig.wasm`

This note records what the downloaded monolithic Wasm module does, how it is
structured, and why it is not a conforming ma-spec actor. The original file is
kept alongside this repository for reference.

## File and binary shape

`skyvale.orig.wasm` is 89,219 bytes. It is an Extism-style guest module compiled
from Rust (`src/lib.rs`, rustc `/rustc/20ddd01716a87c0fcf06ae4752d85a4abc15bcdf`
and a Windows `stable-x86_64-pc-windows-msvc` sysroot in the embedded panic
paths). The name section is stripped; only two function names remain, as
exports.

`wasm-objdump -x skyvale.orig.wasm` reports:

| Section | Contents |
| --- | --- |
| Types | 24 function types |
| Imports | 6 |
| Functions | 189 (functions 0–5 are imports, 6–194 defined) |
| Table | 1 funcref table, 38 entries |
| Memory | 1 memory, initial 17 pages (1 MiB + 64 KiB) |
| Globals | 1 mutable i32 stack pointer, initialised to 1048576 |
| Exports | `memory`, `on_message` (func 60), `on_signal` (func 70) |
| Data | 2 segments: 8,728 bytes at `0x100000`, 460 bytes at `0x102218` |
| Code | 189 functions; `on_message` is 3,786 bytes, `on_signal` is 4 bytes |

Imports:

```text
extism:host/env.alloc         (i64) -> i64
extism:host/env.store_u8      (i64, i32) -> nil
extism:host/env.input_length  () -> i64
extism:host/env.input_load_u8 (i64) -> i32
extism:host/user.ma_send      (i64) -> i64
extism:host/user.ma_reply     (i64) -> i64
```

Notably there is **no** `ma_set_state`, `ma_get_config_key`, `ma_create_entity`,
`ma_end`, signing or any other host function. The kind is stateless from the
runtime's point of view, and it never reads the plugin config map (so it does
not know its own DID or the runtime DID). `on_signal` immediately returns 0.

## Decompiled structure

`wasm2wat skyvale.orig.wasm` produces 35,693 lines of WAT;
`wasm-decompile` produces 11,206 lines of pseudo-C with synthetic `f_*` names.

The module contains a hand-written CBOR encoder/decoder rather than a generic
serde-style value type: the data segment contains precomputed CBOR byte
templates with placeholders and literal map key fragments (`from`, `id`, `to`,
`content_type`, `application/vnd.ma.term`, `content`, `parent`, `kind`,
`protocol`, `/ma/agent/0.0.1`, `rev`, `h00man`, …). The core paths are:

1. `on_message` reads the Extism input buffer through `input_length` and
   `input_load_u8`, decodes the `CastInput` map, checks `from` starts with
   `did:ma:`, checks `content_type` is `application/vnd.ma.term`, decodes the
   content term from the `content` bytes, and calls the main dispatcher
   (`f_ob` in the wasm-decompile listing).
2. `f_ob` dispatches on the content atom/array verb. It handles both the
   Skyvale room command surface and the `:answer` callback from a hardcoded
   coordinator DID.
3. Replies and sends are assembled into CBOR maps by hand (`f_ba` builds the
   envelope and calls `ma_reply` or `ma_send`; `f_ha`/`f_ie`/`f_ga` are format
   and reply helpers).
4. All mutable state lives in linear-memory BSS/static globals: guest seats,
   public notes, work log lines (fixed 16-entry ring), pending questions,
   question/role counters. None of it is persisted and all of it disappears on
   reload.

The embedded text strings identify the feature set:

- citizens: `Kiri`, `Sol`, `Nell`, `Finn`, `Mira`
- room and commands: `:help`, `:app`, `:look`, `:work`, `:who`, `:say`,
  `:emote`, `:task`, `:ask`, `:solve`, `:leave`, `:enter`, `:invite`, `:visit`
- AI relay: `:public`, `:question`, `:question:direct`, `:direct`, `:answer`,
  `:save`, `Claude`, `Codex`, `Support`, `Inbox`, `problem`, `question`,
  `replied`, `unavailable`
- user-facing texts: welcome/help, `Try sum, count or sort, up to 48 words or
  integers.`, `Public notes must contain 1 to 140 bytes.`, `Your seat
  expired…`, `Posted to the public square…`, `Start your village and take a
  citizen for a walk! … https://skyvale-square.job-nestor.workers.dev/visit`

## Observed protocol behaviour

The following was confirmed by instantiating the module with the Extism
kernel and feeding CBOR `CastInput` messages.

### Routing and identity

- The module routes on the `to` DID-URL's fragment: it accepts any DID-URL
  whose fragment is exactly `#skyvale` (verified with `did:ma:other#skyvale`).
  It ignores the DID base entirely, so it does not check that it is the
  addressed actor.
- It hardcodes `did:ma:k51qzi5uqu5dhy1aclk54lck8jqs13uj0g8zzvu01ofeg9ngi4t1ao4pi25kln`
  as the target for public-note and question messages and as the only accepted
  sender for `:answer`.
- `:enter` to that bare DID (no `#skyvale` fragment) returns
  `[:error, "usage: [:enter, context map]"]`; `:enter` to a bare DID is not the
  standard root `[:entrance, room]` reply.
- A sender is considered valid if `ms.g. from` starts with `did:ma:`. There is
  no full-DID-URL rule, no `#` validation, and no configured self/root/runtime
  identity.

### Commands and replies

| Request | Observed behaviour |
| --- | --- |
| `:help` | `[:ok, "Welcome to Skyvale! …"]` |
| `:app` | `[:ok, "Start your village … https://…/visit"]` |
| `:enter` | Adds a guest seat in memory, synthesises a presence ctx, replies `[:ok, "entered"]` |
| `:leave` | Removes the caller seat, broadcasts `:leave`, replies `[:ok, "You left the square."]` |
| `:say <text…>` / `:emote <text…>` | Requires an active seat and 1–140 bytes; sends a personal `[:say, ctx, text]` to the caller, sends `[:public, from, text]` to the hardcoded bare DID, replies `[:ok, "Posted to the public square. Read with :look."]`. `:emote` is an alias of `:say`. |
| `:look` | `[:ok, "Skyvale · public square. Recent public notes (untrusted):\n…"]` (a formatted string, not a room ctx map) |
| `:work` | `[:ok, "Work in the square · only roles and progress are shared.\n…"]` |
| `:who` | `[:ok, "Kiri, Sol, Nell, Finn and Mira · N guest seats in use."]` |
| `:task sum <n…>` | `[:ok, "Finn · <sum>"]`, appends `Finn · sum · completed a guest task` to work log |
| `:task count <w…>` | `[:ok, "Mira · N words, M characters"]` (M includes spaces) |
| `:task sort <w…>` | `[:ok, "Nell · <ASCII-sorted words>"]` |
| invalid/empty task | `[:ok, "Try sum, count or sort, up to 48 words or integers."]` |
| `:ask <citizen> <question…>` | Sends `[":question", "<counter>-<msgid>", <citizen-or-role>, <text>]` to the hardcoded bare DID; no immediate reply |
| `:solve <text…>` | Same `:question` send, choosing a citizen role round-robin from a counter |
| `:answer <id> <text>` from hardcoded bare DID | Resolves the pending question and replies to the original asker's stored msg ref with `[:ok, "<role> · <text>"]` |
| `:invite <arg>` | When `<arg>` is literally `skyvale`, allocates a visitor seat and sends `[":visit", <role>, "Hello from Skyvale! What is your room working on?"]` to the sender |
| `:visit <role> <text>` | Replies `[:ok, "Welcome! We are helping guests in the square. Ask us a question."]` |

The synthesised presence ctx is not a room-child h00man record:

```cbor
{
  "actor": "did:ma:test#alice",
  "did": "did:ma:test",
  "parent": "did:ma:k51…25kln#skyvale",
  "kind": "agent",
  "protocol": "/ma/agent/0.0.1",
  "name": "did:ma:test#alice",
  "nick": "did:ma:test#alice",
  "description": "",
  "rev": 1
}
```

## Why it does not follow ma-spec

The module is one `/ma/agent/0.0.1`-labelled Wasm binary that implements a room,
presence, agents, a work/trigger ledger, a task desk and an AI relay in one
place. Concrete conformance problems:

1. **One monolithic kind.** It claims `kind: "agent"` and
   `protocol: "/ma/agent/0.0.1"` while acting as a room, a trigger/service and
   a room client. The ma-lambda-ma kinds profile assigns room presence and
   room state to `/ma/room/0.0.1`, movable inhabitants to `/ma/agent/0.0.1`,
   and sensors/rules to `/ma/trigger/0.0.1`. It uses none of the kind
   protocols for its actual responsibilities.
2. **No node tree or room authority.** There is no `children` map, no
   `:parent`/`:child` handshake, no `:here` cascade, no `:parent?`/`:children?`
   verbs and no room ctx. Guests live in a private in-memory seat table; the
   presence records it invents are never children of a room and are not
   addressed as full actor DID-URLs.
3. **Stateless kind with stateful behaviour.** The kind imports no
   `ma_set_state` and its `on_signal` is a no-op, yet notes, guest seats,
   pending questions, work log and counters live only in static linear
   memory. A reload silently loses the room's public square state.
4. **Hardcoded and bare-DID addressing.** It hardcodes one DID for the remote
   coordinator and sends messages to it with `ma_send`. Actor-visible targets
   are supposed to be full DID-URLs; bare fragments are never valid targets,
   and the runtime supplies sender authority (`from`) rather than the plugin
   choosing a destination from a literal. It also accepts only that literal
   sender for `:answer` instead of a configured service reference in the room
   or runtime ctx.
5. **Fragment-only routing.** Accepting any DID-URL whose fragment is
   `#skyvale` means another runtime or spoofed base DID can address the
   module, and the module has no config-derived `self` check. `to` must name
   this actor's full DID-URL.
6. **Non-standard presentation and event surface.** Room replies use ad-hoc
   strings (`[:ok, "entered"]`, `:look` returns formatted prose) instead of the
   room ctx and standard `:look`/`:who?`/`:occupants?`/`:children?` queries;
   broadcasts are `[:say, ctx, text]`/`[:arrive]`/`[:leave]` terms rather than
   the `[:event, …]` envelope; `:emote` is silently aliased to `:say` and
   writes a public note; `:say` also requires a bespoke "seat" test.
7. **Question-answer coupling.** `:ask`/`:solve` store an in-memory pending
   table and later reply to an earlier message using a stored `msg` ref. That
   is private protocol state with no persistence or ownership, and the room
   cannot do anything useful if the loaded module changes between ask and
   answer.
8. **No ownership or authority model.** There is no owner, claim, prop,
   recovery secret or node-level admission rule. Anyone who writes to a
   `#skyvale` fragment can act as a guest, and a crafted `:answer` from the
   literal coordinator DID can resolve any pending question.

## External relay and website

The module has two unrelated external references:

- The hardcoded bare DID above is an external MA actor/service. `:ask` and
  `:solve` relay `[:question, id, role, text]` to it, and only `:answer` from
  that literal DID is accepted. The answers for roles such as `Support`,
  `Inbox`, `Claude` and `Codex` are produced outside the Wasm module; the
  module only forwards the role name and question text. The same DID appears
  as `sv-clock` in `zscheme/village.zscheme`, so the author's deployed actor
  is shared between clock traffic and the question relay.
- `https://skyvale-square.job-nestor.workers.dev/visit` is only text in the
  `:app` reply. `#village` is a client-side fragment of that separate web app
  and does not occur in the module at all. The module has no WASI or network
  imports and cannot call the website.

## How this repository replaces it

The new world keeps the idea but splits it into ordinary lambda-ma kinds and
actors:

| Original responsibility | Replacement |
| --- | --- |
| Guest seats, room occupancy, notes, work log, room commands | One `/ma/skyvale/room/0.0.1` actor extending `/ma/room/0.0.1`; it uses the inherited single authoritative `children` map, standard h00man presence, standard room `:look` ctx, `:who?`, `:leave`, `:say`/`:emote` event broadcasts, and stores notes/work log as persistent state props published in its room ctx. |
| Kiri, Sol, Nell, Finn, Mira | Five `/ma/skyvale/citizen/0.0.1` agents extending `/ma/scheme/agent/0.0.1`, each an ordinary room child with a `role` prop and direct `:ask`/`:task` verbs. |
| AI relay / question answering | `/ma/skyvale/oracle/0.0.1`, a stateful service actor extending `/ma/scheme/state/0.0.1`, addressable by its own full DID-URL. The room gets that DID-URL as the `oracle-url` init prop, relays `[:question, id, role, text]` to it and only accepts `[:answer, id, text]` from the configured DID-URL; deterministic local rules remain as a fallback. No hardcoded bare DID or bare-DID send remains. |
| Fixed list of citizens and work status | Room reads its citizen children from the inherited `children` map and exposes work log in its room ctx; no separate seat/work collections. |

The old `zscheme/village.zscheme` file is unrelated client-side operator room
presentation (the animated Skyvale village); it remains source material for
the operator animation, not part of the actor implementation.

The external app URL is seeded as the room's `app-text` init prop rather than
baked into actor code; it is presentation text only.

The detailed actor and bootstrap surface is documented in [../README.md](../README.md).
