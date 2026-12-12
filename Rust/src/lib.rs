// SPDX-License-Identifier: Apache-2.0
//! C bridge of Swift-VectorKit. See `include/CVectorKitBridge/vectorkit_bridge.h`.
//!
//! Input buffers are borrowed only for the duration of a call. Every returned
//! object is owned by Rust and released with its matching `*_free` function.
//! Every entry point catches panics, so no unwinding crosses the C boundary.

mod fonts;
mod render;

#[cfg(test)]
mod tests;

use std::ffi::{CStr, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::PathBuf;
use std::slice;

use fonts::{FontSet, FontSetBuilder, Generic};
use render::{Format, RenderOptions, Status};

/// Render options, mirrored by `VKRenderOptions` in the C header.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct VKRenderOptions {
    /// 0: PDF, 1: PNG.
    pub format: u32,
    pub scale: f32,
    pub maximum_pixels: u64,
    pub maximum_nodes: u32,
    pub embed_text: bool,
    pub filter_scale: f32,
}

/// The outcome of one render call.
pub struct VKResult {
    status: Status,
    data: Vec<u8>,
    message: Vec<u8>,
    width: f64,
    height: f64,
    pixel_width: u32,
    pixel_height: u32,
}

impl VKResult {
    fn failure(status: Status, message: String) -> Self {
        Self { status, data: Vec::new(), message: message.into_bytes(), width: 0.0, height: 0.0, pixel_width: 0, pixel_height: 0 }
    }
}

fn panic_message(payload: Box<dyn std::any::Any + Send>) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".into())
}

/// # Safety
/// `bytes` must be null or point to `length` readable bytes.
unsafe fn borrowed<'a>(bytes: *const u8, length: usize) -> &'a [u8] {
    if bytes.is_null() || length == 0 { &[] } else { unsafe { slice::from_raw_parts(bytes, length) } }
}

// MARK: - Font sets

#[unsafe(no_mangle)]
pub extern "C" fn vk_font_builder_create() -> *mut FontSetBuilder {
    catch_unwind(|| Box::into_raw(Box::new(FontSetBuilder::new()))).unwrap_or(std::ptr::null_mut())
}

/// Adds a font file by its UTF-8 path. Returns the number of faces found
/// (0 if the file has none or can't be read).
///
/// # Safety
/// `builder` must come from `vk_font_builder_create`; `path` must be a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_builder_add_file(builder: *mut FontSetBuilder, path: *const c_char) -> usize {
    if builder.is_null() || path.is_null() {
        return 0;
    }
    let (builder, path) = unsafe { (&mut *builder, CStr::from_ptr(path)) };
    let Ok(path) = path.to_str() else { return 0 };
    catch_unwind(AssertUnwindSafe(|| builder.add_file(PathBuf::from(path)).1)).unwrap_or(0)
}

/// Adds font data, which is copied. Returns the number of faces found.
///
/// # Safety
/// `builder` must come from `vk_font_builder_create`; `data` must point to `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_builder_add_data(builder: *mut FontSetBuilder, data: *const u8, length: usize) -> usize {
    if builder.is_null() {
        return 0;
    }
    let (builder, data) = unsafe { (&mut *builder, borrowed(data, length).to_vec()) };
    catch_unwind(AssertUnwindSafe(|| builder.add_data(data).1)).unwrap_or(0)
}

/// Uses the family of the first face of source `index` (in the order added)
/// for a generic family: 0 sans-serif, 1 serif, 2 monospace.
///
/// # Safety
/// `builder` must come from `vk_font_builder_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_builder_set_generic(builder: *mut FontSetBuilder, generic: u32, index: usize) -> bool {
    let (Some(generic), false) = (Generic::from_raw(generic), builder.is_null()) else { return false };
    let builder = unsafe { &mut *builder };
    catch_unwind(AssertUnwindSafe(|| builder.set_generic(generic, index))).unwrap_or(false)
}

/// Consumes the builder and returns an immutable font set, safe to share across threads.
///
/// # Safety
/// `builder` must come from `vk_font_builder_create` and must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_builder_finish(builder: *mut FontSetBuilder) -> *mut FontSet {
    if builder.is_null() {
        return std::ptr::null_mut();
    }
    let builder = unsafe { Box::from_raw(builder) };
    catch_unwind(AssertUnwindSafe(|| Box::into_raw(Box::new(builder.finish())))).unwrap_or(std::ptr::null_mut())
}

/// Releases a builder that wasn't finished.
///
/// # Safety
/// `builder` must come from `vk_font_builder_create` and must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_builder_free(builder: *mut FontSetBuilder) {
    if !builder.is_null() {
        drop(unsafe { Box::from_raw(builder) });
    }
}

/// # Safety
/// `set` must come from `vk_font_builder_finish`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_set_face_count(set: *const FontSet) -> usize {
    if set.is_null() { 0 } else { unsafe { (*set).face_count() } }
}

/// # Safety
/// `set` must come from `vk_font_builder_finish`, must not be in use, and must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_font_set_free(set: *mut FontSet) {
    if !set.is_null() {
        drop(unsafe { Box::from_raw(set) });
    }
}

// MARK: - Rendering

/// Renders an SVG to PDF or PNG. Never returns null; check `vk_result_status`.
///
/// # Safety
/// `svg` must point to `length` bytes; `fonts` must come from `vk_font_builder_finish`
/// and stay alive until the call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_render(svg: *const u8, length: usize, fonts: *const FontSet, options: VKRenderOptions) -> *mut VKResult {
    let result = if fonts.is_null() {
        VKResult::failure(Status::Internal, "No font set".into())
    } else {
        let (svg, fonts) = unsafe { (borrowed(svg, length), &*fonts) };
        let format = if options.format == 1 { Format::Png } else { Format::Pdf };
        let options = RenderOptions {
            format,
            scale: options.scale,
            maximum_pixels: options.maximum_pixels,
            maximum_nodes: options.maximum_nodes,
            embed_text: options.embed_text,
            filter_scale: if options.filter_scale > 0.0 && options.filter_scale.is_finite() { options.filter_scale } else { 2.0 },
        };
        match catch_unwind(AssertUnwindSafe(|| render::render(svg, fonts, &options))) {
            Ok(Ok(output)) => VKResult {
                status: Status::Ok,
                data: output.data,
                message: Vec::new(),
                width: output.width,
                height: output.height,
                pixel_width: output.pixel_width,
                pixel_height: output.pixel_height,
            },
            Ok(Err(failure)) => VKResult::failure(failure.status, failure.message),
            Err(payload) => VKResult::failure(Status::Internal, format!("Renderer panicked: {}", panic_message(payload))),
        }
    };
    Box::into_raw(Box::new(result))
}

/// # Safety
/// `result` must come from `vk_render`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_status(result: *const VKResult) -> i32 {
    unsafe { (*result).status as i32 }
}

/// # Safety
/// `result` must come from `vk_render`; the pointer is valid until `vk_result_free`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_data(result: *const VKResult) -> *const u8 {
    unsafe { (*result).data.as_ptr() }
}

/// # Safety
/// `result` must come from `vk_render`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_length(result: *const VKResult) -> usize {
    unsafe { (*result).data.len() }
}

/// UTF-8 message of a failed render, not NUL-terminated.
///
/// # Safety
/// `result` must come from `vk_render`; the pointer is valid until `vk_result_free`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_message(result: *const VKResult) -> *const u8 {
    unsafe { (*result).message.as_ptr() }
}

/// # Safety
/// `result` must come from `vk_render`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_message_length(result: *const VKResult) -> usize {
    unsafe { (*result).message.len() }
}

/// The SVG's size in user units (PDF points).
///
/// # Safety
/// `result` must come from `vk_render`; `width` and `height` must be writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_size(result: *const VKResult, width: *mut f64, height: *mut f64) {
    unsafe {
        *width = (*result).width;
        *height = (*result).height;
    }
}

/// The PNG's size in pixels (0 for PDF).
///
/// # Safety
/// `result` must come from `vk_render`; `width` and `height` must be writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_pixel_size(result: *const VKResult, width: *mut u32, height: *mut u32) {
    unsafe {
        *width = (*result).pixel_width;
        *height = (*result).pixel_height;
    }
}

/// # Safety
/// `result` must come from `vk_render` and must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vk_result_free(result: *mut VKResult) {
    if !result.is_null() {
        drop(unsafe { Box::from_raw(result) });
    }
}
