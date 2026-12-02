import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Modelo

enum Clase: String { case imagen = "Imagen", video = "Vídeo", audio = "Audio", otro = "No compatible" }

enum Estado: Equatable {
    case pendiente
    case convirtiendo(Double)
    case listo
    case error(String)
}

struct Archivo: Identifiable {
    let id = UUID()
    let url: URL
    let clase: Clase
    let tamano: Int64
    var estado: Estado = .pendiente
    var salida: URL?
    var tamanoSalida: Int64?
}

enum FormatoImagen: String, CaseIterable, Identifiable {
    case jpg = "JPG", png = "PNG", heic = "HEIC", tiff = "TIFF"
    var id: String { rawValue }
    var tipo: UTType {
        switch self {
        case .jpg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .tiff: return .tiff
        }
    }
    var ext: String { rawValue.lowercased() }
    var conCalidad: Bool { self == .jpg || self == .heic }
}

enum ModoVideo: String, CaseIterable, Identifiable {
    case hevc1080, h264720, mp4, audio
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .hevc1080: return "Comprimir (1080p, buena calidad)"
        case .h264720: return "Comprimir más (720p, compatible con todo)"
        case .mp4: return "Convertir a MP4 sin perder calidad"
        case .audio: return "Extraer solo el audio (M4A)"
        }
    }
}

struct Fallo: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

@MainActor
final class Modelo: ObservableObject {
    static let compartido = Modelo()

    @Published var archivos: [Archivo] = []
    @Published var formato = FormatoImagen.jpg
    @Published var calidad = 0.85
    @Published var maxLado = 0
    @Published var modoVideo = ModoVideo.hevc1080
    @Published var carpetaDestino: URL?
    @Published var trabajando = false

    var hay: Set<Clase> { Set(archivos.map(\.clase)) }
    var pendientes: Int { archivos.filter { $0.estado == .pendiente && $0.clase != .otro }.count }
    var salidas: [URL] { archivos.compactMap(\.salida) }

    func anadir(_ urls: [URL]) {
        let fm = FileManager.default
        var todos: [URL] = []
        for u in urls {
            var dir: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue {
                let hijos = (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil,
                                                         options: [.skipsHiddenFiles])) ?? []
                todos += hijos
            } else {
                todos.append(u)
            }
        }
        for u in todos where !archivos.contains(where: { $0.url == u }) {
            archivos.append(Archivo(url: u, clase: Self.clase(de: u), tamano: tamanoDe(u)))
        }
    }

    static func clase(de url: URL) -> Clase {
        guard let t = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType else { return .otro }
        if t.conforms(to: .image) { return .imagen }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        if t.conforms(to: .audio) { return .audio }
        return .otro
    }

    func elegirArchivos() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.allowedContentTypes = [.image, .movie, .audio, .folder]
        if p.runModal() == .OK { anadir(p.urls) }
    }

    func elegirCarpeta() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Guardar aquí"
        if p.runModal() == .OK { carpetaDestino = p.url }
    }

    func limpiar() { archivos.removeAll() }

    func quitar(_ id: UUID) { archivos.removeAll { $0.id == id } }

    private func destino(para a: Archivo, ext: String, sufijo: String = "") -> URL {
        let dir = carpetaDestino ?? a.url.deletingLastPathComponent()
        let base = a.url.deletingPathExtension().lastPathComponent
        var u = dir.appendingPathComponent(base + sufijo).appendingPathExtension(ext)
        if u == a.url { u = dir.appendingPathComponent(base + " (convertido)").appendingPathExtension(ext) }
        return urlLibre(u)
    }

    func convertir() {
        trabajando = true
        Task {
            for i in archivos.indices where archivos[i].estado == .pendiente && archivos[i].clase != .otro {
                let a = archivos[i]
                archivos[i].estado = .convirtiendo(0)
                do {
                    let salida: URL
                    switch a.clase {
                    case .imagen:
                        salida = destino(para: a, ext: formato.ext)
                        let (f, c, l) = (formato, calidad, maxLado)
                        try await Task.detached(priority: .userInitiated) {
                            try Modelo.convertirImagen(a.url, a: salida, formato: f, calidad: c, maxLado: l)
                        }.value
                    case .video:
                        let audio = modoVideo == .audio
                        salida = destino(para: a, ext: audio ? "m4a" : "mp4",
                                         sufijo: audio ? " (audio)" : modoVideo == .mp4 ? "" : " (comprimido)")
                        try await Modelo.exportar(a.url, a: salida, modo: modoVideo) { p in
                            Task { @MainActor in
                                let m = Modelo.compartido
                                if let j = m.archivos.firstIndex(where: { $0.id == a.id }) { m.archivos[j].estado = .convirtiendo(p) }
                            }
                        }
                    case .audio:
                        salida = destino(para: a, ext: "m4a")
                        try await Modelo.exportar(a.url, a: salida, modo: .audio) { _ in }
                    case .otro:
                        continue
                    }
                    if let j = archivos.firstIndex(where: { $0.id == a.id }) {
                        archivos[j].estado = .listo
                        archivos[j].salida = salida
                        archivos[j].tamanoSalida = tamanoDe(salida)
                    }
                } catch {
                    if let j = archivos.firstIndex(where: { $0.id == a.id }) {
                        archivos[j].estado = .error(error.localizedDescription)
                    }
                }
            }
            trabajando = false
            NSSound(named: "Glass")?.play()
        }
    }

    // MARK: Conversión de imágenes (ImageIO)

    nonisolated static func convertirImagen(_ url: URL, a destino: URL, formato: FormatoImagen,
                                            calidad: Double, maxLado: Int) throws {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Fallo("No se pudo leer la imagen") }
        var lado = maxLado
        if lado == 0, let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let w = p[kCGImagePropertyPixelWidth] as? Int ?? 0
            let h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
            lado = max(w, h)
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // respeta la orientación de la foto
            kCGImageSourceThumbnailMaxPixelSize: max(lado, 1),
        ]
        guard var img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw Fallo("No se pudo procesar la imagen")
        }
        // JPG no admite transparencia: se pone fondo blanco en vez de negro.
        if formato == .jpg, img.alphaInfo != .none, img.alphaInfo != .noneSkipLast, img.alphaInfo != .noneSkipFirst,
           let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: img.width, height: img.height))
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            if let plano = ctx.makeImage() { img = plano }
        }
        guard let dest = CGImageDestinationCreateWithURL(destino as CFURL, formato.tipo.identifier as CFString, 1, nil) else {
            throw Fallo("Este Mac no puede crear archivos \(formato.rawValue)")
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: calidad]
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Fallo("No se pudo guardar la imagen") }
    }

    // MARK: Vídeo y audio (AVFoundation)

    nonisolated static func exportar(_ url: URL, a destino: URL, modo: ModoVideo,
                                     progreso: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: url)
        if modo == .audio, (try? await asset.loadTracks(withMediaType: .audio))?.isEmpty ?? true {
            throw Fallo("Este archivo no tiene sonido")
        }
        if modo != .audio, (try? await asset.loadTracks(withMediaType: .video))?.isEmpty ?? true {
            throw Fallo("Este archivo no tiene imagen de vídeo")
        }
        let preset: String
        let tipo: AVFileType
        switch modo {
        case .hevc1080: preset = AVAssetExportPresetHEVC1920x1080; tipo = .mp4
        case .h264720: preset = AVAssetExportPreset1280x720; tipo = .mp4
        case .mp4: preset = AVAssetExportPresetHighestQuality; tipo = .mp4
        case .audio: preset = AVAssetExportPresetAppleM4A; tipo = .m4a
        }
        guard let s = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw Fallo("Este archivo no se puede convertir así")
        }
        s.shouldOptimizeForNetworkUse = true
        let vigilante = Task {
            for await estado in s.states(updateInterval: 0.25) {
                if case .exporting(let p) = estado { progreso(p.fractionCompleted) }
            }
        }
        defer { vigilante.cancel() }
        try await s.export(to: destino, as: tipo)
    }
}

// MARK: - Vistas

struct VistaPrincipal: View {
    @EnvironmentObject var m: Modelo
    @StateObject private var soltando = Caja(false)

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if m.archivos.isEmpty {
                    ZonaSoltar(icono: "arrow.down.doc", titulo: "Arrastra aquí tus archivos",
                               detalle: "Fotos (HEIC, PNG, JPG, WebP…), vídeos y audio.\nTambién puedes soltar una carpeta entera.",
                               activa: soltando.valor)
                        .padding(28)
                        .onTapGesture { m.elegirArchivos() }
                } else {
                    List {
                        ForEach(m.archivos) { a in FilaArchivo(a: a) }
                    }
                    .scrollContentBackground(.hidden)
                    .overlay(alignment: .bottom) {
                        if soltando.valor {
                            Label("Suelta para añadir", systemImage: "plus.circle.fill")
                                .padding(12).glassEffect().padding()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dropDestination(for: URL.self) { urls, _ in m.anadir(urls); return true } isTargeted: { soltando.valor = $0 }

            Opciones()
                .frame(width: 320)
                .padding(12)
        }
        .frame(minWidth: 860, minHeight: 540)
        .tint(Color(red: 0.6, green: 0.32, blue: 0.85))
        .containerBackground(.ultraThinMaterial, for: .window)
        .toolbar {
            Button { m.elegirArchivos() } label: { Label("Añadir archivos", systemImage: "plus") }
            if !m.archivos.isEmpty {
                Button { m.limpiar() } label: { Label("Vaciar lista", systemImage: "xmark.circle") }
                    .disabled(m.trabajando)
            }
        }
    }
}

struct FilaArchivo: View {
    let a: Archivo
    @EnvironmentObject var m: Modelo

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: a.url.path)).resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(a.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(a.clase.rawValue)
                    Text("·")
                    Text(tamanoTexto(a.tamano))
                    if let t = a.tamanoSalida {
                        Image(systemName: "arrow.right")
                        Text(tamanoTexto(t)).foregroundStyle(t < a.tamano ? .green : .secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(a.clase == .otro ? .red : .secondary)
            }
            Spacer()
            switch a.estado {
            case .pendiente:
                Button { m.quitar(a.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).disabled(m.trabajando)
            case .convirtiendo(let p):
                if p > 0 {
                    ProgressView(value: p).frame(width: 90)
                } else {
                    ProgressView().controlSize(.small)
                }
            case .listo:
                Button { if let s = a.salida { mostrarEnFinder([s]) } } label: {
                    Label("Listo", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.glass)
                .tint(.green)
                .help("Mostrar en el Finder")
            case .error(let e):
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        }
        .padding(.vertical, 4)
    }
}

struct Opciones: View {
    @EnvironmentObject var m: Modelo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                if m.hay.contains(.imagen) || m.archivos.isEmpty {
                    Section("Fotos e imágenes") {
                        Picker("Formato", selection: $m.formato) {
                            ForEach(FormatoImagen.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Picker("Tamaño", selection: $m.maxLado) {
                            Text("Original").tag(0)
                            Text("Grande (3840 px)").tag(3840)
                            Text("Mediano (2048 px)").tag(2048)
                            Text("Pequeño (1280 px)").tag(1280)
                            Text("Para web (800 px)").tag(800)
                        }
                        if m.formato.conCalidad {
                            LabeledContent("Calidad \(Int(m.calidad * 100)) %") {
                                Slider(value: $m.calidad, in: 0.3...1, step: 0.05)
                            }
                        }
                    }
                }
                if m.hay.contains(.video) || m.archivos.isEmpty {
                    Section("Vídeos") {
                        Picker("Qué hacer", selection: $m.modoVideo) {
                            ForEach(ModoVideo.allCases) { Text($0.nombre).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                    }
                }
                if m.hay.contains(.audio) {
                    Section("Audio") {
                        Label("Se convertirá a M4A (AAC), que funciona en todos los dispositivos de Apple.",
                              systemImage: "waveform")
                            .font(.callout)
                    }
                }
                Section("Guardar en") {
                    Picker("Guardar en", selection: Binding(
                        get: { m.carpetaDestino == nil ? 0 : 1 },
                        set: { if $0 == 0 { m.carpetaDestino = nil } else { m.elegirCarpeta() } })) {
                        Text("Junto al original").tag(0)
                        Text(m.carpetaDestino.map { $0.lastPathComponent } ?? "Elegir carpeta…").tag(1)
                    }
                    .labelsHidden()
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            VStack(spacing: 8) {
                Button { m.convertir() } label: {
                    Label(m.trabajando ? "Convirtiendo…" : "Convertir \(m.pendientes) archivo\(m.pendientes == 1 ? "" : "s")",
                          systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(m.pendientes == 0 || m.trabajando)
                .keyboardShortcut(.defaultAction)

                if !m.salidas.isEmpty && !m.trabajando {
                    Button { mostrarEnFinder(m.salidas) } label: {
                        Label("Mostrar resultados", systemImage: "folder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            }
            .padding(14)
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { Modelo.compartido.anadir(urls) }
    }
}

@main
struct TransformaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var modelo = Modelo.compartido

    var body: some Scene {
        Window("Transforma", id: "principal") {
            VistaPrincipal().environmentObject(modelo)
        }
        .defaultSize(width: 940, height: 600)
    }
}
