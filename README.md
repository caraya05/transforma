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

<p align="center">
  <a href="https://github.com/caraya05/transforma/releases/latest"><img src="https://img.shields.io/github/v/release/caraya05/transforma?label=versi%C3%B3n&color=orange" alt="Versión"></a>
  <a href="https://github.com/caraya05/transforma/releases"><img src="https://img.shields.io/github/downloads/caraya05/transforma/total?label=descargas" alt="Descargas"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple" alt="macOS 26 o posterior">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencia-MIT-blue" alt="Licencia MIT"></a>
</p>

<p align="center">
  <img src="docs/ventana.png" width="820" alt="Transforma con fotos, audio y un vídeo listos para convertir, con la tijera para recortar">
</p>

---

## Qué hace

Arrastra archivos (o una carpeta entera) a la ventana, elige qué quieres y pulsa **Convertir**.

**Fotos e imágenes** (HEIC, PNG, JPG, WebP, TIFF, GIF…)
- Convertir a **JPG, PNG, HEIC o TIFF**. Ideal para pasar las fotos HEIC del iPhone a JPG.
- Cambiar el tamaño: original, 3840, 2048, 1280 u 800 px (lado mayor).
- Elegir la calidad. Respeta la orientación de la foto; en JPG, la transparencia se rellena de blanco.
- **Quitar la ubicación** al convertir (para compartir fotos sin que se sepa dónde se hicieron), conservando la fecha y la cámara. También puedes quitar todos los datos o conservarlo todo.

**Vídeos** (MOV, MP4, M4V…)
- **Comprimir** en 1080p (HEVC, buena calidad) o **comprimir más** en 720p (H.264, compatible con todo).
- **Comprimir hasta un tamaño**: elige «menos de 16 MB» para WhatsApp, «menos de 25 MB» para el correo… y Transforma calcula la calidad justa para que quepa.
- **Recortar**: pulsa la tijera de un vídeo o audio y quédate solo con la parte que quieras, con vista previa.
- **Convertir a MP4** sin perder calidad (si el vídeo ya es compatible, se copia tal cual, sin volver a comprimir).
- La ubicación se quita también de los vídeos (como en las fotos).
- **Extraer solo el audio** (M4A).

**Audio** (MP3, WAV, AIFF…)
- Convertir a **M4A (AAC)**.

Además: barra de progreso por archivo, tamaño antes y después, y el resultado se guarda **junto al original** (sin sobrescribirlo nunca) o en la carpeta que elijas. **Recuerda tus ajustes** para la próxima vez.

**Desde el Finder**: haz clic derecho sobre fotos, vídeos o audios › **Servicios › Convertir con Transforma** (o **Abrir con › Transforma**) y se añaden a la lista sin buscarlos.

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

## Preguntas frecuentes

- **¿Por qué macOS dice que no puede comprobar la app?** Porque no está firmada con una cuenta de desarrollador de pago de Apple (cuesta 99 $ al año). El código está aquí, a la vista. Ábrela una vez con «Abrir igualmente» (ver arriba) y no vuelve a preguntar.
- **¿Cómo la actualizo?** Descarga la versión nueva y reemplaza la app en **Aplicaciones**. Tus datos y ajustes se conservan.
- **¿Cómo la desinstalo?** Arrástrala a la Papelera, o usa [Barrido](https://github.com/caraya05/barrido) para quitarla junto con sus ajustes.
- **¿Pierdo calidad?** En fotos eliges la calidad tú. «Convertir a MP4» usa la máxima calidad; las opciones de comprimir sí reducen calidad a cambio de pesar mucho menos.
- **¿Se borra el original?** Nunca. El resultado se guarda aparte, con otro nombre si ya existe uno igual.

## Compilar desde el código

```bash
xcode-select --install
git clone https://github.com/caraya05/transforma.git
cd transforma
./compilar.sh
open build/Transforma.app
```

Al subir cambios a `main`, GitHub compila la app y, si la versión de `Info.plist` es nueva, publica esa versión con el `.zip` listo para descargar ([`publicar.yml`](.github/workflows/publicar.yml)). Si activas el hook con `git config core.hooksPath .githooks`, cada `git push` además la compila e instala en `/Applications`.

## Más apps de la misma familia

Todas gratis, de código abierto y sin enviar nada a internet.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/caraya05/faro/main/docs/icono.png" width="40" alt=""> | [**Faro**](https://github.com/caraya05/faro) | Avisos a pantalla completa que no se te escapan. |
| <img src="https://raw.githubusercontent.com/caraya05/barrido/main/docs/icono.png" width="40" alt=""> | [**Barrido**](https://github.com/caraya05/barrido) | Desinstala apps del todo, con los archivos que dejan escondidos. |
| <img src="https://raw.githubusercontent.com/caraya05/folio/main/docs/icono.png" width="40" alt=""> | [**Folio**](https://github.com/caraya05/folio) | Une, ordena, firma y comprime PDFs. |
| <img src="https://raw.githubusercontent.com/caraya05/burbuja/main/docs/icono.png" width="40" alt=""> | [**Burbuja**](https://github.com/caraya05/burbuja) | Graba tu pantalla con tu cámara en una burbuja. |
| <img src="https://raw.githubusercontent.com/caraya05/pulso/main/docs/icono.png" width="40" alt=""> | [**Pulso**](https://github.com/caraya05/pulso) | CPU, memoria y red en la barra de menús, y qué app frena tu Mac. |

## Desarrollador

<table>
  <tr>
    <td><img src="docs/desarrollador.png" width="72" alt="caraya05"></td>
    <td>
      <b>Creado por <a href="https://github.com/caraya05">caraya05</a></b><br>
      Apps nativas para Mac, gratuitas, de código abierto y sin rastreo.
    </td>
  </tr>
</table>

## Licencia

[MIT](LICENSE).

---

<details>
<summary><b>English</b></summary>

**Transforma** is a drag-and-drop converter for Mac: images to JPG/PNG/HEIC/TIFF with resizing, quality control and location removal; videos compressed to 1080p HEVC, 720p H.264 or to a target size (e.g. under 16 MB), trimmed with a preview, converted to MP4, or audio extracted to M4A; audio to M4A. Remembers your settings and adds a Finder service (right-click › Services › Convertir con Transforma). Everything runs locally with ImageIO and AVFoundation — nothing is uploaded. macOS 26+, universal. [Download](https://github.com/caraya05/transforma/releases/latest/download/Transforma.zip). MIT license.

</details>
