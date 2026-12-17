#include "windows_fullscreen.h"

#include <dwmapi.h>

namespace {

// DWMWA_TRANSITIONS_FORCEDISABLED was added after the oldest Windows SDKs
// supported by the runner. Keep the numeric value local so this still builds
// with those SDKs while DwmSetWindowAttribute handles runtime support.
constexpr auto kDwmTransitionsForcedDisabled =
    static_cast<DWMWINDOWATTRIBUTE>(3);

struct DwmTransitionState {
  BOOL previous_value = FALSE;
  bool previous_value_read = false;
  bool changed = false;
};

DwmTransitionState DisableDwmTransitions(HWND window) {
  DwmTransitionState state;
  state.previous_value_read =
      SUCCEEDED(DwmGetWindowAttribute(
          window, kDwmTransitionsForcedDisabled, &state.previous_value,
          sizeof(state.previous_value)));

  const BOOL disabled = TRUE;
  state.changed =
      SUCCEEDED(DwmSetWindowAttribute(window, kDwmTransitionsForcedDisabled,
                                      &disabled, sizeof(disabled)));
  return state;
}

void RestoreDwmTransitions(HWND window, const DwmTransitionState& state) {
  if (!state.changed) {
    return;
  }

  const BOOL value = state.previous_value_read ? state.previous_value : FALSE;
  DwmSetWindowAttribute(window, kDwmTransitionsForcedDisabled, &value,
                        sizeof(value));
}

void RedrawNonClientArea(HWND window) {
  RedrawWindow(window, nullptr, nullptr,
               RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
}

bool SetWindowStyle(HWND window, int index, LONG_PTR style) {
  // Changing GWL_STYLE can already clear WS_EX_WINDOWEDGE, so a previous
  // extended style of zero is a valid success result.
  SetLastError(ERROR_SUCCESS);
  return SetWindowLongPtr(window, index, style) != 0 ||
         GetLastError() == ERROR_SUCCESS;
}

}  // namespace

bool WindowsFullscreenController::Enter(HWND window) {
  if (!window || active_) {
    return active_;
  }

  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(window, &placement) ||
      !GetWindowRect(window, &window_rect_)) {
    return false;
  }
  const HMONITOR monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFO monitor_info{sizeof(monitor_info)};
  if (!GetMonitorInfo(monitor, &monitor_info)) {
    return false;
  }

  placement_ = placement;
  style_ = GetWindowLongPtr(window, GWL_STYLE);
  ex_style_ = GetWindowLongPtr(window, GWL_EXSTYLE);
  const LONG_PTR fullscreen_style =
      (style_ & ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW)) | WS_POPUP;
  const LONG_PTR fullscreen_ex_style =
      ex_style_ & ~(WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_DLGMODALFRAME |
                    WS_EX_STATICEDGE);

  // DWM and style changes can send non-client messages synchronously.
  active_ = true;
  const DwmTransitionState dwm_transition_state =
      DisableDwmTransitions(window);
  previous_dwm_transitions_ = dwm_transition_state.previous_value;
  previous_dwm_transitions_read_ = dwm_transition_state.previous_value_read;
  dwm_transitions_changed_ = dwm_transition_state.changed;
  const RECT& monitor_rect = monitor_info.rcMonitor;
  changing_style_ = true;
  const bool styled = SetWindowStyle(window, GWL_STYLE, fullscreen_style) &&
      (GetWindowLongPtr(window, GWL_EXSTYLE) == fullscreen_ex_style ||
       SetWindowStyle(window, GWL_EXSTYLE, fullscreen_ex_style));
  changing_style_ = false;
  if (!styled ||
      !SetWindowPos(window, HWND_TOP, monitor_rect.left, monitor_rect.top,
                    monitor_rect.right - monitor_rect.left,
                    monitor_rect.bottom - monitor_rect.top,
                    SWP_FRAMECHANGED | SWP_NOOWNERZORDER | SWP_NOACTIVATE |
                        SWP_NOCOPYBITS | SWP_NOREDRAW)) {
    Exit(window);
    return false;
  }

  // Repaint the Flutter child only once the final bounds are in place.
  RedrawWindow(window, nullptr, nullptr,
               RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
  return true;
}

bool WindowsFullscreenController::CompleteEnter(HWND window) {
  if (!window || !active_) {
    return false;
  }

  if (!dwm_transitions_changed_) {
    return true;
  }

  // Let the resized, borderless frame reach DWM before transitions are
  // enabled again. This prevents the previous non-client frame from being
  // presented during the first fullscreen composition.
  DwmFlush();
  const DwmTransitionState state{
      previous_dwm_transitions_, previous_dwm_transitions_read_,
      dwm_transitions_changed_};
  RestoreDwmTransitions(window, state);
  dwm_transitions_changed_ = false;
  return true;
}

bool WindowsFullscreenController::Exit(HWND window) {
  if (!window || !active_) {
    return !active_;
  }

  // An interrupted entry already has transitions disabled. Preserve the
  // pre-entry setting instead of saving the temporary disabled value.
  const DwmTransitionState dwm_transition_state = dwm_transitions_changed_
      ? DwmTransitionState{previous_dwm_transitions_,
                           previous_dwm_transitions_read_, true}
      : DisableDwmTransitions(window);
  dwm_transitions_changed_ = false;
  // The regular frame is being restored below. Let WM_NCCALCSIZE calculate
  // the normal client area while the placement is applied.
  active_ = false;
  SetWindowLongPtr(window, GWL_STYLE, style_);
  SetWindowLongPtr(window, GWL_EXSTYLE, ex_style_);
  // A maximized window stays maximized throughout. Restore its actual bounds
  // directly so Windows never resizes the player to the normal rect first.
  const bool maximized = placement_.showCmd == SW_SHOWMAXIMIZED;
  const bool placement_restored =
      maximized || SetWindowPlacement(window, &placement_) != FALSE;
  const bool frame_updated = SetWindowPos(
      window, nullptr, window_rect_.left, window_rect_.top,
      window_rect_.right - window_rect_.left,
      window_rect_.bottom - window_rect_.top,
      SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED |
          (maximized ? 0 : SWP_NOMOVE | SWP_NOSIZE)) != FALSE;
  RedrawNonClientArea(window);
  RestoreDwmTransitions(window, dwm_transition_state);
  return placement_restored && frame_updated;
}
