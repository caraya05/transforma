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
    /// Parte del vídeo o del audio que se quiere conservar (nil = entero).
    var recorte: CMTimeRange?
}

/// Qué hacer con los datos escondidos de fotos y vídeos (ubicación, fecha, cámara…).
enum Datos: String, CaseIterable, Identifiable {
    case sinUbicacion, ninguno, todos
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .sinUbicacion: return "Quitar la ubicación"
        case .ninguno: return "Quitar todos los datos"
        case .todos: return "Conservarlo todo"
        }
    }
    var detalle: String {
        switch self {
        case .sinUbicacion: return "Se conservan la fecha y la cámara, pero no dónde se hizo."
        case .ninguno: return "Sin ubicación, fecha, cámara ni ningún otro dato."
        case .todos: return "Incluida la ubicación: cuidado al compartir."
        }
    }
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
    case hevc1080, h264720, tamano, mp4, audio
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .hevc1080: return "Comprimir (1080p, buena calidad)"
        case .h264720: return "Comprimir más (720p, compatible con todo)"
        case .tamano: return "Comprimir hasta un tamaño"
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
    @Published var trabajando = false
    @Published var recortando: UUID?

    // Ajustes: se recuerdan para la próxima vez.
    @Published var formato = FormatoImagen.jpg { didSet { guardarAjustes() } }
    @Published var calidad = 0.85 { didSet { guardarAjustes() } }
    @Published var maxLado = 0 { didSet { guardarAjustes() } }
    @Published var modoVideo = ModoVideo.hevc1080 { didSet { guardarAjustes() } }
    @Published var megas = 25 { didSet { guardarAjustes() } }
    @Published var datos = Datos.sinUbicacion { didSet { guardarAjustes() } }
    @Published var carpetaDestino: URL? { didSet { guardarAjustes() } }
    @Published var widgetActivo = false { didSet { guardarAjustes(); sincronizarBuzon() } }
    @Published var widgetFijo = false { didSet { guardarAjustes(); sincronizarBuzon() } }
    @Published var widgetEncima = false { didSet { guardarAjustes(); sincronizarBuzon() } }

    private func sincronizarBuzon() {
        guard !cargando else { return }
        DispatchQueue.main.async {
            ControladorBuzon.compartido.sincronizar(con: Modelo.compartido)
        }
    }

    private var cargando = false
    private init() { cargarAjustes() }

    private func cargarAjustes() {
        // Al cargar no se guarda: si no, el primer ajuste cargado pisaría los demás con los valores por defecto.
        cargando = true
        defer { cargando = false }
        let d = UserDefaults.standard
        if let v = d.string(forKey: "formato").flatMap(FormatoImagen.init(rawValue:)) { formato = v }
        if d.object(forKey: "calidad") != nil { calidad = min(max(d.double(forKey: "calidad"), 0.3), 1) }
        if d.object(forKey: "maxLado") != nil { maxLado = d.integer(forKey: "maxLado") }
        if let v = d.string(forKey: "modoVideo").flatMap(ModoVideo.init(rawValue:)) { modoVideo = v }
        if d.object(forKey: "megas") != nil, d.integer(forKey: "megas") > 0 { megas = d.integer(forKey: "megas") }
        if let v = d.string(forKey: "datos").flatMap(Datos.init(rawValue:)) { datos = v }
        if let ruta = d.string(forKey: "carpetaDestino") {
            var dir: ObjCBool = false
            if FileManager.default.fileExists(atPath: ruta, isDirectory: &dir), dir.boolValue {
                carpetaDestino = URL(fileURLWithPath: ruta, isDirectory: true)
            }
        }
        widgetActivo = d.bool(forKey: "widgetActivo")
        widgetFijo = d.bool(forKey: "widgetFijo")
        widgetEncima = d.bool(forKey: "widgetEncima")
    }

    private func guardarAjustes() {
        guard !cargando else { return }
        let d = UserDefaults.standard
        d.set(formato.rawValue, forKey: "formato")
        d.set(calidad, forKey: "calidad")
        d.set(maxLado, forKey: "maxLado")
        d.set(modoVideo.rawValue, forKey: "modoVideo")
        d.set(megas, forKey: "megas")
        d.set(datos.rawValue, forKey: "datos")
        d.set(carpetaDestino?.path, forKey: "carpetaDestino")
        d.set(widgetActivo, forKey: "widgetActivo")
        d.set(widgetFijo, forKey: "widgetFijo")
        d.set(widgetEncima, forKey: "widgetEncima")
    }

    func fijarRecorte(_ id: UUID, _ rango: CMTimeRange?) {
        guard let i = archivos.firstIndex(where: { $0.id == id }) else { return }
        archivos[i].recorte = rango
        archivos[i].estado = .pendiente
        archivos[i].salida = nil
        archivos[i].tamanoSalida = nil
    }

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
                        let (f, c, l, d) = (formato, calidad, maxLado, datos)
                        try await Task.detached(priority: .userInitiated) {
                            try Modelo.convertirImagen(a.url, a: salida, formato: f, calidad: c, maxLado: l, datos: d)
                        }.value
                    case .video:
                        let audio = modoVideo == .audio
                        let sufijo = audio ? " (audio)" : modoVideo == .mp4 ? (a.recorte == nil ? "" : " (recortado)") : " (comprimido)"
                        salida = destino(para: a, ext: audio ? "m4a" : "mp4", sufijo: sufijo)
                        let avance: @Sendable (Double) -> Void = { p in
                            Task { @MainActor in
                                let m = Modelo.compartido
                                if let j = m.archivos.firstIndex(where: { $0.id == a.id }) { m.archivos[j].estado = .convirtiendo(p) }
                            }
                        }
                        if modoVideo == .tamano {
                            let limite = Int64(megas) * 1_000_000
                            if a.recorte == nil, a.tamano <= limite {
                                throw Fallo("Ya ocupa menos de \(megas) MB: no hace falta comprimirlo")
                            }
                            try await Modelo.comprimirATamano(a.url, a: salida, bytes: limite, recorte: a.recorte,
                                                              datos: datos, progreso: avance)
                        } else {
                            try await Modelo.exportar(a.url, a: salida, modo: modoVideo, recorte: a.recorte,
                                                      datos: datos, progreso: avance)
                        }
                    case .audio:
                        salida = destino(para: a, ext: "m4a", sufijo: a.recorte == nil ? "" : " (recortado)")
                        try await Modelo.exportar(a.url, a: salida, modo: .audio, recorte: a.recorte, datos: datos) { _ in }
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
                                            calidad: Double, maxLado: Int, datos: Datos) throws {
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
        var props: [CFString: Any] = [:]
        if datos != .ninguno, var meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            if datos == .sinUbicacion {
                meta.removeValue(forKey: kCGImagePropertyGPSDictionary)
                if var iptc = meta[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                    for k in [kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
                              kCGImagePropertyIPTCCountryPrimaryLocationName, kCGImagePropertyIPTCCountryPrimaryLocationCode] {
                        iptc.removeValue(forKey: k)
                    }
                    meta[kCGImagePropertyIPTCDictionary] = iptc
                }
            }
            // La imagen ya está girada y quizá reducida: la orientación y las medidas viejas ya no valen.
            meta[kCGImagePropertyOrientation] = 1
            if var tiff = meta[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                meta[kCGImagePropertyTIFFDictionary] = tiff
            }
            if var exif = meta[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = img.width
                exif[kCGImagePropertyExifPixelYDimension] = img.height
                meta[kCGImagePropertyExifDictionary] = exif
            }
            for k in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth,
                      kCGImagePropertyHasAlpha, kCGImagePropertyColorModel, kCGImagePropertyProfileName,
                      kCGImagePropertyPNGDictionary, kCGImagePropertyGIFDictionary, kCGImagePropertyHEICSDictionary] {
                meta.removeValue(forKey: k)
            }
            props = meta
        }
        props[kCGImageDestinationLossyCompressionQuality] = calidad
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Fallo("No se pudo guardar la imagen") }
    }

    // MARK: Vídeo y audio (AVFoundation)

    nonisolated static func exportar(_ url: URL, a destino: URL, modo: ModoVideo, recorte: CMTimeRange?, datos: Datos,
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
        case .mp4:
            // Si el vídeo ya va en un formato que cabe en MP4, se copia tal cual: sin volver a comprimir.
            let directo = await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough,
                                                                     with: asset, outputFileType: .mp4)
            preset = directo ? AVAssetExportPresetPassthrough : AVAssetExportPresetHighestQuality
            tipo = .mp4
        case .audio: preset = AVAssetExportPresetAppleM4A; tipo = .m4a
        case .tamano: throw Fallo("Modo no válido aquí")
        }
        guard let s = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw Fallo("Este archivo no se puede convertir así")
        }
        s.shouldOptimizeForNetworkUse = true
        if let recorte { s.timeRange = recorte }
        s.metadata = try await metadatos(de: asset, datos: datos)
        let vigilante = Task {
            for await estado in s.states(updateInterval: 0.25) {
                if case .exporting(let p) = estado { progreso(p.fractionCompleted) }
            }
        }
        defer { vigilante.cancel() }
        try await s.export(to: destino, as: tipo)
    }

    /// Los datos del vídeo que se copian al resultado, según lo elegido.
    nonisolated static func metadatos(de asset: AVAsset, datos: Datos) async throws -> [AVMetadataItem] {
        if datos == .ninguno { return [] }
        let todos = (try? await asset.load(.metadata)) ?? []
        if datos == .todos { return todos }
        return todos.filter { item in
            let id = (item.identifier?.rawValue ?? "").lowercased()
            let clave = ((item.key as? String) ?? "").lowercased()
            return !id.contains("location") && !clave.contains("location") && !id.contains("©xyz") && !clave.contains("©xyz")
        }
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
        .sheet(isPresented: Binding(get: { m.recortando != nil }, set: { if !$0 { m.recortando = nil } })) {
            if let id = m.recortando, let a = m.archivos.first(where: { $0.id == id }) {
                HojaRecorte(archivo: a).environmentObject(m)
            }
        }
        .toolbar {
            Button { m.elegirArchivos() } label: { Label("Añadir archivos", systemImage: "plus") }
            Button { m.widgetActivo.toggle() } label: {
                Label(m.widgetActivo ? "Ocultar buzón" : "Buzón en escritorio",
                      systemImage: m.widgetActivo ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
            }
            .help("Muestra un pequeño buzón flotante en el escritorio para convertir arrastrando archivos.")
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
                    if let r = a.recorte {
                        Text("·")
                        Label("\(tiempoTexto(r.start)) – \(tiempoTexto(r.end))", systemImage: "scissors")
                            .labelStyle(.titleAndIcon)
                    }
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
                if a.clase == .video || a.clase == .audio {
                    Button { m.recortando = a.id } label: { Image(systemName: "scissors") }
                        .buttonStyle(.borderless)
                        .help(a.recorte == nil ? "Recortar: quedarse solo con una parte" : "Cambiar el recorte")
                        .disabled(m.trabajando)
                    if a.recorte != nil {
                        Button { m.fijarRecorte(a.id, nil) } label: { Image(systemName: "arrow.uturn.backward.circle") }
                            .buttonStyle(.borderless)
                            .help("Quitar el recorte")
                            .disabled(m.trabajando)
                    }
                }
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
                        if m.modoVideo == .tamano {
                            Picker("Que ocupe menos de", selection: $m.megas) {
                                Text("8 MB").tag(8)
                                Text("16 MB (WhatsApp)").tag(16)
                                Text("25 MB (correo)").tag(25)
                                Text("50 MB").tag(50)
                                Text("100 MB").tag(100)
                                Text("500 MB").tag(500)
                            }
                        }
                        Label("Para quedarte solo con una parte, pulsa la tijera de cada vídeo.", systemImage: "scissors")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if m.hay.contains(.audio) {
                    Section("Audio") {
                        Label("Se convertirá a M4A (AAC), que funciona en todos los dispositivos de Apple.",
                              systemImage: "waveform")
                            .font(.callout)
                    }
                }
                if m.hay.contains(.imagen) || m.hay.contains(.video) || m.archivos.isEmpty {
                    Section("Ubicación y otros datos") {
                        Picker("Datos", selection: $m.datos) {
                            ForEach(Datos.allCases) { Text($0.nombre).tag($0) }
                        }
                        .labelsHidden()
                        Text(m.datos.detalle).font(.caption).foregroundStyle(.secondary)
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
    private let servicio = Servicio()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // «Convertir con Transforma» en el menú del clic derecho del Finder (Servicios).
        NSApp.servicesProvider = servicio
        NSUpdateDynamicServices()
        DispatchQueue.main.async {
            ControladorBuzon.compartido.sincronizar(con: Modelo.compartido)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { !Modelo.compartido.widgetActivo }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { Modelo.compartido.anadir(urls) }
    }
}

/// Recibe los archivos elegidos en el Finder con clic derecho › Servicios › Convertir con Transforma.
final class Servicio: NSObject {
    @objc func convertirArchivos(_ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        MainActor.assumeIsolated {
            Modelo.compartido.anadir(urls)
            NSApp.activate()
        }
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
        .commands { ComandosAcercaDe() }
    }
}
