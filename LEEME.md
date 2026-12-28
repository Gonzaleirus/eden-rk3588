# Eden propio para Orange Pi 5 (RK3588)

- `version.conf`: version de Eden, perfil PGO, compilador y opciones de CPU. Para actualizar, se cambia solo esto.
- `patches/`: parches propios, separados del codigo oficial; `patches/series` fija el orden. Hoy vacio.
- `scripts/compilar.sh base|lto`: baja el codigo oficial limpio, aplica los parches, compila y empaqueta.
- `.github/workflows/compilar.yml`: lo ejecuta en una maquina ARM64 (se lanza a mano).

Diferencias con la receta oficial: Debian trixie (misma glibc 2.41 que ROCKNIX) en lugar de Arch,
FFmpeg y SDL2 del sistema y `-mcpu=cortex-a76`. La variante `base` va sin LTO; `lto`, con LTO.

## Licencia y origen
Compilacion **no oficial**, sin relacion con el proyecto Eden. Eden es GPL-3.0-or-later; el codigo
fuente es el de la etiqueta indicada en `version.conf` (https://github.com/eden-emulator/mirror),
mas los parches de `patches/`. Los archivos de este repositorio se publican bajo la misma licencia
(`LICENSE.txt`). Este repositorio no incluye codigo de terceros, claves, firmware ni juegos.
