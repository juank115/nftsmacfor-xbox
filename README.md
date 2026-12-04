# NfsT — NTFS para Mac y USB para Xbox Dev Mode

App de macOS que formatea memorias USB (NTFS, exFAT, FAT32) y las prepara para emuladores en Xbox Dev Mode. Interfaz en español e inglés.

## Descargar

El instalador está en [Releases](https://github.com/juank115/nftsmacfor-xbox/releases): abre el DMG y arrastra NfsT a Aplicaciones.

## Funciones

- **Preparar Xbox:** formatea, crea carpetas, ordena juegos por sistema, añade RetroArch 1.19.1, verifica con SHA-256, limpia y expulsa.
- **Formatear:** con `mkntfs` incluido, NTFS no requiere instalar nada. Si macOS bloquea el acceso al disco, la app continúa en Terminal.
- **Copiar juegos** e **Historial** exportable.

> ⚠️ Formatear **borra todo el disco**. Revisa bien cuál seleccionas.

## Compilar

Requiere macOS 14 o superior y Xcode.

```sh
swift test      # pruebas (no tocan discos reales)
./make-dmg.sh   # genera dist/NfsT.dmg
```

La primera vez, `make-dmg.sh` descarga el código de ntfs-3g (verificando su SHA-256) y compila `mkntfs`.

La app no está notarizada: la primera vez hay que permitirla en Ajustes del Sistema → Privacidad y seguridad.

## Limitaciones

- macOS no escribe NTFS por sí solo. Para copiar archivos a una USB NTFS hacen falta macFUSE y ntfs-3g.
- Sin probar todavía: el flujo completo de un clic con una USB real, la escritura NTFS desde la app y la lectura en la consola.
- Algunos emuladores en Xbox pueden pedir permisos NTFS que la app no configura.

## Componentes de terceros

- `mkntfs` de [ntfs-3g](https://github.com/tuxera/ntfs-3g) (GPLv2). Se compila con `scripts/build-mkntfs.sh` y se distribuye con su licencia dentro de la app.
- RetroArch se descarga del servidor oficial de libretro; no se incluye en este repositorio.

Usa solo juegos y BIOS de tu propiedad. Proyecto no afiliado a Microsoft, Apple ni libretro.

## Licencia

El código de NfsT tiene licencia [MIT](LICENSE). `mkntfs` es un programa aparte con licencia GPLv2.
