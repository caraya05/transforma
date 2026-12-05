import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Panel flotante para soltar archivos y convertirlos al vuelo sin abrir la ventana principal.
final class PanelBuzon: NSPanel {
    var bloqueado = false
    private var eventoClic: NSEvent?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            eventoClic = event
            super.sendEvent(event)
        case .leftMouseDragged:
            if !bloqueado, let inicio = eventoClic {
                eventoClic = nil
                performDrag(with: inicio)
                return
            }
            super.sendEvent(event)
        case .leftMouseUp:
            eventoClic = nil
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }
}

@MainActor
final class ControladorBuzon: NSObject, NSWindowDelegate {
    static let compartido = ControladorBuzon()

    private var panel: PanelBuzon?
    private var observadorPantallas: NSObjectProtocol?

    private override init() {
        super.init()
        observadorPantallas = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.asegurarEnPantalla() }
        }
    }

    func sincronizar(con m: Modelo) {
        if m.widgetActivo {
            mostrar(m)
        } else {
            ocultar()
        }
    }

    private func mostrar(_ m: Modelo) {
        if let p = panel {
            aplicarEstilo(p, m: m)
            p.orderFront(nil)
            return
        }

        let tam = NSSize(width: 244, height: 158)
        let marco = marcoInicial(tamano: tam)
        let p = PanelBuzon(
            contentRect: marco,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.delegate = self
        aplicarEstilo(p, m: m)

        let hosting = NSHostingController(rootView: VistaBuzon(m: m))
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentViewController = hosting
        p.setFrame(marco, display: true)
        p.orderFront(nil)

        panel = p
        asegurarEnPantalla()
    }

    private func aplicarEstilo(_ p: PanelBuzon, m: Modelo) {
        p.bloqueado = m.widgetFijo
        p.isMovable = !m.widgetFijo
        p.isMovableByWindowBackground = !m.widgetFijo
        if m.widgetEncima {
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        }
    }

    private func ocultar() {
        panel?.orderOut(nil)
        panel?.contentViewController = nil
        panel = nil
    }

    private func marcoInicial(tamano: NSSize) -> NSRect {
        let d = UserDefaults.standard
        if d.object(forKey: "widgetX") != nil && d.object(forKey: "widgetY") != nil {
            return NSRect(x: d.double(forKey: "widgetX"), y: d.double(forKey: "widgetY"),
                          width: tamano.width, height: tamano.height)
        }
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        return NSRect(x: area.maxX - tamano.width - 20, y: area.minY + 24,
                      width: tamano.width, height: tamano.height)
    }

    private func guardarPosicion(_ punto: NSPoint) {
        let d = UserDefaults.standard
        d.set(Double(punto.x), forKey: "widgetX")
        d.set(Double(punto.y), forKey: "widgetY")
    }

    private func asegurarEnPantalla() {
        guard let p = panel else { return }
        let pantallas = NSScreen.screens
        guard !pantallas.isEmpty else { return }
        let destino = pantallas.first(where: { $0.visibleFrame.intersects(p.frame) }) ?? NSScreen.main ?? pantallas[0]
        let area = destino.visibleFrame
        var f = p.frame
        let margen: CGFloat = 12
        f.origin.x = min(max(f.origin.x, area.minX + margen), max(area.minX + margen, area.maxX - f.width - margen))
        f.origin.y = min(max(f.origin.y, area.minY + margen), max(area.minY + margen, area.maxY - f.height - margen))
        if f.origin != p.frame.origin {
            p.setFrameOrigin(f.origin)
            guardarPosicion(f.origin)
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let p = panel else { return }
        guardarPosicion(p.frame.origin)
    }
}

// MARK: - Vista del buzón flotante

struct VistaBuzon: View {
    @ObservedObject var m: Modelo
    @StateObject private var soltando = Caja(false)

    private let tinte = Color(red: 0.6, green: 0.32, blue: 0.85)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tinte)
                Text("Transforma")
                    .font(.caption.weight(.semibold))
                Spacer()
                if m.widgetEncima {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(tinte)
                }
                if m.widgetFijo {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .foregroundStyle(soltando.valor ? tinte : Color.secondary.opacity(0.35))
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(soltando.valor ? tinte.opacity(0.14) : Color.primary.opacity(0.03))
                    )

                if m.trabajando {
                    VStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Convirtiendo…")
                            .font(.caption.weight(.medium))
                    }
                } else if !m.salidas.isEmpty && m.pendientes == 0 {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                        Text("\(m.salidas.count) convertido\(m.salidas.count == 1 ? "" : "s")")
                            .font(.caption.weight(.semibold))
                        HStack(spacing: 8) {
                            Button("Ver en Finder") {
                                mostrarEnFinder(m.salidas)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tinte)
                            Button("Limpiar") {
                                m.limpiar()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: soltando.valor ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                            .font(.title3)
                            .foregroundStyle(tinte)
                        Text(soltando.valor ? "Suelta para convertir" : "Arrastra fotos, vídeo o audio")
                            .font(.caption.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                Text("Foto: \(m.formato.rawValue)")
                Text("·")
                Text("Vídeo: \(etiquetaVideo)")
                Spacer()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(soltando.valor ? tinte.opacity(0.7) : Color.primary.opacity(0.12), lineWidth: 1)
        )
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            m.limpiar()
            m.anadir(urls)
            if m.pendientes > 0 { m.convertir() }
            return true
        } isTargeted: { soltando.valor = $0 }
        .contextMenu {
            Menu("Formato de fotos") {
                ForEach(FormatoImagen.allCases) { f in
                    Button {
                        m.formato = f
                    } label: {
                        if m.formato == f { Label(f.rawValue, systemImage: "checkmark") }
                        else { Text(f.rawValue) }
                    }
                }
            }
            Menu("Modo de vídeo") {
                ForEach(ModoVideo.allCases) { modo in
                    Button {
                        m.modoVideo = modo
                    } label: {
                        if m.modoVideo == modo { Label(modo.nombre, systemImage: "checkmark") }
                        else { Text(modo.nombre) }
                    }
                }
            }
            Divider()
            Toggle("Siempre encima", isOn: $m.widgetEncima)
            Toggle("Bloquear posición", isOn: $m.widgetFijo)
            Divider()
            Button("Abrir Transforma") {
                NSApp.activate(ignoringOtherApps: true)
                for w in NSApp.windows where !(w is PanelBuzon) {
                    w.makeKeyAndOrderFront(nil)
                }
            }
            Button("Ocultar buzón") { m.widgetActivo = false }
        }
    }

    private var etiquetaVideo: String {
        switch m.modoVideo {
        case .hevc1080: "1080p"
        case .h264720: "720p"
        case .tamano: "\(m.megas) MB"
        case .mp4: "MP4"
        case .audio: "M4A"
        }
    }
}
