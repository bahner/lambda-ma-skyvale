# skyvale — Agent Notes

- This repository is a lambda-ma world profile; the base actor library and
  ma-scheme host live in the sibling `../lambda-ma` checkout (`LAMBDA_MA`).
- Keep Skyvale logic in the ma-scheme actor layers (`actors/`), not in a
  monolithic Wasm binary. The original `skyvale.orig.wasm` is reference
  material only.
- Use one authoritative `children` map per room. Never add parallel guest,
  seat, note or work collections: derive views from room children and store
  room-local props in entity state.
- Do not send to bare DIDs or hardcode runtime/service DIDs; use full
  DID-URLs supplied by the runtime/config/ctx.
- Run `make test` (or `make check`) after actor changes.
- British English for project-owned prose.
