//! Where each comment goes: scrolling, top and bottom comments share one set of rows, nothing is drawn over anything else,
//! and what has no room is left out (unless stacking is allowed).
use std::cmp::Reverse;
use std::collections::BinaryHeap;

use crate::dfm_core::model::{DanmakuItem, DanmakuType, GlobalFlags};

/// Marks a comment that did not get a place.
const NO_ROOM: u32 = 99;

/// The space comments may use and how to fill it.
#[derive(Debug, Clone, Copy)]
pub struct PlaceRules {
    pub width: f32,
    pub height: f32,
    /// Part of the height, from the top, for scrolling and top comments; 0 or less is a single row.
    pub display_area: f32,
    /// Part of the height kept free at the bottom (for subtitles); bottom comments stack up from that line.
    pub bottom_reserve: f32,
    /// Space between two rows, as a part of a row.
    pub gap_ratio: f32,
    /// Draw what has no room over the row that empties first instead of leaving it out.
    pub allow_stacking: bool,
    /// At most this many on screen at the same moment, all kinds together.
    pub max_on_screen: Option<u32>,
    /// Distance from the top edge to the first row.
    pub margin: f32,
}

/// A scrolling comment that is still in its row.
#[derive(Debug, Clone, Copy)]
struct Scroll {
    start: i64,
    end: i64,
    width: f32,
    step: f32,
    rightward: bool,
}

impl Scroll {
    fn of(item: &DanmakuItem) -> Self {
        Self {
            start: item.time_ms,
            end: item.time_ms + item.duration_ms,
            width: item.paint_width,
            step: item.step_x.max(f32::EPSILON),
            rightward: item.danmaku_type == DanmakuType::ScrollLR,
        }
    }

    /// How far the front has come at `at`, measured from the edge it enters at.
    fn front(&self, at: i64) -> f32 {
        (at - self.start) as f32 * self.step
    }

    /// How far the tail has come: it is fully on screen from 0 on.
    fn tail(&self, at: i64) -> f32 {
        self.front(at) - self.width
    }

    /// Both in one row: would they touch at any time?
    fn hits(&self, other: &Scroll, view_width: f32) -> bool {
        let (first, second) = if self.start <= other.start {
            (self, other)
        } else {
            (other, self)
        };
        if second.start >= first.end {
            return false;
        }
        if first.rightward != second.rightward {
            return true;
        }
        // The later one must not touch the tail when it enters, nor catch up with it before it is gone.
        first.tail(second.start) < 0.0 || second.front(first.end) > view_width
    }
}

/// A top or bottom comment that has its place.
#[derive(Debug, Clone, Copy)]
struct Fixed {
    start: i64,
    end: i64,
    left: f32,
    right: f32,
    top: f32,
    bottom: f32,
}

impl Fixed {
    /// Would a scrolling comment in the row `top..bottom` run through this one?
    fn hits(&self, scroll: &Scroll, top: f32, bottom: f32, view_width: f32) -> bool {
        if top >= self.bottom || bottom <= self.top {
            return false;
        }
        let (left, right) = if scroll.rightward {
            (view_width - self.right, view_width - self.left)
        } else {
            (self.left, self.right)
        };
        // Its front reaches the comment's near edge, then its tail leaves the far edge.
        let from = scroll.start + ((view_width - right) / scroll.step) as i64;
        let to = scroll.start + ((view_width + scroll.width - left) / scroll.step) as i64;
        from < self.end && to > self.start
    }
}

/// Gives every comment that is not filtered yet a height, or filters it when there is no room. `is_me` (by the item's
/// index) marks the viewer's own comments: those are always shown.
pub fn place(items: &mut [DanmakuItem], is_me: &[bool], flags: &GlobalFlags, rules: &PlaceRules) {
    let mut order: Vec<usize> = (0..items.len())
        .filter(|&i| !items[i].is_filtered)
        .collect();
    order.sort_by_key(|&i| items[i].time_ms);
    let Some(&any) = order.first() else { return };

    let row_height = items[any].paint_height.max(1.0);
    let step = row_height * (1.0 + rules.gap_ratio.max(0.0));
    let bottom_line = rules.height * (1.0 - rules.bottom_reserve.clamp(0.0, 0.9));
    let area = (rules.height * rules.display_area).min(bottom_line);
    let rows = if rules.display_area <= 0.001 {
        1
    } else {
        (((area - rules.margin) / step) as usize).max(1)
    };
    // Top and bottom comments get a quarter of the rows each; with stacking they may use all of them.
    let fixed_rows = if rules.allow_stacking {
        rows
    } else {
        (rows / 4).max(1)
    };
    let mine = |item: &DanmakuItem| is_me.get(item.index as usize).copied().unwrap_or(false);

    // Top and bottom comments first: scrolling ones go around them.
    let mut free_at = [vec![i64::MIN; fixed_rows], vec![i64::MIN; fixed_rows]];
    let mut fixed: Vec<Fixed> = Vec::new();
    let mut longest = 0;
    for &i in &order {
        let item = &mut items[i];
        let top_side = match item.danmaku_type {
            DanmakuType::FixTop => true,
            DanmakuType::FixBottom => false,
            DanmakuType::Special => {
                leave_out(item);
                continue;
            }
            _ => continue,
        };
        let ends = &mut free_at[usize::from(!top_side)];
        let row = match ends.iter().position(|&end| item.time_ms >= end) {
            Some(row) => row,
            None if rules.allow_stacking || mine(item) => earliest(ends),
            None => {
                leave_out(item);
                continue;
            }
        };
        let end = item.time_ms + item.duration_ms;
        ends[row] = ends[row].max(end);
        let y = if top_side {
            rules.margin + row as f32 * step
        } else {
            bottom_line - rules.margin - row_height - row as f32 * step
        };
        show(item, y, flags);
        longest = longest.max(item.duration_ms);
        fixed.push(Fixed {
            start: item.time_ms,
            end,
            left: (rules.width - item.paint_width) / 2.0,
            right: (rules.width + item.paint_width) / 2.0,
            top: y,
            bottom: y + row_height,
        });
    }

    // Then everything in the order it appears, so that the limit counts all kinds together.
    let mut tracks: Vec<Vec<Scroll>> = vec![Vec::new(); rows];
    let mut on_screen: BinaryHeap<Reverse<i64>> = BinaryHeap::new();
    for &i in &order {
        let item = &mut items[i];
        if item.is_filtered {
            continue;
        }
        let now = item.time_ms;
        let own = mine(item);
        if let Some(limit) = rules.max_on_screen {
            while on_screen.peek().is_some_and(|end| end.0 <= now) {
                on_screen.pop();
            }
            if on_screen.len() >= limit as usize && !own {
                leave_out(item);
                continue;
            }
        }
        if item.danmaku_type.is_scroll() {
            let scroll = Scroll::of(item);
            for track in tracks.iter_mut() {
                track.retain(|other| other.end > now);
            }
            let near = &fixed[fixed.partition_point(|f| f.start < now - longest)..];
            let clear = |row: usize| {
                let top = rules.margin + row as f32 * step;
                rules.allow_stacking
                    || !near
                        .iter()
                        .take_while(|f| f.start < scroll.end)
                        .any(|f| f.hits(&scroll, top, top + row_height, rules.width))
            };
            let free = (0..rows).find(|&row| {
                !tracks[row]
                    .iter()
                    .any(|other| scroll.hits(other, rules.width))
                    && clear(row)
            });
            let row = match free {
                Some(row) => row,
                None if rules.allow_stacking || own => least_behind(&tracks, now),
                None => {
                    leave_out(item);
                    continue;
                }
            };
            tracks[row].push(scroll);
            show(item, rules.margin + row as f32 * step, flags);
        }
        on_screen.push(Reverse(now + item.duration_ms));
    }
}

fn show(item: &mut DanmakuItem, y: f32, flags: &GlobalFlags) {
    item.y = y;
    item.is_shown = true;
    item.flags.visible = flags.visible_flag;
}

fn leave_out(item: &mut DanmakuItem) {
    item.is_filtered = true;
    item.filter_param = NO_ROOM;
}

fn earliest(ends: &[i64]) -> usize {
    (0..ends.len()).min_by_key(|&row| ends[row]).unwrap_or(0)
}

/// The row that has room for another comment first: the one whose last tail is furthest in.
fn least_behind(tracks: &[Vec<Scroll>], now: i64) -> usize {
    let behind = |row: usize| {
        tracks[row]
            .iter()
            .map(|other| -other.tail(now) / other.step)
            .fold(f32::MIN, f32::max)
    };
    (0..tracks.len())
        .min_by(|&a, &b| behind(a).total_cmp(&behind(b)))
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    const W: f32 = 1920.0;
    const ROW: f32 = 48.0;

    fn rules() -> PlaceRules {
        PlaceRules {
            width: W,
            height: 1080.0,
            display_area: 0.25,
            bottom_reserve: 0.15,
            gap_ratio: 0.15,
            allow_stacking: false,
            max_on_screen: None,
            margin: 2.0,
        }
    }

    fn item(time_ms: i64, width: f32, kind: DanmakuType) -> DanmakuItem {
        let duration = if kind.is_scroll() { 10_000 } else { 4_000 };
        let mut item = DanmakuItem::new(time_ms, "x".into(), 0xffff_ffff, 40.0, kind, duration);
        item.paint_width = width;
        item.paint_height = ROW;
        item.step_x = (W + width) / duration as f32;
        item
    }

    fn run(mut items: Vec<DanmakuItem>, rules: &PlaceRules) -> Vec<DanmakuItem> {
        for (i, item) in items.iter_mut().enumerate() {
            item.index = i as u32;
        }
        place(&mut items, &[], &GlobalFlags::default(), rules);
        items
    }

    fn shown(items: &[DanmakuItem]) -> usize {
        items.iter().filter(|i| !i.is_filtered).count()
    }

    fn left(item: &DanmakuItem, at: i64) -> f32 {
        match item.danmaku_type {
            DanmakuType::ScrollRL => W - (at - item.time_ms) as f32 * item.step_x,
            DanmakuType::ScrollLR => {
                (at - item.time_ms) as f32 * item.step_x - item.paint_width
            }
            _ => (W - item.paint_width) / 2.0,
        }
    }

    /// Pairs drawn over each other at any quarter of a second.
    fn overlaps(items: &[DanmakuItem]) -> usize {
        let last = items.iter().map(|i| i.time_ms).max().unwrap_or(0) + 10_000;
        let mut found = 0;
        for at in (0..last).step_by(250) {
            let now: Vec<&DanmakuItem> = items
                .iter()
                .filter(|i| !i.is_filtered && i.time_ms <= at && at < i.time_ms + i.duration_ms)
                .collect();
            for (n, a) in now.iter().enumerate() {
                for b in &now[n + 1..] {
                    let (x, y) = (left(a, at), left(b, at));
                    let across = x + a.paint_width > y + 1.0 && y + b.paint_width > x + 1.0;
                    if across && (a.y - b.y).abs() < ROW - 0.5 {
                        found += 1;
                    }
                }
            }
        }
        found
    }

    /// A crowded minute: about twelve a second, some at the top and the bottom.
    fn crowd() -> Vec<DanmakuItem> {
        (0..720)
            .map(|n: i64| {
                let kind = match n % 15 {
                    3 | 11 => DanmakuType::FixTop,
                    7 => DanmakuType::FixBottom,
                    13 => DanmakuType::ScrollLR,
                    _ => DanmakuType::ScrollRL,
                };
                item(n * 83, 120.0 + ((n * 37) % 11) as f32 * 45.0, kind)
            })
            .collect()
    }

    #[test]
    fn a_crowd_never_overlaps_and_every_row_is_used() {
        for area in [0.0, 0.125, 0.25, 0.5, 0.75, 1.0] {
            let rules = PlaceRules {
                display_area: area,
                ..rules()
            };
            let items = run(crowd(), &rules);
            assert_eq!(overlaps(&items), 0, "area {area}");
            assert!(items.iter().all(|i| i.is_filtered || i.y >= 0.0));
        }
        // A quarter of the screen: four rows, all of them busy, scrolling comments get around the top ones.
        let items = run(crowd(), &rules());
        let mut rows: Vec<i32> = items
            .iter()
            .filter(|i| !i.is_filtered && i.danmaku_type == DanmakuType::ScrollRL)
            .map(|i| i.y as i32)
            .collect();
        rows.sort_unstable();
        let first = rows.iter().filter(|&&y| y == 2).count();
        rows.dedup();
        assert_eq!(rows.len(), 4, "{rows:?}");
        // A top comment is there nearly all the time, a few scrolling ones still get past.
        assert!(first > 0, "{first}");
    }

    #[test]
    fn a_full_row_keeps_what_it_has_and_the_new_one_is_left_out() {
        let rules = PlaceRules {
            display_area: 0.0,
            ..rules()
        };
        let items = run(
            vec![
                item(0, 600.0, DanmakuType::ScrollRL),
                item(200, 300.0, DanmakuType::ScrollRL),
                item(6000, 300.0, DanmakuType::ScrollRL),
            ],
            &rules,
        );
        assert!(!items[0].is_filtered);
        assert!(items[1].is_filtered, "no room yet");
        assert!(!items[2].is_filtered, "the first one's tail is in by now");
    }

    #[test]
    fn a_faster_one_does_not_catch_up() {
        // The long one is quicker (same time across): entering right behind the tail it would run into it.
        let rules = PlaceRules {
            display_area: 0.0,
            ..rules()
        };
        let slow = item(0, 100.0, DanmakuType::ScrollRL);
        let tail_in = (100.0 / slow.step_x) as i64 + 5;
        let items = run(vec![slow, item(tail_in, 1500.0, DanmakuType::ScrollRL)], &rules);
        assert!(items[1].is_filtered);
    }

    #[test]
    fn top_and_bottom_take_a_quarter_of_the_rows_and_the_rest_is_left_out() {
        let many = |kind| (0..6).map(|n| item(n * 100, 400.0, kind)).collect::<Vec<_>>();
        // Four rows: one each.
        assert_eq!(shown(&run(many(DanmakuType::FixTop), &rules())), 1);
        assert_eq!(shown(&run(many(DanmakuType::FixBottom), &rules())), 1);
        // The whole screen above the subtitles: sixteen rows, four each.
        let full = PlaceRules {
            display_area: 1.0,
            ..rules()
        };
        let top = run(many(DanmakuType::FixTop), &full);
        assert_eq!(shown(&top), 4);
        assert!(top[..4].windows(2).all(|p| p[1].y > p[0].y));
    }

    #[test]
    fn bottom_comments_stack_up_from_the_subtitle_line_or_the_edge() {
        let two = || {
            vec![
                item(0, 400.0, DanmakuType::FixBottom),
                item(100, 400.0, DanmakuType::FixBottom),
            ]
        };
        let full = PlaceRules {
            display_area: 1.0,
            ..rules()
        };
        let above = run(two(), &full);
        assert!(above[0].y + ROW <= 918.0 && above[0].y > 918.0 - 2.0 * ROW, "{}", above[0].y);
        assert!(above[1].y < above[0].y);
        // They do not follow the display area.
        assert_eq!(run(two(), &rules())[0].y, above[0].y);
        let edge = PlaceRules {
            bottom_reserve: 0.0,
            ..rules()
        };
        let edge = run(two(), &edge);
        assert!(edge[0].y + ROW <= 1080.0 && edge[0].y > 1080.0 - 2.0 * ROW, "{}", edge[0].y);
    }

    #[test]
    fn scrolling_comments_keep_out_of_the_subtitle_strip_only_when_asked() {
        let lowest = |reserve| {
            let rules = PlaceRules {
                display_area: 1.0,
                bottom_reserve: reserve,
                ..rules()
            };
            run(crowd(), &rules)
                .iter()
                .filter(|i| !i.is_filtered && i.danmaku_type.is_scroll())
                .map(|i| i.y + ROW)
                .fold(0.0, f32::max)
        };
        assert!(lowest(0.15) <= 918.0);
        assert!(lowest(0.0) > 960.0 && lowest(0.0) <= 1080.0);
    }

    #[test]
    fn a_scrolling_comment_goes_around_a_top_one() {
        let items = run(
            vec![
                item(0, 300.0, DanmakuType::ScrollRL),
                item(4_000, 500.0, DanmakuType::FixTop),
                item(9_000, 300.0, DanmakuType::ScrollRL),
            ],
            &rules(),
        );
        assert_eq!(items[1].y, 2.0);
        assert!(items[0].y > 2.0, "it would be in the middle at the same time");
        assert_eq!(items[2].y, 2.0, "gone before this one gets there");
    }

    #[test]
    fn with_stacking_nothing_is_left_out() {
        let rules = PlaceRules {
            allow_stacking: true,
            ..rules()
        };
        let items = run(crowd(), &rules);
        assert_eq!(shown(&items), items.len());
        assert!(items.iter().all(|i| i.y >= 0.0 && i.y < 1080.0));
        // The spill goes to the row that empties first, not all to one.
        let count = |y: f32| items.iter().filter(|i| i.danmaku_type.is_scroll() && (i.y - y).abs() < 1.0).count();
        let step = ROW * 1.15;
        let rows: Vec<usize> = (0..4).map(|r| count(2.0 + r as f32 * step)).collect();
        assert!(rows.iter().all(|&n| n > 80), "{rows:?}");
    }

    #[test]
    fn the_limit_counts_everything_on_screen() {
        for limit in [10, 20, 40] {
            let rules = PlaceRules {
                display_area: 1.0,
                max_on_screen: Some(limit),
                ..rules()
            };
            let items = run(crowd(), &rules);
            let most = (0..70_000)
                .step_by(100)
                .map(|at| {
                    items
                        .iter()
                        .filter(|i| !i.is_filtered && i.time_ms <= at && at < i.time_ms + i.duration_ms)
                        .count()
                })
                .max()
                .unwrap();
            assert_eq!(most, limit as usize);
        }
        // An old one that is over makes room.
        let rules = PlaceRules {
            max_on_screen: Some(1),
            ..rules()
        };
        let items = run(
            vec![
                item(0, 100.0, DanmakuType::ScrollRL),
                item(5_000, 100.0, DanmakuType::FixTop),
                item(10_000, 100.0, DanmakuType::ScrollRL),
            ],
            &rules,
        );
        assert_eq!(
            items.iter().map(|i| i.is_filtered).collect::<Vec<_>>(),
            [false, true, false]
        );
    }

    #[test]
    fn the_gap_changes_the_number_of_rows() {
        let rows = |gap| {
            let rules = PlaceRules {
                gap_ratio: gap,
                ..rules()
            };
            let mut ys: Vec<i32> = run(crowd(), &rules)
                .iter()
                .filter(|i| !i.is_filtered && i.danmaku_type.is_scroll())
                .map(|i| i.y as i32)
                .collect();
            ys.sort_unstable();
            ys.dedup();
            ys.len()
        };
        assert_eq!((rows(0.0), rows(0.15), rows(0.5)), (5, 4, 3));
    }

    #[test]
    fn the_viewers_own_comment_is_always_shown() {
        let mut items: Vec<DanmakuItem> = (0..8)
            .map(|n| item(n * 10, 900.0, DanmakuType::ScrollRL))
            .collect();
        for (i, item) in items.iter_mut().enumerate() {
            item.index = i as u32;
        }
        let mut is_me = vec![false; 8];
        is_me[7] = true;
        place(&mut items, &is_me, &GlobalFlags::default(), &rules());
        assert!(!items[7].is_filtered);
        assert!(items[5].is_filtered);
    }

    #[test]
    fn already_filtered_ones_take_no_room() {
        let mut items = vec![
            item(0, 900.0, DanmakuType::FixTop),
            item(10, 900.0, DanmakuType::FixTop),
        ];
        items[0].is_filtered = true;
        let items = run(items, &rules());
        assert!(items[0].is_filtered && !items[1].is_filtered);
    }
}
