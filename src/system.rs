//! Read-only information about the running system: Ocelado release,
//! edition, device model and session type.

use std::collections::HashMap;
use std::fs;
use std::path::Path;

/// Parsed `/etc/os-release` (or `/usr/lib/os-release`).
#[derive(Debug, Default, Clone)]
pub struct OsRelease {
    fields: HashMap<String, String>,
}

impl OsRelease {
    pub fn load() -> Self {
        for path in ["/etc/os-release", "/usr/lib/os-release"] {
            if let Ok(text) = fs::read_to_string(path) {
                return Self::parse(&text);
            }
        }
        Self::default()
    }

    pub fn parse(text: &str) -> Self {
        let mut fields = HashMap::new();
        for line in text.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            if let Some((key, value)) = line.split_once('=') {
                let value = value.trim();
                let value = value
                    .strip_prefix('"')
                    .and_then(|v| v.strip_suffix('"'))
                    .or_else(|| value.strip_prefix('\'').and_then(|v| v.strip_suffix('\'')))
                    .unwrap_or(value);
                fields.insert(key.trim().to_string(), value.to_string());
            }
        }
        Self { fields }
    }

    pub fn get(&self, key: &str) -> Option<&str> {
        self.fields.get(key).map(String::as_str)
    }
}

/// Which Ocelado image is installed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Edition {
    SteamDeck,
    Handheld,
    Desktop,
    DesktopMinimal,
}

impl Edition {
    /// Editions with the gamescope Game Mode session (and therefore Decky).
    pub fn has_game_mode(self) -> bool {
        matches!(self, Edition::SteamDeck | Edition::Handheld)
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Edition::SteamDeck => "Edición Steam Deck",
            Edition::Handheld => "Edición Handheld",
            Edition::Desktop => "Edición Desktop",
            Edition::DesktopMinimal => "Edición Desktop Minimal",
        }
    }

    /// Detects the edition from os-release `VARIANT_ID`, falling back to the
    /// device model when the variant is generic.
    pub fn detect(os: &OsRelease, device: &Device) -> Self {
        let variant = os.get("VARIANT_ID").unwrap_or("").to_ascii_lowercase();
        if variant.contains("minimal") {
            Edition::DesktopMinimal
        } else if variant.contains("desktop") {
            Edition::Desktop
        } else if variant.contains("deck") || device.is_steam_deck() {
            Edition::SteamDeck
        } else {
            Edition::Handheld
        }
    }
}

/// Hardware model from DMI.
#[derive(Debug, Default, Clone)]
pub struct Device {
    pub vendor: String,
    pub product: String,
}

impl Device {
    pub fn load() -> Self {
        let read = |name: &str| {
            fs::read_to_string(Path::new("/sys/class/dmi/id").join(name))
                .map(|s| s.trim().to_string())
                .unwrap_or_default()
        };
        Self {
            vendor: read("sys_vendor"),
            product: read("product_name"),
        }
    }

    /// Steam Deck LCD is "Jupiter", OLED is "Galileo".
    pub fn is_steam_deck(&self) -> bool {
        self.vendor.eq_ignore_ascii_case("valve")
            && matches!(self.product.as_str(), "Jupiter" | "Galileo")
    }
}

/// True when running inside the gamescope Game Mode session.
pub fn in_game_mode() -> bool {
    std::env::var("XDG_CURRENT_DESKTOP")
        .map(|d| d.eq_ignore_ascii_case("gamescope"))
        .unwrap_or(false)
        || std::env::var_os("GAMESCOPE_WAYLAND_DISPLAY").is_some()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn editions() {
        let deck = Device { vendor: "Valve".into(), product: "Jupiter".into() };
        let other = Device { vendor: "AOKZOE".into(), product: "AOKZOE A1X".into() };
        let detect = |variant: &str, device| Edition::detect(&OsRelease::parse(&format!("VARIANT_ID=\"{variant}\"")), device);
        assert_eq!(detect("desktop", &deck), Edition::Desktop);
        assert_eq!(detect("handheld", &deck), Edition::SteamDeck);
        assert_eq!(detect("handheld", &other), Edition::Handheld);
        assert_eq!(detect("desktop-minimal", &other), Edition::DesktopMinimal);
        assert!(Edition::Handheld.has_game_mode() && !Edition::Desktop.has_game_mode());
    }
}
