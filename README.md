# FlowStock

[![Android debug APK](https://github.com/sunoldev/Control-Inventario/actions/workflows/android-apk.yml/badge.svg)](https://github.com/sunoldev/Control-Inventario/actions/workflows/android-apk.yml)
[![iOS quality and build](https://github.com/sunoldev/Control-Inventario/actions/workflows/ios-build.yml/badge.svg)](https://github.com/sunoldev/Control-Inventario/actions/workflows/ios-build.yml)

**FlowStock** es una aplicación móvil desarrollada con Flutter para gestionar el inventario y las operaciones diarias de una cafetería o pequeño negocio.

## Funcionalidades

- Catálogo de productos con costo, precio de venta y existencias.
- Niveles mínimos y alertas de inventario bajo.
- Registro e historial de entradas de mercancía.
- Cierre diario mediante conteo físico.
- Reportes de ventas, unidades y ganancias.
- Exportación y restauración de copias de seguridad JSON.
- Almacenamiento local con SQLite; no requiere internet.

## Tecnologías

Flutter · Dart · SQLite · GitHub Actions

## Requisitos

- Flutter estable.
- Android Studio y Android SDK para compilar Android.
- Xcode en macOS para compilar iOS.

## Instalación

```bash
git clone https://github.com/sunoldev/Control-Inventario.git
cd Control-Inventario
flutter pub get
```

## Validar y ejecutar

```bash
flutter analyze
flutter test
flutter run
```

## Datos y migraciones

La base local se almacena como `cafeteria.db`. El esquema utiliza migraciones versionadas para conservar los datos al actualizar. Los productos eliminados se archivan para preservar su historial.

## Distribución

Antes de distribuir Android, configura el identificador de aplicación y la firma de producción. El flujo actual de iOS genera un IPA sin firmar; la firma final requiere una cuenta y certificados Apple válidos.

Proyecto desarrollado bajo **SunolDev**.