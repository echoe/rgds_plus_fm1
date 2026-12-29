#!/bin/bash
# Builds the FM-1 emulator as a PortMaster port for aarch64 handhelds.
#
#   bash build_fm1.sh [firmware.fwsc ...]
#
# Named firmware (or every .fwsc here) is used only to optimize the emulator.
# Optional, beside this script: gameinfo.xml and fm1-view.png.
# Needs: git, podman, zip, python3 (plus qemu-user-static on x86).
set -euo pipefail
shopt -s nullglob

# ---- 1. Training firmware ---------------------------------------------------
[ $# -gt 0 ] || set -- ./*.fwsc
[ $# -gt 0 ] || { echo "Put at least one .fwsc file in this folder"; exit 1; }

# ---- 2. Emulator source, pinned --------------------------------------------
[ -d fm1-emu ] || git clone https://github.com/joakimeriksson/fm1-emu
git -C fm1-emu checkout -qf 80943d6
git -C fm1-emu reset --hard -q 80943d6
rm -rf fm1-emu/train; mkdir -p fm1-emu/train fm1-emu/crates/minifb-sdl/src fm1-menu/src
if ! grep -q "let mut grab: Option<Ctl> = None;" fm1-emu/crates/fm1-live/src/main.rs; then
    echo "ERROR: fm1-live main.rs is not pristine after reset"
    git -C fm1-emu rev-parse HEAD
    git -C fm1-emu status --porcelain
    grep -n "struct Grab\|let mut grab" fm1-emu/crates/fm1-live/src/main.rs || true
    exit 1
fi
rm -rf fm1-emu/train; mkdir -p fm1-emu/train fm1-emu/crates/minifb-sdl/src fm1-menu/src
n=0; for f in "$@"; do n=$((n+1)); cp "$f" "fm1-emu/train/$n.fwsc"; done

# ---- 3. SDL2 window and gamepad pointer (replaces minifb) -------------------
cat > fm1-emu/crates/minifb-sdl/Cargo.toml <<'SHIM'
[package]
name = "minifb-sdl"
version = "0.1.0"
edition = "2021"
[lib]
name = "minifb"
[dependencies]
sdl2 = { version = "0.37", features = ["unsafe_textures"] }
SHIM
cat > fm1-emu/crates/minifb-sdl/src/lib.rs <<'SHIM'
//! The part of minifb's API that fm1-live uses, on SDL2.
use sdl2::{controller::{Button, GameController}, event::Event, keyboard::Scancode as S, pixels::PixelFormatEnum as P, render::*};
use std::time::{Duration, Instant};
macro_rules! keys { ($($k:ident=$s:ident),*) => {
    #[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)] pub enum Key { $($k),* }
    const KEYS: &[(Key, S)] = &[$((Key::$k, S::$s)),*];
}}
keys!(A=A,D=D,E=E,F=F,G=G,H=H,J=J,K=K,L=L,O=O,P=P,S=S,T=T,U=U,W=W,X=X,Y=Y,Z=Z,
 Key0=Num0,Key1=Num1,Key2=Num2,Key3=Num3,Key4=Num4,Key5=Num5,Key6=Num6,Key7=Num7,Key8=Num8,Key9=Num9,
 F1=F1,F2=F2,F3=F3,F4=F4,Apostrophe=Apostrophe,Backspace=Backspace,Comma=Comma,Delete=Delete,Down=Down,Up=Up,Left=Left,Right=Right,
 Escape=Escape,LeftShift=LShift,RightShift=RShift,Period=Period,Semicolon=Semicolon,Space=Space);
#[derive(Clone, Copy, PartialEq)] pub enum KeyRepeat { Yes, No }
#[derive(Clone, Copy)] pub enum MouseButton { Left, Right }
#[derive(Clone, Copy)] pub enum MouseMode { Pass, Clamp }
#[derive(Clone, Copy, Default)] pub enum ScaleMode { #[default] UpperLeft }
#[derive(Default)] pub struct WindowOptions { pub resize: bool, pub scale_mode: ScaleMode }

pub struct Window {
    tex: Option<(Texture, usize, usize)>, canvas: WindowCanvas, pump: sdl2::EventPump, _pad: Vec<GameController>,
    _sdl: sdl2::Sdl, _video: sdl2::VideoSubsystem, _gc: sdl2::GameControllerSubsystem,
    panels: bool, vwin: (u32, u32),
    top: u8, // panels mode only: 2 = zoomed LCD, 1 = mirror, 0 = off
    size: (usize, usize), open: bool, down: Vec<Key>, pressed: Vec<(Key, bool)>,
    mouse: (f32, f32), buttons: [bool; 2], wheel: f32, frame: Duration, last: Instant, cursor: bool, held: f32,
    touches: Vec<((i64, i64), (f32, f32))>, primary_touch: Option<(i64, i64)>,
}
impl Window {
    pub fn new(title: &str, w: usize, h: usize, _o: WindowOptions) -> Result<Self, String> {
        let _ = sdl2::hint::set("SDL_TOUCH_MOUSE_EVENTS", "0");
        let sdl = sdl2::init()?;
        let video = sdl.video()?;
        // BananaOS panels mode (launcher set SDL_BANANA_PANELS + evdev):
        // ONE native window over both panels, exactly as FFMM --native does.
        let panels = std::env::var_os("SDL_BANANA_PANELS").is_some_and(|v| !v.is_empty());
        let top_env = std::env::var("FM1_TOP").unwrap_or_default().to_ascii_lowercase();
        let top: u8 = match top_env.as_str() { "mirror" => 1, "off" | "black" | "none" => 0, _ => 2 };
        eprintln!("SDL video: {}, screens: {}, panels: {}", video.current_video_driver(), video.num_video_displays()?, panels);
        let gc = sdl.game_controller()?;
        let pad = (0..gc.num_joysticks()?).filter_map(|i| gc.open(i).ok()).collect();
        let (canvas, vwin) = if panels {
            let b = video.display_bounds(0)?;
            let win = video.window(title, b.width(), b.height()).build().map_err(|e| e.to_string())?;
            (win.into_canvas().software().build().map_err(|e| e.to_string())?, (b.width(), b.height()))
        } else {
            let screen: i32 = std::env::var("FM1_DISPLAY").ok().and_then(|s| s.parse().ok()).unwrap_or(0);
            let b = video.display_bounds(screen.min(video.num_video_displays()? - 1))?;
            let win = video.window(title, b.width(), b.height()).position(b.x(), b.y()).fullscreen_desktop().build().map_err(|e| e.to_string())?;
            (win.into_canvas().build().map_err(|e| e.to_string())?, (b.width(), b.height()))
        };
        Ok(Window { tex: None, canvas, pump: sdl.event_pump()?, _pad: pad, _sdl: sdl, _video: video, _gc: gc, panels, vwin, top, size: (w, h), open: true, down: vec![], pressed: vec![],
            mouse: (0.0, 0.0), buttons: [false; 2], wheel: 0.0, frame: Duration::from_millis(33), last: Instant::now(), cursor: false, held: 0.0, touches: vec![], primary_touch: None })
    }
    pub fn update_with_buffer(&mut self, buf: &[u32], w: usize, h: usize) -> Result<(), String> {
        if self.tex.as_ref().map_or(true, |t| (t.1, t.2) != (w, h)) {
            let lw = if self.panels { w * 2 } else { w };
            self.canvas.set_logical_size(lw as u32, h as u32).map_err(|e| e.to_string())?;
            let t = self.canvas.texture_creator().create_texture_streaming(P::RGB888, w as u32, h as u32).map_err(|e| e.to_string())?;
            self.tex = Some((t, w, h));
        }
        let bytes = unsafe { std::slice::from_raw_parts(buf.as_ptr() as *const u8, w * h * 4) };
        let t = &mut self.tex.as_mut().unwrap().0;
        t.update(None, bytes, w * 4).map_err(|e| e.to_string())?;
        self.canvas.set_draw_color(sdl2::pixels::Color::RGB(0, 0, 0));
        self.canvas.clear();
        if self.panels {
            // Bottom (touch) panel = right half: full panel, unchanged.
            self.canvas.copy(t, None, sdl2::rect::Rect::new(w as i32, 0, w as u32, h as u32))?;
            match self.top {
                2 => {
                    // Top panel = left half: zoomed firmware LCD.
                    // LCD in the 1280x820 panel frame: (370, 42), 480x480.
                    // Scaled by the actual frame size in case that ever changes.
                    let src = sdl2::rect::Rect::new(
                        (370.0 * w as f32 / 1280.0) as i32,
                        (42.0 * h as f32 / 820.0) as i32,
                        ((480.0 * w as f32 / 1280.0) as u32).max(1),
                        ((480.0 * h as f32 / 820.0) as u32).max(1));
                    // Largest square that fits the top half, centred.
                    let side = w.min(h) as u32;
                    let dst = sdl2::rect::Rect::new(((w - side as usize) / 2) as i32, 0, side, side);
                    self.canvas.copy(t, Some(src), Some(dst))?;
                }
                1 => { // mirror (previous behaviour)
                    self.canvas.copy(t, None, sdl2::rect::Rect::new(0, 0, w as u32, h as u32))?;
                }
                _ => {} // off: left half stays at the cleared black
            }
        } else {
            self.canvas.copy(t, None, None)?;
        }
        if self.cursor && self.touches.is_empty() {
            // Gamepad pointer: a ring-like square, dark outline around yellow
            let (x, y, r) = (self.mouse.0 as i32, self.mouse.1 as i32, (w as i32 / 80).max(6));
            let offs: &[i32] = if self.panels { &[w as i32] } else { &[0] };
            for off in offs {
                for (d, col) in [(0, (0, 0, 0)), (1, (255, 220, 0)), (2, (255, 220, 0)), (3, (0, 0, 0))] {
                    self.canvas.set_draw_color(sdl2::pixels::Color::RGB(col.0, col.1, col.2));
                    self.canvas.draw_rect(sdl2::rect::Rect::new(x + *off - r + d, y - r + d, (2 * (r - d)) as u32, (2 * (r - d)) as u32))?;
                }
            }
        }
        // One ring per touching finger
        for (_, (fx, fy)) in self.touches.clone() {
            let (x, y, r) = (fx as i32, fy as i32, (w as i32 / 80).max(6));
            let off: i32 = if self.panels { w as i32 } else { 0 };
            for (d, col) in [(0, (0, 0, 0)), (1, (90, 230, 140)), (2, (90, 230, 140)), (3, (0, 0, 0))] {
                self.canvas.set_draw_color(sdl2::pixels::Color::RGB(col.0, col.1, col.2));
                self.canvas.draw_rect(sdl2::rect::Rect::new(x + off - r + d, y - r + d, (2 * (r - d)) as u32, (2 * (r - d)) as u32))?;
            }
        }
        self.canvas.present();
        std::thread::sleep(self.frame.saturating_sub(self.last.elapsed()));
        self.last = Instant::now();
        self.poll();
        Ok(())
    }
    fn poll(&mut self) {
        self.pressed.clear();
        self.wheel = 0.0;
        let key = |s: S| KEYS.iter().find(|k| k.1 == s).map(|k| k.0);
        let (panels, vwin, frame) = (self.panels, self.vwin, self.tex.as_ref().map_or(self.size, |t| (t.1, t.2)));
        let to_frame = move |x: i32, y: i32| -> (f32, f32) {
            if panels && vwin.0 > 0 && frame.0 > 0 {
                let lx = x as f32 * (2 * frame.0) as f32 / vwin.0 as f32;
                let ly = y as f32 * frame.1 as f32 / vwin.1.max(1) as f32;
                (lx % frame.0 as f32, ly)
            } else { (x as f32, y as f32) }
        };
        let to_frame_norm = move |x: f32, y: f32| -> (f32, f32) {
            // Finger coords are 0..1 over the window; in panels mode the
            // touch panel is the right half, so fold x back onto one panel.
            let lw = if panels { 2 * frame.0 } else { frame.0 };
            let lx = x * lw as f32;
            let lx = if panels && frame.0 > 0 { lx % frame.0 as f32 } else { lx };
            (lx.clamp(0.0, (frame.0.max(1) - 1) as f32), (y * frame.1 as f32).clamp(0.0, (frame.1.max(1) - 1) as f32))
        };
        for e in self.pump.poll_iter() {
            match e {
                Event::Quit { .. } => self.open = false,
                Event::KeyDown { scancode: Some(s), repeat, .. } => if let Some(k) = key(s) {
                    if !repeat { self.down.push(k); }
                    self.pressed.push((k, repeat));
                },
                Event::KeyUp { scancode: Some(s), .. } => if let Some(k) = key(s) { self.down.retain(|d| *d != k); },
                Event::MouseMotion { x, y, .. } => {
                    if !self.panels && self.touches.is_empty() { self.mouse = to_frame(x, y); }
                }
                Event::MouseButtonDown { x, y, .. } | Event::MouseButtonUp { x, y, .. } => {
                    if !self.panels && self.touches.is_empty() { self.mouse = to_frame(x, y); }
                }
                Event::MouseWheel { y, .. } => self.wheel += y as f32,
                Event::FingerDown { touch_id, finger_id, x, y, .. } => {
                    let p = to_frame_norm(x, y);
                    let id = (touch_id, finger_id);
                    if !self.touches.iter().any(|t| t.0 == id) { self.touches.push((id, p)); }
                    if self.primary_touch.is_none() { self.primary_touch = Some(id); self.mouse = p; self.cursor = true; }
                }
                Event::FingerMotion { touch_id, finger_id, x, y, .. } => {
                    let p = to_frame_norm(x, y);
                    let id = (touch_id, finger_id);
                    if let Some(t) = self.touches.iter_mut().find(|t| t.0 == id) { t.1 = p; } else { self.touches.push((id, p)); }
                    if self.primary_touch == Some(id) { self.mouse = p; self.cursor = true; }
                }
                Event::FingerUp { touch_id, finger_id, .. } => {
                    let id = (touch_id, finger_id);
                    self.touches.retain(|t| t.0 != id);
                    if self.primary_touch == Some(id) {
                        match self.touches.first().cloned() {
                            Some(t) => { self.primary_touch = Some(t.0); self.mouse = t.1; }
                            None => self.primary_touch = None,
                        }
                    }
                }
                Event::ControllerButtonDown { button: Button::Start, .. } => {
                    if self._pad.iter().any(|p| p.button(Button::Back)) { self.open = false; }
                }
                Event::ControllerButtonDown { button: b @ (Button::LeftShoulder | Button::RightShoulder), .. } => {
                    if self._pad.iter().any(|p| p.button(Button::Back)) {
                        let _ = std::fs::write("speed.step", if b == Button::RightShoulder { "1" } else { "-1" });
                        self.open = false;
                    } else {
                        // Without Select: turn the knob under the pointer
                        self.wheel += if b == Button::RightShoulder { 1.0 } else { -1.0 };
                    }
                }
                Event::ControllerButtonDown { button: Button::Y, .. } => self.pressed.push((Key::Space, false)),
                _ => {}
            }
        }
        let pinned = self.primary_touch.and_then(|id| {
            self.touches.iter().find(|t| t.0 == id).map(|t| t.1)
        });
        if let Some(p) = pinned { self.mouse = p; }
        let m = self.pump.mouse_state();
        // D-pad or left stick moves the pointer, speeding up while held; A (reported as B) clicks
        use sdl2::controller::Axis;
        let (mut dx, mut dy, mut click, mut play) = (0.0f32, 0.0f32, false, false);
        for p in &self._pad {
            let on = |b| p.button(b) as i32 as f32;
            let stick = |a| { let v = p.axis(a) as f32 / 32767.0; if v.abs() > 0.25 { v } else { 0.0 } };
            dx += on(Button::DPadRight) - on(Button::DPadLeft) + stick(Axis::LeftX);
            dy += on(Button::DPadDown) - on(Button::DPadUp) + stick(Axis::LeftY);
            click |= p.button(if std::env::var("FM1_SWAP_AB").is_ok_and(|v| v == "0") { Button::A } else { Button::B });
            play |= p.button(Button::Y);
        }
        // Y holds PLAY (the emulator's Space key) for as long as it is down
        if play && !self.down.contains(&Key::Space) { self.down.push(Key::Space); self.cursor = true; }
        if !play && self.pressed.iter().all(|k| k.0 != Key::Space) && !self.pump.keyboard_state().is_scancode_pressed(S::Space) {
            self.down.retain(|k| *k != Key::Space);
        }
        self.held = if dx == 0.0 && dy == 0.0 { 0.0 } else { (self.held + 1.0).min(20.0) };
        if (self.held > 0.0 || click) && self.primary_touch.is_none() {
            self.cursor = true;
            let (w, h) = self.tex.as_ref().map_or(self.size, |t| (t.1, t.2));
            let step = (2.0 + self.held * 0.6) * w as f32 / 640.0;
            self.mouse.0 = (self.mouse.0 + dx.clamp(-1.0, 1.0) * step).clamp(0.0, w as f32 - 1.0);
            self.mouse.1 = (self.mouse.1 + dy.clamp(-1.0, 1.0) * step).clamp(0.0, h as f32 - 1.0);
        }
        self.buttons = [m.left() || click || self.primary_touch.is_some(), m.right()];
    }
    pub fn is_open(&self) -> bool { self.open }
    pub fn get_size(&self) -> (usize, usize) { self.size }
    pub fn set_title(&mut self, t: &str) { let _ = self.canvas.window_mut().set_title(t); }
    pub fn set_position(&mut self, _x: isize, _y: isize) {}
    pub fn set_target_fps(&mut self, fps: usize) { self.frame = Duration::from_millis(1000 / fps.clamp(1, 30) as u64); }
    pub fn get_keys(&self) -> Vec<Key> { self.down.clone() }
    pub fn is_key_down(&self, k: Key) -> bool { self.down.contains(&k) }
    pub fn get_keys_pressed(&self, r: KeyRepeat) -> Vec<Key> { self.pressed.iter().filter(|p| r == KeyRepeat::Yes || !p.1).map(|p| p.0).collect() }
    pub fn is_key_pressed(&self, k: Key, r: KeyRepeat) -> bool { self.get_keys_pressed(r).contains(&k) }
    pub fn get_mouse_down(&self, b: MouseButton) -> bool { self.buttons[b as usize] }
    pub fn get_mouse_pos(&self, _m: MouseMode) -> Option<(f32, f32)> { Some(self.mouse) }
    pub fn get_touches(&self) -> Vec<((i64, i64), (f32, f32))> { self.touches.clone() }
    pub fn get_scroll_wheel(&self) -> Option<(f32, f32)> { (self.wheel != 0.0).then_some((0.0, self.wheel)) }
}
SHIM
sed -i 's|^minifb = .*|minifb = { package = "minifb-sdl", path = "../minifb-sdl" }|' fm1-emu/crates/fm1-live/Cargo.toml

# ---- 4. Speed patch: remember decoded instructions --------------------------
(cd fm1-emu && python3 - <<'PATCH'
p='crates/fm1-core/src/lib.rs'; s=open(p).read()
old='fn decode_any(win: u64, pc: u32) -> Result<fm1_isa::Instruction, fm1_isa::DecodeError> {\n'
assert old in s
s=s.replace(old,'''// Decoding depends on the word alone (pc is only recorded), so remember recent results.
fn decode_any(win: u64, pc: u32) -> Result<fm1_isa::Instruction, fm1_isa::DecodeError> {
    thread_local!(static SEEN: std::cell::RefCell<Vec<Option<(u64, fm1_isa::Instruction)>>> = std::cell::RefCell::new(vec![None; 8192]));
    let slot = (win.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> 51) as usize;
    SEEN.with(|seen| {
        if let Some((w, i)) = &seen.borrow()[slot] {
            if *w == win { let mut i = i.clone(); i.addr = pc; return Ok(i); }
        }
        let i = decode_uncached(win, pc)?;
        seen.borrow_mut()[slot] = Some((win, i.clone()));
        Ok(i)
    })
}
fn decode_uncached(win: u64, pc: u32) -> Result<fm1_isa::Instruction, fm1_isa::DecodeError> {
''',1)
open(p,'w').write(s)
PATCH
)

# ---- 4b. Multitouch: up to ten simultaneous pointers in fm1-live ------------
(cd fm1-emu && python3 - <<'PATCH'
p='crates/fm1-live/src/main.rs'; s=open(p).read()
def rep(old, new):
    global s
    assert old in s, old[:70]
    s = s.replace(old, new, 1)

import re
pat = r"    let mut grab: Option<Ctl> = None;[ \t]*\n    let mut was_pressed = false;[ \t]*\n    let mut mouse_vel = 0u8;[^\n]*\n    let \(mut last_y, mut drag_acc\) = \(0f32, 0f32\);[ \t]*\n"
s, n = re.subn(
    pat,
    "    struct Grab { ctl: Option<Ctl>, last_y: f32, drag_acc: f32, vel: u8 }\n"
    "    let mut grabs: std::collections::HashMap<(i64, i64), Grab> = Default::default();\n",
    s,
    count=1,
)
assert n == 1, "4b: grab declarations not found"


new_mouse = '''        // ---- mouse / multitouch
        let pos = mouse_pos(&win).map(|(x, y)| fit.to_panel(x, y));
        let pressed = win.get_mouse_down(MouseButton::Left);

        // Every finger reported by the shim. If there are no fingers, use
        // the legacy mouse/gamepad pointer as pointer (-1, 0), preserving
        // the previous single-pointer behaviour.
        let mut pointers: Vec<((i64, i64), (f32, f32))> =
            win.get_touches()
                .iter()
                .map(|(id, (x, y))| (*id, fit.to_panel(*x, *y)))
                .collect();

        if pointers.is_empty() && pressed {
            if let Some(p) = pos {
                pointers.push(((-1, 0), p));
            }
        }

        pointers.truncate(10);
        grabs.retain(|id, _| pointers.iter().any(|(pid, _)| pid == id));

        for (id, (mx, my)) in &pointers {
            if !grabs.contains_key(id) {
                let ctl = panel::hit(*mx, *my);
                let vel = if let Some(Ctl::Key(k)) = ctl {
                    panel::key_vel(k, *my)
                } else {
                    100
                };
                grabs.insert(
                    *id,
                    Grab {
                        ctl,
                        last_y: *my,
                        drag_acc: 0.0,
                        vel,
                    },
                );
                continue;
            }

            let g = grabs.get_mut(id).unwrap();

            match g.ctl {
                // Glissando: this finger follows across keys. On the same
                // key, its height produces aftertouch pressure.
                Some(Ctl::Key(k0)) => {
                    if let Some(Ctl::Key(k)) = panel::hit(*mx, *my) {
                        let v = panel::key_vel(k, *my);

                        if k != k0 {
                            g.ctl = Some(Ctl::Key(k));
                            g.vel = v;
                        } else if v.abs_diff(g.vel) >= 4 {
                            g.vel = v;
                            let _ = tx.send(Action::Pressure { id: k, vel: v });
                        }
                    }
                }

                Some(Ctl::Enc(i)) => {
                    g.drag_acc += g.last_y - *my;

                    while g.drag_acc >= DRAG_PER_CLICK {
                        g.drag_acc -= DRAG_PER_CLICK;
                        turn(i, 1, &mut enc_clicks, &mut turning);
                    }

                    while g.drag_acc <= -DRAG_PER_CLICK {
                        g.drag_acc += DRAG_PER_CLICK;
                        turn(i, -1, &mut enc_clicks, &mut turning);
                    }
                }

                Some(Ctl::Pot) => {
                    let v = (pot as f32 + (g.last_y - *my) * 4.0)
                        .clamp(0.0, 1023.0) as u16;

                    if v != pot {
                        pot = v;
                        turning[7] = 10;
                        let _ = tx.send(Action::Adc { ch: 4, value: pot });
                    }
                }

                _ => {}
            }

            g.last_y = *my;
        }

        if let Some((mx, my)) = pos {
            if let Some((_, dy)) = win.get_scroll_wheel() {
                match panel::hit(mx, my) {
                    Some(Ctl::Enc(i)) => {
                        scroll_acc[i] += dy;

                        while scroll_acc[i] >= 1.0 {
                            scroll_acc[i] -= 1.0;
                            turn(i, 1, &mut enc_clicks, &mut turning);
                        }

                        while scroll_acc[i] <= -1.0 {
                            scroll_acc[i] += 1.0;
                            turn(i, -1, &mut enc_clicks, &mut turning);
                        }
                    }

                    Some(Ctl::Pot) => {
                        pot = (pot as f32 + dy * 24.0).clamp(0.0, 1023.0) as u16;
                        turning[7] = 10;
                        let _ = tx.send(Action::Adc { ch: 4, value: pot });
                    }

                    _ => {}
                }
            }
        }
'''

start = s.index("        // ---- mouse\n")
end_marker = "        was_pressed = pressed;\n"
end = s.index(end_marker, start) + len(end_marker)
s = s[:start] + new_mouse + s[end:]

rep("""        if let Some(Ctl::Key(id) | Ctl::Btn(id)) = grab {
            want[id as usize] = true;
        }
""", """        for g in grabs.values() {
            if let Some(Ctl::Key(id) | Ctl::Btn(id)) = g.ctl {
                want[id as usize] = true;
            }
        }
""")

rep("""                if want[id] && id >= 14 {
                    // the mouse's key at its height, the computer keyboard's at 100
                    let mouse = matches!(grab, Some(Ctl::Key(k)) if k as usize == id);
                    let _ = tx.send(Action::KeyVel { vel: if mouse { mouse_vel } else { 100 } });
                }
""", """                if want[id] && id >= 14 {
                    // A touching finger's key uses its height-derived velocity;
                    // keyboard/controller keys use 100.
                    let vel = grabs
                        .values()
                        .find_map(|g| match g.ctl {
                            Some(Ctl::Key(k)) if k as usize == id => Some(g.vel),
                            _ => None,
                        })
                        .unwrap_or(100);
                    let _ = tx.send(Action::KeyVel { vel });
                }
""")

open(p,'w').write(s)
PATCH
)


# ---- 5. Firmware Hub menu ---------------------------------------------------
cat > fm1-menu/Cargo.toml <<'EOF'
[package]
name = "fm1-menu"
version = "0.1.0"
edition = "2021"
[dependencies]
sdl2 = { version = "0.37", features = ["ttf"] }
serde_json = "1"
EOF
cat > fm1-menu/src/main.rs <<'EOF'
use sdl2::{controller::Button as B, event::Event, keyboard::Keycode as K, pixels::Color, rect::Rect};
use std::{fs, path::Path, process::Command, time::Duration};
const HUB: &str = "https://thefirmwarehub.com/";
const ROWS: usize = 11;
const SORTS: [&str; 4] = ["Name", "Name Z-A", "Newest", "Author"];
const MHZ: [&str; 10] = ["50", "60", "70", "85", "100", "110", "120", "130", "140", "240"];
fn speed(id: &str) -> Option<usize> {
    fs::read_to_string(format!("firmware/{id}.speed")).ok()?.trim().parse().ok().filter(|i| *i < MHZ.len())
}
// Step the saved clock: Auto, then each speed, then Auto again.
fn cycle(id: &str, by: i64) {
    let n = MHZ.len() as i64 + 1;
    let next = (speed(id).map_or(0, |i| i as i64 + 1) + by).rem_euclid(n);
    let path = format!("firmware/{id}.speed");
    if next == 0 { let _ = fs::remove_file(path); } else { let _ = fs::write(path, (next - 1).to_string()); }
}
fn curl(url: &str, out: &str) -> bool {
    Command::new("curl").args(["-fsSL", "--connect-timeout", "15", "--max-time", "180", "-o", out, url]).status().is_ok_and(|s| s.success())
}
// Fastest of these clocks that benchmarks at real time; the number is the launcher's speed index.
fn tune(fw: &str) -> usize {
    for (mhz, i) in [("100", 4), ("70", 2), ("60", 1)] {
        let o = Command::new("./fm1-live").args(["--fwsc", fw, "--mhz", mhz, "--bench", "2000"]).output();
        let t = o.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
        let r = t.split("s wall: ").nth(1).and_then(|s| s.split('x').next()).and_then(|s| s.parse::<f32>().ok());
        if r.is_some_and(|r| r >= 1.0) { return i; }
    }
    0
}
fn main() -> Result<(), String> {
    let _ = fs::create_dir_all("firmware");
    let _ = fs::remove_file("selected");
    let sdl = sdl2::init()?;
    let video = sdl.video()?;
    let panels = std::env::var_os("SDL_BANANA_PANELS").is_some_and(|v| !v.is_empty());
    let fm1_top = std::env::var("FM1_TOP").unwrap_or_default().to_ascii_lowercase();
    let logo_top = !matches!(fm1_top.as_str(), "mirror" | "off" | "black" | "none");
    let mirror_top = fm1_top == "mirror";
    let (mut c, vwin) = if panels {
        let b = video.display_bounds(0)?;
        let win = video.window("FM1", b.width(), b.height()).build().map_err(|e| e.to_string())?;
        let mut c = win.into_canvas().software().build().map_err(|e| e.to_string())?;
        c.set_logical_size(1280, 480).map_err(|e| e.to_string())?;
        (c, (b.width(), b.height()))
    } else {
        let d = std::env::var("FM1_DISPLAY").ok().and_then(|s| s.parse().ok()).unwrap_or(0);
        let b = video.display_bounds(d.min(video.num_video_displays()? - 1))?;
        let win = video.window("FM1", 640, 480).position(b.x(), b.y()).fullscreen_desktop().build().map_err(|e| e.to_string())?;
        let mut c = win.into_canvas().build().map_err(|e| e.to_string())?;
        c.set_logical_size(640, 480).map_err(|e| e.to_string())?;
        (c, (b.width(), b.height()))
    };
    let tc = c.texture_creator();
    let ttf = sdl2::ttf::init().map_err(|e| e.to_string())?;
    let font = ttf.load_font("font.ttf", 22)?;
    let mid_font = ttf.load_font("font.ttf", 32)?;
    let logo_font = ttf.load_font("font.ttf", 72)?;
    let gc = sdl.game_controller()?;
    let _pads: Vec<_> = (0..gc.num_joysticks()?).filter_map(|i| gc.open(i).ok()).collect();
    let mut pump = sdl.event_pump()?;
    let swap = !std::env::var("FM1_SWAP_AB").is_ok_and(|v| v == "0");
    let (ok, other) = if swap { (B::B, B::A) } else { (B::A, B::B) };
    let mut draw = |status: &str, names: &[String], sel: usize| {
        c.set_draw_color(Color::RGB(16, 18, 24));
        c.clear();
        if panels && logo_top {
            // Top panel (left half in side mode): logo + selected firmware,
            // instead of a second copy of the list.
            c.set_draw_color(Color::RGB(30, 18, 46));
            let _ = c.fill_rect(Rect::new(0, 0, 640, 480));
            c.set_draw_color(Color::RGB(255, 190, 60));
            let _ = c.fill_rect(Rect::new(0, 0, 640, 6));
            let _ = c.fill_rect(Rect::new(0, 474, 640, 6));
            c.set_draw_color(Color::RGB(90, 230, 140));
            let _ = c.fill_rect(Rect::new(48, 195, 544, 3));
            for (i, bh) in [18_u32, 34, 26, 42, 30, 48, 36, 22, 40, 28, 16, 32, 44, 24].iter().enumerate() {
                c.set_draw_color(if i % 3 == 0 { Color::RGB(90, 230, 140) } else { Color::RGB(255, 190, 60) });
                let _ = c.fill_rect(Rect::new(72 + i as i32 * 34, 325 - *bh as i32, 18, *bh));
            }
            macro_rules! centered {
                ($canvas:expr, $tc:expr, $font:expr, $s:expr, $cx:expr, $y:expr, $col:expr) => {{
                    if let Ok(t) = $font.render($s).blended($col).map_err(|e| e.to_string()).and_then(|f| $tc.create_texture_from_surface(f).map_err(|e| e.to_string())) {
                        let q = t.query();
                        let w = q.width.min(560);
                        let _ = $canvas.copy(&t, None, Rect::new($cx - (w / 2) as i32, $y, w, q.height));
                    }
                }};
            }
            let sel_name: String = names.get(sel).map(|s| s.chars().take(26).collect::<String>()).unwrap_or_else(|| "No firmware selected".to_string());
            let count_line = format!("{} FIRMWARE{} AVAILABLE", names.len(), if names.len() == 1 { "" } else { "S" });
            centered!(c, tc, logo_font, "FM-1", 320, 55, Color::RGB(255, 190, 60));
            centered!(c, tc, mid_font, "E M U L A T O R", 320, 145, Color::RGB(220, 220, 220));
            centered!(c, tc, mid_font, sel_name.as_str(), 320, 215, Color::RGB(90, 230, 140));
            centered!(c, tc, font, "A / TAP: LAUNCH", 320, 350, Color::RGB(220, 220, 220));
            centered!(c, tc, font, "D-PAD OR STICK: SELECT", 320, 380, Color::RGB(170, 170, 170));
            centered!(c, tc, font, "SELECT: SEE DOWNLOADED FIRMWARE", 320, 410, Color::RGB(255, 190, 60));
            centered!(c, tc, font, count_line.as_str(), 320, 440, Color::RGB(170, 170, 170));
        }

        let offs: &[i32] = if panels && logo_top { &[640] }
            else if panels && mirror_top { &[0, 640] }
            else if panels { &[] }
            else { &[0] };

        for off in offs {
            let off = *off;
            let mut text = |s: &str, x: i32, y: i32, col: Color| {
                if let Ok(t) = font.render(if s.is_empty() { " " } else { s }).blended(col).map_err(|e| e.to_string()).and_then(|f| tc.create_texture_from_surface(f).map_err(|e| e.to_string())) {
                    let q = t.query();
                    let _ = c.copy(&t, None, Rect::new(x + off, y, q.width.min((628 - x) as u32), q.height));
                }
            };
            for (line, l) in status.split('\n').enumerate() {
                for (col, part) in l.split('\t').enumerate() {
                    text(part, 12 + col as i32 * 210, 8 + line as i32 * 34, Color::RGB(255, 190, 60));
                }
            }
            let top = sel / ROWS * ROWS;
            for (row, n) in names.iter().skip(top).take(ROWS).enumerate() {
                text(n, 12, 78 + row as i32 * 35, if top + row == sel { Color::RGB(90, 230, 140) } else { Color::RGB(220, 220, 220) });
            }
        }
        c.present();
    };
    // Show the saved catalog at once and refresh it for next time; wait only if there is none yet.
    // The shell outlives the menu, so launching a firmware doesn't cut the refresh off.
    let online = if Path::new("catalog.json").exists() {
        let _ = Command::new("sh").args(["-c", "curl -fsSL --connect-timeout 15 --max-time 180 -o catalog.new.$$ \"$0\" && mv catalog.new.$$ catalog.json || rm -f catalog.new.$$"]).arg(format!("{HUB}catalog.json")).spawn();
        true
    } else {
        draw("Loading catalog...", &[], 0);
        curl(&format!("{HUB}catalog.json"), "catalog.new") && fs::rename("catalog.new", "catalog.json").is_ok()
    };
    let cat: serde_json::Value = fs::read("catalog.json").ok().and_then(|d| serde_json::from_slice(&d).ok()).unwrap_or_default();
    let mut list: Vec<(String, String, String, String)> = cat["firmwares"].as_array().into_iter().flatten().filter_map(|e| {
        let id = e["id"].as_str()?;
        if !id.chars().all(|c| c.is_ascii_alphanumeric() || "-_.".contains(c)) { return None; }
        let name = format!("{} {}", e["name"].as_str().unwrap_or(id), e["version"].as_str().unwrap_or(""));
        Some((id.into(), name, e["pkg"].as_str()?.into(), e["sha256"].as_str()?.into()))
    }).collect();
    // id -> (tags, author, date). The catalog's tags are in "kind": a string or a list.
    let meta: std::collections::HashMap<String, (Vec<String>, String, String)> = cat["firmwares"].as_array().into_iter().flatten().filter_map(|e| {
        let low = |v: &serde_json::Value| v.as_str().unwrap_or("").to_lowercase();
        let tags = match &e["kind"] {
            serde_json::Value::Array(a) => a.iter().map(low).collect(),
            v => low(v).split(',').map(|t| t.trim().to_string()).collect::<Vec<_>>(),
        };
        let date = e["date"].as_str().or(e["added"].as_str()).unwrap_or("").to_string();
        Some((e["id"].as_str()?.to_string(), (tags.into_iter().filter(|t| !t.is_empty()).collect(), low(&e["author"]), date)))
    }).collect();
    let mut tags: Vec<String> = meta.values().flat_map(|m| m.0.clone()).collect();
    tags.sort();
    tags.dedup();
    let (mut mine, mut tag, mut sort) = (false, 0usize, 0usize);
    // Sideloaded: any .fwsc in firmware/ that isn't a catalog download, listed first
    let mut own: Vec<(String, String, String, String)> = fs::read_dir("firmware").into_iter().flatten().flatten().filter_map(|f| {
        let id = f.file_name().to_str()?.strip_suffix(".fwsc")?.to_string();
        if list.iter().any(|e| e.0 == id) { return None; }
        Some((id.clone(), format!("{id} (yours)"), String::new(), String::new()))
    }).collect();
    own.sort();
    list.splice(0..0, own);
    let mut sel = 0usize;
    // Which entries are installed, and their speeds: read from disk only when something changes
    let mut disk: Vec<(bool, Option<usize>)> = Vec::new();
    let mut status = if list.is_empty() { "No catalog. Check Wi-Fi, B quits." } else if online { "A run  B quit  X tag  Y sort  Select view" } else { "Offline. A: run   B: quit" }.to_string();
    loop {
        if disk.is_empty() {
            disk = list.iter().map(|e| (Path::new(&format!("firmware/{}.fwsc", e.0)).exists(), speed(&e.0))).collect();
        }
        let mut view: Vec<usize> = (0..list.len()).filter(|&i| {
            let id = &list[i].0;
            (!mine || disk[i].0) && (tag == 0 || meta.get(id).is_some_and(|m| m.0.contains(&tags[tag - 1])))
        }).collect();
        view.sort_by_key(|&i| list[i].1.to_lowercase());
        match sort {
            1 => view.reverse(),
            2 => view.sort_by(|&a, &b| meta.get(&list[b].0).map(|m| &m.2).cmp(&meta.get(&list[a].0).map(|m| &m.2))),
            3 => view.sort_by_key(|&i| meta.get(&list[i].0).map(|m| m.1.clone()).unwrap_or_default()),
            _ => {}
        }
        sel = sel.min(view.len().saturating_sub(1));
        let head = format!("[{}]\t[Tag: {}]\t[{}]\n{status}", if mine { "Downloaded" } else { "All" }, if tag == 0 { "any" } else { &tags[tag - 1] }, SORTS[sort]);
        let names: Vec<String> = view.iter().map(|&i| (&list[i], disk[i])).map(|(e, d)| format!("[{}] {}{}", d.1.map_or("Auto", |i| MHZ[i]), if d.0 { "* " } else { "  " }, e.1)).collect();
        draw(&head, &names, sel);
        let (mut step, mut go) = (0i64, false);
        for ev in pump.poll_iter() {
            match ev {
                Event::Quit { .. } | Event::KeyDown { keycode: Some(K::Escape), .. } => return Ok(()),
                Event::ControllerButtonDown { button, .. } if button == other => return Ok(()),
                Event::ControllerButtonDown { button, .. } => match button {
                    B::Back => { mine = !mine; sel = 0 }
                    B::X => { tag = (tag + 1) % (tags.len() + 1); sel = 0 }
                    B::Y => { sort = (sort + 1) % SORTS.len(); sel = 0 }
                    B::DPadUp => step = -1, B::DPadDown => step = 1,
                    B::DPadLeft => if let Some(&i) = view.get(sel) { { cycle(&list[i].0, -1); disk.clear() } },
                    B::DPadRight => if let Some(&i) = view.get(sel) { cycle(&list[i].0, 1); disk.clear() },
                    B::LeftShoulder => step = -(ROWS as i64), B::RightShoulder => step = ROWS as i64,
                    b if b == ok => go = true, _ => {}
                },
                // Touch: first tap selects, second tap runs
                Event::MouseButtonDown { x, y, .. } => {
                    let (x, y) = if panels {
                        (((x as f32 * 1280.0 / vwin.0.max(1) as f32) as i32) % 640,
                         (y as f32 * 480.0 / vwin.1.max(1) as f32) as i32)
                    } else { (x, y) };
                    if y < 42 {
                        if x < 215 { mine = !mine } else if x < 425 { tag = (tag + 1) % (tags.len() + 1) } else { sort = (sort + 1) % SORTS.len() }
                        sel = 0;
                    } else if y >= 78 {
                        let i = sel / ROWS * ROWS + ((y - 78) / 35) as usize;
                        if i >= view.len() { continue }
                        if x < 90 { sel = i; cycle(&list[view[i]].0, 1); disk.clear() } else if i == sel { go = true } else { sel = i }
                    }
                }
                _ => {}
            }
        }
        sel = (sel as i64 + step).clamp(0, view.len().saturating_sub(1) as i64) as usize;
        if go && sel < view.len() {
            let (id, _, pkg, sha) = &list[view[sel]];
            let fw = format!("firmware/{id}.fwsc");
            if !Path::new(&fw).exists() {
                draw("Downloading...", &names, sel);
                let part = format!("{fw}.part");
                let url = if pkg.starts_with("https://") { pkg.clone() } else { format!("{HUB}{}", pkg.trim_start_matches('/')) };
                let good = curl(&url, &part) && Command::new("sha256sum").arg(&part).output().is_ok_and(|o| String::from_utf8_lossy(&o.stdout).starts_with(sha.as_str()));
                if !good || fs::rename(&part, &fw).is_err() {
                    let _ = fs::remove_file(&part);
                    status = "Download failed or checksum mismatch".into();
                    continue;
                }
            }
            if !Path::new(&format!("firmware/{id}.speed")).exists() {
                draw("Testing speed (first run only)...", &names, sel);
                let _ = fs::write(format!("firmware/{id}.speed"), tune(&fw).to_string());
            }
            return fs::write("selected", fw).map_err(|e| e.to_string());
        }
        std::thread::sleep(Duration::from_millis(30));
    }
}
EOF

# ---- 6. Compile for ARM64 (Debian 11: needs glibc 2.31 or newer on device) --
cat > container.sh <<'BOX'
set -eu
printf "deb http://archive.debian.org/debian bullseye main\ndeb http://archive.debian.org/debian bullseye-updates main\ndeb http://archive.debian.org/debian-security bullseye-security main\n" > /etc/apt/sources.list
echo "Acquire::Check-Valid-Until false; Acquire::Retries 5;" > /etc/apt/apt.conf.d/99archive
apt-get update -qq
apt-get install -y -qq pkg-config libasound2-dev libsdl2-dev libsdl2-ttf-dev fonts-dejavu-core >/dev/null
rustup component add llvm-tools-preview
export CARGO_PROFILE_RELEASE_LTO=fat CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
# cortex-a53 runs on every 64-bit handheld; A55-only code would crash on A53 devices
CPU="-C target-cpu=cortex-a53"
cd /w/fm1-emu
build() { RUSTFLAGS="$CPU $1" cargo build --release -p fm1-live --target-dir /w/fm1-emu/target-arm64; }
# Training build only: empty stand-ins for SDL calls newer than Debian 11
for f in UnionFRect IntersectFRect IntersectFRectAndLine HasIntersectionF FlashWindow SetWindowKeyboardGrab GetWindowKeyboardGrab SetWindowMouseGrab GetWindowMouseGrab GetWindowMouseRect SetWindowAlwaysOnTop GetWindowICCProfile SetPrimarySelectionText HasPrimarySelectionText GetPrimarySelectionText GameControllerHasRumble GameControllerHasRumbleTriggers GameControllerSendEffect JoystickHasRumble JoystickHasRumbleTriggers JoystickSendEffect GetTicks64 GetAudioDeviceSpec; do echo "void SDL_$f(void) {}"; done > /tmp/stubs.c
cc -c /tmp/stubs.c -o /tmp/stubs.o
rm -rf pgo-data
echo "PGO 1/3: instrumented build"; build "-Cprofile-generate=/w/fm1-emu/pgo-data -Clink-arg=/tmp/stubs.o"
echo "PGO 2/3: training (slow under emulation)"
for fw in train/*.fwsc; do for mhz in 70 240; do target-arm64/release/fm1-live --fwsc "$fw" --mhz $mhz --bench 3000 || echo "training failed: $fw"; done; done
"$(rustc --print sysroot)"/lib/rustlib/aarch64-unknown-linux-gnu/bin/llvm-profdata merge -o pgo-data/merged.profdata pgo-data/*.profraw
echo "PGO 3/3: optimized build"; build "-Cprofile-use=/w/fm1-emu/pgo-data/merged.profdata"
cd /w/fm1-menu
RUSTFLAGS="$CPU" cargo build --release
# Files to ship: the font, and SDL_ttf with its dependencies (not on every firmware)
rm -rf /w/bundle; mkdir -p /w/bundle/libs.aarch64
cp /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf /w/bundle/font.ttf
for l in libSDL2_ttf-2.0.so.0 libfreetype.so.6 libpng16.so.16 libbrotlidec.so.1 libbrotlicommon.so.1; do
  cp -L /usr/lib/aarch64-linux-gnu/$l /w/bundle/libs.aarch64/
done
BOX
podman run --rm --platform linux/arm64 -v "$PWD:/w:Z" docker.io/library/rust:1-bullseye bash /w/container.sh

# ---- 7. Package -------------------------------------------------------------
rm -rf pkg fm1emu_portmaster.zip; mkdir -p pkg/fm1emu/firmware
cp -r bundle/. fm1-emu/target-arm64/release/fm1-live fm1-menu/target/release/fm1-menu fm1-emu/LICENSE pkg/fm1emu/
for f in fm1-view.png gameinfo.xml; do if [ -f "$f" ]; then cp "$f" pkg/fm1emu/; fi; done

cat > pkg/fm1emu/port.json <<'JSON'
{"version": 2, "name": "fm1emu.zip", "items": ["FM1Emulator.sh", "fm1emu"], "items_opt": [],
 "attr": {"title": "FM1 Emulator", "porter": ["echoe"], "desc": "M-VAVE FM-1 emulator with a Firmware Hub menu.",
          "inst": "Download firmware in the menu, or copy .fwsc files into fm1emu/firmware.",
          "genres": ["other"], "rtr": true, "runtime": [], "reqs": [], "arch": ["aarch64"]}}
JSON

cat > pkg/FM1Emulator.sh <<'RUN'
#!/bin/bash
XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
if [ -d /opt/system/Tools/PortMaster/ ]; then controlfolder=/opt/system/Tools/PortMaster
elif [ -d /opt/tools/PortMaster/ ]; then controlfolder=/opt/tools/PortMaster
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then controlfolder=$XDG_DATA_HOME/PortMaster
else controlfolder=/roms/ports/PortMaster; fi
DIR="$(cd "$(dirname "$0")" && pwd)/fm1emu"
if [ -f "$controlfolder/control.txt" ]; then
  source "$controlfolder/control.txt"
  [ -f "$controlfolder/mod_${CFW_NAME}.txt" ] && source "$controlfolder/mod_${CFW_NAME}.txt"
  get_controls
fi
cd "$DIR" || exit 1
exec > log.txt 2>&1
export SDL_GAMECONTROLLERCONFIG="${sdl_controllerconfig:-}"
export LD_LIBRARY_PATH="$DIR/libs.aarch64:${LD_LIBRARY_PATH:-}"
# Device settings. settings.txt may override any of these.
[ -f settings.txt ] && source settings.txt
export FM1_SWAP_AB="${FM1_SWAP_AB:-0}"    # set to 0 if A and B are the wrong way round
export FM1_DISPLAY="${FM1_DISPLAY:-1}"    # non-BananaOS single screen only; ignored on BananaOS panels

# --- which system is this? (same test as FFMM.sh) -----
BANANA=0
if [ -f /usr/libexec/banana/one-panel ] || grep -qis banana /etc/os-release 2>/dev/null; then BANANA=1; fi
if [ "$BANANA" = 1 ]; then
  # CRITICAL, as in FFMM.sh: evdev, not dummy and not unset. evdev reuses the
  # dummy framebuffer that honours SDL_BANANA_PANELS; unset -> kmsdrm ignores it.
  export SDL_VIDEODRIVER=evdev
  export SDL_BANANA_PANELS="${FM1_PANELS:-side}"
  export SDL_RENDER_DRIVER=software
else
  unset SDL_BANANA_PANELS
fi
echo "video: banana=$BANANA FM1_DISPLAY=$FM1_DISPLAY SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-unset} SDL_BANANA_PANELS=${SDL_BANANA_PANELS:-} SDL_RENDER_DRIVER=${SDL_RENDER_DRIVER:-}"

# --- panels on BananaOS (FFMM dual-screen path, verbatim in effect) -----
if [ "$BANANA" = 1 ] && [ -f /usr/libexec/banana/one-panel ]; then
  . /usr/libexec/banana/one-panel
  one_panel_dark top   # locate the bottom backlight...
  one_panel_restore    # ...and immediately turn it back on (no trap!)
fi
chmod +x fm1-live fm1-menu

SPEEDS=(50 60 70 85 100 140 240)
while true; do
  ./fm1-menu
  [ -f selected ] || break
  FW=$(cat selected)
  SAVE="${FW%.fwsc}.speed"
  i=$(cat "$SAVE" 2>/dev/null || echo 1)
  while true; do
    rm -f speed.step
    echo "emulated clock: ${SPEEDS[$i]} MHz"
    ./fm1-live --fwsc "$FW" --flash "${FW%.fwsc}.flash" --mhz "${SPEEDS[$i]}"
    [ -f speed.step ] || break
    i=$(( i + $(cat speed.step) ))
    (( i < 0 )) && i=0
    (( i >= ${#SPEEDS[@]} )) && i=$(( ${#SPEEDS[@]} - 1 ))
    echo "$i" > "$SAVE"
  done
done
type pm_finish >/dev/null 2>&1 && pm_finish
RUN
chmod +x pkg/FM1Emulator.sh
(cd pkg && zip -qr ../fm1emu_portmaster.zip .)
echo "Done: fm1emu_portmaster.zip (unzip into your ports folder)"
