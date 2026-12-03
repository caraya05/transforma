import SwiftUI
import AVKit

/// Elegir el principio y el final de un vídeo o audio, con vista previa (el recortador de QuickTime).
struct HojaRecorte: View {
    let archivo: Archivo
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Text("Recortar «\(archivo.url.lastPathComponent)»")
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            VistaRecorte(url: archivo.url, inicial: archivo.recorte) { rango in
                if let rango { m.fijarRecorte(archivo.id, rango.isValid ? rango : nil) }
                dismiss()
            }
            .frame(width: 680, height: archivo.clase == .audio ? 120 : 390)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack {
                Text("Arrastra los bordes amarillos hasta el principio y el final que quieres, y pulsa «Acortar».")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.glass)
            }
        }
        .padding(20)
    }
}

struct VistaRecorte: NSViewRepresentable {
    let url: URL
    let inicial: CMTimeRange?
    /// nil si se cancela.
    let listo: (CMTimeRange?) -> Void

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .inline
        v.showsFullScreenToggleButton = false
        let item = AVPlayerItem(url: url)
        if let r = inicial {
            item.reversePlaybackEndTime = r.start
            item.forwardPlaybackEndTime = r.end
        }
        v.player = AVPlayer(playerItem: item)
        empezar(v, intentos: 40)
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) {
        v.player?.pause()
        v.player = nil
    }

    /// El recortador solo se puede abrir cuando el vídeo ya está cargado y la vista está en pantalla.
    private func empezar(_ v: AVPlayerView, intentos: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard v.window != nil, v.canBeginTrimming else {
                if intentos > 0 { empezar(v, intentos: intentos - 1) }
                return
            }
            v.beginTrimming { resultado in
                guard resultado == .okButton, let item = v.player?.currentItem else { listo(nil); return }
                let total = item.duration
                let ini = item.reversePlaybackEndTime.isNumeric ? item.reversePlaybackEndTime : .zero
                let fin = item.forwardPlaybackEndTime.isNumeric ? item.forwardPlaybackEndTime : total
                let rango = CMTimeRange(start: ini, end: fin)
                // Si se deja entero, no hay recorte.
                let entero = ini.seconds < 0.05 && (!total.isNumeric || abs(fin.seconds - total.seconds) < 0.05)
                listo(entero || rango.duration.seconds <= 0 ? CMTimeRange.invalid : rango)
            }
        }
    }
}

/// «1:05», o «1:02:05» si dura más de una hora.
func tiempoTexto(_ t: CMTime) -> String {
    let s = max(0, Int(t.seconds.isFinite ? t.seconds.rounded() : 0))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
