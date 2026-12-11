//! haseen console (plan 275): an owner-only web console for one haseen
//! machine. `haseen-console` serves the page as an unprivileged user;
//! `haseen-console-helper` is the root half, and it does only what its fixed
//! verb table names.

pub mod audit;
pub mod client;
pub mod helper;
pub mod proto;
pub mod sys;
pub mod web;

/// haseen's version when built by tools/build-sidecar.sh, else the crate's.
pub const VERSION: &str = match option_env!("HASEEN_VERSION") {
    Some(v) => v,
    None => env!("CARGO_PKG_VERSION"),
};
