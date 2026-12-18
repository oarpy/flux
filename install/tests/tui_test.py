#!/usr/bin/env python3
import importlib.util
import json
import os
import pty
import select
import subprocess
import sys
import tempfile
import struct
import time
import unittest
import zlib
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
TUI_PATH = REPO / "install" / "tui.py"
I18N_DIR = REPO / "src" / "assets" / "languages"

LOGO_PATH = REPO / "install" / "logo_pixel.py"
logo_spec = importlib.util.spec_from_file_location("flux_logo_pixel_test", LOGO_PATH)
logo_pixel = importlib.util.module_from_spec(logo_spec)
logo_spec.loader.exec_module(logo_pixel)

spec = importlib.util.spec_from_file_location("flux_tui", TUI_PATH)
tui = importlib.util.module_from_spec(spec)
sys.modules["flux_tui"] = tui
spec.loader.exec_module(tui)


class FakeTerminal:
    def __init__(self, cols=110, rows=36, keys=None):
        self.cols = cols
        self.rows = rows
        self.keys = list(keys or [])
        self.frames = []
        self.resized = False
        self.entered = False
        self.left = False

    def enter(self):
        self.entered = True

    def leave(self):
        self.left = True

    def render_lines(self, lines):
        self.frames.append(lines)

    def read_key(self, timeout=0.05):
        if self.keys:
            return self.keys.pop(0)
        return None


class RenderAndAlignmentTests(unittest.TestCase):
    def make_app(self, cols=110, rows=36, state_mode="current", auth_demo=False, lang="en"):
        state = tui.build_preview_state(str(REPO), state_mode, auth_demo)
        i18n = tui.I18n(str(I18N_DIR), lang_override=lang)
        term = FakeTerminal(cols=cols, rows=rows)
        return tui.InstallerTUI(state, i18n, term=term)

    def assert_frame_fits(self, lines, cols, rows):
        self.assertLessEqual(len(lines), rows)
        for idx, ln in enumerate(lines):
            w = tui.display_width(ln)
            self.assertLessEqual(w, cols, f"Line {idx} overflowed {cols} cols (width={w}): {tui.strip_ansi(ln)!r}")

    def test_all_screens_fit_across_terminal_sizes(self):
        sizes = [(120, 40), (100, 32), (84, 26), (80, 24), (66, 20), (50, 14)]
        screens = ["main", "packages", "compositors", "sddm", "uninstall_confirm", "auth", "progress", "complete"]
        for cols, rows in sizes:
            app = self.make_app(cols=cols, rows=rows)
            app.steps = app.build_steps("update")
            app.steps[0].status = "done"
            app.steps[0].duration = 0.4
            app.steps[1].status = "running"
            app.steps[1].sub_ratio = 0.55
            app.steps[1].sub_text = "quickshell (4/7)"
            app.active_step_idx = 1
            app.run_started_at = time.monotonic() - 12.0
            app.log_lines.append(":: Installing quickshell...")
            app.log_lines.append("[ OK ] Successfully installed matugen")
            for screen in screens:
                app.screen = screen
                app.draw()
                self.assert_frame_fits(app.term.frames[-1], cols, rows)

    def test_box_borders_align_perfectly(self):
        app = self.make_app(cols=110, rows=36)
        for screen in ("main", "packages", "compositors", "sddm", "uninstall_confirm", "auth", "complete"):
            app.screen = screen
            app.draw()
            frame = app.term.frames[-1]
            box_lines = [tui.strip_ansi(ln) for ln in frame if "╭" in ln or "│" in ln or "├" in ln or "╰" in ln]
            self.assertGreater(len(box_lines), 3, screen)
            widths = {tui.display_width(ln) for ln in box_lines}
            self.assertEqual(len(widths), 1, f"{screen} misaligned box widths: {widths}")

    def test_multilingual_rendering_fits(self):
        for lang in ("en", "ru", "ua", "de", "ja", "zh"):
            app = self.make_app(cols=100, rows=32, lang=lang)
            for screen in ("main", "packages", "compositors", "sddm", "uninstall_confirm", "complete"):
                app.screen = screen
                app.draw()
                self.assert_frame_fits(app.term.frames[-1], 100, 32)

    def test_all_logo_tiers_render_and_clear_cleanly(self):
        for mode in ("kitty", "sixel", "braille", "blocks"):
            state = tui.build_preview_state(str(REPO), "current", False)
            i18n = tui.I18n(str(I18N_DIR), lang_override="en")
            term = FakeTerminal(cols=104, rows=34)
            term.graphics_proto = mode
            term.cell_w = 9
            term.cell_h = 18
            graphics_seen = []

            def capture(lines, graphic=None, _t=term, _seen=graphics_seen):
                _t.frames.append(lines)
                _seen.append(graphic)

            term.render_lines = capture
            app = tui.InstallerTUI(state, i18n, term=term, logo_mode=mode)
            for screen in ("main", "packages", "complete"):
                app.screen = screen
                app.draw()
                self.assert_frame_fits(term.frames[-1], 104, 34)
            if mode in ("kitty", "sixel"):
                self.assertEqual(graphics_seen[0][0], mode)
                self.assertIsNone(graphics_seen[1])
                self.assertEqual(graphics_seen[2][0], mode)
            else:
                self.assertEqual(graphics_seen, [None, None, None])


class InteractionAndPreviewSafetyTests(unittest.TestCase):
    def test_navigation_and_toggles(self):
        state = tui.build_preview_state(str(REPO), "current", False)
        i18n = tui.I18n(str(I18N_DIR), lang_override="en")
        term = FakeTerminal(cols=110, rows=36)
        app = tui.InstallerTUI(state, i18n, term=term)

        app.handle_main_key("DOWN")
        app.handle_main_key("DOWN")
        app.handle_main_key("DOWN")
        self.assertEqual(app.main_config_idx, 3)
        app.handle_main_key("LEFT")
        self.assertFalse(app.state.enable_telemetry)

        app.handle_main_key("DOWN")
        self.assertEqual(app.main_focus_section, "actions")
        app.handle_main_key("RIGHT")
        self.assertEqual(app.main_action_idx, 1)

        app.handle_main_key("1")
        self.assertEqual(app.screen, "packages")
        app.handle_packages_key("RIGHT")
        self.assertEqual(app.pkg_tab, 1)
        app.handle_packages_key("/")
        for ch in "quick":
            app.handle_packages_key(ch)
        self.assertEqual([p for p, _ in app.filtered_packages()], ["quickshell"])
        app.handle_packages_key("ESC")
        app.handle_packages_key("ESC")
        app.handle_packages_key("ESC")
        self.assertEqual(app.screen, "main")

        app.handle_main_key("2")
        self.assertEqual(app.screen, "compositors")
        app.handle_compositors_key("2")
        self.assertIn("niri", app.state.selected_compositors)
        app.handle_compositors_key("ESC")
        self.assertEqual(app.screen, "main")

        app.handle_main_key("3")
        self.assertEqual(app.screen, "sddm")
        orig_sddm = app.state.opt_sddm
        app.handle_sddm_key("SPACE")
        self.assertEqual(app.state.opt_sddm, not orig_sddm)
        app.handle_sddm_key("ESC")
        self.assertEqual(app.screen, "main")

    def test_preview_executes_zero_subprocesses_for_install_and_uninstall(self):
        for mode in ("update", "reinstall", "uninstall"):
            state = tui.build_preview_state(str(REPO), "current", False)
            i18n = tui.I18n(str(I18N_DIR), lang_override="en")
            term = FakeTerminal(cols=110, rows=36, keys=["f"] * 40)
            app = tui.InstallerTUI(state, i18n, term=term)
            with mock.patch("subprocess.run", side_effect=AssertionError("subprocess.run called in preview")), \
                 mock.patch("subprocess.Popen", side_effect=AssertionError("subprocess.Popen called in preview")):
                app.begin_action(mode)
            self.assertEqual(app.screen, "complete")
            self.assertTrue(all(s.status in ("done", "skipped") for s in app.steps))
            app.handle_complete_key("y")
            self.assertEqual(app.state.action_result, "exit")
            if mode != "uninstall":
                self.assertIn("Preview", app.toast_text)

    def test_no_compositor_blocks_install_with_toast(self):
        state = tui.build_preview_state(str(REPO), "fresh", False)
        state.selected_compositors = []
        i18n = tui.I18n(str(I18N_DIR), lang_override="en")
        term = FakeTerminal(cols=110, rows=36)
        app = tui.InstallerTUI(state, i18n, term=term)
        app.begin_action("install")
        self.assertEqual(app.screen, "main")
        self.assertEqual(app.main_config_idx, 1)
        self.assertEqual(app.toast_kind, "error")

    def test_preview_launcher_pty_smoke(self):
        import fcntl, struct, termios
        master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 34, 104, 0, 0))
        proc = subprocess.Popen(
            [sys.executable, str(TUI_PATH), "--preview", "--state", "current"],
            stdin=slave,
            stdout=slave,
            stderr=slave,
            env=dict(os.environ, TERM="xterm-256color", COLORTERM="truecolor"),
            close_fds=True,
        )
        os.close(slave)
        output = bytearray()
        def drain(duration=0.15):
            end = time.monotonic() + duration
            while time.monotonic() < end:
                ready, _, _ = select.select([master], [], [], 0.03)
                if ready:
                    try:
                        chunk = os.read(master, 8192)
                    except OSError:
                        break
                    if not chunk:
                        break
                    output.extend(chunk)
        try:
            drain(0.5)
            os.write(master, b"1")
            drain(0.2)
            os.write(master, b"\x1b")
            drain(0.2)
            os.write(master, b"q")
            drain(0.4)
            proc.wait(timeout=3.0)
        finally:
            os.close(master)
        self.assertEqual(proc.returncode, 0)
        text = tui.strip_ansi(output.decode("utf-8", errors="replace"))
        self.assertIn("Preview", text)
        self.assertIn("Configuration", text)
        self.assertIn("Package installation overview", text)

    def test_real_step_answers_sudo_prompt_with_verified_password(self):
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "step_runner.sh").write_text(
                'for i in 1 2; do printf %s "$SUDO_PROMPT"; sleep 0.3; read -rs pw; echo; [ "$pw" = hunter2 ] || exit 1; done; echo AUTH_OK\n'
            )
            app = RenderAndAlignmentTests.make_app(self)
            app.state.modules_dir = tmp
            app.sudo_password = "hunter2"
            r, w = os.pipe()
            app.term.in_fd = r
            try:
                rc = app._run_real_step(tui.StepItem("deps", "deps"))
            finally:
                os.close(r)
                os.close(w)
            self.assertEqual(rc, 0)
            self.assertIn("AUTH_OK", app.log_lines)
            self.assertFalse(any("hunter2" in ln or tui.SUDO_PROMPT_MARKER.strip() in ln for ln in app.log_lines))

    def test_real_step_logs_lines_printed_while_running(self):
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "step_runner.sh").write_text(
                "echo first line; sleep 0.3; printf '50%% (1/2)\\r'; sleep 0.3; printf '100%% (2/2)\\r'; sleep 0.3; echo second line; sleep 0.3\n"
            )
            app = RenderAndAlignmentTests.make_app(self)
            app.state.modules_dir = tmp
            r, w = os.pipe()
            app.term.in_fd = r
            step = tui.StepItem("wallpapers", "wallpapers")
            try:
                rc = app._run_real_step(step)
            finally:
                os.close(r)
                os.close(w)
            self.assertEqual(rc, 0)
            self.assertEqual([ln for ln in app.log_lines if "line" in ln or "%" in ln], ["first line", "second line"])
            self.assertEqual(step.sub_ratio, 1.0)

    def test_password_prompt_input_is_masked(self):
        app = RenderAndAlignmentTests.make_app(self)
        app.screen = "progress"
        app.waiting_input = True
        app.input_masked = True
        app.input_buffer = "hunter2"
        frame = "\n".join(tui.strip_ansi(ln) for ln in app.render_progress_screen())
        self.assertNotIn("hunter2", frame)
        self.assertIn("•" * 7, frame)

    def test_password_inputs_keep_spaces(self):
        app = RenderAndAlignmentTests.make_app(self)
        for key in ("a", "SPACE", "b"):
            app.handle_auth_key(key)
        self.assertEqual(app.auth_password, "a b")

        app.waiting_input = True
        r, w = os.pipe()
        try:
            for key in ("c", "SPACE", "d"):
                app._handle_progress_key(key, master_fd=w)
            self.assertEqual(app.input_buffer, "c d")
        finally:
            os.close(r)
            os.close(w)

    def test_json_translations_valid(self):
        data = json.loads((I18N_DIR / "en.json").read_text(encoding="utf-8"))
        self.assertIn("installer", data)
        self.assertIn("steps", data["installer"])
        self.assertIn("section_config", data["installer"]["ui"])


class FluxDesignTests(unittest.TestCase):
    def make_app(self, cols=120, rows=36, state_mode="current", lang="en"):
        return RenderAndAlignmentTests.make_app(self, cols=cols, rows=rows, state_mode=state_mode, lang=lang)

    def frame_text(self, app):
        app.draw()
        return [tui.strip_ansi(ln) for ln in app.term.frames[-1]]

    def start_run(self, app, mode="install", running=3):
        app.run_mode = mode
        app.steps = app.build_steps(mode)
        for idx, st in enumerate(app.steps):
            if st.status == "skipped":
                continue
            if idx < running:
                st.status = "done"
                st.duration = 1.5
            elif idx == running:
                st.status = "running"
                st.sub_ratio = 0.5
                st.sub_text = "quickshell (3/6)"
        app.active_step_idx = running
        app.run_started_at = time.monotonic() - 30
        app.log_lines.extend([":: Installing quickshell (3/6)...", "[ OK ] Successfully installed matugen"])
        app.screen = "progress"

    def test_wordmarks_spell_flux_and_are_rectangular(self):
        old_name = "SERP" + "ANTINUM"
        self.assertFalse(any(name.startswith("WORDMARK_") and name[9:].isdigit() for name in dir(tui)))
        widths = []
        for wm in tui.WORDMARKS:
            self.assertTrue(wm)
            self.assertEqual(len({len(row) for row in wm}), 1, wm)
            self.assertNotIn(old_name, "".join(wm).upper())
            widths.append(len(wm[0]))
        self.assertEqual(widths, sorted(widths, reverse=True))
        self.assertEqual(tui.WORDMARK_XS, ("F L U X",))
        self.assertEqual([len(tui.WORDMARK_L), len(tui.WORDMARK_M), len(tui.WORDMARK_S)], [5, 3, 2])

    def test_gradient_runs_cyan_to_violet_with_256_fallback(self):
        true = tui.Theme(depth=24).gradient("FLUX")
        self.assertIn("38;2;34;211;238", true)
        self.assertIn("38;2;139;92;246", true)
        c256 = tui.Theme(depth=8).gradient("FLUX")
        self.assertIn("38;5;", c256)
        self.assertNotIn("38;2;", c256)
        self.assertEqual(tui.strip_ansi(tui.Theme(depth=0).gradient("FLUX")), "FLUX")

    def test_welcome_shows_brand_version_and_distro(self):
        app = self.make_app()
        text = "\n".join(self.frame_text(app))
        self.assertIn("v" + app.state.target_version, text)
        self.assertIn("◆ Arch Linux", text)
        self.assertIn("Configuration", text)
        app.state.os_name = "CachyOS"
        text = "\n".join(self.frame_text(app))
        self.assertIn("◆ CachyOS · Arch Linux", text)

    def test_progress_rail_lists_every_step_with_state_glyphs(self):
        app = self.make_app(cols=140, rows=40)
        self.start_run(app)
        app.steps[-2].status = "skipped"
        app.steps[-3].status = "failed"
        lines = self.frame_text(app)
        rail = [ln.split("│")[0] for ln in lines if "│" in ln]
        rail_text = "\n".join(rail)
        for st in app.steps:
            self.assertIn(st.label[:12], rail_text)
        for glyph in ("●", "✕", "–", "○"):
            self.assertIn(glyph, rail_text)
        self.assertTrue(any(ch in rail_text for ch in tui.SPINNER_FRAMES))
        joined = "\n".join(lines)
        self.assertIn("Overall", joined)
        self.assertIn("Current step", joined)
        self.assertIn("quickshell (3/6)", joined)
        self.assertIn("Live output", joined)
        self.assertIn("Successfully installed matugen", joined)

    def test_progress_collapses_rail_at_80x24(self):
        app = self.make_app(cols=80, rows=24)
        self.start_run(app)
        lines = self.frame_text(app)
        self.assertEqual(len(lines), 24)
        joined = "\n".join(lines)
        self.assertNotIn(" │ ", joined)
        self.assertIn(f"Step 4 of {len(app.steps)}", joined)
        self.assertIn(app.steps[3].label, joined)

    def test_progress_handles_resize_between_frames(self):
        app = self.make_app(cols=140, rows=40)
        self.start_run(app)
        for cols, rows in ((140, 40), (80, 24), (61, 18), (50, 12), (100, 30)):
            app.term.cols, app.term.rows = cols, rows
            app.draw()
            frame = app.term.frames[-1]
            self.assertLessEqual(len(frame), rows)
            for ln in frame:
                self.assertLessEqual(tui.display_width(ln), cols)

    def test_failed_step_offers_retry_continue_abort(self):
        app = self.make_app(cols=80, rows=24)
        self.start_run(app)
        app.steps[3].status = "failed"
        app.step_failed = True
        joined = "\n".join(self.frame_text(app))
        for key in ("installer.ui.progress_retry", "installer.ui.progress_continue", "installer.ui.progress_abort"):
            self.assertIn(app.t(key), joined)

    def test_summary_lists_failures_and_next_steps(self):
        for cols, rows in ((120, 36), (80, 24)):
            app = self.make_app(cols=cols, rows=rows)
            self.start_run(app, mode="install", running=len(app.build_steps("install")))
            app.state.failed_pkgs = ["satty", "gpu-screen-recorder"]
            app.screen = "complete"
            joined = "\n".join(self.frame_text(app))
            self.assertIn("satty, gpu-screen-recorder", joined)
            self.assertIn("Next steps", joined)
            self.assertIn("fluxd start", joined)
            self.assertIn("Hyprland", joined)

    def test_summary_asks_for_a_reboot_after_a_kernel_update(self):
        for pending in (True, False):
            app = self.make_app(cols=120, rows=36)
            self.start_run(app, mode="install", running=len(app.build_steps("install")))
            app.screen = "complete"
            with mock.patch.object(tui, "kernel_update_pending", return_value=pending):
                joined = "\n".join(self.frame_text(app))
            self.assertEqual("Restart the computer" in joined, pending)
            self.assertIn("fluxd start", joined)

    def test_kernel_update_pending_compares_running_kernel_with_disk(self):
        release = os.uname().release
        with tempfile.TemporaryDirectory() as root:
            self.assertFalse(tui.kernel_update_pending(root))
            mods = Path(root, "usr", "lib", "modules")
            (mods / "0.0.0-new").mkdir(parents=True)
            self.assertTrue(tui.kernel_update_pending(root))
            (mods / release).mkdir()
            self.assertFalse(tui.kernel_update_pending(root))

    def test_kernel_update_pending_honors_the_target_kernel(self):
        with tempfile.TemporaryDirectory() as root:
            (Path(root, "usr", "lib", "modules") / "7.0.0-target").mkdir(parents=True)
            with mock.patch.dict(os.environ, {"FLUX_KERNEL_RELEASE": "7.0.0-target"}):
                self.assertFalse(tui.kernel_update_pending(root))
            with mock.patch.dict(os.environ, {"FLUX_KERNEL_RELEASE": "6.0.0-gone"}):
                self.assertTrue(tui.kernel_update_pending(root))

    def test_chroot_install_offers_no_reboot(self):
        for chroot, expected in (("1", ["exit"]), ("0", ["exit", "reboot"])):
            app = self.make_app(cols=120, rows=36)
            self.start_run(app, mode="install", running=len(app.build_steps("install")))
            app.screen = "complete"
            app.state.preview = False
            with mock.patch.dict(os.environ, {"FLUX_CHROOT": chroot}):
                self.assertEqual([b[0] for b in app.complete_buttons()], expected)
                if chroot == "1":
                    self.assertTrue(app.handle_complete_key("y"))
                    self.assertNotEqual(app.state.action_result, "reboot")

    def test_missing_translation_uses_default(self):
        i18n = tui.I18n(str(I18N_DIR), lang_override="en")
        self.assertEqual(i18n.t("installer.ui.__missing__", default="Fallback {n}", n=3), "Fallback 3")
        self.assertEqual(i18n.t("installer.ui.__missing__"), "installer.ui.__missing__")

    def test_snapshot_cli_renders_demo_frames(self):
        for size in ("120x36", "80x24"):
            cols, rows = (int(v) for v in size.split("x"))
            proc = subprocess.run(
                [sys.executable, str(TUI_PATH), "--demo", "--snapshot", "-", "--size", size, "--lang", "en"],
                capture_output=True, text=True, timeout=60,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            frames = proc.stdout.split("===== ")[1:]
            names = [f.split(" ", 1)[0] for f in frames]
            self.assertEqual(names, ["welcome", "packages", "packages-optional", "progress", "progress-log", "progress-failed", "summary"])
            for frame in frames:
                body = frame.split("\n")[1:]
                body = body[:rows]
                for ln in body:
                    self.assertLessEqual(tui.display_width(ln), cols, ln)
            self.assertNotIn("\x1b[", proc.stdout)

    def test_no_terminal_exits_with_fallback_status(self):
        proc = subprocess.run(
            [sys.executable, str(TUI_PATH), "--demo"],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, start_new_session=True,
        )
        self.assertEqual(proc.returncode, tui.EXIT_NO_TERMINAL)


def make_png(width, height, color_type, bit_depth, rows, plte=None, trns=None):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, bit_depth, color_type, 0, 0, 0))
    if plte:
        out += chunk(b"PLTE", plte)
    if trns:
        out += chunk(b"tRNS", trns)
    return out + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def disc_rows(width, height, channels=2):
    rows = []
    cx, cy, r = width / 2, height / 2, min(width, height) / 2.2
    for y in range(height):
        row = []
        for x in range(width):
            inside = (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= r * r
            row.extend([255, 255 if inside else 0] if channels == 2 else [255, 255, 255, 255 if inside else 0])
        rows.append(row)
    return rows


class LogoPixelTests(unittest.TestCase):
    def test_bundled_logo_loads(self):
        mark = logo_pixel.LogoMark.load()
        self.assertIsNotNone(mark)
        self.assertGreater(mark.width, 0)
        self.assertGreater(mark.height, 0)

    def test_decodes_palette_gray_and_16bit_pngs(self):
        pal = make_png(8, 2, 3, 4, [[0x01, 0x10, 0x01, 0x10], [0x11, 0x11, 0x00, 0x00]],
                       plte=bytes([0, 0, 0, 255, 255, 255]), trns=bytes([0]))
        w, h, data = logo_pixel.decode_png_rgba(pal)
        self.assertEqual((w, h), (8, 2))
        self.assertEqual([data[i + 3] for i in range(0, 32, 4)], [0, 255, 255, 0, 0, 255, 255, 0])

        gray16 = make_png(2, 1, 0, 16, [[0xFF, 0xFF, 0x00, 0x00]])
        self.assertEqual(logo_pixel.decode_png_rgba(gray16)[2], bytes([255, 255, 255, 255, 0, 0, 0, 255]))
        self.assertIsNone(logo_pixel.decode_png_rgba(b"not a png"))

    def test_any_aspect_ratio_fits_its_box(self):
        for w, h in ((64, 64), (120, 30), (30, 120), (7, 5)):
            mark = logo_pixel.LogoMark.from_rgba(logo_pixel.decode_png_rgba(make_png(w, h, 4, 8, disc_rows(w, h))))
            self.assertIsNotNone(mark, (w, h))
            for max_cols, max_rows in ((40, 12), (12, 4), (80, 6)):
                cols, rows = mark.fit(max_cols, max_rows)
                self.assertLessEqual(cols, max_cols)
                self.assertLessEqual(rows, max_rows)
                for lines in (mark.render_blocks(cols, rows, depth=24), mark.render_braille(cols, rows, depth=8)):
                    self.assertEqual(len(lines), rows)
                    for ln in lines:
                        self.assertEqual(tui.display_width(ln), cols)

    def test_mark_is_tinted_with_brand_gradient(self):
        mark = logo_pixel.LogoMark.from_rgba(logo_pixel.decode_png_rgba(make_png(40, 40, 6, 8, disc_rows(40, 40, 4))))
        lines = mark.render_blocks(20, 10, depth=24)
        joined = "".join(lines)
        self.assertIn("38;2;", joined)
        _w, _h, rgba = mark.tinted_rgba(max_dim=32)
        colours = {tuple(rgba[i:i + 3]) for i in range(0, len(rgba), 4) if rgba[i + 3] > 200}
        self.assertTrue(any(c[0] < 80 and c[1] > 150 for c in colours))
        self.assertTrue(any(c[0] > 110 and c[1] < 120 for c in colours))
        seq = mark.kitty_seq(1, 1, 10, 5)
        self.assertIn("f=32", seq)
        self.assertIn("c=10,r=5", seq)

    def test_opaque_logo_uses_contrast_mask(self):
        rows = []
        for y in range(10):
            rows.append(sum(([0, 0, 0] if 3 <= x < 7 and 2 <= y < 8 else [255, 255, 255] for x in range(10)), []))
        mark = logo_pixel.LogoMark.from_rgba(logo_pixel.decode_png_rgba(make_png(10, 10, 2, 8, rows)))
        self.assertEqual((mark.width, mark.height), (4, 6))


class DepsProgressTests(unittest.TestCase):
    def feed(self, lines, installed):
        app = RenderAndAlignmentTests.make_app(self)
        app.state.package_installed = installed
        step = tui.StepItem("deps", "deps")
        tracker = {}
        ratios = []
        for ln in lines:
            app._parse_step_progress(step, ln, tracker)
            ratios.append(round(step.sub_ratio, 4))
        return step, ratios

    def test_pacman_batch_download_and_install_advance_progress(self):
        step, ratios = self.feed([
            "-> Found 2 missing packages to install.",
            " Total (  0/40)     1.0 MiB  1.0 MiB/s 00:10 [----------]   0%",
            " Total ( 20/40)    50.0 MiB  5.0 MiB/s 00:05 [#####-----]  50%",
            " Total ( 40/40)   100.0 MiB  5.0 MiB/s 00:00 [##########] 100%",
            "(  1/40) installing libfoo                [##########] 100%",
            "( 12/40) installing kitty                 [##########] 100%",
            "( 39/40) installing jq                    [##########] 100%",
            ":: Running post-transaction hooks...",
            "[ OK ] Installed kitty",
            "[ OK ] Installed jq",
        ], {"kitty": False, "jq": False, "ffmpeg": True})
        self.assertEqual(ratios, sorted(ratios))
        self.assertEqual(ratios[:7], [0.05, 0.05, 0.275, 0.5, 0.5, 0.725, 0.95])
        self.assertEqual(ratios[-1], 0.95)

    def test_pacman_batch_without_downloads_uses_install_lines(self):
        step, ratios = self.feed([
            "-> Found 4 missing packages to install.",
            "(  1/90) installing kitty    [##########] 100%",
            "(  2/90) installing libbar   [##########] 100%",
            "( 50/90) installing grim     [##########] 100%",
            "( 51/90) reinstalling grim   [##########] 100%",
        ], {"kitty": False, "grim": False, "jq": False, "satty": False})
        self.assertEqual(ratios, [0.05, 0.275, 0.275, 0.5, 0.5])
        self.assertEqual(step.sub_text, "grim (2/4)")

    def test_per_package_flow_never_moves_backwards(self):
        step, ratios = self.feed([
            "-> Found 2 missing packages to install.",
            "(1/1) installing kitty  [##########] 100%",
            "[ OK ] Installed kitty",
            "(1/3) installing libbaz [##########] 100%",
            "(3/3) installing jq     [##########] 100%",
            "[ OK ] Installed jq",
        ], {"kitty": False, "jq": False})
        self.assertEqual(ratios, sorted(ratios))
        self.assertEqual(ratios[-1], 0.95)


class OptionalPackagesTests(unittest.TestCase):
    CATALOG = REPO / "install" / "optional-packages.json"

    def make_app(self, cols=110, rows=36, lang="en"):
        state = tui.build_preview_state(str(REPO), "fresh", False)
        i18n = tui.I18n(str(I18N_DIR), lang_override=lang)
        return tui.InstallerTUI(state, i18n, term=FakeTerminal(cols=cols, rows=rows))

    def open_optional_tab(self, app):
        app.open_packages()
        app.pkg_tab = tui.PKG_TAB_OPTIONAL
        app.draw()
        return [tui.strip_ansi(ln) for ln in app.term.frames[-1]]

    def test_catalog_is_well_formed_and_disjoint_from_required(self):
        cats = tui.load_optional_catalog(str(REPO))
        self.assertGreater(len(cats), 0)
        names = [p["name"] for c in cats for p in c["packages"]]
        self.assertEqual(len(names), len(set(names)), "duplicate optional package")
        for wanted in ("zen-browser-bin", "teams-for-linux", "github-cli", "glab"):
            self.assertIn(wanted, names)
        required = set(tui.DEFAULT_REQUIRED_PKGS)
        deps_sh = (REPO / "install" / "modules" / "deps.sh").read_text(encoding="utf-8")
        required |= set(__import__("re").findall(r'"([a-z0-9][a-z0-9+._-]*)"', deps_sh.split("REQUIRED_PKGS=(", 1)[1].split(")", 1)[0]))
        self.assertFalse(required & set(names), f"optional packages already required: {required & set(names)}")
        for c in cats:
            self.assertTrue(c["id"] and c["label"])
            for pkg in c["packages"]:
                self.assertRegex(pkg["name"], r"^[a-z0-9][a-z0-9+._-]*$")
                self.assertTrue(pkg["label"])

    def test_missing_or_broken_catalog_is_empty(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(tui.load_optional_catalog(tmp), [])
            (Path(tmp) / "install").mkdir()
            (Path(tmp) / "install" / "optional-packages.json").write_text("{not json", encoding="utf-8")
            self.assertEqual(tui.load_optional_catalog(tmp), [])

    def test_optional_tab_lists_categories_and_packages(self):
        app = self.make_app()
        text = "\n".join(self.open_optional_tab(app))
        self.assertIn("Optional", text)
        self.assertIn("BROWSERS", text)
        self.assertIn("Zen Browser", text)
        self.assertIn("AUR", text)

    def test_space_selects_and_feeds_the_install(self):
        app = self.make_app()
        self.open_optional_tab(app)
        rows = app.optional_rows()
        target = next(i for i, r in enumerate(r for r in rows if r["kind"] == "pkg") if r["name"] == "zen-browser-bin")
        app.pkg_cursor = target
        app.handle_packages_key("SPACE")
        self.assertIn("zen-browser-bin", app.state.optional_selected)
        self.assertIn("zen-browser-bin", app.state.active_packages())
        self.assertEqual(app._step_env()["OPTIONAL_PKGS_STR"], "zen-browser-bin")
        app.handle_packages_key("SPACE")
        self.assertNotIn("zen-browser-bin", app.state.optional_selected)
        self.assertNotIn("zen-browser-bin", app.state.active_packages())
        self.assertEqual(app._step_env()["OPTIONAL_PKGS_STR"], "")

    def test_installed_optional_package_cannot_be_selected(self):
        app = self.make_app()
        self.open_optional_tab(app)
        pkgs = [r for r in app.optional_rows() if r["kind"] == "pkg"]
        idx = next(i for i, r in enumerate(pkgs) if r["installed"])
        app.pkg_cursor = idx
        app.handle_packages_key("SPACE")
        self.assertEqual(app.state.optional_selected, [])

    def test_search_filters_optional_packages(self):
        app = self.make_app()
        self.open_optional_tab(app)
        app.pkg_query = "glab"
        names = [r["name"] for r in app.optional_rows() if r["kind"] == "pkg"]
        self.assertEqual(names, ["glab"])
        headers = [r["label"] for r in app.optional_rows() if r["kind"] == "header"]
        self.assertEqual(headers, ["Development"])

    def test_welcome_row_counts_selected_optionals(self):
        app = self.make_app()
        app.state.optional_selected = ["github-cli", "glab"]
        app.screen = "main"
        app.draw()
        text = tui.strip_ansi("\n".join(app.term.frames[-1]))
        self.assertIn("2 optional", text)

    def test_optional_tab_fits_small_terminals_and_languages(self):
        for cols, rows in ((120, 40), (80, 24), (66, 20)):
            for lang in ("en", "es", "ja"):
                app = self.make_app(cols=cols, rows=rows, lang=lang)
                app.state.optional_selected = ["zen-browser-bin"]
                lines = self.open_optional_tab(app)
                self.assertLessEqual(len(app.term.frames[-1]), rows)
                for ln in app.term.frames[-1]:
                    self.assertLessEqual(tui.display_width(ln), cols)

    def test_provided_name_counts_as_installed(self):
        app = self.make_app()
        app.state.package_installed["pdfcraft"] = True
        app.state.package_installed.pop("artcraft-pdfcraft-bin", None)
        row = next(r for r in app.optional_rows() if r["kind"] == "pkg" and r["name"] == "artcraft-pdfcraft-bin")
        self.assertTrue(row["installed"])
        cats = tui.load_optional_catalog(str(REPO))
        entry = next(p for c in cats for p in c["packages"] if p["name"] == "artcraft-pdfcraft-bin")
        self.assertEqual(entry["check"], "pdfcraft")
        plain = next(p for c in cats for p in c["packages"] if p["name"] == "glab")
        self.assertEqual(plain["check"], "glab")

    def test_real_context_loads_catalog(self):
        with tempfile.TemporaryDirectory() as tmp:
            ctx = Path(tmp) / "ctx.json"
            ctx.write_text(json.dumps({
                "project_root": str(REPO),
                "modules_dir": str(REPO / "install" / "modules"),
                "package_installed": {"firefox": True},
                "optional_selected": ["glab", "not-in-catalog"],
            }), encoding="utf-8")
            state = tui.load_real_state(str(ctx))
        self.assertTrue(state.optional_catalog)
        self.assertEqual(state.optional_selected, ["glab"])


class AIAgentTests(unittest.TestCase):
    """AI agents in the Optional tab and the Engram step they bring."""

    def make_app(self):
        state = tui.build_preview_state(str(REPO), "fresh", False)
        for name in ("claude-code", "gentle-shell", "gentle-shell-gpui"):
            state.package_installed[name] = False
        i18n = tui.I18n(str(I18N_DIR), lang_override="en")
        return tui.InstallerTUI(state, i18n, term=FakeTerminal(cols=110, rows=36))

    def toggle(self, app, name):
        app.open_packages()
        app.pkg_tab = tui.PKG_TAB_OPTIONAL
        pkgs = [r for r in app.optional_rows() if r["kind"] == "pkg"]
        app.pkg_cursor = next(i for i, r in enumerate(pkgs) if r["name"] == name)
        app.handle_packages_key("SPACE")

    def test_catalog_keeps_agent_fields(self):
        cats = tui.load_optional_catalog(str(REPO))
        agents = next(c for c in cats if c["id"] == "ai_agents")
        by_name = {p["name"]: p for p in agents["packages"]}
        self.assertEqual(
            list(by_name),
            ["claude-code", "claude-desktop", "opencode", "opencode-desktop", "gentle-shell", "gentle-shell-gpui-bin"],
        )
        self.assertEqual(by_name["gentle-shell"]["npm"], "gentle-pi")
        self.assertEqual(by_name["gentle-shell-gpui-bin"]["requires"], ["gentle-shell"])
        self.assertEqual(by_name["opencode-desktop"]["engram"], "opencode")
        self.assertIsNone(next(p for c in cats for p in c["packages"] if p["name"] == "glab")["engram"])

    def test_agents_category_has_translated_label(self):
        for lang in ("en", "es"):
            data = json.loads((I18N_DIR / f"{lang}.json").read_text(encoding="utf-8"))
            self.assertIn("ai_agents", data["installer"]["ui"]["optional_category"])

    def test_desktop_brings_its_terminal_app(self):
        app = self.make_app()
        self.toggle(app, "gentle-shell-gpui-bin")
        self.assertEqual(app.state.optional_selected, ["gentle-shell-gpui-bin", "gentle-shell"])

    def test_dropping_a_required_app_drops_what_needs_it(self):
        app = self.make_app()
        self.toggle(app, "gentle-shell-gpui-bin")
        self.toggle(app, "gentle-shell")
        self.assertEqual(app.state.optional_selected, [])

    def test_support_packages_join_the_package_list(self):
        app = self.make_app()
        app.state.optional_selected = ["claude-code"]
        self.assertIn("engram-bin", app.state.active_packages())
        app.state.optional_selected = ["gentle-shell"]
        active = app.state.active_packages()
        self.assertNotIn("engram-bin", active)
        self.assertIn("nodejs", active)
        self.assertIn("npm", active)
        app.state.optional_selected = ["glab"]
        self.assertFalse({"engram-bin", "nodejs", "npm"} & set(app.state.active_packages()))

    def test_agents_step_only_with_an_agent(self):
        app = self.make_app()
        self.assertNotIn("agents", [s.id for s in app.build_steps("install")])
        app.state.optional_selected = ["glab"]
        self.assertNotIn("agents", [s.id for s in app.build_steps("install")])
        app.state.optional_selected = ["opencode"]
        ids = [s.id for s in app.build_steps("install")]
        self.assertIn("agents", ids)
        self.assertGreater(ids.index("agents"), ids.index("deps"))
        self.assertLess(ids.index("agents"), ids.index("finalize"))

    def test_preview_runs_the_agents_step(self):
        app = self.make_app()
        app.state.optional_selected = ["claude-code"]
        sim = tui.PreviewSimulator(app.state, "install")
        self.assertIn("agents", sim.step_scripts)


class ColumnWidthTests(unittest.TestCase):
    """Labels are shown whole whenever the row has room for them."""

    def make_app(self, lang, cols, rows=36, state_mode="current"):
        state = tui.build_preview_state(str(REPO), state_mode, False)
        i18n = tui.I18n(str(I18N_DIR), lang_override=lang)
        return tui.InstallerTUI(state, i18n, term=FakeTerminal(cols=cols, rows=rows))

    def frame_text(self, app, screen):
        app.screen = screen
        app.draw()
        return [tui.strip_ansi(ln) for ln in app.term.frames[-1]]

    def test_welcome_labels_and_actions_are_not_cut(self):
        for lang in ("es", "de", "fr", "ru", "pt"):
            app = self.make_app(lang, 110)
            text = "\n".join(self.frame_text(app, "main"))
            for label, _meta, action in app.main_config_rows():
                self.assertIn(label, text, f"{lang}: welcome label cut")
                self.assertIn(action, text, f"{lang}: welcome action cut")

    def test_summary_keys_are_not_cut(self):
        app = self.make_app("de", 110)
        app.steps = app.build_steps("update")
        for st in app.steps:
            st.status = "done"
        text = "\n".join(self.frame_text(app, "complete"))
        self.assertIn("Installationsschritte", text)

    def test_step_rail_grows_with_the_terminal(self):
        app = self.make_app("de", 160, rows=40)
        app.steps = app.build_steps("update")
        app.active_step_idx = 0
        app.steps[0].status = "running"
        app.steps[0].duration = 12.4
        app.run_started_at = time.monotonic() - 12.0
        text = "\n".join(self.frame_text(app, "progress"))
        for st in app.steps:
            self.assertIn(st.label, text, "step label cut on a wide terminal")

    def test_narrow_terminals_still_fit(self):
        for lang in ("es", "de"):
            for cols, rows in ((92, 24), (84, 24), (80, 24)):
                app = self.make_app(lang, cols, rows)
                app.steps = app.build_steps("update")
                app.steps[0].status = "running"
                for screen in ("main", "progress", "complete"):
                    app.screen = screen
                    app.draw()
                    for ln in app.term.frames[-1]:
                        self.assertLessEqual(tui.display_width(ln), cols, f"{lang} {screen} {cols}x{rows}")


class StepRunnerCoverageTests(unittest.TestCase):
    """Every step the TUI schedules has to exist in step_runner.sh, or the
    install stops with "Unknown installer step" halfway through."""

    def runner_steps(self):
        import re
        text = (REPO / "install" / "modules" / "step_runner.sh").read_text(encoding="utf-8")
        labels = re.findall(r"^    ([a-z_|]+)\)\s*$", text, flags=re.MULTILINE)
        return {name for label in labels for name in label.split("|")}

    def test_every_tui_step_has_a_runner_case(self):
        known = self.runner_steps()
        i18n = tui.I18n(str(I18N_DIR), lang_override="en")
        for state_mode in ("current", "legacy", "fresh"):
            for mode in ("install", "update", "reinstall", "uninstall"):
                for reinstall in (False, True):
                    for picked in ([], ["claude-code"]):
                        state = tui.build_preview_state(str(REPO), state_mode, False)
                        state.is_reinstall = reinstall
                        state.opt_sddm = True
                        state.optional_selected = list(picked)
                        app = tui.InstallerTUI(state, i18n, term=FakeTerminal(cols=110, rows=36))
                        for step in app.build_steps(mode):
                            with self.subTest(state=state_mode, mode=mode, reinstall=reinstall, picked=picked, step=step.id):
                                self.assertIn(step.id, known)


class OptionalSelectionTests(unittest.TestCase):
    def test_context_optional_selection_is_kept(self):
        ctx = {
            "project_root": str(REPO),
            "modules_dir": str(REPO / "install" / "modules"),
            "optional_selected": ["zen-browser-bin", "glab", "not-in-catalog"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "ctx.json"
            path.write_text(json.dumps(ctx), encoding="utf-8")
            state = tui.load_real_state(str(path))
        self.assertEqual(state.optional_selected, ["zen-browser-bin", "glab"])

    def test_env_reaches_context(self):
        script = (
            'source "$PROJECT_ROOT/install/modules/deps.sh"; '
            'read -r -a r <<< "$FLUX_OPTIONAL_PKGS"; '
            'set_optional_pkgs "${r[@]}"; '
            "printf '%s\\n' \"${OPTIONAL_PKGS[@]}\""
        )
        env = dict(os.environ, PROJECT_ROOT=str(REPO), FLUX_OPTIONAL_PKGS="glab zen-browser-bin bogus")
        out = subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True, check=True).stdout.split()
        self.assertIn("glab", out)
        self.assertIn("zen-browser-bin", out)
        self.assertNotIn("bogus", out)


if __name__ == "__main__":
    unittest.main()
