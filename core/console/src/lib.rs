//! haseen console (plan 275): an owner-only web console for one haseen
//! machine. `haseen-console` serves the page as an unprivileged user;
//! `haseen-console-helper` is the root half, and it does only what its fixed
//! verb table names.

pub mod audit;
pub mod b64;
pub mod cbor;
pub mod change;
pub mod client;
pub mod cpa;
pub mod doors;
pub mod drivetek_connect;
pub mod env;
pub mod firewall;
pub mod helper;
pub mod owner;
pub mod proto;
pub mod samba;
pub mod session;
pub mod ssh;
pub mod sys;
pub mod ui;
pub mod web;
pub mod webauthn;

/// haseen's version when built by tools/build-sidecar.sh, else the crate's.
pub const VERSION: &str = match option_env!("HASEEN_VERSION") {
    Some(v) => v,
    None => env!("CARGO_PKG_VERSION"),
};
