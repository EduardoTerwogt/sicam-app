import Cocoa
import FlutterMacOS
#if canImport(Sparkle)
  import Sparkle
#endif

@main
class AppDelegate: FlutterAppDelegate {
  #if canImport(Sparkle)
    private var actualizador: SPUStandardUpdaterController?
    private var fallaMostrada = false

    /// Solo la app publicada trae de dónde actualizarse: la escribe "Publicar".
    override func applicationDidFinishLaunching(_ notification: Notification) {
      guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
      actualizador = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
      actualizador?.updater.checkForUpdatesInBackground()
    }
  #endif

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

#if canImport(Sparkle)
  extension AppDelegate: SPUUpdaterDelegate {
    /// Ya se descargó. Si no se acepta, se instala al cerrar la app.
    func updater(
      _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
      immediateInstallationBlock instalar: @escaping () -> Void
    ) -> Bool {
      guard let ventana = mainFlutterWindow else { return false }
      let aviso = NSAlert()
      aviso.messageText = "Hay una versión nueva de SICAM"
      aviso.informativeText =
        "Si tienes algo a medio capturar, guárdalo antes. Lo ya guardado no se pierde."
      aviso.addButton(withTitle: "Actualizar ahora")
      aviso.addButton(withTitle: "Al cerrar")
      // Sale solo: un Enter de quien está escribiendo no debe cerrar la app.
      aviso.buttons.forEach { $0.keyEquivalent = "" }
      // Con el aviso abierto también se puede cerrar la app.
      aviso.window.preventsApplicationTerminationWhenModal = false
      aviso.beginSheetModal(for: ventana) { if $0 == .alertFirstButtonReturn { instalar() } }
      return true
    }

    /// Una vez por sesión, solo lo que impide instalar. Sin versión nueva o sin señal no es una falla.
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
      let falla = error as NSError
      let fueraDeLugar = [1003, 1005].contains(falla.code)  // Abierta desde Descargas o el instalador.
      let cancelada = [4007, 4008].contains(falla.code)
      guard falla.domain == SUSparkleErrorDomain, fueraDeLugar || falla.code >= 3000, !cancelada,
        !fallaMostrada, let ventana = mainFlutterWindow
      else { return }
      fallaMostrada = true
      let aviso = NSAlert()
      aviso.messageText = "SICAM no se pudo actualizar"
      aviso.informativeText =
        fueraDeLugar
        ? "Cierra la app, muévela a la carpeta Aplicaciones y ábrela desde ahí."
        : "Puedes seguir trabajando. Avisa a quien administra la app: \(falla.localizedDescription)"
      aviso.addButton(withTitle: "Entendido")
      aviso.window.preventsApplicationTerminationWhenModal = false
      aviso.beginSheetModal(for: ventana)
    }
  }
#endif
