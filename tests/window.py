"""在调整窗口尺寸掩盖启动布局问题前，检查实际 Flutter HWND。"""

import ctypes as ct
import os
import subprocess
import sys
import tempfile
import time
from ctypes import wintypes as win
from pathlib import Path

EXE = Path(__file__).resolve().parents[1] / "desktop" / "VoiceStudio.exe"
user = ct.WinDLL("user32", use_last_error=True)
user.FindWindowExW.argtypes = [win.HWND, win.HWND, win.LPCWSTR, win.LPCWSTR]
user.FindWindowExW.restype = win.HWND
user.SendMessageW.argtypes = [win.HWND, win.UINT, win.WPARAM, win.LPARAM]
user.SendMessageW.restype = ct.c_ssize_t


def visible_view(pid):
    parent = None
    while parent := user.FindWindowExW(None, parent, None, "VoiceStudio"):
        owner = win.DWORD()
        user.GetWindowThreadProcessId(parent, ct.byref(owner))
        if owner.value == pid:
            view = user.FindWindowExW(parent, None, "FLUTTERVIEW", None)
            if view and user.IsWindowVisible(view):
                return parent, view
    return None


def check_layout(parent, view):
    client, child = win.RECT(), win.RECT()
    if not user.GetClientRect(parent, ct.byref(client)) or not user.GetWindowRect(
        view, ct.byref(child)
    ):
        raise ct.WinError(ct.get_last_error())
    user.MapWindowPoints(None, parent, ct.byref(child), 2)
    expected = (0, 0, client.right, client.bottom)
    actual = (child.left, child.top, child.right, child.bottom)
    print("client", expected, "Flutter", actual)
    assert client.right > 0 and client.bottom > 0 and actual == expected


def caption_drag_x(parent, view):
    # 新版顶栏采用测得的空白拖拽区域，不使用旧版固定菜单位置。
    # 扫描测试窗口的非客户区。
    bounds = win.RECT()
    assert user.GetWindowRect(view, ct.byref(bounds))
    scale = user.GetDpiForWindow(parent) / 96
    width = (bounds.right - bounds.left) / scale
    y = 23
    def point(x):
        return ((bounds.top + round(y * scale)) << 16) | ((bounds.left + round(x * scale)) & 0xFFFF)
    candidates = [x for x in range(20, int(width)-20, 8)
                  if user.SendMessageW(parent, 0x84, 0, point(x)) == 2 and
                  user.SendMessageW(view, 0x84, 0, point(x)) == -1]
    assert len(candidates) >= 3, "Missing usable native drag strip"
    return round(candidates[len(candidates)//2] * scale)


def check_caption(parent, view):
    # 在实际标题栏空白区域验证原生拖拽；
    # 搜索、侧栏及窗口控件必须接收输入，而非触发拖拽。
    bounds = win.RECT()
    assert user.GetWindowRect(view, ct.byref(bounds))
    scale = user.GetDpiForWindow(parent) / 96
    width = (bounds.right - bounds.left) / scale
    caption_drag_x(parent, view)

    def point(x, y):
        sx, sy = bounds.left + round(x * scale), bounds.top + round(y * scale)
        return (sy << 16) | (sx & 0xFFFF)

    def hit(handle, x, y):
        return user.SendMessageW(handle, 0x84, 0, point(x, y))

    search_x = (72 + 16 + 70) if width < 1050 else (248 + 24 + 80)
    for x, y in ((search_x, 23), (width - 25, 23), (width - 125, 23), (30, 110)):
        assert hit(view, x, y) == 1, "Search, sidebar and caption controls need clicks"
    if not user.IsZoomed(parent):
        assert hit(view, 2, 180) == -1 and hit(parent, 2, 180) == 10
    print("native drag strip, interactive controls and resize hit tests passed")


def check_move(parent, view):
    # 消息仅发送给测试进程，不进行全局输入。
    assert user.GetWindowThreadProcessId(parent, None) == user.GetWindowThreadProcessId(
        view, None
    )

    def rect():
        r = win.RECT()
        assert user.GetWindowRect(parent, ct.byref(r))
        return r.left, r.top, r.right, r.bottom

    def drag(x, y, dx, dy):
        left, top, _, _ = rect()
        point = ((top + y) << 16) | ((left + x) & 0xFFFF)
        assert user.SendMessageW(view, 0x84, 0, point) == -1
        hit = user.SendMessageW(parent, 0x84, 0, point)
        assert hit == 2
        user.SendMessageW(parent, 0xA1, hit, point)  # WM_NCLBUTTONDOWN
        try:
            user.SendMessageW(parent, 0x200, 1, ((y + dy) << 16) | (x + dx))
        finally:
            user.SendMessageW(parent, 0x202, 0, (y << 16) | x)
        user.SendMessageW(parent, 0x200, 1, ((y + 11) << 16) | (x + 9))

    before = rect()
    scale = user.GetDpiForWindow(parent) / 96
    y = round(22 * scale)
    drag(caption_drag_x(parent, view), y, 32, 14)
    after = rect()
    assert after == tuple(v + d for v, d in zip(before, (32, 14, 32, 14))), (
        before,
        after,
    )
    drag(caption_drag_x(parent, view), y, -32, -14)
    assert rect() == before
    print("native title drag", before, "->", after, "->", rect())
    check_layout(parent, view)
    user.SendMessageW(parent, 0xA3, 2, 0)
    time.sleep(0.3)
    assert user.IsZoomed(parent)
    drag(caption_drag_x(parent, view), y, 45, 38)
    time.sleep(0.3)
    restored = rect()
    assert (
        not user.IsZoomed(parent) and restored[2] - restored[0] == before[2] - before[0]
    )
    print("dragging a maximized caption restored", restored)
    check_layout(parent, view)


def run(exe=EXE):
    user.SetProcessDpiAwarenessContext(ct.c_void_p(-4))
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, VS_HOME=home)
        env.pop("VS_RENDER_TEST", None)
        proc = subprocess.Popen([exe], env=env, cwd=exe.parent)
        handles = None
        try:
            deadline = time.monotonic() + 20
            while proc.poll() is None and time.monotonic() < deadline:
                handles = visible_view(proc.pid)
                if handles:
                    break
                time.sleep(0.05)
            assert handles, "No visible Flutter view for this process"
            time.sleep(0.5)
            check_layout(*handles)
            check_caption(*handles)
            check_move(*handles)
            for maximized in (True, False):
                user.SendMessageW(handles[0], 0xA3, 2, 0)  # WM_NCLBUTTONDBLCLK
                time.sleep(0.4)
                assert bool(user.IsZoomed(handles[0])) == maximized
                check_layout(*handles)
                check_caption(*handles)
        finally:
            if handles and visible_view(proc.pid) == handles:
                user.PostMessageW(handles[0], 0x0010, 0, 0)  # WM_CLOSE
            try:
                proc.wait(timeout=8 if handles else 0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        assert proc.returncode == 0


if __name__ == "__main__":
    run(EXE.parents[1] / "desktop.staging" / EXE.name if "--stage" in sys.argv else EXE)
