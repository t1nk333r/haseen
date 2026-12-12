//! Passkeys (WebAuthn Level 3), the narrow part the console needs (plan 275,
//! part 2): ES256 (ECDSA P-256 with SHA-256) only, attestation not checked,
//! user verification required. webauthn-rs links OpenSSL, which the static
//! musl release cannot carry; this module verifies with RustCrypto's `p256`
//! and parses only what the two ceremonies send.
//!
//! What a ceremony proves, step by step (WebAuthn §7.1 and §7.2):
//! - clientDataJSON names the ceremony, carries our challenge, and was made
//!   by a page on exactly our origin (scheme, host and port), not in a frame;
//! - the authenticator data was made for our relying party id (its SHA-256),
//!   with the user present and verified (a PIN, a fingerprint, a face);
//! - at sign-in, the signature over authenticatorData ‖ SHA-256(clientData)
//!   verifies with the key stored at enrollment, and the signature counter,
//!   where the authenticator keeps one, went up.
//!
//! Attestation is not checked: the console does not care which make of
//! authenticator the owner uses, and "none" is what it asks for.

use crate::{b64, cbor};
use p256::ecdsa::signature::Verifier;
use p256::ecdsa::{Signature, VerifyingKey};
use serde_json::Value;
use sha2::{Digest, Sha256};

/// COSE algorithm -7: ECDSA with SHA-256 on P-256.
pub const ES256: i64 = -7;

const FLAG_UP: u8 = 0x01;
const FLAG_UV: u8 = 0x04;
const FLAG_BE: u8 = 0x08;
const FLAG_BS: u8 = 0x10;
const FLAG_AT: u8 = 0x40;
const FLAG_ED: u8 = 0x80;

/// The longest credential id WebAuthn allows (§5.8.3 / §6.5.1).
pub const MAX_CREDENTIAL_ID: usize = 1023;

/// What a verification is checked against.
#[derive(Debug, Clone)]
pub struct Expect<'a> {
    pub challenge: &'a [u8],
    /// The page's origin exactly: `http://localhost:8743`.
    pub origin: &'a str,
    pub rp_id: &'a str,
}

/// A passkey made at enrollment.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewCredential {
    pub id: Vec<u8>,
    /// SEC1 uncompressed: 0x04 ‖ x ‖ y, 65 bytes.
    pub public_key: Vec<u8>,
    pub counter: u32,
    /// The authenticator may sync this passkey (iCloud, Google, a manager).
    pub backup_eligible: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Error(pub String);

fn err<T>(why: impl Into<String>) -> Result<T, Error> {
    Err(Error(why.into()))
}

fn sha256(data: &[u8]) -> [u8; 32] {
    Sha256::digest(data).into()
}

/// Equal without leaking where the first difference is.
pub fn ct_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// Steps 5–12 of both ceremonies: the client data's type, challenge and
/// origin. `ceremony` is `webauthn.create` or `webauthn.get`.
fn check_client_data(client_data: &[u8], ceremony: &str, want: &Expect) -> Result<(), Error> {
    let cd: Value =
        serde_json::from_slice(client_data).map_err(|_| Error("client data is not JSON".into()))?;
    if cd["type"] != ceremony {
        return err(format!("client data is not a {ceremony} ceremony"));
    }
    let challenge = cd["challenge"]
        .as_str()
        .and_then(b64::decode)
        .ok_or_else(|| Error("client data has no challenge".into()))?;
    if !ct_eq(&challenge, want.challenge) {
        return err("the challenge is not this console's");
    }
    if cd["origin"] != want.origin {
        return err(format!(
            "made for another origin ({}), not {}",
            crate::proto::printable(cd["origin"].as_str().unwrap_or("none")),
            want.origin
        ));
    }
    // A page that framed the console could otherwise ask for a passkey on
    // its behalf; the console's own pages are never framed.
    if cd["crossOrigin"] == true || !cd["topOrigin"].is_null() {
        return err("made inside a frame");
    }
    Ok(())
}

/// The fixed head of authenticator data: rpIdHash, flags, counter.
struct AuthData<'a> {
    flags: u8,
    counter: u32,
    rest: &'a [u8],
}

fn parse_auth_data<'a>(data: &'a [u8], want: &Expect) -> Result<AuthData<'a>, Error> {
    if data.len() < 37 {
        return err("authenticator data too short");
    }
    if !ct_eq(&data[..32], &sha256(want.rp_id.as_bytes())) {
        return err(format!("made for another site, not {}", want.rp_id));
    }
    let flags = data[32];
    if flags & FLAG_UP == 0 {
        return err("the user was not present");
    }
    if flags & FLAG_UV == 0 {
        return err("the user was not verified (no PIN, fingerprint or face)");
    }
    // Backup state without backup eligibility is invalid (§6.1.3).
    if flags & FLAG_BS != 0 && flags & FLAG_BE == 0 {
        return err("invalid backup flags");
    }
    Ok(AuthData {
        flags,
        counter: u32::from_be_bytes(data[33..37].try_into().unwrap()),
        rest: &data[37..],
    })
}

/// The COSE_Key of an ES256 credential, as SEC1 uncompressed bytes. Every
/// other key type and algorithm is refused.
fn es256_key(key: &cbor::Value) -> Result<Vec<u8>, Error> {
    let int = |k| key.get_int(k).and_then(cbor::Value::as_int);
    if int(1) != Some(2) {
        return err("the passkey is not an elliptic-curve key");
    }
    if int(3) != Some(ES256.into()) {
        return err("the passkey does not use ES256");
    }
    if int(-1) != Some(1) {
        return err("the passkey is not on P-256");
    }
    let x = key.get_int(-2).and_then(cbor::Value::as_bytes);
    let y = key.get_int(-3).and_then(cbor::Value::as_bytes);
    let (Some(x), Some(y)) = (x, y) else {
        return err("the passkey's point is missing");
    };
    if x.len() != 32 || y.len() != 32 {
        return err("the passkey's point has the wrong size");
    }
    let mut sec1 = Vec::with_capacity(65);
    sec1.push(0x04);
    sec1.extend_from_slice(x);
    sec1.extend_from_slice(y);
    // On the curve, not the identity.
    VerifyingKey::from_sec1_bytes(&sec1)
        .map_err(|_| Error("the passkey's point is not on P-256".into()))?;
    Ok(sec1)
}

/// Verifies a registration (§7.1) and returns the new passkey.
pub fn verify_registration(
    client_data: &[u8],
    attestation_object: &[u8],
    want: &Expect,
) -> Result<NewCredential, Error> {
    check_client_data(client_data, "webauthn.create", want)?;
    let att = cbor::decode(attestation_object)
        .map_err(|e| Error(format!("attestation object: {}", e.0)))?;
    if att.get_text("fmt").and_then(cbor::Value::as_text).is_none() {
        return err("attestation object has no format");
    }
    let auth = att
        .get_text("authData")
        .and_then(cbor::Value::as_bytes)
        .ok_or_else(|| Error("attestation object has no authenticator data".into()))?;
    let ad = parse_auth_data(auth, want)?;
    if ad.flags & FLAG_AT == 0 {
        return err("no credential in the authenticator data");
    }
    let rest = ad.rest;
    // aaguid (16), then the id's length (2), the id, the key.
    if rest.len() < 18 {
        return err("credential data too short");
    }
    let id_len = u16::from_be_bytes([rest[16], rest[17]]) as usize;
    if id_len == 0 || id_len > MAX_CREDENTIAL_ID || rest.len() < 18 + id_len {
        return err("credential id has a bad length");
    }
    let id = rest[18..18 + id_len].to_vec();
    let (key, used) = cbor::decode_prefix(&rest[18 + id_len..])
        .map_err(|e| Error(format!("credential key: {}", e.0)))?;
    let after = &rest[18 + id_len + used..];
    // Only extensions may follow the key, and only when the flag says so.
    if ad.flags & FLAG_ED == 0 && !after.is_empty() {
        return err("bytes after the credential key");
    }
    if ad.flags & FLAG_ED != 0 {
        cbor::decode(after).map_err(|e| Error(format!("extensions: {}", e.0)))?;
    }
    Ok(NewCredential {
        id,
        public_key: es256_key(&key)?,
        counter: ad.counter,
        backup_eligible: ad.flags & FLAG_BE != 0,
    })
}

/// Parses an ASN.1 DER ECDSA-Sig-Value: SEQUENCE { INTEGER r, INTEGER s },
/// strictly (short lengths, minimal integers, nothing after it).
fn parse_der_signature(der: &[u8]) -> Result<Signature, Error> {
    fn integer(input: &[u8]) -> Option<(&[u8], &[u8])> {
        let (&tag, input) = input.split_first()?;
        let (&len, input) = input.split_first()?;
        let len = len as usize;
        if tag != 0x02 || len == 0 || len > 33 || input.len() < len {
            return None;
        }
        let (value, rest) = input.split_at(len);
        // Minimal: no leading zero unless the next byte's top bit is set,
        // and never negative.
        if value[0] & 0x80 != 0 || (len > 1 && value[0] == 0 && value[1] & 0x80 == 0) {
            return None;
        }
        let value = if len == 33 {
            if value[0] != 0 {
                return None;
            }
            &value[1..]
        } else {
            value
        };
        Some((value, rest))
    }
    fn scalar(v: &[u8]) -> [u8; 32] {
        let mut out = [0u8; 32];
        out[32 - v.len()..].copy_from_slice(v);
        out
    }
    let bad = || Error("the signature is not DER".into());
    let [0x30, len, body @ ..] = der else {
        return Err(bad());
    };
    if *len as usize != body.len() || *len >= 0x80 {
        return Err(bad());
    }
    let (r, rest) = integer(body).ok_or_else(bad)?;
    let (s, rest) = integer(rest).ok_or_else(bad)?;
    if !rest.is_empty() {
        return Err(bad());
    }
    let sig = Signature::from_scalars(scalar(r), scalar(s)).map_err(|_| bad())?;
    // Both (r, s) and (r, n - s) are valid ECDSA; take the low one so the
    // check does not depend on which the authenticator made.
    Ok(sig.normalize_s())
}

/// Verifies a sign-in (§7.2) with the stored key and counter, and returns
/// the authenticator's new counter.
pub fn verify_assertion(
    client_data: &[u8],
    authenticator_data: &[u8],
    signature: &[u8],
    public_key: &[u8],
    stored_counter: u32,
    want: &Expect,
) -> Result<u32, Error> {
    check_client_data(client_data, "webauthn.get", want)?;
    let ad = parse_auth_data(authenticator_data, want)?;
    let key = VerifyingKey::from_sec1_bytes(public_key)
        .map_err(|_| Error("the stored passkey is damaged".into()))?;
    let sig = parse_der_signature(signature)?;
    let mut signed = Vec::with_capacity(authenticator_data.len() + 32);
    signed.extend_from_slice(authenticator_data);
    signed.extend_from_slice(&sha256(client_data));
    key.verify(&signed, &sig)
        .map_err(|_| Error("the signature does not verify".into()))?;
    // A counter that stays at zero means the authenticator keeps none
    // (synced passkeys); one that does not go up means a copy (§6.1.1).
    if (ad.counter != 0 || stored_counter != 0) && ad.counter <= stored_counter {
        return err("the passkey's counter went back: it may have been copied");
    }
    Ok(ad.counter)
}

#[cfg(test)]
pub mod testkit {
    //! A software authenticator for tests: it makes the exact bytes a
    //! browser and a passkey would.
    use super::*;
    use p256::ecdsa::signature::Signer;
    use p256::ecdsa::SigningKey;

    pub struct Authenticator {
        pub key: SigningKey,
        pub id: Vec<u8>,
        pub counter: u32,
        pub flags: u8,
    }

    impl Authenticator {
        pub fn new(seed: u8) -> Authenticator {
            Authenticator {
                key: SigningKey::from_slice(&[seed.max(1); 32]).unwrap(),
                id: vec![seed; 16],
                counter: 0,
                flags: FLAG_UP | FLAG_UV,
            }
        }

        pub fn public_key(&self) -> Vec<u8> {
            self.key
                .verifying_key()
                .to_sec1_point(false)
                .as_bytes()
                .to_vec()
        }

        pub fn client_data(ceremony: &str, challenge: &[u8], origin: &str) -> Vec<u8> {
            serde_json::json!({
                "type": ceremony,
                "challenge": b64::encode(challenge),
                "origin": origin,
                "crossOrigin": false,
            })
            .to_string()
            .into_bytes()
        }

        fn head(&self, rp_id: &str, flags: u8) -> Vec<u8> {
            let mut d = sha256(rp_id.as_bytes()).to_vec();
            d.push(flags);
            d.extend_from_slice(&self.counter.to_be_bytes());
            d
        }

        pub fn cose_key(&self) -> Vec<u8> {
            let pk = self.public_key();
            let mut k = vec![0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20];
            k.extend_from_slice(&pk[1..33]);
            k.extend_from_slice(&[0x22, 0x58, 0x20]);
            k.extend_from_slice(&pk[33..]);
            k
        }

        /// The attestationObject a "none" attestation returns.
        pub fn attestation(&self, rp_id: &str) -> Vec<u8> {
            let mut auth = self.head(rp_id, self.flags | FLAG_AT);
            auth.extend_from_slice(&[0u8; 16]);
            auth.extend_from_slice(&(self.id.len() as u16).to_be_bytes());
            auth.extend_from_slice(&self.id);
            auth.extend_from_slice(&self.cose_key());
            let mut att = vec![0xa3];
            att.extend_from_slice(&[0x63, b'f', b'm', b't', 0x64, b'n', b'o', b'n', b'e']);
            att.extend_from_slice(&[0x67, b'a', b't', b't', b'S', b't', b'm', b't', 0xa0]);
            att.extend_from_slice(&[0x68, b'a', b'u', b't', b'h', b'D', b'a', b't', b'a']);
            att.push(0x59);
            att.extend_from_slice(&(auth.len() as u16).to_be_bytes());
            att.extend_from_slice(&auth);
            att
        }

        /// (authenticatorData, DER signature) for a sign-in.
        pub fn assert(&self, rp_id: &str, client_data: &[u8]) -> (Vec<u8>, Vec<u8>) {
            let auth = self.head(rp_id, self.flags);
            let mut signed = auth.clone();
            signed.extend_from_slice(&sha256(client_data));
            let sig: Signature = self.key.sign(&signed);
            (auth, der(&sig))
        }
    }

    pub fn der(sig: &Signature) -> Vec<u8> {
        fn int(v: &[u8]) -> Vec<u8> {
            let mut v: Vec<u8> = v.iter().copied().skip_while(|&b| b == 0).collect();
            if v.is_empty() || v[0] & 0x80 != 0 {
                v.insert(0, 0);
            }
            let mut out = vec![0x02, v.len() as u8];
            out.extend(v);
            out
        }
        let (r, s) = sig.split_bytes();
        let body = [int(&r), int(&s)].concat();
        let mut out = vec![0x30, body.len() as u8];
        out.extend(body);
        out
    }
}

#[cfg(test)]
mod tests {
    use super::testkit::*;
    use super::*;

    const ORIGIN: &str = "http://localhost:8743";
    const RP: &str = "localhost";

    fn want(challenge: &[u8]) -> Expect<'_> {
        Expect {
            challenge,
            origin: ORIGIN,
            rp_id: RP,
        }
    }

    #[test]
    fn registers_and_signs_in() {
        let mut a = Authenticator::new(7);
        let ch = [1u8; 32];
        let cd = Authenticator::client_data("webauthn.create", &ch, ORIGIN);
        let cred = verify_registration(&cd, &a.attestation(RP), &want(&ch)).unwrap();
        assert_eq!(cred.id, a.id);
        assert_eq!(cred.public_key, a.public_key());
        let ch2 = [2u8; 32];
        let cd2 = Authenticator::client_data("webauthn.get", &ch2, ORIGIN);
        let (ad, sig) = a.assert(RP, &cd2);
        assert_eq!(
            verify_assertion(&cd2, &ad, &sig, &cred.public_key, 0, &want(&ch2)),
            Ok(0)
        );
        // A counter that moves must keep moving up.
        a.counter = 5;
        let (ad, sig) = a.assert(RP, &cd2);
        assert_eq!(
            verify_assertion(&cd2, &ad, &sig, &cred.public_key, 4, &want(&ch2)),
            Ok(5)
        );
        assert!(verify_assertion(&cd2, &ad, &sig, &cred.public_key, 5, &want(&ch2)).is_err());
    }

    #[test]
    fn refuses_the_wrong_challenge_origin_site_or_ceremony() {
        let a = Authenticator::new(3);
        let ch = [9u8; 32];
        let att = a.attestation(RP);
        for (cd, why) in [
            (
                Authenticator::client_data("webauthn.create", &[8u8; 32], ORIGIN),
                "challenge",
            ),
            (
                Authenticator::client_data("webauthn.create", &ch, "http://localhost:8744"),
                "origin",
            ),
            (
                Authenticator::client_data("webauthn.create", &ch, "http://evil.example"),
                "origin",
            ),
            (
                Authenticator::client_data("webauthn.get", &ch, ORIGIN),
                "ceremony",
            ),
        ] {
            assert!(verify_registration(&cd, &att, &want(&ch)).is_err(), "{why}");
        }
        let cd = Authenticator::client_data("webauthn.create", &ch, ORIGIN);
        assert!(verify_registration(&cd, &a.attestation("evil.example"), &want(&ch)).is_err());
        let framed = serde_json::json!({
            "type": "webauthn.create", "challenge": b64::encode(&ch),
            "origin": ORIGIN, "crossOrigin": true,
        })
        .to_string();
        assert!(verify_registration(framed.as_bytes(), &att, &want(&ch)).is_err());
    }

    #[test]
    fn requires_presence_and_verification() {
        let ch = [4u8; 32];
        let cd = Authenticator::client_data("webauthn.create", &ch, ORIGIN);
        for flags in [FLAG_UP, FLAG_UV, 0] {
            let mut a = Authenticator::new(4);
            a.flags = flags;
            assert!(
                verify_registration(&cd, &a.attestation(RP), &want(&ch)).is_err(),
                "{flags:#x}"
            );
        }
    }

    #[test]
    fn refuses_another_key_or_a_forged_signature() {
        let a = Authenticator::new(5);
        let other = Authenticator::new(6);
        let ch = [5u8; 32];
        let cd = Authenticator::client_data("webauthn.get", &ch, ORIGIN);
        let (ad, sig) = a.assert(RP, &cd);
        assert!(verify_assertion(&cd, &ad, &sig, &other.public_key(), 0, &want(&ch)).is_err());
        let mut tampered = ad.clone();
        tampered[36] ^= 1;
        assert!(verify_assertion(&cd, &tampered, &sig, &a.public_key(), 0, &want(&ch)).is_err());
        let mut bad_sig = sig.clone();
        let last = bad_sig.len() - 1;
        bad_sig[last] ^= 1;
        assert!(verify_assertion(&cd, &ad, &bad_sig, &a.public_key(), 0, &want(&ch)).is_err());
    }

    #[test]
    fn accepts_a_high_s_signature_and_strict_der_only() {
        let a = Authenticator::new(8);
        let ch = [6u8; 32];
        let cd = Authenticator::client_data("webauthn.get", &ch, ORIGIN);
        let (ad, sig) = a.assert(RP, &cd);
        let parsed = parse_der_signature(&sig).unwrap();
        // The same signature with s replaced by n - s.
        let (r, s) = parsed.split_bytes();
        let high = Signature::from_scalars(r, s).unwrap();
        let flipped = {
            let neg = -*high.s();
            Signature::from_scalars(r, neg.to_bytes()).unwrap()
        };
        let high_der = der(&flipped);
        assert_eq!(
            verify_assertion(&cd, &ad, &high_der, &a.public_key(), 0, &want(&ch)),
            Ok(0)
        );
        for bad in [
            vec![],
            vec![0x30, 0x00],
            vec![0x31, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01],
            vec![0x30, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01, 0x00],
            vec![0x30, 0x07, 0x02, 0x02, 0x00, 0x01, 0x02, 0x01, 0x01],
            vec![0x30, 0x06, 0x02, 0x01, 0x81, 0x02, 0x01, 0x01],
        ] {
            assert!(parse_der_signature(&bad).is_err(), "{bad:02x?}");
        }
    }

    #[test]
    fn refuses_other_key_types() {
        let a = Authenticator::new(2);
        let mut key = a.cose_key();
        key[4] = 0x38; // alg -25 (ECDH), not -7
        key.insert(5, 0x18);
        assert!(es256_key(&cbor::decode(&key).unwrap()).is_err());
        let rsa = cbor::decode(&[0xa2, 0x01, 0x03, 0x03, 0x39, 0x01, 0x00]).unwrap();
        assert!(es256_key(&rsa).is_err());
        let mut off_curve = a.cose_key();
        let n = off_curve.len();
        off_curve[n - 1] ^= 1;
        assert!(es256_key(&cbor::decode(&off_curve).unwrap()).is_err());
    }
}
