use crate::{Scene, Zone};
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use std::collections::BTreeSet;

#[derive(Clone, Debug, Deserialize, PartialEq, Eq)]
pub struct Window {
    pub id: u64,
    pub app_id: Option<String>,
    pub position: [i32; 2],
    pub size: [u32; 2],
    pub mode: String,
    pub is_widget: bool,
    pub suspended: bool,
    pub is_focused: bool,
}

impl Window {
    fn movable(&self) -> bool {
        self.mode == "Normal" && !self.is_widget && !self.suspended
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct Move {
    pub id: u64,
    pub zone: String,
    pub from: [i32; 2],
    pub to: [i32; 2],
}

#[derive(Clone, Copy)]
struct Rect {
    x: i64,
    y: i64,
    w: i64,
    h: i64,
}

impl From<&Window> for Rect {
    fn from(win: &Window) -> Self {
        Self {
            x: win.position[0].into(),
            y: win.position[1].into(),
            w: win.size[0].into(),
            h: win.size[1].into(),
        }
    }
}

// Candidate centers are at the top/left margin or just past an obstacle.
// Work in integer pixels and round half-pixel gaps outwards.
fn first_fit(zone: &Zone, rect: Rect, occupied: &[Rect]) -> Option<Rect> {
    let gap = i64::from(zone.gap);
    let [cx, cy] = zone.center.map(i64::from);
    let [width, height] = zone.size.map(i64::from);
    let dx = width - rect.w - 2 * gap;
    let dy = height - rect.h - 2 * gap;
    if dx < 0 || dy < 0 {
        return None;
    }
    let left = cx - dx / 2;
    let top = cy + dy / 2;
    let mut xs = BTreeSet::from([left]);
    let mut ys = BTreeSet::from([top]);
    let mut forbidden = Vec::new();
    for other in occupied {
        let w = (rect.w + other.w + 1) / 2 + gap;
        let h = (rect.h + other.h + 1) / 2 + gap;
        let (l, r, b, t) = (other.x - w, other.x + w, other.y - h, other.y + h);
        if r <= left || l >= cx + dx / 2 || t <= cy - dy / 2 || b >= top {
            continue;
        }
        forbidden.push((l, r, b, t));
        if r <= cx + dx / 2 {
            xs.insert(r);
        }
        if b >= cy - dy / 2 {
            ys.insert(b);
        }
    }
    for y in ys.into_iter().rev() {
        for &x in &xs {
            if forbidden
                .iter()
                .all(|&(l, r, b, t)| x <= l || x >= r || y <= b || y >= t)
            {
                return Some(Rect { x, y, ..rect });
            }
        }
    }
    None
}

/// First-fit packing per zone in stable ID order. Fail the entire plan on overflow.
/// Unmatched windows and non-normal frames keep their occupied rectangles.
pub fn plan(scene: &Scene, windows: &[Window]) -> Result<Vec<Move>> {
    scene.validate()?;
    let mut ids = BTreeSet::new();
    let mut occupied = Vec::new();
    let mut pending = Vec::new();
    for win in windows {
        ensure!(
            ids.insert(win.id) && !win.size.contains(&0),
            "invalid or duplicate window {}",
            win.id
        );
        let zone = scene.zones.iter().find(|zone| {
            win.movable()
                && win
                    .app_id
                    .as_ref()
                    .is_some_and(|id| zone.apps.iter().any(|a| a.eq_ignore_ascii_case(id)))
        });
        if let Some(zone) = zone {
            pending.push((zone, win));
        } else {
            occupied.push(Rect::from(win));
        }
    }
    pending.sort_by_key(|(z, w)| (&z.name, w.id));
    let mut moves = Vec::new();
    for (zone, win) in pending {
        let rect = first_fit(zone, win.into(), &occupied).with_context(|| {
            format!(
                "no space in {:?} for window {} ({}x{})",
                zone.name, win.id, win.size[0], win.size[1]
            )
        })?;
        occupied.push(rect);
        let to = [rect.x.try_into()?, rect.y.try_into()?];
        if win.position != to {
            moves.push(Move {
                id: win.id,
                zone: zone.name.clone(),
                from: win.position,
                to,
            });
        }
    }
    Ok(moves)
}
