# Prueba en la moto — guía paso a paso

> **In English, in short:** this is the checklist for a first ride. Install the app (easiest: the public
> TestFlight beta, <https://testflight.apple.com/join/aWur6hxp>; or the free sideload IPA from Releases:
> [INSTALAR.md](INSTALAR.md#english)), pair the bike by scanning the dash QR, tap **Connect** with the
> engine off and compare what you see with the table in «En la moto». The «Autonomía (combustible)»
> section checks the fuel-range estimate: pick the model, log a full refuel, compare the app's km with
> the trip meter, and see the low-range dash alert once. With the sideload build you join
> the bike Wi-Fi yourself: the app shows the **"Join the bike Wi-Fi"** sheet (use the sideload row of
> the table). Then share the logs (Logs ▸ Share) in a
> [field report](https://github.com/Kevinparra535/opencfmoto-ios/issues/new?template=field-report.yml).

Esta guía es para la **primera prueba real** de RoadTrip con tu tablero CFMoto / Carbit.
Todo lo que se pudo probar sin moto ya pasó:

- **Más de 1900 pruebas automáticas.**
- **Comparación byte a byte del protocolo con la app Android**: en 6 escenarios se comporta igual
  (ver `docs/verification/pxc-differential.md`).
- **La app real en el simulador de iOS conectada a un tablero simulado**, sin violaciones del
  protocolo y con todo el video decodificable.

Lo que falta es lo que solo un iPhone y un tablero reales pueden confirmar: el Wi-Fi de la moto, el
permiso de red local, el codificador de video del teléfono y el comportamiento exacto de tu tablero.

## Antes de salir

1. **Instala la app** en tu iPhone. **La más fácil, gratis y sin Mac**: la beta pública de TestFlight
   ([INSTALAR.md](INSTALAR.md#testflight-la-beta-pública)); ya es Release y la variante completa (en la
   tabla, la fila de TestFlight). **Con tu Apple ID gratuito**: la versión sideload de Releases
   ([INSTALAR.md](INSTALAR.md)); es Release, pero la variante «free»: al Wi-Fi de la moto te unes tú en
   Ajustes (ver la tabla). **Sin Mac, con cuenta de pago**: tu propio TestFlight
   ([TESTFLIGHT.md](TESTFLIGHT.md)); esa build ya es Release y la variante completa. **Con Mac**:
   desde Xcode (README → *Compilar e instalar*), con `OCM_FLAVOR = full`, que permite que la app se
   una sola al Wi-Fi de la moto; para la moto compílala en **Release** (va más fluida) y ábrela desde
   la pantalla de inicio, sin el Mac.
2. **Abre la app una vez en casa** y completa la bienvenida: permiso de ubicación *Al usar la app* y
   precisa.
3. **Opcional, para probar sin moto**: en una computadora conectada a la misma Wi-Fi que el iPhone
   (Mac; Linux con `avahi-utils`; Windows con Python 3 y el servicio Bonjour de Apple) ejecuta
   `python3 tools/fakedash/fakedash.py --bonjour --ffplay --scenario cfdl16 --seconds 120`
   (`--ffplay` necesita ffmpeg: `brew install ffmpeg` en Mac, `sudo apt install ffmpeg` en Linux), empareja a mano tu Wi-Fi de casa en Garaje ▸
   *Ingresar Wi-Fi manualmente* y pulsa **Conectar** antes de 90 s (versión sideload u
   `OCM_FLAVOR = free`: si aparece «Conéctate al Wi-Fi de la moto», ya estás en tu Wi-Fi: toca
   **«Ya me he conectado»**). Si en una ventana de la computadora ves
   el mapa durante 2 minutos, toda la cadena funciona en tu iPhone (ver `tools/fakedash/README.md`).

## En la moto (con el motor parado y la moto segura)

1. Enciende el tablero y abre su pantalla de **conexión del teléfono / QR** (la misma que usa la app
   oficial de CFMoto). **Cierra la app oficial de CFMoto** en el iPhone, porque ocupa los mismos puertos.
2. En RoadTrip: **Escanear el código** (o el nombre de la moto arriba ▸ **Añadir moto**) → apunta al QR del
   tablero. Debe aparecer tu moto en el Garaje.
3. Si no se conecta sola, pulsa **Conectar**. En Inicio, un hilo sube paso a paso (Wi-Fi, tablero, mapa). Lo esperado, en orden:

   | Paso | Qué verás en el iPhone | Tiempo típico |
   |---|---|---|
   | Unirse al Wi-Fi (TestFlight, o Xcode con `OCM_FLAVOR = full`) | iOS pregunta «¿Conectarse a la red CFMOTO…?» → **Conectar** | 2–10 s |
   | Unirse al Wi-Fi (versión sideload, o Xcode con `OCM_FLAVOR = free`) | La hoja **«Conéctate al Wi-Fi de la moto»**: copia la contraseña con su botón (la copia dura 2 minutos), ve a Ajustes ▸ Wi-Fi, elige la red de la moto, pégala y vuelve a RoadTrip; sigue sola o toca **«Ya me he conectado»**. Si el iPhone ya estaba en la red de la moto, la hoja no aparece | a tu ritmo |
   | Red local | La primera vez, iOS pide **permiso de red local** → **Permitir** (imprescindible) | — |
   | Vinculando | «Vinculando al panel…» | 1–5 s |
   | En vivo | «Conectada» (verde), arriba la imagen en vivo del tablero, y **el mapa aparece en el tablero** | < 1 s |

4. Toca el tablero (si es táctil): botones **+ / −**, el **menú ⋮**, la **barra de búsqueda**.
   Toca también la **imagen del tablero** en Inicio: la abre en grande, con lo mismo que ve la moto.
5. Navega a un destino desde el iPhone (**¿A dónde vamos?** → elige → **Salir**) y comprueba en el tablero el cartel
   de giro, las distancias, la hora de llegada y la voz en el iPhone o el casco.
6. Para rodar: guarda el teléfono en **Modo bolsillo**. La app lo ofrece sola: 5 s después de
   **Conectar** o de **Ir** aparece la cuenta regresiva «Modo bolsillo en 5 s · Guarda el teléfono: el
   tablero sigue en vivo» y entra, salvo que toques **Quedarme aquí** o cualquier parte de la pantalla
   (también está el botón **Bolsillo** en Inicio). La pantalla queda negra, el teléfono no se bloquea y el
   tablero sigue recibiendo el mapa. Para salir, mantén presionado 1,5 s.
7. En una parada, apaga la moto un minuto y vuelve a encenderla: el iPhone no debe mostrar ninguna
   alarma. El estado dice «Moto apagada» y el mapa vuelve al tablero solo.

## Telemetría local (experimental)

El laboratorio escucha los mensajes que MotoPlay ya entrega a RoadTrip por Wi-Fi. El tablero y el
T-Box pueden tener interfaces distintas. Esta prueba no demuestra una conexión directa al T-Box.
La app mantiene sus fuentes habituales para la velocidad y la autonomía.

### Capturar sin tocar el teléfono durante el viaje

1. Con la moto estacionada, guarda cualquier resumen pendiente y detén la conexión de RoadTrip.
   Si se conecta sola, desactiva temporalmente **Ajustes ▸ Inicio y recuperación ▸ Conexión automática
   al iniciar**. Cierra la app oficial.
2. En **Registros ▸ Más (···) ▸ Telemetría local**, elige 5, 30 o 120 minutos. Puedes etiquetar la
   prueba como **Motor apagado**, **En ralentí** o **En ruta**. La etiqueta la eliges tú. El
   laboratorio no mide el movimiento ni usa el GPS para asignarla.
3. Pulsa **Iniciar captura** antes de conectar, cierra la hoja y conéctate como de costumbre.
   El reloj empieza al pulsar el botón. Antes de salir, guarda el teléfono. La captura acaba al
   cumplirse el tiempo, al terminar la sesión o si pulsas **Detener captura**. Un corte en la red
   dentro de la misma sesión no reinicia el reloj. Si iOS suspende la app puede haber huecos.
4. Una vez estacionado, revisa la actividad por minuto y los intervalos de cada comando. Guarda
   **Compartir resumen (JSON) ▸ Guardar en Archivos ▸ En mi iPhone** antes de borrar la captura
   o cerrar la app. Los resultados en memoria se pierden si iOS termina el proceso.
   El resumen omite los valores, los mensajes originales, las ubicaciones y los identificadores.
   Los registros generales son un archivo distinto.

### Qué captura necesito para la gasolina (versión 3)

La versión 3 del resumen añade **Nombres de campos**: por cada mensaje, los nombres de los campos que
trae (por ejemplo `data.oilLevel`), cuántas veces cambiaron, cuántos valores distintos tuvieron (hasta
16) y un rango aproximado (`0…100`, `0…8`…). **Nunca los valores.** Un nombre de ubicación, identidad,
red, contraseña o música (`lat`, `gps`, `vin`, `ssid`, `pwd`, `name`, `song`…) se omite con todo lo que
cuelga de él.

Para encontrar el nivel de gasolina y el encendido, comparte **tres** resúmenes JSON:

1. **Motor apagado, contacto puesto**, 5 minutos: lo que el tablero envía sin motor.
2. **En ruta**, 30 minutos o más, con el tanque bajando de verdad (sale mejor si empiezas cerca de
   lleno y el indicador baja al menos una barra).
3. **Después de tanquear**: una captura corta de 5 minutos justo al salir de la estación.

Con la moto estacionada, anota qué marcaba el indicador al empezar y al terminar cada captura
(barras o %). Compara cambios repetibles con el tablero. Un rango amplio o un nombre parecido por sí
solos pueden llevar a confundir dos lecturas. El JSON omite los valores y no permite reconstruir su
dirección ni su escala. Valida ambas por separado antes de añadir algo a `BikeSignalMap.confirmed`.
Si no aparecen nombres, solo sabemos que el detector no encontró campos exportables en los mensajes
admitidos durante esa sesión. La conexión Wi-Fi a MotoPlay no prueba que el teléfono hable con el T-Box.

### Comparar dos sesiones

En **Comparar capturas**, elige A como referencia y B como segunda prueba. Si acabas de detener
una captura, B ya contiene su resumen. Puedes elegir JSON de la build 8 (versión 1), de la versión 2
o de la versión 3, mezclados, de hasta 512 KiB cada uno. Se leen localmente. Los resúmenes
importados se descartan al salir del comparador. La **build 8** captura cinco minutos como máximo
y no incluye el comparador ni la actividad por minuto.

Compara el mismo canal y código. Busca campos candidatos nuevos y mensajes que se repitan con
contenido. La tasa por minuto usa la duración total, incluida la espera inicial. El tamaño del
mensaje por sí solo no demuestra que su contenido sea idéntico. El detector de la versión 2 busca
en más lugares, así que una diferencia entre versiones puede deberse al detector.

| Resultado | Interpretación |
|---|---|
| Sin mensajes | Comprueba que inició la proyección y que la captura estaba activa. |
| Sin inicio de conexión observado | La captura puede haber empezado después de conectar. |
| Todos los cuerpos vacíos | En esta ventana no hubo contenido para buscar lecturas. |
| Cero JSON analizados | Consulta cuántos se excluyeron por tipo o tamaño, cuántos parecían binarios y cuántos eran otros textos. |
| JSON analizados sin coincidencias | No se reconocieron las claves numéricas admitidas en las rutas examinadas. |
| Posibles lecturas | Contrástalas con el tablero en varias sesiones antes de interpretarlas. Un cero en reposo no valida una señal. |

### Alcance del informe v2 y v3

Se guardan como máximo 64 grupos por canal y código en total, con el primer y último segundo y
contadores de contenido por grupo. Los mensajes de grupos adicionales suman al total y a la actividad
por minuto pero se cuentan por separado como omitidos del análisis. Cada minuto con tráfico genera
una entrada, hasta 120. Solo se conserva la última lectura candidata en memoria por grupo y campo.

En control sin clasificar, RVINFO y PERIODIC_NOTIFY se revisan objetos JSON de hasta 4096 bytes.
Las claves numéricas admitidas son rpm, gear, speedKmh, fuelLevelPercent, coolantTempC y batteryVoltage.
Se recorren las secciones data, vehicle, telemetry, engine y sensors, con profundidad máxima de cuatro,
32 nodos y ocho elementos por lista. En CLIENT_INFO, REQ_CONFIGCAPTUREREXTEND y multimedia sin
clasificar se exige una sección explícita de vehículo, telemetría, motor o sensores. Si un mensaje
contiene valores distintos para la misma señal, esa señal se descarta. Se excluyen CHECK_SN, la
configuración de vídeo binaria, los toques y QUERY_SPEED (enlace Wi-Fi), entre otros. La etiqueta
«posibles datos binarios» solo indica que el contenido apto para inspección no parece texto UTF-8.
No se decodifican señales binarias.

En la versión 3, los mismos mensajes guardan además hasta 48 nombres de campo por grupo (los demás se
cuentan), con como mucho 96 nodos, profundidad seis, 32 claves por objeto y el primer elemento de cada
lista contado una vez por mensaje. Un nombre debe empezar por letra, tener hasta 32 letras, cifras o
guiones bajos, y no parecer un identificador (hexadecimal largo, seis cifras seguidas).

### Bluetooth de la moto (prueba independiente)

Esta prueba permite comprobar si el iPhone ve un anuncio Bluetooth LE de la moto y qué servicios ofrece al
conectarse. El ensayo funciona sin internet y sin abrir CFMOTO RIDE. No requiere una cámara ni otra
compra. Los avisos de Bluetooth del equipo de audio y las funciones de la cámara son independientes.

1. Estaciona la moto. Termina y guarda la captura Wi-Fi si está activa. Con el contacto puesto,
   abre **Registros ▸ Más (···) ▸ Telemetría local ▸ Bluetooth de la moto**. Elige **Motor apagado**.
2. Activa **Observar actividad durante 20 segundos**. Si lo dejas apagado, solo verás el catálogo.
   La opción de batería es independiente y no hace falta para comparar.
3. Pulsa **Buscar durante 15 segundos** y permite Bluetooth. Comprueba el nombre en tu tablero,
   elige solo tu equipo y confirma **Observar durante 20 segundos**. Mantén la pantalla abierta.
   Si solo aparece un anuncio o el nombre no coincide, termina la prueba.
4. Guarda **Compartir resumen Bluetooth (JSON)** en **En mi iPhone** como `ble-apagado.json`.
   Si hay muestras válidas de tipos únicos, toca **Conservar como A y repetir**. Si se interrumpió
   la observación, guarda el JSON y usa **Conservar resumen parcial como A y repetir** para
   revisar los dos diagnósticos. Mantén el mismo
   estado de MotoPlay para que solo cambie la condición que quieres estudiar.
5. Al aire libre y con la moto estacionada, repite con **En ralentí** y el mismo dispositivo.
   Comprueba que se ve el resumen A. Guarda `ble-ralenti.json` antes de salir.
   El estado del motor es una etiqueta que eliges tú. No se detecta automáticamente.

**Qué se mide.** Hay un minuto para elegir el dispositivo y hasta 15 segundos para cada fase
de conexión y consulta. El catálogo cubre hasta 24 servicios y 16 características por servicio.
Si lo pides, se consulta una vez el nivel de batería estándar del dispositivo (servicio `180F`,
característica `2A19`, hasta 8 segundos). El porcentaje solo aparece en pantalla.

La observación opcional cubre hasta ocho características compatibles. Usa los tipos ambientales
de temperatura, presión y humedad, la medición de ciclismo y pares de tipos sin identificar de
128 bits o del rango Fxxx. El tipo por sí solo no garantiza que pertenezca a la moto.
Se excluyen servicios incompletos y datos estándar de identidad o ubicación. Se hacen hasta
cuatro lecturas espaciadas en las características de solo lectura. Al empezar la observación
se solicitan primero las suscripciones temporales. Si una característica admite avisos o
indicaciones, la app se suscribe directamente, incluso cuando también admite lectura. Así se
evita esperar una lectura inicial y se cuentan los avisos solo tras confirmar la suscripción.
La app cuenta como máximo 256 muestras de 1 a 512 bytes por característica. No envía comandos
de control. Salir, cancelar, pasar a segundo plano o activar el bloqueo de movimiento detiene
la prueba y descarta las muestras en memoria.

**Cómo comparar.** En la misma pantalla, la segunda prueba indica si cambió la última muestra
de cada tipo que se pudo emparejar con A. Se requiere el mismo dispositivo y dos observaciones
completas. Una señal constante en cada ventana puede ser distinta entre A y B. El campo opcional
`differsFromReference` resume esa diferencia frente a la referencia en vivo. Si falta, no hay
una comparación de valores válida para esa característica.

**Comparar pruebas Bluetooth** acepta dos JSON con catálogo completo de hasta 256 KiB cada uno. La versión 1
(build 12) permite comparar categorías y recuentos. La versión 2 también permite comparar
propiedades, lecturas, avisos, tamaños y cambios dentro de cada prueba. La versión 3 registra
la operación afectada y el código de iOS cuando está disponible. Usa la misma instalación
para que coincidan las etiquetas locales. Los tipos duplicados se presentan sin emparejarlos.
Si el método de observación cambió entre versiones, se omite la comparación de actividad
de las características que admiten tanto lectura como avisos.

**Si se corta la conexión**, el resumen conserva los segundos observados, los contadores y los
diagnósticos disponibles. Se puede compartir en esa pantalla y abrir en el comparador, incluso
si es una prueba interrumpida de la build 13. Los dos informes se muestran por separado. Una
observación interrumpida nunca sirve como referencia de valores. La build 13 podía contar
una lectura aún pendiente como error y no guardaba el motivo de la desconexión.

En la versión 3, `diagnostics` contiene los problemas generales, incluida la desconexión.
En cada canal, `activity.issue` indica la operación afectada. `CBErrorDomain` y
`CBATTErrorDomain` conservan el código numérico. `noCode` indica que iOS no dio un código.
El código puede describir el síntoma sin identificar qué equipo provocó el corte.

| Resultado | Qué podemos concluir |
|---|---|
| Sin anuncio compatible | iOS no vio un nombre admitido en esa ventana. Puede haber Bluetooth clásico, otro nombre o un equipo que no se anuncia. |
| Solo anuncio | Se recibió un anuncio sin confirmar que acepte conexión. |
| Conexión incompleta | Revisa permisos, distancia y alimentación. Un error de entrada no equivale a cero servicios. |
| Servicios visibles | Compara categorías y contadores. Una propiedad de lectura o de avisos no confirma RPM, marcha ni nivel de gasolina. |
| `unconfirmed` | La suscripción quedó sin respuesta al interrumpirse la prueba (`interrupted`) o al agotarse el tiempo (`noResponse`). |
| `failed` | La suscripción falló o dejó de estar activa. Revisa el diagnóstico del canal. |
| `confirmed` | Se confirmó la suscripción. El contador `updates` indica cuántos avisos válidos se recibieron. |

`roadtrip-ble.json` usa un formato propio. El comparador de MotoPlay solo acepta los resúmenes Wi-Fi.
Solo los recuentos de avisos recibidos confirman actividad. Una suscripción confirmada puede quedar
en silencio. Un fallo de lectura tampoco equivale a un valor cero. El informe omite identificadores
de equipos, UUID, nombres, anuncios y valores. Un cambio puede ser un contador o un mensaje interno.
Para asignarle una unidad física se necesitan referencias independientes y resultados repetibles.

La [guía de Insta360 para CFMOTO](https://onlinemanual.insta360.com/x5/en-us/operating-tutorials/connect/cfmoto)
describe dos nombres para la X3 y confirmación por CFMOTO RIDE. Esa integración no acredita una API
para iPhone. RoadTrip no simula una cámara. La lectura opcional sigue el
[servicio de batería de Bluetooth SIG](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/BAS_v1.1/out/en/index-en.html).

## Apple Music en el tablero

Actívalo **en casa o con la moto parada**: Ajustes ▸ **Apple Music en el tablero** ▸ **«Mostrar Apple
Music en el tablero»** y permite **Multimedia y Apple Music**. Si el interruptor ya está activado y
aparece **«Permitir el acceso a Multimedia y Apple Music»**, tócalo (iOS aún no lo había preguntado).
Solo funciona con la app **Música** de Apple: iOS no deja ver lo que suena en Spotify u otras apps.

Comparte los registros (líneas `MUSIC` y `BTN`). No llevan títulos, artistas ni identificadores: cada
canción es un código que cambia en cada arranque de la app, por ejemplo
`state paused track=p3f9a01c2 other=1` (`other=1`: iOS oye otro audio, o todavía el final de la
canción justo tras una pausa).

1. **Permiso**: el texto del aviso de iOS. Con **No permitir** no aparece música en el tablero;
   actívalo luego en Ajustes de iOS ▸ RoadTrip ▸ **Multimedia y Apple Music** y, al volver a la
   app, aparece la portada sin reiniciarla.
2. **Una canción descargada**: la portada en el recuadro del mapa (abajo a la derecha), la barra de
   progreso y, al tocarlo, la hoja **Música** con ⏮ ⏯ ⏭. **Pausar con ⏯ deja la hoja abierta** y
   ⏯ la reanuda. ⏮ con más de 3 s de canción vuelve al principio; con menos, va a la anterior.
   Al pasar de canción con ⏮ o ⏭ la hoja sigue abierta en el mismo botón; si el registro muestra
   `no song in the reading`, iOS dio un instante sin canción y el tablero siguió con la anterior.
3. **Una canción en streaming** que no está en tu biblioteca: si sale la portada (registro
   `artwork source=mp`, `musickit` o `none`, y `ms=`). Repítelo con los **datos móviles desactivados
   para RoadTrip** (Ajustes de iOS ▸ Datos móviles).
4. **Una radio o emisora en directo**: sin barra ni tiempos, con el título.
5. **Música en primer plano y RoadTrip en segundo plano**: al pasar de canción en Música, el
   tablero cambia en unos 2 s; el ⏯ del tablero funciona.
6. **Tablero sin táctil** (Ajustes ▸ «Desactivar pantalla táctil») **con el mando multimedia del
   teléfono activado** (Controles): ◀ lleva al recuadro (el aro blanco lo rodea; sin recuadro, ◀ es el
   botón ⋮ y ◀ ★ ★ abre el menú y elige «Recentrar»: nada termina ni cambia la ruta), ★ abre la hoja,
   ★ pone la música → aviso «Los botones del manillar controlan ahora Apple Music» y la hoja se
   cierra; los botones pasan de canción. ★ en el manillar pausa la música → aviso «Los botones del
   manillar vuelven a controlar el tablero» (registro `handlebar buttons back on the dash`). Dos ▶
   rápidos son dos pasos, igual que dos lentos (antes abrían el menú). Un aviso de voz con
   música baja la música sin pararla.
7. **Spotify con Música en pausa**: si Spotify ya sonaba al abrir el tablero, no aparece el recuadro;
   si empieza después, el recuadro se va a los 3 s (registro `other audio for 3 s: song hidden`). Un
   sonido corto de otra app no lo quita.
8. **Navegando**: la hoja Música se cierra sola unos 200 m antes de un giro y tras 10 s sin tocarla
   en marcha; con la moto parada sigue abierta.
9. **Bloquear y desbloquear el iPhone**: lo que muestre el tablero bloqueado (el mapa en vivo con el
   codificador de RoadTrip, o la imagen fija «Mapa en pausa», ver la sección siguiente) y, al
   desbloquear, el recuadro correcto.

## Tablero: botones, terminar la ruta y modo noche

Con la moto parada y navegando hacia un destino, con el mando multimedia del teléfono activado:

1. **El foco por defecto** es el botón de recentrar (⌖), con un aro blanco alrededor: ★ solo recentra.
   Ya no hay botón «Fin» en la tarjeta de abajo ni la columna ALT.
2. **Dobles pulsaciones**: dos ★ rápidos cuentan como uno; más lentos, dos. Dos ▶ o dos ◀ mueven
   siempre dos pasos, rápidos o lentos: cada pulsación cuenta. Un doble nunca hace otra cosa. El texto del tablero (donde sale la canción) dice «< > mover  * elegir».
3. **Terminar la ruta**: ★ sobre el mapa abre el menú en «Recentrar» (★ ahí solo recentra el
   mapa); baja hasta «Terminar la ruta…» (lo último de la sección Viaje, después de «Recalcular ruta»)
   y pulsa ★: sale «¿Terminar la ruta?» con
   **Seguir** marcado. ★ deja la ruta; ▶ ★ (Terminar) la termina. Sin tocar nada, la tarjeta se va
   sola a los 8 s y la ruta sigue.
4. **Cambiar de ruta**: con una ruta en marcha, busca otro destino y pulsa **Ir**: pregunta
   «¿Cambiar de ruta?» con **Seguir** marcado.
5. **Al llegar**: la tarjeta abre en **Listo** (★ la cierra). «Estacionar aquí» solo guarda el
   lugar; pulsarlo dos veces no lo borra.
6. **Velocidad y límite** siempre a la vista, también con el menú, la búsqueda o la hoja Música
   abiertos, y en el mismo sitio con o sin señal de límite.
7. **Modo noche en AUTO**: el mapa pasa a oscuro al ponerse el sol donde estás (ya no a las 19:00 ni
   con el modo oscuro del iPhone), y la barra de búsqueda y la hoja de búsqueda se vuelven oscuras.
   Apunta la hora a la que cambió.
8. **El mapa**: gris claro de día y gris oscuro de noche, con la ruta bordeada y la flecha blanca.
   Dinos si se lee bien a pleno sol.
9. **Diseño Horizonte** (Ajustes ▸ Diseño del tablero; viene activado): lejos del giro, una tarjeta
   pequeña arriba a la izquierda («→ 2,4 km Av. Calle 26»); a 300 m crece, con la flecha ámbar, la
   distancia grande, «luego …» si viene otro giro pronto y una barra que se vacía al llegar al giro. Abajo a
   la izquierda, la llegada («14:31 llegada · 103 km · 2 h 03»). No dibujamos velocidad (la da la moto) y el
   límite va arriba a la derecha. Comprueba que el aviso de **SIDE STAND** de la moto no tape nada nuestro y
   dinos si prefieres el diseño **Clásico**.
10. **Sin botones en el mapa** (Ajustes ▸ «Botones del mapa en el tablero», viene desactivado): en el
    tablero no hay barra de búsqueda, ni botones de zoom o menú, ni el recuadro de la canción; eso se
    toca en el deck. Sobre el mapa, las flechas y la rueda no hacen nada y **★ abre el menú** en «Recentrar»
    (para terminar la ruta sin el teléfono); si el deck muestra el perfil en el tablero, el primer ★ trae el
    mapa y el segundo abre el menú. Dinos si echas algo de menos.
11. **Qué ve la app de tus botones** (Ajustes ▸ Controles): con el mando multimedia activado, una línea dice si
    RoadTrip tiene los botones o los tiene otra app que está sonando, y otra si ▲/▼ pueden llegar. Con los
    audífonos o el intercomunicador sonando no llegan: iOS solo comparte el volumen de la salida en uso. En una
    moto que solo envía ★ aparece «Usar solo ★»: ★ mueve, ★★ elige y, en el mapa, ★★ abre el menú.

## Inicio: el deck, puesto de pie

1. **Lista**: tu autonomía, el clima de ahora y tres lugares a un toque. El ámbar es siempre el paso siguiente.
2. **Un destino**: toca un lugar. Mira la llegada «si sales ahora» y «Antes de salir» (lluvia, frío, gasolina); luego
   **Conectar y salir**.
3. **En ruta**: la imagen de la moto, llegada, lo que falta y si te alcanza. **Gira el teléfono**: se abre el deck.
   Mantén «Mantén para salir» para volver; no debe abrirse otra vez solo.
4. **En una parada** con la moto apagada: cuánto falta y qué ponerte antes de seguir. Al encender, sigue sola.
5. **Al llegar**: el resumen (camino, tiempo en marcha, lo más alto). Compáralo con el trip de la moto.
6. **Con poca gasolina**: la zona punteada es lo que alcanzas, más o menos, sin entrar en reserva. Dinos si es realista.
7. **¿Qué ve la moto?** (arriba a la derecha sin conexión, o la etiqueta sobre la imagen): mapa o espejo.

## Deck: el iPhone en horizontal con botones grandes

Con el iPhone en el soporte, en horizontal, y la moto parada:

1. **Se abre solo**: conecta con el iPhone ya en horizontal (sin el bloqueo de rotación). Al verse el
   mapa en el tablero, el iPhone muestra el deck en vez de la cuenta atrás del modo bolsillo. Con el
   bloqueo de rotación puesto, ábrelo desde Inicio ▸ **Deck**: gira a horizontal igual.
2. **Mapa · Ruta · Música** arriba cambia lo que muestra el tablero: «Ruta» con una ruta en marcha
   enseña la ruta entera y se queda así (no vuelve sola a los 12 s); «Mapa» la vuelve a centrar.
   Sin ruta, «Ruta» enseña Casa y tus favoritos: cada uno abre la vista previa en el tablero.
3. **Responde desde el deck**: con una vista previa, **Ir**; con «¿Terminar la ruta?», **Seguir con la
   ruta** o **Sí, terminarla**; al llegar, **Listo** o **Estacionar aquí**. El tablero debe hacer lo
   mismo que con el manillar.
4. **Música**: con Apple Music activado, Anterior / Reproducir / Siguiente; el tablero abre su hoja
   Música. Si la hoja se cierra sola, el deck vuelve a «Mapa».
5. **Bloqueo**: la pantalla no se apaga sola con el deck. Bloquea con el botón lateral: el tablero
   sigue en vivo como siempre. Al desbloquear vuelve el deck.
6. **Salir**: mantén «Mantén para salir» 1 s. Un toque corto no sale. «Bolsillo» pasa al modo bolsillo.
7. Dinos si los botones se aciertan con guantes, si algo se lee mal a pleno sol y qué botones
   cambiarías.

## Avisos en marcha y paradas

Con una ruta de **Mis rutas** que tenga dos o tres paradas y algo de montaña:

1. **Al salir**, con señal, espera un minuto en el deck ▸ **Ruta**: arriba la próxima parada, a qué hora llegas y a qué
   hora sales; en la gráfica, las paradas con su número y las curvas cerradas en rojo.
2. **Curvas**: el tablero avisa unos 12 segundos antes de una curva que sorprende. En medio de un puerto, donde todo son
   curvas, no avisa de cada una: solo de las que cierran mucho más. Dinos si te faltó alguna o si sobraron.
3. **Subidas y bajadas largas**: una tarjeta de 12 segundos al empezar.
4. **Al acercarte a una parada**, la tarjeta «Tu parada». Quieto unos segundos en ella, el deck cuenta el tiempo que te
   queda: prueba **10 min más** y **Seguir ahora**. Apaga la moto allí y enciéndela: debe seguir hacia la siguiente.
5. **Pasa de largo una parada**: el deck pregunta si vuelves; el tablero no dice nada.
6. **Paradas** (moto detenida): arrastra una por los puntos de la izquierda y prueba **Mejor orden**.
7. **En el planificador del iPhone**, mueve varias paradas seguidas. La lista, los números del mapa y las horas deben
   decir siempre lo mismo; si la lista se queda con el orden viejo, haz una captura.

## Autonomía (combustible)

La moto no le envía a la app ningún dato de gasolina: la app **estima** la autonomía con el tanque de tu
moto y los km que mide el GPS desde tu última carga, mientras está conectada a la moto. Siempre sale con
«~», redondeada hacia abajo y contada hasta la reserva (en la 450MT, los 2,8 L a los que el manual dice que se enciende
la luz: 16 % del tanque; en otras, 12 % si no la cambias), nunca hasta vaciar el tanque. **El indicador de la moto manda.** Todo se escribe en el iPhone y solo con la moto
parada: en marcha la app no deja escribir y dice «Detente para…».

1. **Elige tu moto** después de la primera conexión. En Inicio, bajo «Autonomía», aparece
   **«¿Cuál es tu moto?»** (nunca una ventana que se abra sola; con la moto andando no sale). Detenido, tócalo: con una 450MT la lista empieza por **CFMOTO 450MT** (tanque 17,5 L, ~20,5 km/L). Revisa
   el tanque, el rendimiento y la reserva y toca **Guardar**. Anota si tu modelo estaba en la lista y en
   qué lugar. (Si tocaste **Luego**, está en Garaje ▸ tu moto ▸ Combustible ▸
   **Elegir moto**.)
2. **Registra una carga llena** al llenar el tanque: **Cargué gasolina** ▸ **Lleno** ▸ litros y precio
   si quieres ▸ **Guardar**, y reinicia el trip de la moto. La tarjeta muestra la autonomía (con una 450MT
   recién llena, unos «~300 km hasta la reserva») y debajo **«Carga registrada · Deshacer»** durante 10 s.
   Toca **Deshacer** una vez: la carga desaparece del Historial de cargas (Garaje ▸ tu moto ▸
   Combustible). Vuelve a registrarla. Si cargaste **antes de conectar** y ya rodaste, abre
   **¿Cargaste hace rato?** y escribe los km desde que cargaste: la autonomía resta justo esos km (con
   una 450MT llena y 40 km, «~260 km hasta la reserva»), sin «?».
3. **Rueda conectado** (Conectar y Modo bolsillo) al menos 30 km. Al llegar, compara en la tarjeta
   «Desde tu última carga: N km» con el **trip de la moto**, y la autonomía con el **indicador de
   gasolina** de la moto. Anota los números: unos pocos % de diferencia son normales (el GPS mide algo
   menos en las curvas cerradas).
4. **Caminar lejos de la moto**: apaga la moto, espera **4 minutos** (los primeros 3 la app espera a que
   vuelva el Wi-Fi), camina 500 m o más con el iPhone y vuelve. Al reconectar, «Desde tu última carga» no
   debe haber crecido por la caminata.
5. **Aviso de autonomía baja**, con la moto parada y conectada (por ejemplo, justo antes de cargar
   gasolina): Garaje ▸ tu moto ▸ Combustible ▸ **Corregir nivel** ▸ **1/4** ▸ **Guardar**. En unos
   segundos el tablero muestra **una vez** «Autonomía baja: ~30 km hasta la reserva» (con una 450MT)
   durante 6 s, debajo de la barra de arriba, sin tapar la velocidad ni el límite; con los avisos de voz
   activados se oye «Autonomía baja. Unos 30 kilómetros hasta la reserva.». No se repite. En modo
   espejo solo se oye. Si corriges el nivel antes de conectar, el aviso se oye en cuanto la app cuenta
   km y sale en el tablero cuando este ya muestra el mapa (nunca mientras dice «Reconectando…» ni con el
   iPhone bloqueado en la imagen de espera).
   - **Nunca encima de una tarjeta** (opcional, con una ruta en marcha): deja lista en el iPhone la
     pantalla de **Corregir nivel** con **1/4** elegido, sin guardar. En el tablero abre ⋮ ▸ «Terminar la
     ruta…» y, con la tarjeta «¿Terminar la ruta?» abierta, toca **Guardar** en el iPhone. El aviso
     **no** sale encima de la tarjeta: sale cuando se cierra (Seguir, o sola a los 8 s). La voz no
     espera a la tarjeta, pero nunca corta una indicación de giro: espera a que termine.
6. **En reserva**: sube la **Reserva** al 30 % (Garaje ▸ tu moto ▸ Combustible). La tarjeta pasa a «En
   reserva» y en unos segundos el tablero dice una vez «En reserva: carga gasolina pronto» (la voz:
   «Estás en reserva. Carga gasolina pronto.»).
7. **Una carga vuelve a armar el aviso**: vuelve a poner la reserva en 16 % (o la que tenías) y, al llenar el tanque,
   registra la carga llena (paso 2). La tarjeta vuelve a «~… km hasta la reserva» y el próximo aviso
   saldrá cuando la autonomía vuelva a bajar. Si no vas a cargar ahora, borra el «Ajuste de nivel · ¼»
   del Historial de cargas (desliza ▸ **Eliminar** ▸ «¿Eliminar este ajuste de nivel?»): la autonomía
   vuelve a contar desde tu última carga. Con la luz de reserva de la moto encendida, **Corregir nivel**
   ▸ **Reserva** deja la tarjeta en «En reserva».
8. **Sin GPS preciso** (en casa, con la moto encendida y parada): en Ajustes de iOS ▸ RoadTrip ▸
   Ubicación, desactiva **Ubicación exacta**, conecta y espera 2 minutos. La tarjeta muestra la cifra
   con «?» y «La app no pudo medir los km (sin GPS preciso). Revisa el indicador de la moto.». Vuelve a
   activar **Ubicación exacta**; si el aviso sigue, se quita con tu próxima carga o con **Corregir
   nivel**. Con **Ubicación exacta** activada pero bajo techo (en casa, en un garaje subterráneo), la
   cifra sale con «?» mientras no hay buen GPS; si desconectas sin haber movido la moto, la «?» se va
   (la app no perdió km). Si la moto se movió o no llegó ninguna posición, la «?» queda hasta tu próxima
   carga.
9. **Ruta**: en **Mapa** busca un destino. Bajo las rutas aparece una línea con el ícono de gasolina: «Llegas con
   ~N km antes de la reserva», «Justo: carga antes de salir» o «Necesitas cargar gasolina en el
   camino». Dinos si cuadra con lo que esperabas.

10. **Con pasajero y maletas**: en Garaje, «Cómo vas», pon tu peso con el equipo y toca cómo vas casi siempre: la
    autonomía de Inicio cambia al momento. Si sales con pasajero o cargado, anota cuántos km hiciste con el tanque: con
    eso ajustamos la regla (hoy, 8 % menos por un pasajero de 65 kg y 7 % menos con maletas).
11. **Cómo ir**: en Viajes ▸ una ruta ▸ «Cómo ir», activa **Destapado** y mira si la ruta que sale va por asfalto por
    donde tú conoces. El mapa no sabe el estado de todas las vías: dinos en qué tramo se equivocó. Mira también si
    **Divertida** te lleva por curvas que valen la pena.
12. **Lo que marca la moto**: Garaje ▸ tu moto ▸ **Autonomía y gasolina** ▸ **Escribe lo que marca la moto**. En la 450MT
    la autonomía en km está en la segunda pantalla de información del tablero, junto al promedio. Escríbela, rueda 30 km o
    más y escríbela otra vez sin haber cargado: la página dice cuánto promete tu moto y cuánto rinde. Dinos ese número y si
    la autonomía de la moto llega a 0 en la reserva o con el tanque vacío: la app supone que es con el tanque vacío.
13. **Medio tanque**: con la mitad del tanque, el tablero lo dice una vez y, con una ruta, el deck propone una gasolinera
    **antes** de llegar a la mitad. Al cargar allí, di si había extra: la próxima vez la app lo tiene en cuenta. Si prefieres
    un cuarto, o solo la reserva, cámbialo en la misma página.
14. **Adaptador de diagnóstico** (opcional y experimental): necesitas un ELM327 que diga **Bluetooth LE** o 4.0. Con la
    moto apagada, conéctalo al puerto de diagnóstico (bajo el asiento), abre el contacto y entra en **Nivel por Bluetooth**.
    Si sale un nivel, compáralo con el indicador antes de tocar **Sí, usarlo**. Si dice «Esta moto no da su nivel por
    aquí», cuéntanoslo: también sirve. Desconéctalo si dejas la moto varios días.

## Viajes de varios días y compartir

1. **Varios días**: prepara una ruta larga en Viajes ▸ **Por hacer** y abre **Varios días**. Pon cuántas horas quieres
   manejar por día y mira dónde propone dormir. Dinos si los pueblos tienen sentido y si de verdad hay dónde quedarse.
2. **Compartir**: en una ruta ▸ **Compartir**, que otro iPhone con RoadTrip lea el código con **Traer una ruta** ▸
   **Escanear su código**. Debe salir la misma ruta con sus paradas, y sin tu casa.
3. **El enlace**: mándalo por el chat que uses y ábrelo en el otro teléfono. Si la página dice que llegó sin la ruta, dinos
   qué aplicación lo cortó.
4. **Archivo y GPX**: abre el GPX en otra app de mapas y revisa que el camino sea el mismo.

Para quien publica una build con el catálogo de combustible: antes de subirla a TestFlight, abre en
`Packages/OpenCfMotoKit/Sources/OpenCfMotoCore/Fuel/FuelCatalogData.swift` cada `tankSource` —primero las
filas de prensa (`tankKind: .published`): 700MT 18 L, 800NK Advanced, X-Cape 650, X-Cape 700 y
Seiemmezzo— y cada `consumptionSource`. Comprueba los litros, y que cada rendimiento (`seedKmPerL`) sea
igual o menor que la cifra más baja de uso real en esa página y en las otras pruebas publicadas del
mismo modelo (la regla de la semilla: la prueba independiente más baja, redondeada hacia abajo). Revisa
sobre todo el **Seiemmezzo** (19,5 km/L por una cifra de autopista): si la prueba de Autotrader UK
(«just over 50 mpg» UK medidas de lleno a lleno, unos 17,7 km/L) se confirma, baja su semilla a 17,5 y
cítala; si no, a 19,0 por la cifra de MCN (54 mpg UK). Las cifras se tomaron del texto de los resultados
de búsqueda, no de la página misma.

## Teléfono bloqueado: prueba de campo (fase 1)

Con el iPhone bloqueado la app sigue mandando el mapa: primero intenta el codificador de vídeo por
software de iOS y, si iOS lo rechaza, usa **el codificador propio de RoadTrip** (`cpu-swift`). Si
ninguno sirve, el tablero muestra la imagen fija «Mapa en pausa» (sin números; los botones del
manillar no hacen nada mientras se ve). Con el teléfono bloqueado el mapa va a 8 imágenes por
segundo como máximo y baja a 5, 3 o 2 si el teléfono se calienta, está en modo de bajo consumo o
con poca batería; con la batería por debajo del 10 % sin cargar, o muy caliente, pasa a «Mapa en
pausa» y vuelve solo cuando todo está bien un minuto. Ajustes ▸ **iPhone bloqueado** permite elegir
otra opción (solo el de iOS, solo el de RoadTrip o la imagen en pausa). Los registros apuntan qué
codificador usó, cuánto tardó cada imagen (`enc=…ms`), cuánta CPU (`cpu=…%`) y si el Wi-Fi, el enlace,
el GPS y la brújula siguieron vivos.

Antes de salir:

1. Instala la última versión: con TestFlight o, si usas la versión sideload, el IPA nuevo de
   Releases con la misma herramienta y el mismo Apple ID ([INSTALAR.md](INSTALAR.md#actualizar)).
2. En Ajustes de iOS ▸ RoadTrip:
   - Ubicación: «Mientras se usa la app», con «Ubicación exacta» activada;
   - «Red local» activada;
   - «Actualización en segundo plano» activada.
3. Desactiva el Modo de bajo consumo. Apunta si tienes activados los botones del manillar.

En la moto, parada y segura, con el contacto puesto:

4. Conecta y espera a ver el mapa en el tablero, sin menú ni hoja abierta (abajo a la derecha se ve
   la hora).
5. En Registros ▸ «Diagnóstico del enlace», activa «Grabar el video enviado al tablero» (si ya está
   activado, desactívalo y vuelve a activarlo: así empieza una grabación nueva). A los 5 segundos,
   bloquea el iPhone con el botón lateral y apunta la hora.
6. Mira el tablero a los 30 s, a los 2 min y a los 10 min. Con la moto parada el mapa en vivo no
   se mueve: lo que cambia es la **hora del tablero** (abajo a la derecha), una vez por minuto.
   ¿Qué ves?
   - el mapa sin aviso y la hora del tablero avanza (en vivo);
   - «Mapa en pausa»;
   - el mapa sin aviso y la hora no avanza (imagen congelada);
   - sin imagen o desconectado.
7. Desbloquea. ¿Vuelve el mapa en menos de 5 s? Enseguida, antes de volver a bloquear y en este orden:
   - desactiva «Grabar el video enviado al tablero» si sigue activado (se desactiva solo al llegar a
     los 600 fotogramas) y toca **«Compartir la grabación»**: la app solo ofrece la última grabación,
     y compartir antes el registro puede borrarla;
   - después, Registros ▸ **Compartir**.

   Si al desbloquear la app se abrió de nuevo (iOS la cerró), la grabación de esa condición ya no está,
   pero el registro sí: compártelo enseguida, antes de la siguiente condición.
8. Repite los pasos 4 a 7 en estas condiciones:
   - **A:** iPhone cargando;
   - **B:** sin cargar;
   - **C** (opcional): con los botones del manillar activados.
9. Al terminar, envía las horas, lo que viste en cada momento, el % de batería al empezar y al terminar,
   y si el iPhone se calentó.

Qué significa cada resultado (con el iPhone bloqueado):

- **El mapa en vivo** (sin aviso y la hora del tablero avanza; con la moto parada el mapa no se
  mueve): lo que buscamos. El registro dice con qué codificador (`encoder vt-sw` el de iOS,
  `encoder cpu-swift` el de RoadTrip) y cuánto gasta: compártelo igual, aunque haya ido bien.
- **«Mapa en pausa»**: ningún codificador sirvió, o el control de batería y temperatura lo pausó;
  la app siguió viva y respondió al tablero. El registro dice por qué (líneas `[bg] try …` y
  `[bg-budget] …`).
- **La imagen congelada** (el último mapa, sin el aviso, y la hora del tablero no avanza): la app
  dejó de recibir peticiones del tablero, no tenía imagen de pausa para esa pantalla, o el tablero
  no muestra el vídeo nuevo; el registro lo dice.
- **Sin imagen o desconectado**: iOS cortó el Wi-Fi del tablero o paró la app. Repite con el iPhone
  cargando (condición A).
- Para rodar, **Modo bolsillo** sigue siendo lo fiable: pantalla negra y el teléfono no se bloquea.

## Si algo falla

- **Comparte los registros**: Registros ▸ **Compartir**. Los datos sensibles van ocultos por defecto.
  Para un fallo concreto usa **Informar de un problema**, que adjunta el diagnóstico.
- **Graba lo que se envía al tablero**: Registros ▸ **«Grabar el video enviado al tablero»**.
  Actívalo y reproduce el problema; si sigue activado, desactívalo (se desactiva solo al llegar a los
  600 fotogramas). Luego toca **«Compartir la grabación»** para enviar el archivo `.h264`. Se puede
  analizar con ffmpeg.
- **Prueba la compatibilidad**: si el tablero **no conecta** o **corta el enlace**, activa Ajustes ▸
  **Compatibilidad ▸ «Identificarse como teléfono Android»** y reconecta. Es la única diferencia
  con la app Android en lo que se envía al tablero.
- **Perfil del tablero**: si la imagen se ve cortada, estirada o en la orientación equivocada,
  elige el modelo exacto en Ajustes ▸ **Perfil de moto** y ajusta **Márgenes de la pantalla…**.
- **«Cierra la app oficial de CFMoto»**: otra app ocupa los puertos 10920–10922. Ciérrala desde el
  selector de apps y pulsa **Reintentar**.
- **«El acceso a la red local está desactivado»**: Ajustes de iOS ▸ RoadTrip ▸ **Red local** → activar.
- **«Algo en el teléfono bloquea el Wi-Fi de la moto (VPN, restricción de datos o filtro)»**: la red
  local está permitida, pero iOS cortó igualmente la conexión con el tablero. Desactiva la VPN (o su
  opción de bloquear el tráfico fuera de la VPN), los filtros de contenido o la restricción de datos
  Wi-Fi para RoadTrip, y vuelve a conectar. La app lo reintenta sola cada 20 s.
- **«El teléfono bloqueó la conexión con el tablero»**: iOS no dijo por qué. Revisa las dos cosas de
  arriba (red local activada, ninguna VPN ni restricción) y comparte los registros.
- **Versión sideload: la hoja «Conéctate al Wi-Fi de la moto» no se cierra al volver de Ajustes**:
  esta versión no lee el nombre de la red y reconoce la de la moto solo por su dirección. Comprueba
  en Ajustes ▸ Wi-Fi que el iPhone está en la red de la moto (no en la de casa) y toca **«Ya me he
  conectado»**.
- **Versión sideload: «Ningún tablero respondió en este Wi-Fi…»**: lo más probable es que el iPhone
  siga en el Wi-Fi de casa (por ejemplo, tocaste «Ya me he conectado» sin cambiar de red): la app no
  puede distinguirlas. Únete a la red de la moto en Ajustes ▸ Wi-Fi (la contraseña está en
  **Garaje ▸ tu moto**), vuelve, toca **Detener** y luego **Conectar**. Si el iPhone ya estaba en la
  red de la moto, abre en el tablero su pantalla de conexión / QR.
- **Pulsaste Conectar justo cuando la app ya conectaba sola**: ese toque no la detiene (cuenta como
  Conectar). Para detenerla, vuelve a pulsar.
- **La autonomía no cuadra con el indicador de la moto**: el indicador manda. Revisa en Garaje ▸ tu
  moto ▸ Combustible que el modelo y el tanque son los tuyos, y registra tus llenos con litros: con dos
  llenos con litros la app mide el rendimiento real de tu moto. Si rodaste sin la app, toca **Corregir
  nivel** con lo que marca el indicador.
- **El tablero muestra «Mapa en pausa» con el iPhone bloqueado**: mira Ajustes ▸ **iPhone
  bloqueado** (con «Imagen en pausa» es lo esperado) y el % de batería y la temperatura del teléfono
  (ver «Qué significa cada resultado» en la prueba de campo de arriba). Para rodar sin dudas, usa
  **Modo bolsillo** en lugar de bloquear.

## Qué me ayuda saber de tu prueba

1. Modelo de moto y año, y el texto que aparece en el tablero en la pantalla de conexión.
2. Cómo la instalaste (versión sideload, TestFlight o Xcode), hasta qué paso de la tabla llegaste y
   cuánto tardó cada uno.
3. Si el mapa se ve completo, nítido y fluido, y si los toques responden en el lugar correcto.
4. **Espejo con el iPhone en horizontal** (por ejemplo, un vídeo de YouTube a pantalla completa): si
   la imagen se ve derecha en el tablero girando el iPhone hacia un lado y hacia el otro. Y con los
   **botones del manillar** activados, si el recuadro de música del tablero dice «RoadTrip < > move»
   sin cuadros vacíos.
5. **Autonomía**: el modelo que elegiste, si estaba en la lista (y en qué lugar), el **ID de modelo** de
   Garaje ▸ tu moto, y en cada lleno los litros, los km de la app y los del trip de la moto, y lo que
   marcaba el indicador. Los precios no hacen falta.
6. El archivo de registros compartido (y el `.h264` si algo se ve mal).
