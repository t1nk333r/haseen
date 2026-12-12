//! The little CBOR (RFC 8949) WebAuthn needs: an attestation object and a
//! COSE public key. A strict, bounded decoder for definite-length items only:
//! integers, byte and text strings, arrays, maps, booleans and null. Floats,
//! tags and indefinite lengths are refused; nothing WebAuthn sends the console
//! uses them. The input comes from a browser before anyone signed in, so every
//! length is checked against what is left and nesting is capped.

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Value {
    /// Major types 0 and 1 together: -2^64 .. 2^64-1.
    Int(i128),
    Bytes(Vec<u8>),
    Text(String),
    Array(Vec<Value>),
    Map(Vec<(Value, Value)>),
    Bool(bool),
    Null,
}

impl Value {
    /// The value under an integer key of a map.
    pub fn get_int(&self, key: i128) -> Option<&Value> {
        self.get(&Value::Int(key))
    }

    /// The value under a text key of a map.
    pub fn get_text(&self, key: &str) -> Option<&Value> {
        self.get(&Value::Text(key.to_string()))
    }

    fn get(&self, key: &Value) -> Option<&Value> {
        match self {
            Value::Map(entries) => entries.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    pub fn as_bytes(&self) -> Option<&[u8]> {
        match self {
            Value::Bytes(b) => Some(b),
            _ => None,
        }
    }

    pub fn as_int(&self) -> Option<i128> {
        match self {
            Value::Int(i) => Some(*i),
            _ => None,
        }
    }

    pub fn as_text(&self) -> Option<&str> {
        match self {
            Value::Text(t) => Some(t),
            _ => None,
        }
    }
}

/// Nesting deeper than this is refused: an attestation object is three deep.
const MAX_DEPTH: usize = 8;
/// More items in one array or map than this is refused.
const MAX_ITEMS: u64 = 256;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Error(pub &'static str);

/// Decodes the one item at the start of `input` and returns it with the
/// number of bytes it took. Bytes after it are the caller's (authenticator
/// data puts extensions after the public key).
pub fn decode_prefix(input: &[u8]) -> Result<(Value, usize), Error> {
    let mut r = Reader { input, pos: 0 };
    let v = r.item(0)?;
    Ok((v, r.pos))
}

/// Decodes exactly one item: trailing bytes are refused.
pub fn decode(input: &[u8]) -> Result<Value, Error> {
    let (v, used) = decode_prefix(input)?;
    if used != input.len() {
        return Err(Error("bytes after the CBOR item"));
    }
    Ok(v)
}

struct Reader<'a> {
    input: &'a [u8],
    pos: usize,
}

impl Reader<'_> {
    fn take(&mut self, n: u64) -> Result<&[u8], Error> {
        let left = (self.input.len() - self.pos) as u64;
        if n > left {
            return Err(Error("CBOR item longer than its input"));
        }
        let start = self.pos;
        self.pos += n as usize;
        Ok(&self.input[start..self.pos])
    }

    fn byte(&mut self) -> Result<u8, Error> {
        Ok(self.take(1)?[0])
    }

    /// The argument of an initial byte: the value itself below 24, else the
    /// 1, 2, 4 or 8 bytes after it. Non-minimal encodings are allowed (RFC
    /// 8949 does not require the preferred one), indefinite lengths are not.
    fn argument(&mut self, info: u8) -> Result<u64, Error> {
        Ok(match info {
            0..=23 => u64::from(info),
            24 => u64::from(self.byte()?),
            25 => u64::from(u16::from_be_bytes(self.take(2)?.try_into().unwrap())),
            26 => u64::from(u32::from_be_bytes(self.take(4)?.try_into().unwrap())),
            27 => u64::from_be_bytes(self.take(8)?.try_into().unwrap()),
            31 => return Err(Error("indefinite-length CBOR is not accepted")),
            _ => return Err(Error("reserved CBOR length")),
        })
    }

    fn item(&mut self, depth: usize) -> Result<Value, Error> {
        if depth > MAX_DEPTH {
            return Err(Error("CBOR nested too deep"));
        }
        let first = self.byte()?;
        let (major, info) = (first >> 5, first & 0x1f);
        Ok(match major {
            0 => Value::Int(i128::from(self.argument(info)?)),
            1 => Value::Int(-1 - i128::from(self.argument(info)?)),
            2 => {
                let n = self.argument(info)?;
                Value::Bytes(self.take(n)?.to_vec())
            }
            3 => {
                let n = self.argument(info)?;
                let bytes = self.take(n)?.to_vec();
                Value::Text(String::from_utf8(bytes).map_err(|_| Error("CBOR text is not UTF-8"))?)
            }
            4 => {
                let n = self.argument(info)?;
                if n > MAX_ITEMS {
                    return Err(Error("CBOR array too long"));
                }
                let mut items = Vec::with_capacity(n as usize);
                for _ in 0..n {
                    items.push(self.item(depth + 1)?);
                }
                Value::Array(items)
            }
            5 => {
                let n = self.argument(info)?;
                if n > MAX_ITEMS {
                    return Err(Error("CBOR map too long"));
                }
                let mut entries: Vec<(Value, Value)> = Vec::with_capacity(n as usize);
                for _ in 0..n {
                    let k = self.item(depth + 1)?;
                    if entries.iter().any(|(seen, _)| *seen == k) {
                        return Err(Error("CBOR map repeats a key"));
                    }
                    let v = self.item(depth + 1)?;
                    entries.push((k, v));
                }
                Value::Map(entries)
            }
            7 => match info {
                20 => Value::Bool(false),
                21 => Value::Bool(true),
                22 => Value::Null,
                _ => return Err(Error("CBOR floats and simple values are not accepted")),
            },
            _ => return Err(Error("CBOR tags are not accepted")),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_rfc_8949_examples() {
        assert_eq!(decode(&[0x00]), Ok(Value::Int(0)));
        assert_eq!(decode(&[0x17]), Ok(Value::Int(23)));
        assert_eq!(decode(&[0x18, 0x18]), Ok(Value::Int(24)));
        assert_eq!(decode(&[0x19, 0x03, 0xe8]), Ok(Value::Int(1000)));
        assert_eq!(decode(&[0x20]), Ok(Value::Int(-1)));
        assert_eq!(decode(&[0x38, 0x63]), Ok(Value::Int(-100)));
        assert_eq!(
            decode(&[0x1b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]),
            Ok(Value::Int(u64::MAX as i128))
        );
        assert_eq!(
            decode(&[0x3b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]),
            Ok(Value::Int(-1 - u64::MAX as i128))
        );
        assert_eq!(
            decode(&[0x44, 1, 2, 3, 4]),
            Ok(Value::Bytes(vec![1, 2, 3, 4]))
        );
        assert_eq!(decode(&[0x62, b'h', b'i']), Ok(Value::Text("hi".into())));
        assert_eq!(
            decode(&[0x83, 0x01, 0x02, 0x03]),
            Ok(Value::Array(vec![
                Value::Int(1),
                Value::Int(2),
                Value::Int(3)
            ]))
        );
        let m = decode(&[0xa2, 0x01, 0x02, 0x61, b'a', 0xf5]).unwrap();
        assert_eq!(m.get_int(1), Some(&Value::Int(2)));
        assert_eq!(m.get_text("a"), Some(&Value::Bool(true)));
        assert_eq!(decode(&[0xf6]), Ok(Value::Null));
    }

    #[test]
    fn refuses_what_webauthn_never_sends() {
        for bad in [
            &[0x5f, 0x41, 0x00, 0xff][..],   // indefinite bytes
            &[0x9f, 0xff],                   // indefinite array
            &[0xc0, 0x00],                   // a tag
            &[0xf9, 0x3c, 0x00],             // a half float
            &[0x1c],                         // reserved length
            &[0x44, 1, 2],                   // shorter than it says
            &[0x63, 0xff, 0xfe, 0xfd],       // text that is not UTF-8
            &[0xa2, 0x01, 0x00, 0x01, 0x00], // a repeated key
            &[0x01, 0x02],                   // trailing bytes
            &[],                             // nothing
        ] {
            assert!(decode(bad).is_err(), "{bad:02x?}");
        }
        // A length near u64::MAX must not allocate or overflow.
        assert!(decode(&[0x5b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]).is_err());
        assert!(decode(&[0x9b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]).is_err());
    }

    #[test]
    fn caps_nesting() {
        let deep = vec![0x81; 64];
        assert_eq!(decode(&deep), Err(Error("CBOR nested too deep")));
    }

    #[test]
    fn a_prefix_leaves_the_rest() {
        let (v, used) = decode_prefix(&[0x01, 0xaa, 0xbb]).unwrap();
        assert_eq!((v, used), (Value::Int(1), 1));
    }
}
