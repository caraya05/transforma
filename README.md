<p align="center">
  <img src="docs/icono.png" width="128" alt="Icono de Transforma">
</p>

<h1 align="center">Transforma</h1>

<p align="center">
  <b>Convierte fotos, vídeos y audio arrastrando y soltando.</b><br>
  Sin subir nada a internet, sin anuncios, sin límites.
</p>

<p align="center">
  <a href="https://github.com/caraya05/transforma/releases/latest/download/Transforma.zip"><b>⬇︎ Descargar Transforma para Mac</b></a>
  · macOS 26 o posterior · Apple silicon e Intel · Gratis y de código abierto
</p>

---

## Qué hace

Arrastra archivos (o una carpeta entera) a la ventana, elige qué quieres y pulsa **Convertir**.

**Fotos e imágenes** (HEIC, PNG, JPG, WebP, TIFF, GIF…)
- Convertir a **JPG, PNG, HEIC o TIFF**. Ideal para pasar las fotos HEIC del iPhone a JPG.
- Cambiar el tamaño: original, 3840, 2048, 1280 u 800 px (lado mayor).
- Elegir la calidad. Respeta la orientación de la foto; en JPG, la transparencia se rellena de blanco.

**Vídeos** (MOV, MP4, M4V…)
- **Comprimir** en 1080p (HEVC, buena calidad) o **comprimir más** en 720p (H.264, compatible con todo).
- **Convertir a MP4** sin perder calidad.
- **Extraer solo el audio** (M4A).

**Audio** (MP3, WAV, AIFF…)
- Convertir a **M4A (AAC)**.

Además: barra de progreso por archivo, tamaño antes y después, y el resultado se guarda **junto al original** (sin sobrescribirlo nunca) o en la carpeta que elijas.

Alternativa gratuita a Permute y a las webs de conversión.

## Instalación

1. [Descarga **Transforma.zip**](https://github.com/caraya05/transforma/releases/latest/download/Transforma.zip) y ábrelo.
2. Arrastra **Transforma** a **Aplicaciones**.
3. **La primera vez**, macOS dirá que no puede comprobar la app (no está firmada con una cuenta de pago de Apple). Ve a **Ajustes del Sistema › Privacidad y seguridad** y pulsa **«Abrir igualmente»**. O en el Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Transforma.app
   ```

## Privacidad

Todo se convierte **en tu Mac**, con las herramientas del propio sistema (ImageIO y AVFoundation). Nada se sube a internet. Sin cuentas ni estadísticas.

## Compilar desde el código

```bash
xcode-select --install
git clone https://github.com/caraya05/transforma.git
cd transforma
./compilar.sh
open build/Transforma.app
```

## Más apps de la misma familia

| | |
|---|---|
| [**Faro**](https://github.com/caraya05/faro) | Recordatorios a pantalla completa que no se te escapan. |
| [**Barrido**](https://github.com/caraya05/barrido) | Desinstala apps del todo, con los archivos que dejan escondidos. |
| [**Folio**](https://github.com/caraya05/folio) | Une, ordena, firma y comprime PDFs. |
| [**Burbuja**](https://github.com/caraya05/burbuja) | Graba tu pantalla con tu cámara en una burbuja. |

## Licencia

[MIT](LICENSE).

---

<details>
<summary><b>English</b></summary>

**Transforma** is a drag-and-drop converter for Mac: images to JPG/PNG/HEIC/TIFF with resizing and quality control; videos compressed to 1080p HEVC or 720p H.264, converted to MP4, or audio extracted to M4A; audio to M4A. Everything runs locally with ImageIO and AVFoundation — nothing is uploaded. macOS 26+, universal. [Download](https://github.com/caraya05/transforma/releases/latest/download/Transforma.zip). MIT license.

</details>
