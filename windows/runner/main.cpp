#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

#ifdef SICAM_FEED
#include <winsparkle.h>

#include <string>

namespace {

HWND ventana = nullptr;

// Busca al abrir y cada hora, y pregunta antes de instalar. Solo acepta
// versiones con nuestra firma.
void BuscarVersiones(HWND principal) {
  ventana = principal;
  const std::wstring numero = std::to_wstring(FLUTTER_VERSION_BUILD);
  win_sparkle_set_appcast_url(SICAM_FEED);
  win_sparkle_set_eddsa_public_key(SICAM_CLAVE);
  win_sparkle_set_app_details(L"SICAM", L"SICAM", (L"0.1." + numero).c_str());
  win_sparkle_set_app_build_version(numero.c_str());
  win_sparkle_set_lang("es");
  win_sparkle_set_automatic_check_for_updates(1);
  win_sparkle_set_update_check_interval(3600);
  // Se cierra como con la X; el instalador la vuelve a abrir.
  win_sparkle_set_shutdown_request_callback(
      [] { ::PostMessage(ventana, WM_CLOSE, 0, 0); });
  win_sparkle_init();
}

}  // namespace
#endif

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"SICAM", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

#ifdef SICAM_FEED
  BuscarVersiones(window.GetHandle());
#endif

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

#ifdef SICAM_FEED
  win_sparkle_cleanup();
#endif

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
