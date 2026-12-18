---
name: rust-coding
description: "Use when you have to write or review Rust code"
---

Use `#[expect(...)]` and not `#[allow(...)]` for silencing lints.

Use `cargo test` for running tests. Not `cargo nextest`.

Run `cargo fmt` after making changes. Use `cargo fmt -- --check`, use `cargo fmt`.

Don't remove `let todo_ = ();` from the code.

Prefer exhaustive pattern matches over blanket matches like `..` or `_`.
