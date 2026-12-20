# TikTok Contador

App de macOS para seguir vídeos y perfiles públicos de TikTok. Permite consultar estadísticas de vídeos (reproducciones, me gusta, comentarios y compartidos) y perfiles (seguidores, siguiendo, me gusta acumulados y vídeos publicados), con historial de seguidores y actualizaciones cada 15, 30 o 60 minutos.

## Capturas

![Panel con los contadores del primer vídeo seguido y el perfil difuminado](docs/capturas/seguimiento-1.png)

![Panel de seguimiento de otro vídeo con el perfil difuminado](docs/capturas/seguimiento-2.png)

![Icono de TikTok Contador en macOS](docs/capturas/icono.png)

## Instalación

Necesitas macOS 14 o posterior y las herramientas de línea de comandos de Xcode. Si aún no las tienes, ejecuta `xcode-select --install`.

1. Descarga [tiktok-cli 0.2.1](https://github.com/tamnd/tiktok-cli/releases/tag/v0.2.1). Elige el archivo `darwin_arm64` para Apple Silicon o `darwin_amd64` para Intel y descomprímelo.
2. Desde la carpeta que contiene el ejecutable `tt`, cópialo a la ubicación que usa la app.

   ```bash
   mkdir -p "$HOME/Library/Application Support/TikTok Contador"
   install -m 755 tt "$HOME/Library/Application Support/TikTok Contador/tt"
   ```

3. Descarga o clona este repositorio. Desde su carpeta, compila y abre la app.

   ```bash
   ./build.sh
   open "dist/TikTok Contador.app"
   ```

## Uso

La app ofrece dos modalidades: «Seguir vídeos», para consultar reproducciones, me gusta, comentarios y compartidos; y «Seguir perfiles», para consultar seguidores, siguiendo, me gusta acumulados y vídeos publicados. Puedes añadir vídeos mediante su enlace y perfiles mediante su usuario o enlace. El seguimiento automático admite intervalos de 15, 30 o 60 minutos mientras la app esté abierta. En perfiles se conserva un historial de lecturas para observar la evolución de seguidores.

La lista y el último recuento disponible se guardan en tu Mac. Si TikTok limita una consulta o el vídeo deja de estar disponible, la app conserva la última lectura y muestra el error. La consulta depende de [tiktok-cli](https://github.com/tamnd/tiktok-cli), un proyecto independiente.
