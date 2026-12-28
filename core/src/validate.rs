//! What the root helpers accept. Nothing here goes through a shell; these
//! rules keep zypper from reading an argument as something else.

/// A plain package name. Refuses anything zypper would understand as an
/// option, a glob, a version condition, a `repository:package` pair or a
/// local .rpm file.
pub fn package_name(name: &str) -> bool {
    let mut chars = name.chars();
    chars.next().is_some_and(|c| c.is_ascii_alphanumeric())
        && chars.all(|c| c.is_ascii_alphanumeric() || "+._-".contains(c))
        && name.len() <= 128
        && !name.to_ascii_lowercase().ends_with(".rpm")
}

/// The words of a search, or None when there is nothing to look for.
/// Globs, slashes (regular expressions) and leading dashes are dropped.
pub fn search_words(query: &str) -> Option<Vec<String>> {
    let words: Vec<String> = query
        .chars()
        .take(100)
        .collect::<String>()
        .split_whitespace()
        .map(|w| w.chars().filter(|c| c.is_alphanumeric() || "+._-".contains(*c)).collect::<String>())
        .map(|w| w.trim_start_matches('-').to_string())
        .filter(|w| !w.is_empty())
        .take(6)
        .collect();
    (words.iter().map(|w| w.chars().count()).sum::<usize>() >= 2).then_some(words)
}

/// Repository alias as written in the [section] of a .repo file.
pub fn repo_alias(alias: &str) -> bool {
    !alias.is_empty()
        && alias.len() <= 200
        && !alias.starts_with(['-', '.'])
        && alias.chars().all(|c| c.is_ascii_alphanumeric() || "+._-:() ".contains(c))
}

/// Full OpenPGP fingerprint (v4: 40 hex digits, v5/v6: 64), upper case.
pub fn fingerprint(text: &str) -> Option<String> {
    let clean: String = text.chars().filter(|c| !c.is_whitespace()).collect::<String>().to_ascii_uppercase();
    (matches!(clean.len(), 40 | 64) && clean.chars().all(|c| c.is_ascii_hexdigit())).then_some(clean)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names() {
        for ok in ["kdenlive", "libstdc++6", "patterns-ogc-handheld-kde", "7zip", "python313-Qt.py", "a"] {
            assert!(package_name(ok), "{ok}");
        }
        for bad in [
            "", "-kdenlive", "--root", "~x", "!x", "+x", "a b", "a;b", "a*", "a?", "a=1", "a>1", "repo:a", "/tmp/a.rpm",
            "a.rpm", "a.RPM", "$(id)", "`id`", "a\nb", "ñ", ".x",
        ] {
            assert!(!package_name(bad), "{bad:?}");
        }
        assert!(!package_name(&"a".repeat(129)));
    }

    #[test]
    fn searches() {
        assert_eq!(search_words("  vídeo editor "), Some(vec!["vídeo".into(), "editor".into()]));
        assert_eq!(search_words("--root /x"), Some(vec!["root".into(), "x".into()]));
        assert_eq!(search_words("c++"), Some(vec!["c++".into()]));
        assert_eq!(search_words("a"), None);
        assert_eq!(search_words("*"), None);
        assert_eq!(search_words(""), None);
    }

    #[test]
    fn aliases_and_fingerprints() {
        assert!(repo_alias("home:Luthenis:ogc-handheld"));
        assert!(repo_alias("openSUSE:repo-oss"));
        assert!(!repo_alias("../x"));
        assert!(!repo_alias("-x"));
        assert!(!repo_alias("a/b"));
        assert_eq!(fingerprint(&"ab12 ".repeat(10)), Some("AB12".repeat(10)));
        assert_eq!(fingerprint("C862B42C"), None);
    }
}
