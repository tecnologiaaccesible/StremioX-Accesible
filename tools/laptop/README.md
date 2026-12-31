# Guardar en el portátil (tvOS)

El botón envía el enlace temporal del vídeo al receptor. Usa solo archivos que puedas guardar. El portátil solicita el archivo entero desde el principio. La reproducción y la copia pueden consumir dos conexiones. El proveedor puede limitar sesiones, geolocalización o vigencia del enlace.

## Windows

1. Instala Python 3.11 o posterior con el lanzador py. Guarda receiver.py en una carpeta del usuario. Desde esa carpeta ejecuta en PowerShell:

    py -3 .\receiver.py

2. Mantén la consola abierta mientras se guarda. Sin permisos de administrador, el receptor solo escucha en 127.0.0.1:18763. Los vídeos van a C:\Multimedia\Grabaciones. Puedes definir STREMIOX_OUTPUT antes del arranque. La clave aleatoria de 32 caracteres está en %LOCALAPPDATA%\StremioXReceiver\token.txt. No la publiques. Para renovarla, detén el proceso, retira ese archivo y vuelve a arrancar.
3. En Caddy, dentro del sitio HTTPS local que ya tiene certificado válido, añade las siguientes directivas antes de la ruta general. Sustituye 192.0.2.10 por la IP reservada del Apple TV. Si el sitio usa bloques handle o route, integra las reglas antes de la ruta por defecto para que esta nunca reciba la clave. No habilites registro de cuerpos ni de Authorization. No expongas el receptor por túnel ni abras un puerto en el router.

```caddyfile
@saveTV {
    path /sx-save /sx-save/*
    remote_ip 192.0.2.10
}
handle @saveTV {
    reverse_proxy 127.0.0.1:18763
}
@saveOthers path /sx-save /sx-save/*
handle @saveOthers {
    respond 403
}
```

4. Haz copia del Caddyfile, valida y recarga Caddy. Verifica que desde otro dispositivo /sx-save responde 403 y que el servicio multimedia habitual sigue funcionando. La app requiere conexión directa al servidor local y un certificado HTTPS de confianza.
5. Con el mando, mantén pulsado Seleccionar sobre una fuente compatible en la lista completa o entra en Player Settings durante la reproducción. Elige Guardar en el portátil. Introduce el dominio local sin https:// ni ruta y la clave. Pulsa Guardar archivo completo. El estado se actualiza cada dos segundos mientras la pantalla está abierta. Volver no cancela una descarga ya aceptada. Al cerrar se pierde la consulta del progreso, pero el fichero .part sigue creciendo hasta el cambio de nombre final.
6. Si necesitas detener la transferencia, usa Ctrl+C en la consola del receptor. Tras un cierre forzado pueden quedar archivos .part sin terminar. Solo retíralos con el receptor parado. Para desinstalar, retira las reglas añadidas, recarga Caddy y elimina el script y la clave.

## Alcance

Se aceptan enlaces públicos HTTPS en el puerto 443 por IPv4, con tamaño conocido, de archivos MKV, MP4, MOV y WebM reconocidos por su cabecera. La comprobación de cabecera y longitud no certifica que el vídeo pueda reproducirse. Se admiten User-Agent, Referer, Origin, Accept y Accept-Language. Las redirecciones entre dominios solo conservan User-Agent. No admite cookies, enlaces de la LAN, P2P, listas HLS/DASH, DRM ni directos. El botón puede aparecer antes de conocer el formato final. Una descarga simultánea y 5 GiB de reserva. No hay conversión, reanudación ni ejecución automática del archivo.

## VoiceOver

Los títulos de las filas de inicio y los de la lista completa de fuentes son encabezados. El grupo se infiere de los metadatos publicados por cada complemento. Una resolución 4K y 2160p forma una sola categoría. Se conservan el filtro de complemento y la selección automática original. El rotor y el comportamiento del foco deben verificarse en el Apple TV real.

## Pruebas

Ejecuta python -m unittest discover -s tools/laptop -v desde la raíz. En la prueba de extremo a extremo usa un vídeo propio servido por HTTPS público, compara los dos SHA-256 con Get-FileHash y comprueba el rechazo de una clave incorrecta y una segunda solicitud concurrente.
