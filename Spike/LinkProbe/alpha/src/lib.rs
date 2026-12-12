// SPDX-License-Identifier: Apache-2.0
//! A minimal Rust bridge that uses the standard library, allocation, formatting and unwinding.
use std::panic::{AssertUnwindSafe, catch_unwind};

/// Sums the lengths of n formatted strings; returns u32::MAX when n is 0 (a caught panic).
#[unsafe(no_mangle)]
pub extern "C" fn alpha_value(n: u32) -> u32 {
    catch_unwind(AssertUnwindSafe(|| {
        if n == 0 { panic!("alpha panics on zero"); }
        let values: Vec<String> = (0..n).map(|i| format!("alpha-{i}")).collect();
        values.iter().map(|s| s.len() as u32).sum()
    }))
    .unwrap_or(u32::MAX)
}
