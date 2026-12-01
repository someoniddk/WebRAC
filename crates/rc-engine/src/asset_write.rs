//! **Port-only: writes to GPU-backed assets that only count when something changed.** Every `Assets::get_mut` marks the
//! asset modified, and Bevy then uploads it again (a `ShaderBuffer` through `queue.write_buffer`, which allocates a
//! staging buffer per write; a `Mesh` through the mesh allocator, its vertices and its indices): the systems that
//! rebuild a buffer every frame would upload it every frame even when the bytes are the same. [`set_buffer`] compares
//! first and copies in place.

use bevy::asset::RenderAssetUsages;
use bevy::prelude::*;
use bevy::render::storage::ShaderBuffer;

const EMPTY_SHADER_BUFFER: [u8; 16] = [0; 16];

/// Creates a labelled, non-empty GPU storage buffer. WebGPU rejects zero-sized storage bindings even
/// when the corresponding runtime array has no entries; the zero sentinel is safe because there is no
/// draw that can index an empty instance list. The label is included in driver validation errors.
pub fn new_shader_buffer(data: &[u8], usage: RenderAssetUsages, label: &'static str) -> ShaderBuffer {
    let data = if data.is_empty() {
        bevy::log::warn!("WebRAC: {label} had no entries; allocating a zero sentinel for WebGPU");
        &EMPTY_SHADER_BUFFER
    } else {
        data
    };
    let mut buffer = ShaderBuffer::new(data, usage);
    buffer.buffer_description.label = Some(label);
    buffer
}

/// Sets `h`'s contents to `bytes` unless they already are (no change, no upload); true when it wrote.
pub fn set_buffer(buffers: &mut Assets<ShaderBuffer>, h: &Handle<ShaderBuffer>, bytes: &[u8]) -> bool {
    let was_empty = bytes.is_empty();
    let bytes = if was_empty {
        &EMPTY_SHADER_BUFFER
    } else {
        bytes
    };
    if buffers.get(h).and_then(|b| b.data.as_deref()).is_some_and(|d| d == bytes) { return false; }
    let Some(mut b) = buffers.get_mut(h) else { return false };
    if was_empty {
        bevy::log::warn!("WebRAC: {} was updated with no entries; retaining a zero sentinel for WebGPU", b.buffer_description.label.unwrap_or("unnamed storage buffer"));
    }
    match b.data.as_mut() {
        Some(d) if d.len() == bytes.len() => d.copy_from_slice(bytes),
        _ => b.data = Some(bytes.to_vec()),
    }
    true
}
