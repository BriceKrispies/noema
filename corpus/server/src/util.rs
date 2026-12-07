//! Small helpers: the source-position macro, a downcasting probe, a name list and a label.

use std::any::Any;

/// `file!()` and `line!()` expand at the call site, so error bodies carry source positions.
macro_rules! here {
    () => {
        format!("{}:{}", file!(), line!())
    };
}

/// Describes a value of unknown type by downcasting it to the types the server uses.
pub fn describe(value: Box<dyn Any>) -> String {
    if let Some(port) = value.downcast_ref::<u16>() {
        format!("port {port}")
    } else if let Some(text) = value.downcast_ref::<String>() {
        format!("text {text}")
    } else {
        "opaque value".to_string()
    }
}

/// Audit kinds the database writes (the trigger writes the first one).
pub fn audit_kinds() -> impl Iterator<Item = &'static str> {
    ["reservation.cancelled", "fee.refund"].into_iter()
}

/// Human label for a byte count. The identifier is non-ASCII on purpose.
pub fn größe_label(bytes: u64) -> String {
    format!("{bytes} B")
}
