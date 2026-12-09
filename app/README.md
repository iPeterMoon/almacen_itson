# Almacenes ITSON — app móvil

App Flutter (Android) del sistema Almacenes ITSON. Solo habla con la API REST del servidor
NestJS (`../servidor`); nunca con Supabase directamente ni guarda claves de Supabase.

## Cómo ejecutarla

```bash
cd app
flutter pub get
flutter run --dart-define=API_URL=http://10.0.2.2:3000/api/v1   # emulador Android -> servidor local
flutter analyze
flutter test
```

`API_URL` puede ir con o sin `/api/v1` ("http://10.0.2.2:3000" también funciona): la app agrega el
prefijo automáticamente. Si da 404, revisa el log del servidor: la ruta debe empezar con
`/api/v1/...`.

## Generar la APK

Contra la API desplegada en Render (base de pruebas):

```bash
cd app
flutter build apk --release --split-per-abi \
  --dart-define=API_URL=https://almacenes-itson-api.onrender.com/api/v1
```

Queda en `build/app/outputs/flutter-apk/`; casi todos los teléfonos usan
`app-arm64-v8a-release.apk` (sin `--split-per-abi` sale una sola `app-release.apk` más grande
que sirve en cualquiera). Se instala aceptando "orígenes desconocidos".

- Sin `--dart-define=API_URL` la ventanilla usa datos simulados.
- El release se firma con la llave de debug: sirve para demos, no para la Play Store.
- En el plan gratuito, Render duerme el servidor tras 15 min sin uso y tarda de 30 a 60 s en
  despertar, más que el tiempo de espera de la app. Antes de usarla, abre
  <https://almacenes-itson-api.onrender.com/api/v1/salud> y espera a que responda.

## Paquetes acordados

`flutter_riverpod` (estado), `go_router` (navegación), `dio` (HTTP),
`flutter_secure_storage` (tokens de sesión), `signature` (captura de firmas), `file_saver`
(guardar en Descargas) y `file_picker` (elegir archivos).

## Estructura (por funcionalidad)

```
lib/
  main.dart            arranque de la app (ProviderScope)
  app.dart             raíz: MaterialApp; aquí irán tema y rutas
  core/                lo compartido por todas las funcionalidades
    config/            URL del servidor (--dart-define=API_URL)
    tema/              colores, tipografía y espaciados del Figma
    red/               cliente dio con token y renovación
    archivos/          elegir y guardar archivos del dispositivo
    errores/           ErrorNegocio a partir de { codigo, mensaje }
    widgets/           botones, campos y tarjetas reutilizables
  features/            una carpeta por funcionalidad
    autenticacion/        inicio de sesión, perfil, rol y campus
    catalogo_inventario/  HU1-5
    ventanilla/           HU6
    prestamos/            HU7-10
    alertas/              notificaciones
    reportes/             etapa futura
      (cada una con)
      datos/           repositorios que llaman a la API y modelos
      presentacion/    pantallas, widgets y controladores
test/                  pruebas
```

Cada carpeta tiene un `README.md` de una línea que explica su propósito (también hace que Git
conserve las carpetas vacías).
