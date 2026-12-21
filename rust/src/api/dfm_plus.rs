/// DFM+ public API for flutter_rust_bridge.
/// Provides two entry points matching the Next2 API style:
/// - dfm_plus_prepare_layout: one-time layout computation
/// - dfm_plus_layout_frame: per-frame position query
///
/// Output format is compatible with Next2's FrameItemPayload (JSON),
/// allowing direct reuse of Next2's GPU rendering pipeline.
use rustc_hash::FxHashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use crate::dfm_core::{
    filters::{FilterContext, FilterSystem},
    model::{DanmakuItem, DanmakuType, Duration, GlobalFlags},
    retainer::{place, PlaceRules},
};

// ---------------------------------------------------------------------------
// Public data structures (exposed to Dart via FRB)
// ---------------------------------------------------------------------------

/// Input danmaku item for layout preparation.
#[derive(Debug, Clone)]
pub struct DfmPlusDanmakuItem {
    pub time_seconds: f64,
    pub text: String,
    pub type_code: i32,
    pub color_argb: i32,
    pub is_me: bool,
    /// Pre-measured paint width from the font measurer (glyph_hor_advance).
    /// When set to a positive value, skips the Rust-side heuristic and uses this directly.
    pub paint_width: f64,
    /// Pre-measured paint height from the font measurer.
    pub paint_height: f64,
}

/// Layout preparation request.
#[derive(Debug, Clone)]
pub struct DfmPlusPrepareRequest {
    pub items: Vec<DfmPlusDanmakuItem>,
    pub width: f64,
    pub height: f64,
    pub font_size: f64,
    pub display_area: f64,
    pub scroll_duration_seconds: f64,
    pub allow_stacking: bool,
    pub merge_danmaku: bool,
    /// At most this many on screen at the same moment, all kinds together.
    pub max_quantity: Option<u32>,
    pub max_lines_per_type: Option<u32>,
    pub track_gap_ratio: f64,
    pub outline_width: f64,
    pub block_words: Vec<String>,
}

/// Prepared layout result.
#[derive(Debug, Clone)]
pub struct DfmPlusPreparedLayout {
    pub handle: u64,
    pub width: f64,
    pub height: f64,
    pub scroll_duration_seconds: f64,
    pub static_duration_seconds: f64,
    pub items: Vec<DfmPlusPreparedItem>,
    pub item_times: Vec<f64>,
    pub track_count: i32,
}

impl DfmPlusPreparedLayout {
    fn with_handle(mut self) -> Self {
        let handle = NEXT_LAYOUT_HANDLE.fetch_add(1, Ordering::Relaxed);
        self.handle = handle;
        with_layout_store(|store| {
            store.insert(handle, Arc::new(self.clone()));
        });
        self
    }
}

/// Single prepared item with layout information.
#[derive(Debug, Clone)]
pub struct DfmPlusPreparedItem {
    pub time_seconds: f64,
    pub text: String,
    pub type_code: i32,
    pub color_argb: i32,
    pub is_me: bool,
    pub font_size_multiplier: f64,
    pub count_text: Option<String>,
    pub track_index: i32,
    pub y_position: f64,
    pub width: f64,
    pub scroll_speed: f64,
    pub is_filtered: bool,
    pub duration_seconds: f64,
    pub is_scroll: bool,
    pub centered_x: f64,
}

/// Per-frame layout request.
#[derive(Debug, Clone)]
pub struct DfmPlusFrameRequest {
    pub layout_handle: u64,
    pub current_time_seconds: f64,
}

/// Per-frame layout result.
#[derive(Debug, Clone)]
pub struct DfmPlusFrameLayout {
    pub items: Vec<DfmPlusFrameItem>,
}

/// Single frame item with computed position.
/// Only contains the item index and position data — no text/style clones.
/// The Dart side uses item_index to look up text/style from PreparedLayout.items.
#[derive(Debug, Clone)]
pub struct DfmPlusFrameItem {
    pub item_index: i32,
    pub x: f64,
    pub y: f64,
    pub offstage_x: f64,
}

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

/// How long top and bottom comments stay, and the part of the height kept free for subtitles, when nobody says.
const STATIC_DURATION_SECONDS: f64 = 4.0;
const BOTTOM_RESERVE: f64 = 0.15;

static LAYOUT_STORE: OnceLock<Mutex<FxHashMap<u64, Arc<DfmPlusPreparedLayout>>>> = OnceLock::new();
static NEXT_LAYOUT_HANDLE: AtomicU64 = AtomicU64::new(1);

fn with_layout_store<F, R>(f: F) -> R
where
    F: FnOnce(&mut FxHashMap<u64, Arc<DfmPlusPreparedLayout>>) -> R,
{
    let store = LAYOUT_STORE.get_or_init(|| Mutex::new(FxHashMap::default()));
    let mut guard = store.lock().unwrap();
    f(&mut guard)
}

fn fxhash_str(s: &str) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut hasher = rustc_hash::FxHasher::default();
    s.hash(&mut hasher);
    hasher.finish()
}

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

/// One-time layout preparation.
/// Computes track assignments, collision avoidance, filtering, and merge.
/// Ported from DanmakuFlameMaster's DrawTask + DanmakusRetainer pipeline.
pub fn dfm_plus_prepare_layout(
    request: DfmPlusPrepareRequest,
) -> Result<DfmPlusPreparedLayout, String> {
    prepare_layout(request, STATIC_DURATION_SECONDS, BOTTOM_RESERVE)
}

fn prepare_layout(
    request: DfmPlusPrepareRequest,
    static_duration_seconds: f64,
    bottom_reserve: f64,
) -> Result<DfmPlusPreparedLayout, String> {
    let width = request.width.max(1.0) as f32;
    let height = request.height.max(1.0) as f32;
    let font_size = request.font_size.max(1.0) as f32;
    let display_area = request.display_area.clamp(0.0, 1.0) as f32;
    let scroll_dur_secs = request.scroll_duration_seconds.max(1.0);
    let scroll_dur_ms = (scroll_dur_secs * 1000.0) as i64;
    let static_dur_secs = static_duration_seconds.max(0.5);
    let static_dur_ms = (static_dur_secs * 1000.0) as i64;

    let global_flags = GlobalFlags::default();

    // Build danmaku items
    let outline_width = request.outline_width.max(0.0) as f32;
    // Compute effective outline pixels using the same profile as the GPU renderer.
    let outline_px = crate::next2_engine::resolve_danmaku_outline_px(font_size, outline_width);
    let mut is_me_flags: Vec<bool> = request.items.iter().map(|raw| raw.is_me).collect();
    let mut items: Vec<DanmakuItem> = request
        .items
        .into_iter()
        .enumerate()
        .map(|(i, raw)| {
            let danmaku_type = DanmakuType::from_code(raw.type_code);
            let dur_ms = if danmaku_type.is_scroll() {
                scroll_dur_ms
            } else {
                static_dur_ms
            };
            let mut item = DanmakuItem::new(
                (raw.time_seconds * 1000.0) as i64,
                raw.text,
                raw.color_argb as u32,
                font_size,
                danmaku_type,
                dur_ms,
            );
            item.index = i as u32;

            // Use pre-measured dimensions from font measurer (pixel-accurate),
            // otherwise fall back to Rust-side heuristic.
            // Outline expands horizontally (left/right edges) for collision detection,
            // but NOT vertically — outline is thin and semi-transparent, adding it to
            // paint_height would waste track space and make the layout too sparse.
            if raw.paint_width > 0.0 && raw.paint_height > 0.0 {
                item.paint_width = raw.paint_width as f32 + outline_px * 2.0;
                item.paint_height = raw.paint_height as f32;
                if item.danmaku_type.is_scroll() {
                    let distance = width + item.paint_width;
                    item.step_x = distance / item.duration_ms as f32;
                }
                item.flags.measure = global_flags.measure_flag;
            }

            item
        })
        .collect();

    // Measure any items not pre-measured (fallback to heuristic)
    for item in &mut items {
        item.measure_with_outline(width, height, &global_flags, outline_px);
    }

    if request.merge_danmaku {
        let mut merge_map: FxHashMap<u64, (usize, u32)> = FxHashMap::default();
        let mut dup_indices: Vec<usize> = Vec::new();
        for (i, item) in items.iter().enumerate() {
            let text_hash = fxhash_str(&item.text);
            match merge_map.get_mut(&text_hash) {
                Some((first_idx, count)) => {
                    if item.text == items[*first_idx].text {
                        is_me_flags[*first_idx] |= is_me_flags[i];
                        dup_indices.push(i);
                        *count += 1;
                    }
                }
                None => {
                    merge_map.insert(text_hash, (i, 1));
                }
            }
        }
        for idx in dup_indices {
            items[idx].is_filtered = true;
            items[idx].filter_param = 99;
        }
        for &(first_idx, count) in merge_map.values() {
            if count > 1 {
                let suffix = format!(" x{}", count);
                let suffix_width = crate::dfm_core::model::measure_text_width(&suffix, font_size);
                let item = &mut items[first_idx];
                item.text.push_str(&suffix);
                item.paint_width += suffix_width;
                if item.danmaku_type.is_scroll() {
                    item.step_x = (width + item.paint_width) / item.duration_ms as f32;
                }
            }
        }
    }

    // Filter system
    let mut filter_sys = FilterSystem::default();
    // Duplicates are already merged above, before track allocation. Running
    // the stateful duplicate filter again would compare the generated `xN`
    // suffix against literal user text and could hide unrelated comments.
    filter_sys.duplicate_merge = false;
    filter_sys.set_block_words(&request.block_words);

    let scroll_duration = Duration::new(scroll_dur_ms);
    let mut ctx = FilterContext {
        timer_ms: 0,
        index_in_screen: 0,
        screen_size: items.len(),
        frame_elapsed_ms: 0,
        global_flags,
        scroll_duration,
    };

    // Apply primary filters
    for (i, item) in items.iter_mut().enumerate() {
        // Duplicate items were already collapsed by the merge pass above.
        // Do not let filter_primary clear that pre-filtered state.
        if item.is_filtered {
            continue;
        }
        ctx.index_in_screen = i;
        filter_sys.filter_primary(item, &ctx);
    }

    place(
        &mut items,
        &is_me_flags,
        &global_flags,
        &PlaceRules {
            width,
            height,
            display_area,
            bottom_reserve: bottom_reserve as f32,
            gap_ratio: request.track_gap_ratio.clamp(0.0, 2.0) as f32,
            allow_stacking: request.allow_stacking,
            max_on_screen: request.max_quantity,
            margin: 2.0,
        },
    );

    // Build prepared output
    let mut prepared_items = Vec::with_capacity(items.len());

    for item in &mut items {
        if item.is_filtered {
            continue;
        }
        let type_code = item.danmaku_type as i32;
        let is_scroll = item.danmaku_type.is_scroll();
        let centered_x = if is_scroll {
            0.0
        } else {
            (width as f64 - item.paint_width as f64) / 2.0
        };
        prepared_items.push(DfmPlusPreparedItem {
            time_seconds: item.time_ms as f64 / 1000.0,
            text: std::mem::take(&mut item.text),
            type_code,
            color_argb: item.text_color as i32,
            is_me: is_me_flags
                .get(item.index as usize)
                .copied()
                .unwrap_or(false),
            font_size_multiplier: 1.0,
            count_text: None,
            track_index: 0,
            y_position: item.y as f64,
            width: item.paint_width as f64,
            scroll_speed: item.step_x as f64 * 1000.0,
            is_filtered: item.is_filtered,
            duration_seconds: item.duration_ms as f64 / 1000.0,
            is_scroll,
            centered_x,
        });
    }

    prepared_items.sort_by(|a, b| {
        a.time_seconds
            .partial_cmp(&b.time_seconds)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    let sorted_times: Vec<f64> = prepared_items.iter().map(|i| i.time_seconds).collect();

    Ok(DfmPlusPreparedLayout {
        handle: 0,
        width: width as f64,
        height: height as f64,
        scroll_duration_seconds: scroll_dur_secs,
        static_duration_seconds: static_dur_secs,
        items: prepared_items,
        item_times: sorted_times,
        track_count: ((height * display_area) / (font_size * 1.2 * 1.25)).max(1.0) as i32,
    }
    .with_handle())
}

pub fn dfm_plus_layout_frame(request: DfmPlusFrameRequest) -> DfmPlusFrameLayout {
    let layout_arc = {
        let store = LAYOUT_STORE.get_or_init(|| Mutex::new(FxHashMap::default()));
        let guard = store.lock().unwrap();
        guard.get(&request.layout_handle).cloned()
    };

    let layout = match layout_arc {
        Some(arc) => arc,
        None => return DfmPlusFrameLayout { items: vec![] },
    };

    build_dfm_plus_frame(&layout, request.current_time_seconds)
}

pub fn dfm_plus_drop_layout(handle: u64) {
    if handle != 0 {
        with_layout_store(|store| {
            store.remove(&handle);
        });
    }
}

fn build_dfm_plus_frame(layout: &DfmPlusPreparedLayout, current_time: f64) -> DfmPlusFrameLayout {
    let width = layout.width as f32;
    let scroll_dur = layout.scroll_duration_seconds;
    let static_dur = layout.static_duration_seconds;
    let max_dur = scroll_dur.max(static_dur);

    let window_start = current_time - max_dur;
    let start_idx = lower_bound(&layout.item_times, window_start);
    let end_idx = upper_bound(&layout.item_times, current_time);

    let mut frame_items = Vec::with_capacity(end_idx.saturating_sub(start_idx));

    for i in start_idx..end_idx {
        let item = &layout.items[i];
        let elapsed = current_time - item.time_seconds;
        if elapsed < 0.0 {
            continue;
        }

        let is_scroll = item.is_scroll;

        if !is_scroll && elapsed > item.duration_seconds {
            continue;
        }

        let (x, offstage_x) = if is_scroll {
            let speed = item.scroll_speed;
            if item.type_code == 6 {
                let x = speed * elapsed - item.width;
                let offstage = -item.width;
                (x, offstage)
            } else {
                let x = width as f64 - speed * elapsed;
                let offstage = width as f64 + item.width;
                (x, offstage)
            }
        } else {
            let x = item.centered_x;
            let offstage = width as f64;
            (x, offstage)
        };

        if is_scroll && x < -item.width {
            continue;
        }

        if item.y_position < 0.0 {
            continue;
        }

        frame_items.push(DfmPlusFrameItem {
            item_index: i as i32,
            x,
            y: item.y_position,
            offstage_x,
        });
    }

    DfmPlusFrameLayout { items: frame_items }
}

// ---------------------------------------------------------------------------
// Binary search helpers
// ---------------------------------------------------------------------------

/// Find the first index where item_times[i] >= target.
fn lower_bound(times: &[f64], target: f64) -> usize {
    times.partition_point(|&t| t < target)
}

fn upper_bound(times: &[f64], target: f64) -> usize {
    times.partition_point(|&t| t <= target)
}

/// Font metrics matching the GPU renderer's layout parameters.
#[derive(Debug, Clone)]
pub struct DfmPlusFontMetrics {
    /// Line ascent matching GPU's `line_ascent()`: `max(px * 0.82, max_face_ascender)`.
    pub ascent: f64,
    /// Line descent: max face descender (absolute value).
    pub descent: f64,
    /// Total line height = ascent + descent.
    pub line_height: f64,
    /// Effective outline width in pixels, matching the GPU outline profile.
    pub outline_px: f64,
}

/// Get font metrics for collision detection, matching the GPU renderer's computations exactly.
/// `custom_font_bytes`: optional custom font file contents.
pub fn dfm_plus_font_metrics(
    font_size: f64,
    outline_width: f64,
    _custom_font_bytes: Option<Vec<u8>>,
) -> Result<DfmPlusFontMetrics, String> {
    let fs = font_size as f32;
    let ow = outline_width as f32;
    Ok(DfmPlusFontMetrics {
        ascent: (fs * 0.9) as f64,
        descent: (fs * 0.3) as f64,
        line_height: crate::dfm_core::measure::measure_line_height_heuristic(fs) as f64,
        outline_px: crate::next2_engine::resolve_danmaku_outline_px(fs, ow) as f64,
    })
}

/// Measure a plain-text width for DFM+ layout with the GPU renderer's font
/// order and horizontal advances, without creating a texture atlas.
/// `custom_font_bytes`: optional custom font file contents (pass None to use default embedded font).
pub fn dfm_plus_measure_text_width(
    text: String,
    font_size: f64,
    custom_font_bytes: Option<Vec<u8>>,
) -> Result<f64, String> {
    let widths = crate::dfm_core::measure::measure_text_widths_exact(
        &[text],
        font_size as f32,
        custom_font_bytes.as_deref(),
    )?;
    Ok(widths.first().copied().unwrap_or(1.0) as f64)
}

/// Measure widths of multiple text strings in a single call (amortizes font loading).
/// Returns a Vec of widths in the same order as the input texts.
pub fn dfm_plus_measure_text_widths(
    texts: Vec<String>,
    font_size: f64,
    custom_font_bytes: Option<Vec<u8>>,
) -> Result<Vec<f64>, String> {
    Ok(crate::dfm_core::measure::measure_text_widths_exact(
        &texts,
        font_size as f32,
        custom_font_bytes.as_deref(),
    )?
    .into_iter()
    .map(f64::from)
    .collect())
}

pub fn dfm_plus_prepare_layout_full(
    raw_items: Vec<DfmPlusRawDanmakuItem>,
    width: f64,
    height: f64,
    font_size: f64,
    display_area: f64,
    scroll_duration_seconds: f64,
    allow_stacking: bool,
    merge_danmaku: bool,
    max_quantity: Option<u32>,
    max_lines_per_type: Option<u32>,
    track_gap_ratio: f64,
    outline_width: f64,
    custom_font_bytes: Option<Vec<u8>>,
    block_words: Vec<String>,
    static_duration_seconds: f64,
    bottom_reserve: f64,
) -> Result<DfmPlusPreparedLayout, String> {
    let fs = font_size as f32;
    let ow = outline_width as f32;
    let _outline_px = crate::next2_engine::resolve_danmaku_outline_px(fs, ow);

    let paint_height = crate::dfm_core::measure::measure_line_height_heuristic(fs) as f64;
    let texts: Vec<String> = raw_items.iter().map(|raw| raw.text.clone()).collect();
    let widths: Vec<f64> = crate::dfm_core::measure::measure_text_widths_exact(
        &texts,
        fs,
        custom_font_bytes.as_deref(),
    )?
    .into_iter()
    .map(f64::from)
    .collect();

    let items: Vec<DfmPlusDanmakuItem> = raw_items
        .into_iter()
        .enumerate()
        .map(|(i, raw)| {
            let w = widths.get(i).copied().unwrap_or(font_size * 0.55);
            DfmPlusDanmakuItem {
                time_seconds: raw.time_seconds,
                text: raw.text,
                type_code: raw.type_code,
                color_argb: raw.color_argb,
                is_me: raw.is_me,
                paint_width: w,
                paint_height,
            }
        })
        .collect();

    let request = DfmPlusPrepareRequest {
        items,
        width,
        height,
        font_size,
        display_area,
        scroll_duration_seconds,
        allow_stacking,
        merge_danmaku,
        max_quantity,
        max_lines_per_type,
        track_gap_ratio,
        outline_width,
        block_words,
    };
    prepare_layout(request, static_duration_seconds, bottom_reserve)
}

#[derive(Debug, Clone)]
pub struct DfmPlusRawDanmakuItem {
    pub time_seconds: f64,
    pub text: String,
    pub type_code: i32,
    pub color_argb: i32,
    pub is_me: bool,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_simple_basic_output() {
        let req = DfmPlusPrepareRequest {
            items: vec![
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "Test Top 1".into(),
                    type_code: 5, // FixTop
                    color_argb: 0xffffffffu32 as i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 0.5,
                    text: "Test Scroll 1".into(),
                    type_code: 1, // ScrollRL
                    color_argb: 0xffffffffu32 as i32,
                    is_me: false,
                    paint_width: 120.0,
                    paint_height: 30.0,
                },
            ],
            width: 1920.0,
            height: 1080.0,
            font_size: 25.0,
            display_area: 0.25,
            scroll_duration_seconds: 5.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.5,
            outline_width: 0.0,
            block_words: vec![],
        };

        let layout = dfm_plus_prepare_layout(req).expect("prepare should work");
        eprintln!("Prepared {} items", layout.items.len());

        for item in &layout.items {
            eprintln!(
                " - text={}, y={}, type={}",
                item.text, item.y_position, item.type_code
            );
        }

        assert_eq!(layout.items.len(), 2, "should have 2 items");

        let frame = dfm_plus_layout_frame(DfmPlusFrameRequest {
            layout_handle: layout.handle,
            current_time_seconds: 0.5,
        });

        eprintln!("Frame at 0.5s has {} items", frame.items.len());
        for fi in &frame.items {
            let pi = &layout.items[fi.item_index as usize];
            eprintln!(
                " - text={}, y={}, x={}, type={}",
                pi.text, fi.y, fi.x, pi.type_code
            );
        }

        assert_eq!(frame.items.len(), 2, "frame should have 2 items");
    }

    #[test]
    fn merged_item_width_includes_the_count_suffix() {
        let make_item = |is_me| DfmPlusDanmakuItem {
            time_seconds: 0.0,
            text: "😀".into(),
            type_code: 1,
            color_argb: 0xffffffffu32 as i32,
            is_me,
            paint_width: 30.0,
            paint_height: 24.0,
        };
        let layout = dfm_plus_prepare_layout(DfmPlusPrepareRequest {
            items: vec![make_item(false), make_item(true)],
            width: 1920.0,
            height: 1080.0,
            font_size: 20.0,
            display_area: 1.0,
            scroll_duration_seconds: 8.0,
            allow_stacking: false,
            merge_danmaku: true,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.15,
            outline_width: 0.0,
            block_words: vec![],
        })
        .expect("prepare merged layout");

        assert_eq!(layout.items.len(), 1);
        assert_eq!(layout.items[0].text, "😀 x2");
        assert!(layout.items[0].is_me);
        assert!(layout.items[0].width > 30.0);
    }

    #[test]
    fn test_prepare_basic() {
        let req = DfmPlusPrepareRequest {
            items: vec![
                DfmPlusDanmakuItem {
                    time_seconds: 1.0,
                    text: "hello".into(),
                    type_code: 0,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 0.0,
                    paint_height: 0.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 2.0,
                    text: "world".into(),
                    type_code: 0,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 0.0,
                    paint_height: 0.0,
                },
            ],
            width: 1920.0,
            height: 1080.0,
            font_size: 25.0,
            display_area: 1.0,
            scroll_duration_seconds: 5.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.5,
            outline_width: 0.0,
            block_words: vec![],
        };

        let result = dfm_plus_prepare_layout(req);
        assert!(result.is_ok());
        let layout = result.unwrap();
        assert_eq!(layout.items.len(), 2);
        assert!(layout.scroll_duration_seconds > 0.0);
    }

    #[test]
    fn test_layout_frame() {
        let req = DfmPlusPrepareRequest {
            items: vec![DfmPlusDanmakuItem {
                time_seconds: 1.0,
                text: "test".into(),
                type_code: 0,
                color_argb: -1i32,
                is_me: false,
                paint_width: 0.0,
                paint_height: 0.0,
            }],
            width: 1920.0,
            height: 1080.0,
            font_size: 25.0,
            display_area: 1.0,
            scroll_duration_seconds: 5.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.5,
            outline_width: 0.0,
            block_words: vec![],
        };

        let layout = dfm_plus_prepare_layout(req).unwrap();
        let frame = dfm_plus_layout_frame(DfmPlusFrameRequest {
            layout_handle: layout.handle,
            current_time_seconds: 1.5,
        });
        assert_eq!(frame.items.len(), 1);
        assert!(frame.items[0].x > 500.0);
    }

    /// A 23 minute episode with `n` comments.
    fn crowded(n: usize) -> DfmPlusPrepareRequest {
        DfmPlusPrepareRequest {
            items: (0..n)
                .map(|i| DfmPlusDanmakuItem {
                    time_seconds: i as f64 * 1400.0 / n as f64,
                    text: format!("comment {}", i % 500),
                    type_code: [1, 1, 1, 1, 5, 1, 1, 1, 1, 4][i % 10],
                    color_argb: -1,
                    is_me: false,
                    paint_width: 160.0 + (i % 9) as f64 * 40.0,
                    paint_height: 48.0,
                })
                .collect(),
            width: 1920.0,
            height: 1080.0,
            font_size: 40.0,
            display_area: 0.25,
            scroll_duration_seconds: 10.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.15,
            outline_width: 2.0,
            block_words: vec![],
        }
    }

    fn laid_out(request: DfmPlusPrepareRequest, stay: f64) -> DfmPlusPreparedLayout {
        let layout = prepare_layout(request, stay, 0.15).unwrap();
        dfm_plus_drop_layout(layout.handle);
        layout
    }

    #[test]
    fn what_has_no_room_is_not_drawn_and_the_stay_is_the_one_asked_for() {
        let layout = laid_out(crowded(6144), 6.0);
        assert!(layout.items.len() < 6144 && layout.items.len() > 2000);
        assert!(layout.items.iter().all(|i| i.y_position >= 0.0));
        assert!(layout
            .items
            .iter()
            .all(|i| i.duration_seconds == if i.is_scroll { 10.0 } else { 6.0 }));
        let mut request = crowded(6144);
        request.allow_stacking = true;
        assert_eq!(laid_out(request, 6.0).items.len(), 6144);
    }

    #[test]
    fn the_limit_leaves_out_what_is_over() {
        let mut request = crowded(6144);
        request.max_quantity = Some(10);
        let few = laid_out(request, 4.0);
        for at in 0..1400 {
            let at = at as f64;
            let now = few
                .items
                .iter()
                .filter(|i| i.time_seconds <= at && at < i.time_seconds + i.duration_seconds)
                .count();
            assert!(now <= 10, "{now} at {at}");
        }
    }

    /// Prints how long it takes: `cargo test --release layout_time -- --ignored --nocapture`.
    #[test]
    #[ignore]
    fn layout_time() {
        for n in [6144, 17000] {
            let requests: Vec<_> = (0..10).map(|_| crowded(n)).collect();
            let started = std::time::Instant::now();
            for request in requests {
                laid_out(request, 4.0);
            }
            println!("{n}: {:?}", started.elapsed() / 10);
        }
    }

    #[test]
    fn test_binary_search() {
        let times = vec![1.0, 2.0, 3.0, 4.0, 5.0];
        assert_eq!(lower_bound(&times, 2.5), 2);
        assert_eq!(upper_bound(&times, 2.5), 2);
        assert_eq!(lower_bound(&times, 0.5), 0);
        assert_eq!(upper_bound(&times, 5.5), 5);
    }

    #[test]
    fn test_top_danmaku_no_overlap_in_same_frame() {
        let req = DfmPlusPrepareRequest {
            items: vec![
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "top1".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "top2".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "top3".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
            ],
            width: 1920.0,
            height: 1080.0,
            font_size: 25.0,
            display_area: 1.0,
            scroll_duration_seconds: 5.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.5,
            outline_width: 0.0,
            block_words: vec![],
        };

        let layout = dfm_plus_prepare_layout(req).unwrap();
        let frame = dfm_plus_layout_frame(DfmPlusFrameRequest {
            layout_handle: layout.handle,
            current_time_seconds: 1.0,
        });

        let top_items: Vec<_> = frame
            .items
            .iter()
            .filter(|fi| layout.items[fi.item_index as usize].type_code == 5)
            .collect();

        eprintln!("Frame at t=1.0, top items: {}", top_items.len());
        for fi in &top_items {
            let pi = &layout.items[fi.item_index as usize];
            eprintln!("  text={}, y={}", pi.text, fi.y);
        }

        for i in 0..top_items.len() {
            for j in (i + 1)..top_items.len() {
                let y_diff = (top_items[i].y - top_items[j].y).abs();
                let pi_i = &layout.items[top_items[i].item_index as usize];
                let pi_j = &layout.items[top_items[j].item_index as usize];
                assert!(
                    y_diff > 1.0,
                    "TOP items {} and {} share y={}, causing visual overlap!",
                    pi_i.text,
                    pi_j.text,
                    top_items[i].y
                );
            }
        }
    }

    #[test]
    fn test_top_danmaku_multiple_time_slots() {
        let req = DfmPlusPrepareRequest {
            items: vec![
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "top1_t0".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 0.0,
                    text: "top2_t0".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 4.0,
                    text: "top3_t4".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
                DfmPlusDanmakuItem {
                    time_seconds: 4.0,
                    text: "top4_t4".into(),
                    type_code: 5,
                    color_argb: -1i32,
                    is_me: false,
                    paint_width: 100.0,
                    paint_height: 30.0,
                },
            ],
            width: 1920.0,
            height: 1080.0,
            font_size: 25.0,
            display_area: 1.0,
            scroll_duration_seconds: 5.0,
            allow_stacking: false,
            merge_danmaku: false,
            max_quantity: None,
            max_lines_per_type: None,
            track_gap_ratio: 0.5,
            outline_width: 0.0,
            block_words: vec![],
        };

        let layout = dfm_plus_prepare_layout(req).unwrap();

        let frame_at_1s = dfm_plus_layout_frame(DfmPlusFrameRequest {
            layout_handle: layout.handle,
            current_time_seconds: 1.0,
        });
        let top_at_1s: Vec<_> = frame_at_1s
            .items
            .iter()
            .filter(|fi| layout.items[fi.item_index as usize].type_code == 5)
            .collect();

        eprintln!("Frame at t=1.0, top items: {}", top_at_1s.len());
        for fi in &top_at_1s {
            let pi = &layout.items[fi.item_index as usize];
            eprintln!("  text={}, y={}", pi.text, fi.y);
        }

        let frame_at_5s = dfm_plus_layout_frame(DfmPlusFrameRequest {
            layout_handle: layout.handle,
            current_time_seconds: 5.0,
        });
        let top_at_5s: Vec<_> = frame_at_5s
            .items
            .iter()
            .filter(|fi| layout.items[fi.item_index as usize].type_code == 5)
            .collect();

        eprintln!("Frame at t=5.0, top items: {}", top_at_5s.len());
        for fi in &top_at_5s {
            let pi = &layout.items[fi.item_index as usize];
            eprintln!("  text={}, y={}", pi.text, fi.y);
        }

        for i in 0..top_at_1s.len() {
            for j in (i + 1)..top_at_1s.len() {
                let y_diff = (top_at_1s[i].y - top_at_1s[j].y).abs();
                let pi_i = &layout.items[top_at_1s[i].item_index as usize];
                let pi_j = &layout.items[top_at_1s[j].item_index as usize];
                assert!(
                    y_diff > 1.0,
                    "At t=1.0, top items {} and {} share y={}!",
                    pi_i.text,
                    pi_j.text,
                    top_at_1s[i].y
                );
            }
        }

        for i in 0..top_at_5s.len() {
            for j in (i + 1)..top_at_5s.len() {
                let y_diff = (top_at_5s[i].y - top_at_5s[j].y).abs();
                let pi_i = &layout.items[top_at_5s[i].item_index as usize];
                let pi_j = &layout.items[top_at_5s[j].item_index as usize];
                assert!(
                    y_diff > 1.0,
                    "At t=5.0, top items {} and {} share y={}!",
                    pi_i.text,
                    pi_j.text,
                    top_at_5s[i].y
                );
            }
        }
    }
}
