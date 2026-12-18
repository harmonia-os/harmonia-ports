//! Panic handler calling Bionic `abort()` without requiring ELF TLS.

#![no_std]

use core::panic::PanicInfo;

extern "C" {
    fn abort() -> !;
}

#[panic_handler]
fn panic(_info: &PanicInfo) -> ! {
    // SAFETY: abort() never returns and requires no TLS.
    unsafe { abort() }
}
