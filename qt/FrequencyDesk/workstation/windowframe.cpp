#include "windowframe.h"

#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtCore/qt_windows.h>
#include <commctrl.h>
#include <windowsx.h>

namespace {
struct Caption {
    QQuickWindow *window;
    QPointer<QQuickItem> brand;
    QPointer<QQuickItem> drag;
    QPointer<QQuickItem> maximize;
    QPointer<QQuickItem> icon;
    bool maximizePressed = false;
};

bool contains(const QQuickItem *item, QPointF scenePoint)
{
    return item && item->isVisible() && item->isEnabled()
        && item->contains(item->mapFromScene(scenePoint));
}

LRESULT hitTest(HWND hwnd, LPARAM position, const Caption &caption)
{
    POINT point{GET_X_LPARAM(position), GET_Y_LPARAM(position)};
    ScreenToClient(hwnd, &point);
    if (caption.window->windowState() == Qt::WindowFullScreen)
        return HTCLIENT;
    if (!IsZoomed(hwnd)) {
        RECT client{};
        GetClientRect(hwnd, &client);
        const UINT dpi = GetDpiForWindow(hwnd);
        const int padding = GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
        const int edgeX = GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + padding;
        const int edgeY = GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + padding;
        const bool left = point.x < edgeX;
        const bool right = point.x >= client.right - edgeX;
        if (point.y < edgeY)
            return left ? HTTOPLEFT : right ? HTTOPRIGHT : HTTOP;
        if (point.y >= client.bottom - edgeY)
            return left ? HTBOTTOMLEFT : right ? HTBOTTOMRIGHT : HTBOTTOM;
        if (left || right)
            return left ? HTLEFT : HTRIGHT;
    }
    const QPointF scene = QPointF(point.x, point.y) / caption.window->devicePixelRatio();
    if (contains(caption.maximize, scene))
        return HTMAXBUTTON;
    if (contains(caption.icon, scene))
        return HTSYSMENU;
    if (contains(caption.brand, scene) || contains(caption.drag, scene))
        return HTCAPTION;
    return HTCLIENT;
}

void showSystemMenu(HWND hwnd, POINT anchor)
{
    HMENU menu = GetSystemMenu(hwnd, FALSE);
    if (!menu)
        return;
    const bool maximized = IsZoomed(hwnd);
    EnableMenuItem(menu, SC_RESTORE, maximized ? MF_ENABLED : MF_GRAYED);
    EnableMenuItem(menu, SC_MAXIMIZE, maximized ? MF_GRAYED : MF_ENABLED);
    EnableMenuItem(menu, SC_MOVE, maximized ? MF_GRAYED : MF_ENABLED);
    EnableMenuItem(menu, SC_SIZE, maximized ? MF_GRAYED : MF_ENABLED);
    const auto choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                       anchor.x, anchor.y, 0, hwnd, nullptr);
    if (choice)
        PostMessageW(hwnd, WM_SYSCOMMAND, choice, 0);
}

LRESULT CALLBACK frameProc(HWND hwnd, UINT msg, WPARAM w, LPARAM l, UINT_PTR id, DWORD_PTR data)
{
    auto *caption = reinterpret_cast<Caption *>(data);
    switch (msg) {
    case WM_NCCALCSIZE:
        // QML paints the full client area, including the caption and resize borders.
        return 0;
    case WM_GETMINMAXINFO: {
        // Keep Qt's tracking limits; fit maximization to this monitor's work area.
        const auto result = DefSubclassProc(hwnd, msg, w, l);
        MONITORINFO monitor{sizeof(MONITORINFO)};
        if (GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor)) {
            auto *limits = reinterpret_cast<MINMAXINFO *>(l);
            const auto &work = monitor.rcWork;
            limits->ptMaxPosition = {work.left - monitor.rcMonitor.left, work.top - monitor.rcMonitor.top};
            limits->ptMaxSize = {work.right - work.left, work.bottom - work.top};
        }
        return result;
    }
    case WM_NCHITTEST:
        return hitTest(hwnd, l, *caption);
    case WM_NCLBUTTONDOWN:
        if (w == HTSYSMENU) {
            POINT point{GET_X_LPARAM(l), GET_Y_LPARAM(l)};
            showSystemMenu(hwnd, point);
            return 0;
        }
        if (w == HTMAXBUTTON) {
            caption->maximizePressed = true;
            SetCapture(hwnd);
            return 0;
        }
        break;
    case WM_LBUTTONUP:
    case WM_NCLBUTTONUP:
        if (caption->maximizePressed) {
            POINT point{GET_X_LPARAM(l), GET_Y_LPARAM(l)};
            if (msg == WM_LBUTTONUP)
                ClientToScreen(hwnd, &point);
            caption->maximizePressed = false;
            ReleaseCapture();
            if (hitTest(hwnd, MAKELPARAM(point.x, point.y), *caption) == HTMAXBUTTON)
                PostMessageW(hwnd, WM_SYSCOMMAND, IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE, 0);
            return 0;
        }
        break;
    case WM_CAPTURECHANGED:
        caption->maximizePressed = false;
        break;
    case WM_NCMOUSEMOVE:
        if (w == HTMAXBUTTON) {
            POINT point{GET_X_LPARAM(l), GET_Y_LPARAM(l)};
            ScreenToClient(hwnd, &point);
            // Let Qt paint hover feedback, while Windows observes HTMAXBUTTON for Snap Layouts.
            SendMessageW(hwnd, WM_MOUSEMOVE, 0, MAKELPARAM(point.x, point.y));
        }
        break;
    case WM_NCRBUTTONUP:
        if (w == HTCAPTION || w == HTSYSMENU) {
            showSystemMenu(hwnd, {GET_X_LPARAM(l), GET_Y_LPARAM(l)});
            return 0;
        }
        break;
    case WM_SYSCOMMAND:
        if ((w & 0xfff0) == SC_KEYMENU && l == VK_SPACE) {
            POINT point{0, 0};
            ClientToScreen(hwnd, &point);
            showSystemMenu(hwnd, point);
            return 0;
        }
        break;
    case WM_SYSKEYDOWN:
        if (w == VK_SPACE && (l & (1L << 29))) {
            PostMessageW(hwnd, WM_SYSCOMMAND, SC_KEYMENU, VK_SPACE);
            return 0;
        }
        break;
    case WM_NCDESTROY:
        RemoveWindowSubclass(hwnd, frameProc, id);
        delete caption;
        break;
    }
    return DefSubclassProc(hwnd, msg, w, l);
}
}

void WindowFrame::attach(QQuickWindow *window)
{
    if (!window)
        return;
    m_window = window;
    const HWND hwnd = reinterpret_cast<HWND>(window->winId());
    auto *caption = new Caption{window, window->findChild<QQuickItem *>("captionBrand"),
        window->findChild<QQuickItem *>("captionDrag"), window->findChild<QQuickItem *>("captionMaximize"),
        window->findChild<QQuickItem *>("captionIcon")};
    if (!SetWindowSubclass(hwnd, frameProc, 1, reinterpret_cast<DWORD_PTR>(caption))) {
        delete caption;
        return;
    }
    const LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
    SetWindowLongPtrW(hwnd, GWL_STYLE, style | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}

bool WindowFrame::alwaysOnTop() const
{
    return m_window && (GetWindowLongPtrW(reinterpret_cast<HWND>(m_window->winId()),
                                          GWL_EXSTYLE) & WS_EX_TOPMOST);
}

void WindowFrame::setAlwaysOnTop(bool enabled)
{
    if (!m_window || enabled == alwaysOnTop())
        return;
    const HWND hwnd = reinterpret_cast<HWND>(m_window->winId());
    if (SetWindowPos(hwnd, enabled ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE))
        emit alwaysOnTopChanged();
}
