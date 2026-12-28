# Privacidad · Privacy

*Español primero · [English below](#english)*

Última actualización: 28 de diciembre de 2026. Esta página describe lo que hace la app de iPhone
**RoadTrip** (antes OpenCfMoto para iOS) según el código de este repositorio: la beta pública de TestFlight, la versión
para sideload de [Releases](https://github.com/Kevinparra535/opencfmoto-ios/releases), las copias de
TestFlight que cada persona compila para sí y las que se compilan con Xcode.

## En resumen

- **Sin cuentas, anuncios, analítica de uso ni rastreo.** La app no lleva SDK de
  terceros (ni de analítica ni de publicidad) y RoadTrip no tiene servidor propio: la app no nos envía
  nada de tu iPhone. La excepción es TestFlight, de Apple: con la beta pública, TestFlight nos muestra
  los fallos y el uso de la app y los comentarios que envíes, sin tu nombre ni tu correo (salvo el correo
  que escribas en un comentario; ver [Si la instalas con TestFlight](#si-la-instalas-con-testflight)).
- **Tus datos se quedan en tu iPhone** (motos, viajes, lugares, cargas de gasolina, registros) hasta que
  tú los compartes. Si quieres, puedes guardar una [copia en tu propio iCloud](#copia-en-icloud); viene
  apagada.
- **El mapa, las búsquedas, las rutas y los límites de velocidad** salen de servicios públicos basados
  en OpenStreetMap y, en las pantallas del iPhone, de Apple. Ven tu dirección IP y lo que se les pide,
  que incluye posiciones (detalle abajo).

## Lo que se queda en tu iPhone

Todo esto se guarda solo en tu iPhone. Las motos, viajes, lugares, ajustes, datos de combustible y
registros entran en las copias de seguridad del iPhone (iCloud o el computador) si las usas; las teselas
del mapa y los archivos para compartir (también las grabaciones del tablero), no. La contraseña Wi-Fi va
en el llavero, solo en este iPhone: no pasa a otro iPhone ni al llavero de iCloud, e iOS puede
conservarla aunque borres la app. Para borrarla, quita la moto en Garaje («Eliminar moto») antes de
borrar la app; lo demás se borra con la app.

- **Tus motos** (Garaje): nombre, modelo, nombre de la red Wi-Fi de la moto y lo que el tablero cuenta de
  sí mismo (modelo, número de serie). La **contraseña Wi-Fi** de cada moto va en el llavero (Keychain)
  de iOS, solo en este iPhone (no se sincroniza con el llavero de iCloud). La foto de la moto, si eliges
  una.
- **Tus viajes**: los que se registran solos con «Registrar viajes automáticamente» (activado de
  fábrica, mientras el tablero muestra el mapa) y los que grabas tú con «Empezar a grabar» (o con
  «Grabar la ruta» en el tablero): el recorrido GPS, la distancia, las velocidades y las horas de cada
  uno. El análisis de viajes calcula los totales y los eventos estimados en memoria con esos puntos
  GPS. Solo si eliges compartir el resumen se genera un JSON con distancias, duraciones, velocidades,
  eventos y cobertura del análisis. También puedes iniciar viajes desde Atajos. Si calibras el
  iPhone en su soporte, el archivo del viaje guarda estimaciones de inclinación, aceleración y giro
  junto a los puntos GPS disponibles. Se borran con el viaje. Por separado puedes compartir un JSON
  detallado de velocidades, tiempos relativos, eventos y lecturas del teléfono que puede revelar
  hábitos de conducción. Ambos JSON omiten fechas, horas de inicio, coordenadas e identificadores.
- **Tus lugares**: casa, favoritos, marcadores, los últimos destinos y dónde aparcaste.
- **Combustible** (la autonomía estimada), solo de las motos en las que lo configuras (eliges el modelo
  o registras una carga): el perfil de combustible de la moto (modelo, tanque, rendimiento y reserva);
  las cargas de gasolina que registras, con su fecha y hora, si fue lleno o parcial, el contador de la
  app en ese momento y si antes hubo km que la app no vio y, si los escribes, los litros, el precio, el
  trip de la moto, los km desde que cargaste, los ajustes de nivel, si pusiste extra o corriente y la
  autonomía y el promedio que marca la moto; el contador de km que mide la app;
  la última posición de la moto **redondeada a 3 decimales** (cerca de 100 m) con su hora, para notar si
  la moto se movió sin la app, y las horas en que la app notó que no pudo medir (sin GPS preciso o la
  moto se movió sin la app), hasta 20 de cada una. Los km se cuentan solo durante una conexión con la
  moto: si la apagas, la app deja de contarlos a los 3 minutos. También guarda si ya te avisó de la
  autonomía baja. Aparte guarda, por moto, si tocaste «Luego» (aunque no lo configures), y una sola
  preferencia general: la unidad en que compras la gasolina (litros o galones), que no se borra con la
  moto. Nada de esto entra en el archivo de ajustes que exportas (`opencfmoto.settings`), y al quitar la
  moto en Garaje («Eliminar moto») se borra todo lo suyo. Es la única forma de borrar los datos de
  combustible de una moto: una vez configurado, la app sigue contando km y guardando esa posición
  redondeada cada vez que conectas esa moto. El tablero no le da a la app ningún dato de combustible: la
  autonomía se calcula en el iPhone, sin consultar ningún servicio y sin enviar nada. Aparte, la app
  recuerda en qué gasolineras había extra (hasta 300, con su lugar) y, si conectas un adaptador de
  diagnóstico, cuál es: ninguna de las dos cosas sale en los registros ni en los archivos que exportas.
- **Mis rutas**: las que preparas, con sus lugares, fechas, notas y noches. Solo salen del iPhone cuando
  **compartes** una: entonces la ruta va dentro del código QR, del enlace o del archivo, sin pasar por
  ningún servidor nuestro. Tu casa y tus notas no van si no lo activas, y nunca van la fecha, tu moto ni
  tus datos de gasolina. Al abrir el enlace, el navegador pide la página a GitHub Pages, que ve la
  dirección IP de quien lo abre pero no la ruta: va después del signo `#`, que los navegadores no envían.
  El chat por el que la mandes sí ve el enlace completo.
- **Rodadas**: las motos que sumas a una ruta (modelo, cuánto rinden y si llevan pasajero o maletas) y las
  8 últimas, para no volver a pedirlas. Tu **ficha** solo sale si la muestras o la mandas, igual que una
  ruta: dentro del código o del enlace, y dice eso mismo de tu moto. No lleva tu nombre, tu teléfono, tu
  ubicación ni el nombre o la red de tu moto. Las motos del grupo no van cuando compartes una ruta.
- **Los textos y las fotos de los lugares** que abriste o que son paradas de tus rutas guardadas (hasta 120),
  para verlos sin señal. Vienen de Wikipedia.
- **Tus ajustes**, con tu servidor de mapas y tu clave de openrouteservice si los pones.
- **Los registros** (Registros): lo que hace la app (pasos de la conexión, errores, el modelo del
  tablero, el nombre de la red Wi-Fi de la moto, los nombres de los destinos y, a veces, una posición).
  Las líneas de «Combustible» dicen el modelo elegido, si una carga lleva litros o precio (no cuánto) y la
  autonomía redondeada; nunca litros, precios ni posiciones.
  Una copia, sin contraseñas ni números de serie, se guarda al pasar la app a segundo plano (y cada medio
  minuto mientras está conectada) para no perderla si iOS la cierra; el siguiente arranque la recupera y
  la borra. Si iOS entrega a la app el informe de un cierre inesperado (MetricKit), la app lo guarda con
  los registros.
- **Las grabaciones del tablero** (Registros ▸ Diagnóstico del enlace ▸ «Grabar el video enviado al
  tablero»): el vídeo que recibe el tablero: el mapa alrededor de ti o, en el modo Espejo, todo lo que
  muestra la pantalla del iPhone (también otras apps y avisos). Se borran en el siguiente arranque.
- **Las teselas del mapa** que ya se descargaron (hasta 512 MB, o 90 MB con Stadia Maps; cada una caduca a los 90 días).
- **Los archivos que preparas para compartir** (GPX, registros, ajustes y datos de mapa; estos últimos
  llevan tu casa, tus lugares y dónde aparcaste): se borran solos poco después (al pasar la app a segundo
  plano, los que tienen más de 2 minutos) y en el siguiente arranque.

## Permisos y para qué

- **Cámara**: escanear el código QR de emparejamiento que muestra el tablero, o el de una ruta o una moto
  que te comparten. Solo mientras el escáner está abierto; no se guardan fotos.
- **Fotos**: ningún permiso. El selector de fotos de iOS le da a la app solo la foto que eliges (la de tu
  moto, o una foto del QR).
- **Ubicación** («Al usar la app», ubicación exacta): el mapa, la navegación giro a giro, la velocidad,
  los límites de velocidad y los viajes. Con el iPhone bloqueado la app la sigue usando solo mientras
  está conectada al tablero, graba un viaje o navega; iOS muestra entonces el indicador azul de
  ubicación. La app nunca pide «Siempre».
- La app pide **Bluetooth** al iniciar la prueba opcional de Bluetooth de la moto para localizar el
  dispositivo que elijas y consultar sus servicios, y al buscar el **adaptador de diagnóstico** (opcional):
  la app le pide el nivel de gasolina y no le escribe nada a la moto.
- **Red local**: encontrar el tablero en el Wi-Fi de la moto y enviarle el mapa.
- **Movimiento** (opcional). Al calibrar y grabar, RoadTrip procesa las lecturas de movimiento del
  iPhone localmente. Puedes desactivarlas en Viajes. La calibración sirve para una grabación.
- **Multimedia y Apple Music** (solo si activas Apple Music en el tablero, en Ajustes): leer la canción
  que suena en la app Música (título, artista y portada) y controlarla desde el tablero. Las canciones no
  aparecen en los registros: cada una sale como un código que cambia en cada arranque.
- **Wi-Fi** (solo en las copias de TestFlight o Xcode con cuenta de pago): unirse sola al Wi-Fi de la
  moto y leer el nombre de la red Wi-Fi actual. La versión para sideload no puede hacer ninguna de las
  dos cosas.
- **Audio en segundo plano** (no es un permiso): los avisos de voz y, solo si activas los botones del
  manillar, un audio silencioso para recibirlos. La app no usa el micrófono.
- **Grabación de pantalla** (no es un permiso): la transmisión del modo Espejo, que inicias tú.

## Servicios en línea que usa la app

La app se conecta directamente desde tu iPhone a estos servicios (por los datos móviles mientras estás
unido al Wi-Fi de la moto, que no tiene internet). Cada uno ve tu **dirección IP** y la hora de la
petición, y tiene su propia política de privacidad. A los servicios de mapas la app se presenta como
`OpenCfMoto-iOS/<versión> (moto dash map; +https://github.com/Kevinparra535/opencfmoto-ios)`
(User-Agent), como piden sus normas de uso; no añade ningún identificador tuyo ni de tu iPhone.

| Servicio | Para qué | Qué recibe |
|---|---|---|
| tile.openstreetmap.org (Fundación OpenStreetMap), Stadia Maps (tiles.stadiamaps.com) si lo eliges, o el servidor de teselas que pongas en Ajustes | El mapa del tablero y de la Vista de tablero | Las coordenadas de las teselas que muestra el mapa, es decir, la zona en la que estás y la de tu ruta. Con Stadia Maps o tu propio servidor, también las de la ruta por delante, para tener el mapa sin cobertura (con Stadia, como máximo 2.500 por viaje), y a Stadia Maps la clave de API; a los servidores de OpenStreetMap no se les piden por adelantado. |
| Photon, photon.komoot.io (komoot); si falla o no hay posición, Nominatim, nominatim.openstreetmap.org (Fundación OpenStreetMap) | Buscar lugares y direcciones | El texto que escribes, mientras lo escribes (desde 2 letras), y tu posición **redondeada a 2 decimales** (cerca de 1 km); al buscar para una ruta planeada, la de su último lugar en vez de la tuya. Unas coordenadas o un enlace largo de mapas no se envían a nadie. |
| El servicio del enlace que pegues (por ejemplo, maps.app.goo.gl, de Google) | Saber a qué lugar lleva un enlace corto de mapas | El enlace, como si lo abrieras. Solo si lo pegas en el buscador. |
| Overpass API, overpass-api.de (FOSSGIS e.V.) | Lugares cercanos (gasolina, café, comida…) | La categoría y tu posición **redondeada a 3 decimales** (cerca de 100 m), la del pueblo que escribas o, al buscar para una ruta planeada, los puntos de su camino con el mismo redondeo. Al repartir un viaje en días, los pueblos y sitios para dormir cerca de donde acaba cada día, de la misma forma. Con poca autonomía, la pantalla de inicio busca sola la estación más cercana, como mucho una vez cada 30 minutos o cada 3 km. |
| Overpass API, overpass-api.de (FOSSGIS e.V.) | El límite de velocidad de la vía | Mientras la app recibe tu GPS, tu **posición exacta**, como mucho una vez cada 12 segundos (y una vez cada 10 minutos por cada zona de unos 100 m). |
| Valhalla, valhalla1.openstreetmap.de (FOSSGIS e.V.) y OSRM, router.project-osrm.org (servidor de demostración del proyecto OSRM) | Calcular rutas | El origen (tu **posición exacta**), el destino, los puntos intermedios de las rutas alternativas o de ida y vuelta, y si evitar peajes o autovías. Al recalcular, tu posición de nuevo. |
| openrouteservice, api.openrouteservice.org (HeiGIT), **solo si pones tu propia clave** en Ajustes | Calcular rutas: primero las que evitan peajes o autovías, y de reserva si los otros fallan | Lo mismo que los de arriba, y tu clave. |
| Wikipedia (es.wikipedia.org, en.wikipedia.org) y Wikimedia (thumb.wikimedia.org, upload.wikimedia.org), de la Fundación Wikimedia | La foto y el texto corto de un lugar | Cuando eliges un lugar o guardas una ruta con él: la zona del lugar **redondeada a 2 decimales** (cerca de 1 km), y luego el artículo y la foto elegidos. El nombre del lugar no se envía: se compara en el iPhone. No se pregunta por tu casa ni por donde dejaste la moto (ni por lo que está a menos de 300 m), ni por direcciones, gasolineras u otros sitios del día a día. |
| Apple Maps (MapKit), de Apple | El mapa de las pantallas Mapa y Viajes del iPhone | Lo que iOS pide a Apple para dibujar ese mapa (la zona que muestras). |
| iCloud, de Apple, **solo si enciendes** «Copia en iCloud» | Guardar una copia para cuando cambies de iPhone | Lo que dice [Copia en iCloud](#copia-en-icloud), en tu propia cuenta de iCloud. |
| Apple Music (MusicKit), de Apple, solo con Apple Music en el tablero | La portada de una canción en streaming que no trae la suya | La petición de esa portada a los servidores de Apple. |
| Open-Meteo, api.open-meteo.com (Open-Meteo, datos con licencia CC BY 4.0) | La altitud y el clima a lo largo de la ruta (lluvia por delante, frío, perfil) | Una vez al ver la ruta a un lugar o al empezar el viaje: puntos de la ruta **redondeados a 3 decimales** (cerca de 100 m), como mucho 100 para la altitud y 40 para el clima. La respuesta se guarda con el viaje y no se vuelve a pedir por el camino. |
| Open-Meteo, api.open-meteo.com | El clima de ahora en la pantalla de inicio | Con la pantalla de inicio a la vista y la ubicación permitida: tu posición **redondeada a 2 decimales** (cerca de 1 km), como mucho una vez cada 30 minutos o cada 5 km. |

<a id="copia-en-icloud"></a>
**Copia en iCloud** (Ajustes ▸ «Copia en iCloud»; viene apagada). Si la enciendes, la app guarda en **tu propio
iCloud** tus rutas planeadas (con sus notas y fechas), tu casa, tus favoritos y marcadores, y el nombre, el modelo, el
consumo, los km contados y las cargas de tus motos. **Nunca** van las claves ni la red Wi-Fi de tu moto, dónde la dejaste, los
recorridos grabados, los últimos destinos, los pesos, las motos de tus rodadas ni las claves de los mapas. Para
reconocer cada moto en el iPhone nuevo va una marca corta sacada del nombre de su Wi-Fi: muchas redes dan la misma, así que no dice cuál es.
La copia la guarda Apple con tu cuenta; nosotros no podemos verla. Se escribe poco después de cada cambio y no se mezcla
sola entre iPhones: en el nuevo la enciendes y tocas «Traer». Al apagarla puedes borrarla, y cada copia se puede
borrar desde esa misma pantalla. Mientras está apagada, la app no lee ni escribe nada en iCloud. La versión para
sideload no puede usarla.

**El tablero de la moto** no es un servicio de internet: la app le habla por el Wi-Fi de la moto y le
envía el vídeo del mapa (con la canción, si activaste Apple Music en el tablero). Para enlazar le envía lo
que pide su protocolo: «Apple» y el modelo de tu iPhone (o la marca y el modelo de un teléfono Android si
activas «Identificarse como teléfono Android»), un identificador y una clave de firma que la app crea de
nuevo en cada arranque.

En el modo Espejo («Duplicar toda la pantalla del iPhone»), iOS da a la extensión RoadTrip Mirror la
imagen de la pantalla solo mientras dura la transmisión que tú inicias (la extensión no usa el sonido);
iOS muestra el indicador rojo. La app la envía al tablero por el Wi-Fi de la moto: no se guarda (salvo
que actives la grabación) ni sale a internet.

Las conexiones se limitan a estos servicios, al tablero y, durante la prueba opcional de Bluetooth,
al equipo que elijas. RoadTrip no se conecta a GitHub ni a servidores propios. La autonomía estimada
(«Combustible») se calcula en el iPhone. La letra de una canción en el deck se lee de la propia
canción en tu iPhone si está disponible. Los enlaces de la pantalla Acerca de, y los de la fuente de cada dato del catálogo de combustible («Dato
oficial» / «Dato publicado»), se abren en Safari solo si los tocas.

## Telemetría local de la moto (experimental)

En las versiones que incluyen **Registros ▸ Más ▸ Telemetría local**, tú inicias cada captura.
Durante 5, 30 o 120 minutos se cuentan los mensajes que ya recibe la app del tablero por
Wi-Fi y se buscan posibles lecturas numéricas. La captura Wi-Fi no se conecta a servidores ni envía
solicitudes a la moto. Los resultados y la última muestra por campo quedan en memoria hasta que
borres la captura o termine el proceso de la app.

Si eliges compartir el resumen JSON, incluye canales, tipos de mensaje, tamaños, cantidades,
campos reconocidos, actividad por minuto, motivo de fin, tiempos relativos y la etiqueta opcional
que elijas para la prueba. El comparador lee los dos resúmenes que elijas en el iPhone sin subirlos
ni añadirlos al historial. El JSON excluye los valores de las lecturas, los mensajes originales,
la ubicación y los identificadores de la moto, incluso si activaste «Incluir secretos en registros
compartidos». Los registros generales se comparten por separado.

### Prueba opcional de Bluetooth

En **Telemetría local ▸ Bluetooth de la moto** puedes buscar dispositivos Bluetooth LE que anuncien
un nombre de CFMOTO. RoadTrip usa el nombre y el identificador temporalmente para que elijas el
equipo. Al confirmar, consulta los servicios y las propiedades de sus características. La lectura
del nivel de batería del dispositivo y la observación de actividad son opciones independientes.

Si habilitas la observación, durante 20 segundos la app solicita lecturas y activa avisos temporales
en hasta ocho características compatibles. Pueden incluir tipos que la app no reconoce. RoadTrip
no envía comandos de control. Conserva en memoria solo la última muestra por característica para
comparar. Puedes mantener una prueba como referencia para la siguiente en el mismo dispositivo.
Al borrar la prueba, salir de la pantalla o pasar a segundo plano se descartan las muestras y la
referencia. El ensayo funciona en primer plano, sin internet y sin añadir datos a los viajes ni a
los registros generales.

La app guarda en sus preferencias un valor aleatorio que genera etiquetas de tipos Bluetooth
comparables en esa instalación. Se calculan a partir del tipo de servicio o característica,
sin usar el nombre, el identificador del equipo ni las lecturas. Al compartir el JSON, incluyes
esas etiquetas, la condición elegida, la familia del nombre, propiedades, resultados, recuentos,
tamaños y, si corresponde, si la última muestra cambió respecto de la referencia. Si se interrumpe
la observación, puedes compartir el resumen parcial. Los diagnósticos incluyen la operación
afectada y, cuando está disponible, el código numérico de Core Bluetooth o ATT. Se excluyen
mensajes de error originales, nombres, UUID, anuncios, ubicaciones y lecturas. Los archivos que elijas para comparar se
procesan localmente y la app no conserva copias.

## Registros e informes de problemas

Los registros y los informes de problemas salen del iPhone **solo si tú los compartes** (con el menú de
compartir de iOS: eliges la app y a quién). Antes de compartirlos, la app quita las contraseñas Wi-Fi
(también las que van dentro de un código QR de emparejamiento), los números de serie e identificadores
del tablero y las claves de API en las direcciones de servidores de mapas, salvo que actives
**Ajustes ▸ Privacidad y registros ▸ «Incluir secretos en registros compartidos»**. El nombre de la red
Wi-Fi de la moto, los modelos y los nombres de los destinos sí quedan: léelos antes de publicarlos.
Si vas a adjuntar registros a una incidencia pública de GitHub, quita también las ubicaciones. El
informe de problemas lleva además el ID de modelo del QR de la moto, las 4 primeras letras del
identificador del tablero (dicen la familia del tablero, como en los registros; no el número de serie)
y el modelo elegido en «Combustible» con el número de cargas registradas; nunca litros, precios ni
posiciones.

iOS puede enviar a Apple sus propios datos de diagnóstico si lo permitiste en Ajustes ▸ Privacidad y
seguridad ▸ Análisis y mejoras. Eso lo hace iOS, no la app, y a nosotros no nos llega; con la beta de
TestFlight, los fallos sí nos llegan por TestFlight (ver
[Si la instalas con TestFlight](#si-la-instalas-con-testflight)).

## Si la instalas con TestFlight

TestFlight es un servicio de Apple, con su propio aviso de privacidad:
[TestFlight & Privacy](https://www.apple.com/legal/privacy/data/en/test-flight/) (en inglés). Mientras
pruebas la beta pública, Apple recoge estos datos de la prueba y nos los muestra en App Store Connect, su
web para quien publica la beta:

- **Los fallos:** el informe de cada cierre inesperado de la app y, si TestFlight te ofrece contar qué
  pasó y lo escribes, también ese comentario.
- **El uso:** si la instalaste y cuándo, cuántas veces la usas (sesiones), cuántos fallos tuvo, el modelo
  de tu iPhone y su versión de iOS.
- **Tus comentarios:** lo que envíes desde TestFlight o con una captura de pantalla hecha en la app (el
  texto y las capturas). Una captura muestra todo lo que haya en la pantalla (por ejemplo, el mapa con tu
  ubicación o el nombre del Wi-Fi de la moto): revísala antes de enviarla.
- **Datos del iPhone en ese momento**, con cada comentario y cada aviso de fallo que envíes: modelo,
  versión de iOS, idioma y región, zona horaria, operador, tipo de conexión (Wi-Fi o datos móviles),
  batería, espacio libre, resolución de pantalla, arquitectura y cuánto tiempo llevaba abierta la app.

Con el enlace público no vemos tu nombre ni tu correo: en App Store Connect apareces como anónimo. Si
escribes tu correo al enviar un comentario, lo vemos solo en ese comentario. Si envías un comentario por
correo desde TestFlight, vemos la dirección desde la que lo envías. Lo que Apple hace con estos datos lo
explica su aviso.

RoadTrip no añade nada a esto: la app sigue sin enviarnos datos; esto lo recoge TestFlight, no el
código de la app. Con la versión para sideload o con Xcode no pasa, y en tu propia copia de TestFlight
(un *fork*) estos datos te llegan a ti, no a nosotros.

Para dejar de compartirlos, sal de la beta: en TestFlight, abre RoadTrip (puede aparecer aún como OpenCfMoto), toca «Dejar de probar»
(*Stop Testing*) y después borra la app. Lo que ya se envió sigue el aviso de privacidad de TestFlight.

## Contacto

Dudas o problemas: una [incidencia en GitHub](https://github.com/Kevinparra535/opencfmoto-ios/issues/new/choose).
Fallos de seguridad: en privado, como explica [SECURITY.md](SECURITY.md). Los cambios de esta página quedan
en el historial del repositorio.

---

## English

Last updated: December 28, 2026. This page describes what the **RoadTrip** (formerly OpenCfMoto for iOS) iPhone app does,
according to the code in this repository: the public TestFlight beta, the sideload build from
[Releases](https://github.com/Kevinparra535/opencfmoto-ios/releases), the TestFlight copies each person
builds for themselves, and builds made with Xcode.

### In short

- **No accounts, ads, usage analytics or tracking.** The app contains no third-party SDKs
  (no analytics, no advertising), and RoadTrip has no server of its own: the app sends us nothing from
  your iPhone. The exception is Apple's TestFlight: with the public beta, TestFlight shows us the app's
  crashes and usage and the feedback you send, without your name or e-mail (unless you type your e-mail
  in your feedback; see [If you install it with TestFlight](#if-you-install-it-with-testflight)).
- **Your data stays on your iPhone** (bikes, trips, places, refuels, logs) until you share it. If you want, you
  can keep a [copy in your own iCloud](#icloud-copy); it comes turned off.
- **The map, search, routing and speed limits** come from public OpenStreetMap-based services and, on
  the iPhone's own screens, from Apple. They see your IP address and what is asked of them, which
  includes positions (details below).

### What stays on your iPhone

All of this is kept only on your iPhone. Bikes, trips, places, settings, fuel data and logs are part
of your iPhone's backups (iCloud or a computer) if you use them; map tiles and files prepared for
sharing (dash recordings included) are not. The Wi-Fi password is in the Keychain, on this iPhone
only: it does not move to another iPhone or to iCloud Keychain, and iOS may keep it even after you
delete the app. To erase it, remove the bike in Garage ("Remove bike") before deleting the app;
everything else is deleted with the app.

- **Your bikes** (Garage): name, model, the bike's Wi-Fi network name and what the dash reports about
  itself (model, serial number). Each bike's **Wi-Fi password** is kept in the iOS Keychain, on this
  iPhone only (it does not sync to iCloud Keychain). The bike photo, if you choose one.
- **Your trips**: those logged by themselves with "Log trips automatically" (on by default, while the
  dash shows the map) and those you record with "Start recording" (or with "Record ride" on the dash):
  the GPS track, distance, speeds and times of each. Ride analysis computes totals and estimated
  events in memory from those points. Only when you share the summary does it produce JSON with
  distance, durations, speeds, events and coverage. You can also start rides from Shortcuts. When
  you calibrate your mounted iPhone, estimated roll, acceleration and turn rate are saved alongside
  available GPS fixes and deleted with that ride. Separately you may share a detailed JSON file of
  speeds, relative times, events and phone readings that may reveal riding habits. Both JSON files
  omit dates, start times, coordinates and IDs.
- **Your places**: home, favorites, markers, recent destinations and where you parked.
- **Fuel** (the estimated fuel range), only for the bikes where you set it up (you pick the model or log
  a refuel): the bike's fuel profile (model, tank, fuel economy and reserve); the refuels you log, with
  their date and time, whether each was a full or a partial refuel, the app's counter at that moment and
  whether the app missed km before it and, if you type them, the liters, the price, the bike's trip
  meter, the km since you refueled, level corrections, whether it was premium or regular, and the range
  and average the bike shows; the km counter the app measures; the bike's
  last position **rounded to 3 decimals** (about 100 m) with its time, to notice whether the bike moved
  without the app; and the times when the app noticed it could not measure (no precise GPS, or the bike
  moved without the app), up to 20 of each. Km are counted only during a connection to the bike: when
  you switch it off, the app stops counting them after 3 minutes. It also keeps whether it already
  warned you about a low range. Separately it keeps, per bike, whether you tapped "Later" (even if you
  never set it up), and one general preference: the pump's volume unit (liters or gallons), which is not
  deleted with the bike. None of this is in the settings file you export (`opencfmoto.settings`), and
  removing the bike in Garage ("Remove bike") deletes all of it. That is the only way to delete a bike's
  fuel data: once set up, the app keeps counting km and storing that rounded position whenever you
  connect that bike. The dash gives the app no fuel data at all: the range is worked out on the iPhone,
  without querying any service and without sending anything. Separately, the app remembers which stations
  had premium petrol (up to 300, with their place) and, if you connect a diagnostic adapter, which one it
  is: neither appears in the logs or in the files you export.
- **My routes**: the ones you prepare, with their places, dates, notes and nights. They leave the iPhone
  only when you **share** one: the route then goes inside the QR code, the link or the file, through no
  server of ours. Your home and your notes stay out unless you turn them on, and the date, your bike and
  your fuel data never go. When the link is opened, the browser asks GitHub Pages for the page; it sees
  the IP address of whoever opens it but not the route, which comes after the `#` sign, a part browsers do
  not send. The chat you send it through does see the whole link.
- **Group rides**: the bikes you add to a route (model, how far they go and whether they carry a passenger
  or luggage) and the last 8, so they need not be asked for again. Your **card** leaves only when you show
  it or send it, the same way as a route: inside the code or the link, and it says just that about your
  bike. It has no name, phone or position of yours, nor the name or the network of your bike. The bikes of
  the group do not go when you share a route.
- **The texts and photos of the places** you opened or that are stops of your saved routes (up to 120), to see
  them without signal. They come from Wikipedia.
- **Your settings**, including your tile server and openrouteservice key if you set them.
- **The logs** (Logs): what the app does (connection steps, errors, the dash model, the bike's Wi-Fi
  network name, destination names and, at times, a position). The fuel lines name the chosen model,
  whether a refuel has liters or a price (not how much) and the rounded range; never liters, prices or
  positions. A copy without passwords or serial numbers is saved when the app goes to the background
  (and every half minute while it is connected), so it is not lost if iOS closes the app; the next
  launch restores it and deletes it. If iOS hands the
  app a crash report (MetricKit), the app keeps it with the logs.
- **Dash recordings** (Logs ▸ Link diagnostics ▸ "Record the dash video stream"): the video the dash
  receives: the map around you or, in Mirror mode, everything the iPhone screen shows (other apps and
  notifications too). They are deleted at the next launch.
- **Map tiles** already downloaded (up to 512 MB, or 90 MB with Stadia Maps; each expires after 90 days).
- **Files you prepare for sharing** (GPX, logs, settings and map data; map data carries your home, your
  places and where you parked): deleted soon after by themselves (when the app goes to the background,
  those older than 2 minutes) and at the next launch.

### Permissions and why

- **Camera**: scan the pairing QR code shown on the dash, or that of a route or a bike shared with you. Only while the scanner is open; no photos are
  saved.
- **Photos**: no permission. The iOS photo picker gives the app only the photo you pick (your bike's, or
  a photo of the QR).
- **Location** ("While Using the App", precise): the map, turn-by-turn guidance, speed, speed limits and
  trips. With the iPhone locked the app keeps using it only while it is connected to the dash, recording a
  trip or navigating; iOS then shows the blue location indicator. The app never asks for "Always".
- The app asks for **Bluetooth** when you start the optional bike Bluetooth test to find the device
  you choose and check its services, and when you look for the optional **diagnostic adapter**: the app
  asks it for the fuel level and writes nothing to the bike.
- **Local Network**: find the dash on the bike's Wi-Fi and send it the map.
- **Motion** (optional). During calibration and recording, RoadTrip processes iPhone motion locally.
  Turn it off in Trips. Each calibration lasts for one recording.
- **Media & Apple Music** (only if you turn on Apple Music on the dash in Settings): read the song the
  Music app plays (title, artist and cover) and control it from the dash. Songs do not appear in the
  logs: each one shows as a code that changes at every launch.
- **Wi-Fi** (only in TestFlight or Xcode copies with a paid account): join the bike's Wi-Fi by itself and
  read the name of the current Wi-Fi network. The sideload build can do neither.
- **Background audio** (not a permission): voice prompts and, only if you turn on the handlebar buttons,
  a silent audio track to receive them. The app does not use the microphone.
- **Screen recording** (not a permission): the Mirror mode broadcast, which you start.

### Online services the app uses

The app connects straight from your iPhone to these services (over cellular data while you are joined
to the bike's Wi-Fi, which has no internet). Each one sees your **IP address** and the time of the
request, and has its own privacy policy. To the map services the app introduces itself as
`OpenCfMoto-iOS/<version> (moto dash map; +https://github.com/Kevinparra535/opencfmoto-ios)`
(User-Agent), as their usage policies ask; it adds no identifier of you or your iPhone.

| Service | What for | What it receives |
|---|---|---|
| tile.openstreetmap.org (OpenStreetMap Foundation), Stadia Maps (tiles.stadiamaps.com) if you choose it, or the tile server you set in Settings | The dash map and the Dash view | The coordinates of the tiles the map shows, that is, the area you are in and the one of your route. With Stadia Maps or your own server, also those of the route ahead, to have the map without coverage (with Stadia, at most 2,500 per trip), and to Stadia Maps the API key; OpenStreetMap's servers are never asked in advance. |
| Photon, photon.komoot.io (komoot); if it fails or there is no position, Nominatim, nominatim.openstreetmap.org (OpenStreetMap Foundation) | Place and address search | The text you type, as you type it (from 2 letters), and your position **rounded to 2 decimals** (about 1 km); when searching for a planned route, that of its last place instead of yours. Coordinates or a long map link are sent to nobody. |
| The service of a link you paste (for example maps.app.goo.gl, by Google) | Finding out where a short map link goes | The link, as if you opened it. Only if you paste it in the search. |
| Overpass API, overpass-api.de (FOSSGIS e.V.) | Nearby places (fuel, cafe, food…) | The category and your position **rounded to 3 decimals** (about 100 m), that of the town you type or, when searching for a planned route, the points of its road with the same rounding. When a trip is shared out into days, the towns and places to sleep near where each day ends, the same way. With a low range, Home looks for the nearest station by itself, at most once every 30 minutes or 3 km. |
| Overpass API, overpass-api.de (FOSSGIS e.V.) | The speed limit of the road | While the app gets your GPS, your **exact position**, at most once every 12 seconds (and once every 10 minutes for each area of about 100 m). |
| Valhalla, valhalla1.openstreetmap.de (FOSSGIS e.V.), and OSRM, router.project-osrm.org (the OSRM project's demo server) | Routing | The start (your **exact position**), the destination, the in-between points of alternative or there-and-back routes, and whether to avoid tolls or highways. When rerouting, your position again. |
| openrouteservice, api.openrouteservice.org (HeiGIT), **only if you enter your own key** in Settings | Routing: first for routes that avoid tolls or highways, and as a fallback when the others fail | The same as above, and your key. |
| Wikipedia (es.wikipedia.org, en.wikipedia.org) and Wikimedia (thumb.wikimedia.org, upload.wikimedia.org), by the Wikimedia Foundation | The photo and the short text of a place | When you pick a place or save a route with it: the place's area **rounded to 2 decimals** (about 1 km), and then the article and the photo picked. The place's name is not sent: it is compared on the iPhone. Nothing is asked about your home or where you left the bike (nor what is within 300 m of them), nor about addresses, fuel stations and other everyday places. |
| Apple Maps (MapKit), by Apple | The map on the iPhone's Map and Trips screens | What iOS asks Apple for to draw that map (the area you look at). |
| iCloud, by Apple, **only if you turn on** "iCloud copy" | Keeping a copy for when you change iPhones | What [iCloud copy](#icloud-copy) says, in your own iCloud account. |
| Apple Music (MusicKit), by Apple, only with Apple Music on the dash | The cover of a streamed song that has none of its own | The request for that cover to Apple's servers. |
| Open-Meteo, api.open-meteo.com (Open-Meteo, data licensed CC BY 4.0) | Altitude and weather along the route (rain ahead, cold, profile) | Once when you look at the route to a place or start the trip: points of the route **rounded to 3 decimals** (about 100 m), at most 100 for altitude and 40 for weather. The answer is saved with the trip and not asked again on the way. |
| Open-Meteo, api.open-meteo.com | The weather now on the Home screen | With Home on screen and location allowed: your position **rounded to 2 decimals** (about 1 km), at most once every 30 minutes or 5 km. |

<a id="icloud-copy"></a>
**iCloud copy** (Settings ▸ "iCloud copy"; it comes turned off). If you turn it on, the app keeps in **your own
iCloud** your planned routes (with their notes and dates), your home, favorites and markers, and the name, model, fuel use,
counted km and refuels of your bikes. **Never** in it: your bike's keys or Wi-Fi network, where you left it, recorded
rides, recent destinations, weights, the bikes of your group rides or map keys. To recognise each bike on the new
iPhone it carries a short mark made from its Wi-Fi name: many networks give the same one, so it does not say which. Apple stores the
copy with your account; we cannot see it. It is written shortly after each change and never merges by itself between
iPhones: on the new one you turn it on and tap "Bring it here". When you turn it off you can delete it, and each copy
can be deleted from that same screen. While it is off, the app reads and writes nothing in iCloud. The sideload build
cannot use it.

**The bike's dash** is not an internet service: the app talks to it over the bike's Wi-Fi and sends it the
map video (with the song, if you turned on Apple Music on the dash). To link, it sends what the dash's
protocol asks for: "Apple" and your iPhone's model (or an Android phone's brand and model if you turn on
"Identify as an Android phone"), and an identifier and a signing key the app makes anew at every launch.

In Mirror mode ("Mirror the whole iPhone screen"), iOS gives the RoadTrip Mirror extension the screen
image only while the broadcast you start lasts (the extension does not use the sound); iOS shows the red
indicator. The app sends it to the dash over the bike's Wi-Fi: it is not saved (unless you turn on the
recording) and never goes to the internet.

Connections are limited to these services, the dash and the device you choose during the optional
Bluetooth test. RoadTrip never connects to GitHub or to a server of ours. The app calculates
the estimated fuel range ("Fuel & range") on the iPhone. The deck reads lyrics from the song
itself on your iPhone when available. The links on the About screen, and the source links of the fuel catalog figures ("Official figure" /
"Published figure"), open in Safari only if you tap them.

### Local bike telemetry (experimental)

On builds with **Logs ▸ More ▸ Local telemetry**, you choose 5, 30 or 120 minutes and start each capture.
The Wi-Fi capture counts the messages the app already receives from the dash over Wi-Fi and looks for possible
numeric readings. It never contacts servers or sends requests to the bike. Results and the last sample
for each field stay in memory until you clear the capture or the app process exits.

If you share the JSON summary it includes channels, message types, sizes, counts, recognized fields,
relative times, minute counts, the stop reason and the optional test label you select. Since version 3 it
also lists the names of the fields a message carries, with how often each changed, how many distinct values
it had (up to 16) and a rough span such as "0…100" — never the values. Names that point at a location, an
identity, the network, credentials or media (such as `lat`, `gps`, `vin`, `ssid`, `pwd`, `name`, `song`) are
left out together with everything under them. The comparison
screen reads your selected summaries on the phone without uploading them or adding them to a history.
The JSON excludes sample values, original messages, location and bike identifiers,
even if you enabled "Include secrets in shared logs". Ordinary logs are shared separately.

If a dash is ever confirmed to send its fuel level (see the test guide), the app reads that one field live
to show the range; it stays on the iPhone like the rest of the fuel data, and the logs only say "bike level:
60s %".

### Optional Bluetooth test

In **Local telemetry ▸ Bike Bluetooth**, you can look for Bluetooth LE devices advertising a CFMOTO
name. RoadTrip temporarily uses the name and identifier so you can select your device. Once you
confirm, it checks services and characteristic properties. Device battery level and activity
observation are separate options.

If you enable observation, RoadTrip requests readings and temporarily enables updates for up to
eight eligible characteristics for 20 seconds. This can include unrecognized types. It sends no
control commands. Only the latest sample of each type is held in memory for comparison. You can
keep a reference for the next test on the same device. Clearing the test, leaving the screen or
backgrounding the app discards the samples and reference. The test works offline in the foreground
and adds nothing to trips or general logs.

A random value stored in app preferences generates Bluetooth type labels comparable within this
installation. They depend on service or characteristic types, never the device name, peripheral
identifier or readings. If you share the JSON it includes those labels, selected condition, name
category, properties, outcome, counts, sizes and, when available, whether the last sample changed
from the reference. You can share a partial summary after an interruption. Diagnostics include
the affected operation and any available numeric Core Bluetooth or ATT error code. The summary
omits raw error messages, names, UUIDs, advertisements, location and readings. Selected files
are compared locally without keeping copies.

### Logs and problem reports

Logs and problem reports leave the iPhone **only if you share them** (with the iOS share sheet: you pick
the app and the recipient). Before sharing, the app removes Wi-Fi passwords (also those inside a pairing
QR code), the dash's serial numbers and identifiers, and API keys in map server addresses, unless you turn
on **Settings ▸ Privacy & logs ▸ "Include secrets in shared logs"**. The bike's Wi-Fi network name, the
models and destination names do stay: read them before you post them. If you attach logs to a public
GitHub issue, remove locations too. The problem report also carries the model ID from the bike's QR
code, the first 4 characters of the dash identifier (they name the dash family, as in the logs; not
the serial number) and the model chosen under "Fuel & range" with the number of refuels logged; never
liters, prices or positions.

iOS may send Apple its own diagnostic data if you allowed it in Settings ▸ Privacy & Security ▸
Analytics & Improvements. That is iOS, not the app, and it does not reach us; with the TestFlight beta,
crashes do reach us through TestFlight (see
[If you install it with TestFlight](#if-you-install-it-with-testflight)).

### If you install it with TestFlight

TestFlight is an Apple service with its own privacy notice,
[TestFlight & Privacy](https://www.apple.com/legal/privacy/data/en/test-flight/). While you test the
public beta, Apple collects this testing data and shows it to us in App Store Connect, its website for
whoever publishes the beta:

- **Crashes:** the report of each time the app closes unexpectedly and, if you add a comment when
  TestFlight offers it, that comment too.
- **Usage:** whether and when you installed it, how many times you use it (sessions), how many crashes it
  had, your iPhone model and its iOS version.
- **Your feedback:** what you send from TestFlight or with a screenshot taken in the app (the text and the
  screenshots). A screenshot shows everything on the screen (the map with your location or the bike's
  Wi-Fi name, for example): check it before you send it.
- **Details of the iPhone at that moment**, with each piece of feedback and each crash report you send:
  model, iOS version, language and region, time zone, carrier, connection type (Wi-Fi or cellular),
  battery level, free storage, screen resolution, architecture and how long the app had been open.

Through the public link we do not see your name or e-mail: App Store Connect shows you as anonymous. If you
type your e-mail when you send feedback, we see it on that feedback only. If you send feedback by e-mail
from TestFlight, we see the address you send it from. What Apple does with this data is in its notice.

RoadTrip adds nothing to this: the app still sends us no data; TestFlight collects this, not the app's
code. It does not happen with the sideload build or with Xcode, and in your own TestFlight copy (a fork)
this data reaches you, not us.

To stop sharing it, leave the beta: in TestFlight, open RoadTrip (it may still be listed as OpenCfMoto), tap Stop Testing, then delete the app.
What was already sent follows Apple's TestFlight privacy notice.

### Contact

Questions or problems: a [GitHub issue](https://github.com/Kevinparra535/opencfmoto-ios/issues/new/choose).
Security issues: privately, as [SECURITY.md](SECURITY.md) explains. Changes to this page stay in the
repository's history.
