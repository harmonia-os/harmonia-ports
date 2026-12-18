//! Global Rust allocator backed directly by Bionic libc without ELF TLS.

#![no_std]

use core::alloc::{GlobalAlloc, Layout};
use core::ffi::c_void;
use core::mem;
use core::ptr;

extern "C" {
    fn malloc(size: usize) -> *mut c_void;
    fn calloc(nmemb: usize, size: usize) -> *mut c_void;
    fn realloc(ptr: *mut c_void, size: usize) -> *mut c_void;
    fn free(ptr: *mut c_void);
    fn posix_memalign(memptr: *mut *mut c_void, alignment: usize, size: usize) -> i32;
}

/// Allocator forwarding directly to libc `malloc`/`calloc`/`realloc`/`free`.
pub struct LibcAlloc;

const MIN_ALIGN: usize = mem::size_of::<usize>() * 2;

// SAFETY: Delegates to thread-safe Bionic allocator primitives meeting GlobalAlloc guarantees.
unsafe impl GlobalAlloc for LibcAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        // SAFETY: `layout.size()` and `layout.align()` satisfy GlobalAlloc preconditions.
        unsafe {
            if layout.align() <= MIN_ALIGN {
                malloc(layout.size()) as *mut u8
            } else {
                let mut p: *mut c_void = ptr::null_mut();
                let align = layout.align().max(mem::size_of::<*mut c_void>());
                if posix_memalign(&mut p, align, layout.size()) == 0 {
                    p as *mut u8
                } else {
                    ptr::null_mut()
                }
            }
        }
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        // SAFETY: `layout` satisfies GlobalAlloc preconditions; write_bytes stays within `layout.size()`.
        unsafe {
            if layout.align() <= MIN_ALIGN {
                calloc(1, layout.size()) as *mut u8
            } else {
                let p = self.alloc(layout);
                if !p.is_null() {
                    ptr::write_bytes(p, 0, layout.size());
                }
                p
            }
        }
    }

    unsafe fn dealloc(&self, p: *mut u8, _layout: Layout) {
        // SAFETY: Caller guarantees `p` was allocated by this allocator.
        unsafe {
            free(p as *mut c_void);
        }
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        // SAFETY: Caller guarantees `p` was allocated with `layout` by this allocator.
        unsafe {
            if layout.align() <= MIN_ALIGN {
                realloc(p as *mut c_void, new_size) as *mut u8
            } else {
                let new_layout = Layout::from_size_align_unchecked(new_size, layout.align());
                let new_p = self.alloc(new_layout);
                if !new_p.is_null() {
                    ptr::copy_nonoverlapping(p, new_p, layout.size().min(new_size));
                    self.dealloc(p, layout);
                }
                new_p
            }
        }
    }
}

#[global_allocator]
static ALLOCATOR: LibcAlloc = LibcAlloc;
