# PDFBucket

Aplicación de escritorio para macOS para procesar PDFs e imágenes con flujo visual de arrastrar y soltar.

![PDFBucket UI](docs/images/app-overview.png)

## Funciones

- Crear PDF desde imágenes (1 o varias, 1 imagen por página)
- Unir PDFs (y combinación PDF + imágenes)
- Dividir PDF: individuales, rangos, páginas específicas
- Reordenar páginas (miniaturas + drag & drop)
- Rotar páginas: 90/180/270, todas o específicas
- Poner/quitar contraseña
- Quitar páginas en blanco
- Adelgazar PDF (`screen`, `ebook`, `printer`)
- Numerar páginas
- Añadir marca de agua
- Limpiar metadatos
- Firmar PDF:
  - biblioteca de firmas guardadas con previsualización
  - cargar firma nueva con nombre
  - elegir página de firma
  - ajustar posición, tamaño, transparencia, contraste y color

## Requisitos

- macOS 13+
- Xcode 15+ o Swift 5.10+

## Desarrollo local

```bash
cd /Users/rives/Dev/PDFBucket
swift build
swift run PDFBucket
```

## Instalación desde release

1. Descarga `PDFBucket.dmg` desde Releases.
2. Abre el DMG.
3. Arrastra `PDFBucket.app` a `Applications`.
4. Ejecuta la app.

## Build de distribución

```bash
./scripts/release.sh
```

Esto genera:

- `dist/PDFBucket.app`
- `dist/PDFBucket.dmg`
