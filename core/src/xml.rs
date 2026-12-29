//! Small reader for `zypper --xmlout`: flattens the document into events.

use quick_xml::Reader;
use quick_xml::events::{BytesStart, Event};
use std::collections::HashMap;

pub enum Node {
    Open(String, HashMap<String, String>),
    Text(String),
    Close(String),
}

fn open(e: &BytesStart) -> Node {
    let attrs = e
        .attributes()
        .flatten()
        .map(|a| {
            (
                String::from_utf8_lossy(a.key.as_ref()).into_owned(),
                a.unescape_value().map(|v| v.into_owned()).unwrap_or_default(),
            )
        })
        .collect();
    Node::Open(String::from_utf8_lossy(e.name().as_ref()).into_owned(), attrs)
}

/// Reads as much as possible: rpm and gpg messages sometimes end up in the
/// middle of the document, and whatever came before is still good.
pub fn nodes(xml: &str) -> Vec<Node> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().check_end_names = false;
    let mut out = Vec::new();
    let mut last_error = None;
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => out.push(open(&e)),
            Ok(Event::Empty(e)) => {
                let node = open(&e);
                let name = String::from_utf8_lossy(e.name().as_ref()).into_owned();
                out.push(node);
                out.push(Node::Close(name));
            }
            Ok(Event::End(e)) => out.push(Node::Close(String::from_utf8_lossy(e.name().as_ref()).into_owned())),
            Ok(Event::Text(t)) => out.push(Node::Text(t.decode().map(|s| s.into_owned()).unwrap_or_default())),
            Ok(Event::CData(t)) => out.push(Node::Text(String::from_utf8_lossy(&t).into_owned())),
            // &apos; and friends arrive on their own
            Ok(Event::GeneralRef(r)) => {
                let name = String::from_utf8_lossy(&r).into_owned();
                let text = match name.as_str() {
                    "apos" => "'".to_string(),
                    "quot" => "\"".to_string(),
                    "amp" => "&".to_string(),
                    "lt" => "<".to_string(),
                    "gt" => ">".to_string(),
                    _ => r.resolve_char_ref().ok().flatten().map(String::from).unwrap_or_default(),
                };
                out.push(Node::Text(text));
            }
            Ok(Event::Eof) => break,
            // A loose "&" in one of those messages: carry on after it
            Err(_) if last_error != Some(reader.buffer_position()) => last_error = Some(reader.buffer_position()),
            Err(_) => break,
            Ok(_) => {}
        }
    }
    out
}

/// What zypper reported as an error. It skips a repository it cannot read
/// and goes on, as if that repository had nothing; with no repositories at
/// all it only warns.
pub fn errors(xml: &str) -> String {
    let bad = |kind: &str, text: &str| kind == "error" || text.contains("No repositories defined");
    let texts: Vec<String> = messages(xml).into_iter().filter(|(k, t)| bad(k, t)).map(|(_, t)| t.trim().to_string()).collect();
    texts.join("\n")
}

/// Text of every `<tag type="…">` element, with the type.
pub fn messages(xml: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let mut current: Option<(String, String)> = None;
    for node in nodes(xml) {
        match node {
            Node::Open(tag, attrs) if tag == "message" => {
                current = Some((attrs.get("type").cloned().unwrap_or_default(), String::new()))
            }
            Node::Text(t) => {
                if let Some((_, text)) = current.as_mut() {
                    text.push_str(&t)
                }
            }
            Node::Close(tag) if tag == "message" => out.extend(current.take()),
            _ => {}
        }
    }
    out
}
