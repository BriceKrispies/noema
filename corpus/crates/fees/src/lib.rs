//! Quarry fee rule.
//!
//! The rule is fixed by `CONTRACT.md`. One source builds three ways: an rlib used by the
//! Rust server, a `cdylib` with the C ABI used by the C# service, and
//! `wasm32-unknown-unknown` used by the browser (no wasm-bindgen).
//!
//! ```
//! assert_eq!(quarry_fees::quote(0, 15, 0, 0), 25);
//! assert_eq!(quarry_fees::quote(3, 90, 2, 1), 1890);
//! assert_eq!(quarry_fees::quote(0, 0, 0, 0), -1);
//! ```

use std::ffi::{c_char, CStr};

/// Version handed to C and wasm callers. The `c"..."` literal is NUL-terminated.
static VERSION: &CStr = c"quarry-fees 1.0.0";

pub const MIN_MINUTES: u32 = 1;
pub const MAX_MINUTES: u32 = 1440;
pub const FLAG_WEEKEND: u32 = 1;
pub const FLAG_WAIVED: u32 = 2;
const KNOWN_FLAGS: u32 = FLAG_WEEKEND | FLAG_WAIVED;

pub const ERR_MINUTES: i64 = -1;
pub const ERR_CLASS: i64 = -2;
pub const ERR_TIER: i64 = -3;
pub const ERR_FLAGS: i64 = -4;

/// Base cents per started 15 minutes, by tool class.
const CLASS_BASE: [i64; 4] = [25, 75, 200, 350];

/// Discount percent by tier, built at compile time by a const fn.
const TIER_DISCOUNT: [i64; 3] = tier_discounts();

const fn tier_discounts() -> [i64; 3] {
    let mut table = [0i64; 3];
    table[1] = 10;
    table[2] = 25;
    table
}

/// Base cents for a tool class, or `None` for an unknown class.
pub const fn class_base(tool_class: u32) -> Option<i64> {
    if (tool_class as usize) < CLASS_BASE.len() {
        Some(CLASS_BASE[tool_class as usize])
    } else {
        None
    }
}

/// Discount percent for a tier, or `None` for an unknown tier.
pub const fn tier_discount(tier: u32) -> Option<i64> {
    if (tier as usize) < TIER_DISCOUNT.len() {
        Some(TIER_DISCOUNT[tier as usize])
    } else {
        None
    }
}

/// The fee in cents, or a negative error code (-1 minutes, -2 class, -3 tier, -4 flags).
pub fn quote(tool_class: u32, minutes: u32, tier: u32, flags: u32) -> i64 {
    if !(MIN_MINUTES..=MAX_MINUTES).contains(&minutes) {
        return ERR_MINUTES;
    }
    let Some(base) = class_base(tool_class) else {
        return ERR_CLASS;
    };
    let Some(discount) = tier_discount(tier) else {
        return ERR_TIER;
    };
    if flags & !KNOWN_FLAGS != 0 {
        return ERR_FLAGS;
    }
    let units = i64::from(minutes.div_ceil(15));
    let mut subtotal = units * base;
    if flags & FLAG_WAIVED != 0 {
        return 0;
    }
    if flags & FLAG_WEEKEND != 0 {
        subtotal = subtotal * 120 / 100;
    }
    subtotal * (100 - discount) / 100
}

/// The version string as Rust text.
pub fn version() -> &'static str {
    VERSION.to_str().unwrap_or("")
}

#[no_mangle]
pub extern "C" fn quarry_fee_quote(tool_class: u32, minutes: u32, tier: u32, flags: u32) -> i64 {
    quote(tool_class, minutes, tier, flags)
}

#[no_mangle]
pub extern "C" fn quarry_fee_version() -> *const c_char {
    VERSION.as_ptr()
}

fn explain_text(tool_class: u32, minutes: u32, tier: u32, flags: u32) -> String {
    let cents = quote(tool_class, minutes, tier, flags);
    if cents < 0 {
        format!(
            "class {tool_class} · {minutes} min · tier {tier} · flags {flags}: rejected ({cents})"
        )
    } else {
        format!("class {tool_class} · {minutes} min · tier {tier} · flags {flags}: {cents} cents")
    }
}

/// Writes at most `len` bytes of a one-line UTF-8 explanation into `buf` and returns the full
/// length, so a caller can size a second call.
///
/// # Safety
/// If `buf` is non-null it must be valid for writes of `len` bytes.
#[no_mangle]
pub unsafe extern "C" fn quarry_fee_explain(
    tool_class: u32,
    minutes: u32,
    tier: u32,
    flags: u32,
    buf: *mut u8,
    len: usize,
) -> usize {
    let text = explain_text(tool_class, minutes, tier, flags);
    let bytes = text.as_bytes();
    if !buf.is_null() {
        let n = bytes.len().min(len);
        for (i, &b) in bytes[..n].iter().enumerate() {
            // SAFETY: the caller guarantees `len` writable bytes at `buf`; `i < n <= len`.
            unsafe { buf.add(i).write(b) };
        }
    }
    bytes.len()
}

#[cfg(target_arch = "wasm32")]
mod wasm_memory {
    use std::alloc::{alloc, dealloc, Layout};

    /// Allocates `len` bytes for the host to write into.
    #[no_mangle]
    pub extern "C" fn quarry_alloc(len: usize) -> *mut u8 {
        if len == 0 {
            return std::ptr::NonNull::<u8>::dangling().as_ptr();
        }
        let layout = Layout::from_size_align(len, 1).expect("byte layout");
        // SAFETY: the layout has a non-zero size.
        unsafe { alloc(layout) }
    }

    /// Frees a block from `quarry_alloc` with the same length.
    ///
    /// # Safety
    /// `ptr` and `len` must come from one `quarry_alloc(len)` call and not be freed twice.
    #[no_mangle]
    pub unsafe extern "C" fn quarry_free(ptr: *mut u8, len: usize) {
        if len == 0 || ptr.is_null() {
            return;
        }
        // SAFETY: the caller passes the pair `quarry_alloc` returned.
        unsafe { dealloc(ptr, Layout::from_size_align_unchecked(len, 1)) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every row of the contract's fee table.
    const CONTRACT_TABLE: &[(u32, u32, u32, u32, i64)] = &[
        (0, 15, 0, 0, 25),
        (1, 16, 0, 0, 150),
        (2, 60, 1, 0, 720),
        (3, 90, 2, 1, 1890),
        (1, 45, 1, 1, 243),
        (0, 1440, 2, 0, 1800),
        (2, 10, 0, 2, 0),
        (1, 7, 1, 1, 81),
        (0, 15, 2, 0, 18),
        (1, 15, 2, 1, 67),
        (0, 0, 0, 0, -1),
        (3, 1441, 0, 0, -1),
        (7, 15, 0, 0, -2),
        (0, 15, 5, 0, -3),
        (0, 15, 0, 4, -4),
    ];

    #[test]
    fn contract_table() {
        for &(class, minutes, tier, flags, want) in CONTRACT_TABLE {
            assert_eq!(
                quote(class, minutes, tier, flags),
                want,
                "{class} {minutes} {tier} {flags}"
            );
        }
    }

    #[test]
    fn tier_table_is_const_built() {
        assert_eq!(TIER_DISCOUNT, [0, 10, 25]);
    }

    #[test]
    fn version_is_contract_string() {
        assert_eq!(version(), "quarry-fees 1.0.0");
        let p = quarry_fee_version();
        // SAFETY: the function returns a static NUL-terminated string.
        let s = unsafe { CStr::from_ptr(p) };
        assert_eq!(s.to_str().unwrap(), "quarry-fees 1.0.0");
    }

    #[test]
    fn explain_truncates_and_reports_full_length() {
        let mut small = [0u8; 4];
        // SAFETY: `small` is writable for its length.
        let full = unsafe { quarry_fee_explain(0, 15, 0, 0, small.as_mut_ptr(), small.len()) };
        assert!(full > small.len());
        let mut big = vec![0u8; full];
        // SAFETY: `big` has exactly `full` writable bytes.
        let again = unsafe { quarry_fee_explain(0, 15, 0, 0, big.as_mut_ptr(), big.len()) };
        assert_eq!(again, full);
        assert!(std::str::from_utf8(&big).unwrap().ends_with("25 cents"));
    }
}
