//! Repository keys zypper does not trust yet.

use serde::{Deserialize, Serialize};

use crate::xml::{self, Node};

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Key {
    pub repo: String,
    pub name: String,
    pub fingerprint: String,
}

/// Keys that `zypper --xmlout refresh` asked about.
///
/// zypper puts the key's own XML, escaped, inside the text of a message.
pub fn parse(output: &str) -> Vec<Key> {
    let mut keys: Vec<Key> = Vec::new();
    let texts = xml::messages(output).into_iter().map(|(_, text)| text);
    for key in texts.filter(|t| t.contains("<gpgkey-info>")).flat_map(|t| parse_keys(&t)) {
        if !keys.contains(&key) {
            keys.push(key);
        }
    }
    keys
}

fn parse_keys(xml: &str) -> Vec<Key> {
    // skips the sentence before it
    let xml = &xml[xml.find("<gpgkey-info>").unwrap_or(0)..];
    let mut keys: Vec<Key> = Vec::new();
    let mut key: Option<Key> = None;
    let mut tag = String::new();
    for node in xml::nodes(xml) {
        match node {
            Node::Open(t, _) if t == "gpgkey-info" => key = Some(Key::default()),
            Node::Open(t, _) => tag = t,
            Node::Text(t) => {
                if let Some(k) = key.as_mut() {
                    match tag.as_str() {
                        "repository" => k.repo.push_str(&t),
                        "key-name" => k.name.push_str(&t),
                        "key-fingerprint" => k.fingerprint.push_str(&t),
                        _ => {}
                    }
                }
            }
            Node::Close(t) if t == "gpgkey-info" => {
                if let Some(k) = key.take().filter(|k| !k.fingerprint.is_empty()) {
                    keys.push(k);
                }
            }
            Node::Close(_) => tag.clear(),
        }
    }
    keys
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_inside_a_message() {
        let out = "<stream><message type=\"info\">\nNew repository or package signing key received:\n\n&lt;gpgkey-info&gt;&lt;repository&gt;firmado&lt;/repository&gt;&lt;key-name&gt;Prueba &amp;lt;p@example.org&amp;gt;&lt;/key-name&gt;&lt;key-fingerprint&gt;57C7&lt;/key-fingerprint&gt;&lt;key-expires time_t=&quot;0&quot; text=&quot;0&quot;/&gt;&lt;/gpgkey-info&gt;\n</message></stream>";
        assert_eq!(parse(out), [Key { repo: "firmado".into(), name: "Prueba <p@example.org>".into(), fingerprint: "57C7".into() }]);
        assert!(parse("<stream></stream>").is_empty());
    }
}
