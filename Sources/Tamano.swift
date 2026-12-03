import AVFoundation
import CoreMedia
import VideoToolbox

// MARK: - Comprimir un vídeo hasta un tamaño concreto

extension Modelo {
    /// Vuelve a comprimir el vídeo (H.264 + AAC, compatible con todo) calculando la calidad justa
    /// para que el archivo ocupe menos de `bytes`. Si se pasa, lo intenta otra vez con menos calidad.
    nonisolated static func comprimirATamano(_ url: URL, a destino: URL, bytes: Int64, recorte: CMTimeRange?,
                                             datos: Datos, progreso: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw Fallo("Este archivo no tiene imagen de vídeo")
        }
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let duracion = try await asset.load(.duration)
        let rango = recorte ?? CMTimeRange(start: .zero, duration: duracion)
        let segundos = max(rango.duration.seconds, 0.1)
        let meta = try await metadatos(de: asset, datos: datos)

        // Bits por segundo que caben (con un margen para el contenedor).
        let total = Double(bytes) * 8 * 0.93 / segundos
        let bitsAudio = audio == nil ? 0 : (total > 1_000_000 ? 128_000 : 64_000)
        var bitsVideo = min(total - Double(bitsAudio), 12_000_000)
        let mb = bytes / 1_000_000
        guard bitsVideo >= 120_000 else {
            throw Fallo("Demasiado largo para caber en \(mb) MB: recórtalo o elige un tamaño mayor")
        }

        for intento in 0..<3 {
            try? FileManager.default.removeItem(at: destino)
            try await transcodificar(asset, video: video, audio: audio, rango: rango, a: destino,
                                     bitsVideo: Int(bitsVideo), bitsAudio: bitsAudio, metadatos: meta) { p in
                progreso(min(0.99, (Double(intento) + p) / Double(intento + 1)))
            }
            let ocupa = tamanoReal(destino)
            if ocupa <= bytes { return }
            bitsVideo *= 0.9 * Double(bytes) / Double(max(ocupa, 1))
            if bitsVideo < 120_000 { break }
        }
        try? FileManager.default.removeItem(at: destino)
        throw Fallo("No se pudo dejar en menos de \(mb) MB: recórtalo o elige un tamaño mayor")
    }

    nonisolated private static func tamanoReal(_ url: URL) -> Int64 {
        // Sin caché: URL.resourceValues guardaría el tamaño del intento anterior.
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    nonisolated private static func transcodificar(_ asset: AVAsset, video: AVAssetTrack, audio: AVAssetTrack?,
                                                   rango: CMTimeRange, a destino: URL, bitsVideo: Int, bitsAudio: Int,
                                                   metadatos: [AVMetadataItem],
                                                   progreso: @escaping @Sendable (Double) -> Void) async throws {
        let (natural, giro, fps) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate)

        // Resolución según los bits disponibles: con pocos bits, mejor menos píxeles y nítidos.
        let ladoMax: CGFloat = bitsVideo > 4_000_000 ? 1920 : bitsVideo > 1_800_000 ? 1280 : bitsVideo > 700_000 ? 854 : 640
        let w0 = abs(natural.width), h0 = abs(natural.height)
        let escala = min(1, ladoMax / max(w0, h0, 1))
        let ancho = max(2, Int((w0 * escala / 2).rounded()) * 2)
        let alto = max(2, Int((h0 * escala / 2).rounded()) * 2)

        let lector = try AVAssetReader(asset: asset)
        lector.timeRange = rango
        let salidaV = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        salidaV.alwaysCopiesSampleData = false
        lector.add(salidaV)

        let escritor = try AVAssetWriter(outputURL: destino, fileType: .mp4)
        escritor.shouldOptimizeForNetworkUse = true
        escritor.metadata = metadatos
        var compresion: [String: Any] = [
            AVVideoAverageBitRateKey: bitsVideo,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            // Tope estricto por segundo: sin él, con mucho detalle el codificador se pasa de la media.
            kVTCompressionPropertyKey_DataRateLimits as String: [bitsVideo / 8, 1] as [Int],
        ]
        if fps > 0 {
            compresion[AVVideoExpectedSourceFrameRateKey] = Int(fps.rounded())
            compresion[AVVideoMaxKeyFrameIntervalKey] = Int((fps * 2).rounded())
        }
        let entradaV = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: ancho,
            AVVideoHeightKey: alto,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: compresion,
        ])
        entradaV.transform = giro
        entradaV.expectsMediaDataInRealTime = false
        escritor.add(entradaV)

        var pares: [(AVAssetReaderOutput, AVAssetWriterInput, Bool)] = [(salidaV, entradaV, true)]
        if let audio {
            var canales = 2
            if let f = try await audio.load(.formatDescriptions).first,
               let d = CMAudioFormatDescriptionGetStreamBasicDescription(f) {
                canales = min(max(Int(d.pointee.mChannelsPerFrame), 1), 2)
            }
            let salidaA = AVAssetReaderTrackOutput(track: audio, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVNumberOfChannelsKey: canales,
                AVSampleRateKey: 44_100,
            ])
            lector.add(salidaA)
            let entradaA = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: canales,
                AVSampleRateKey: 44_100,
                AVEncoderBitRateKey: min(bitsAudio, canales == 1 ? 96_000 : 160_000),
            ])
            entradaA.expectsMediaDataInRealTime = false
            escritor.add(entradaA)
            pares.append((salidaA, entradaA, false))
        }

        guard lector.startReading() else { throw lector.error ?? Fallo("No se pudo leer el vídeo") }
        guard escritor.startWriting() else { throw escritor.error ?? Fallo("No se pudo crear el vídeo") }
        escritor.startSession(atSourceTime: rango.start)

        let inicio = rango.start.seconds, largo = max(rango.duration.seconds, 0.1)
        await withCheckedContinuation { (fin: CheckedContinuation<Void, Never>) in
            let grupo = DispatchGroup()
            for (i, (salida, entrada, esVideo)) in pares.enumerated() {
                grupo.enter()
                let cola = DispatchQueue(label: "transforma.pista.\(i)")
                let paso = Bomba(salida: salida, entrada: entrada)
                entrada.requestMediaDataWhenReady(on: cola) {
                    while paso.entrada.isReadyForMoreMediaData {
                        guard let muestra = paso.salida.copyNextSampleBuffer() else {
                            paso.terminar { grupo.leave() }
                            return
                        }
                        if esVideo {
                            let t = CMSampleBufferGetPresentationTimeStamp(muestra).seconds
                            progreso(min(1, max(0, (t - inicio) / largo)))
                        }
                        if !paso.entrada.append(muestra) {
                            paso.terminar { grupo.leave() }
                            return
                        }
                    }
                }
            }
            grupo.notify(queue: .global()) { fin.resume() }
        }

        if lector.status == .failed {
            escritor.cancelWriting()
            throw lector.error ?? Fallo("No se pudo leer el vídeo")
        }
        await escritor.finishWriting()
        if escritor.status != .completed {
            throw escritor.error ?? Fallo("No se pudo crear el vídeo")
        }
    }
}

/// Lleva las muestras de una pista del lector al escritor (y avisa una sola vez al terminar).
private final class Bomba: @unchecked Sendable {
    let salida: AVAssetReaderOutput
    let entrada: AVAssetWriterInput
    private var hecho = false
    init(salida: AVAssetReaderOutput, entrada: AVAssetWriterInput) {
        self.salida = salida
        self.entrada = entrada
    }
    func terminar(_ aviso: () -> Void) {
        guard !hecho else { return }
        hecho = true
        entrada.markAsFinished()
        aviso()
    }
}
