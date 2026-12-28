# Análisis local de viajes

En **Viajes → Hechos → Análisis de viajes** puedes revisar el día de tu último viaje o elegir semana,
mes y año. Las flechas saltan al siguiente periodo que tenga viajes. Toca una barra para ver la
distancia. Para analizar solo un trayecto, abre su ficha y elige **Análisis de viajes**.

El análisis funciona sin internet con los viajes guardados en RoadTrip, incluidos los anteriores a
esta función. Incluye todos los viajes locales. El archivo de un viaje no contiene un identificador
de moto. Si usas dos motos, sus viajes aparecen juntos en el resumen del periodo.

Para guardar nuevos viajes se mantiene la grabación manual y el registro automático durante la
proyección del mapa cuando esa opción está activa. Que iOS se conecte al Bluetooth de la moto, por sí
solo, no inicia una grabación. No se consulta el historial de CFMOTO RIDE.

### Conexión al encender la moto

Si la moto figura como dispositivo del iPhone, crea una [automatización de Bluetooth en Atajos](https://support.apple.com/es-lamr/guide/shortcuts/apde31e9638b/ios).
Elige la moto y la acción **Iniciar viaje de RoadTrip**. Antes del primer uso autoriza la ubicación.
La acción abre la app para activar el GPS sin necesitar la proyección. iOS puede requerir desbloquear
el teléfono. Comprueba el indicador de grabación antes de salir. Una reconexión conserva el viaje en curso.

Al terminar, usa **Finalizar viaje de RoadTrip** desde Atajos o detén la grabación en Viajes.
La acción de cierre solo actúa sobre grabaciones iniciadas por Atajos. No se presupone que iOS ofrezca
un disparador de desconexión. Una grabación iniciada con Atajos continúa si se pierde el Bluetooth.
Se guardan tramos de al menos 100 m y 15 s en movimiento. El grabador puede separar tramos tras más
de tres minutos de inactividad.

### Sensores del iPhone

1. En **Viajes → Hechos → Sensores del iPhone y atajos**, con la moto detenida y vertical, fija
   el iPhone con la pantalla hacia ti y pulsa **Calibrar iPhone en el soporte**. Mantén el conjunto
   quieto unos dos segundos. Una pantalla casi horizontal no permite determinar el eje de avance.
2. Inicia la grabación antes de diez minutos o calibra durante una grabación con la moto detenida.
   La calibración dura una grabación. Si cambias el soporte, desactiva los sensores y repite el proceso.
   Si falla, el GPS sigue funcionando. Sin calibrar se conserva el flujo de los viajes anteriores.
3. Después de parar, abre el viaje y **Análisis de viajes**. Selecciona velocidad, aceleración o
   inclinación estimada por GPS. Si hay lecturas del teléfono, también aparecen inclinación,
   aceleración longitudinal y velocidad de giro del iPhone. Los ángulos y giros positivos apuntan
   a la derecha. Usa las flechas para recorrer eventos o toca la gráfica para ubicar una muestra.
   El marcador indica la confirmación, que puede ser posterior al inicio de la maniobra.
   El trazado se dibuja localmente. **Ver muestra en el mapa** abre MapKit y puede usar la red.

[Core Motion](https://developer.apple.com/documentation/coremotion/cmdevicemotion) proporciona
gravedad, aceleración sin gravedad y velocidad angular. Durante la calibración se obtiene la vertical
y se proyecta la normal de la pantalla hacia delante sobre la horizontal. Se muestrea a unos 10 Hz.
Cada punto GPS puede conservar la media de hasta 600 ms anteriores, con al menos tres muestras
y separaciones máximas de 250 ms. Las muestras crudas se descartan. La extensión opcional
`phoneMotionV1` del archivo local guarda índice del punto, grados, m/s² y grados/s. El GPX no cambia.
Las interrupciones de iOS, el soporte, la aceleración lateral y las vibraciones afectan las estimaciones.
Los sensores del iPhone no miden directamente el ángulo del chasis.

## Cómo interpretar los datos

- Cada viaje se suma completo al periodo en el que empieza, según el calendario local. Los días
  siguen los cambios de horario. La barra de una hora agrupa los viajes iniciados en esa hora.
- El resumen usa las mismas distancias, tiempos en movimiento y velocidades máximas que la ficha
  de cada viaje. La velocidad media es la distancia total dividida por el tiempo en movimiento
  acumulado. El tiempo total suma las duraciones de los viajes con sus paradas, sin incluir las
  horas entre viajes. Los picos ya guardados se conservan incluso si hubo errores de GPS.
- Los eventos usan las posiciones, marcas de tiempo y velocidades de los puntos GPS guardados. El
  grabador puede derivar la velocidad de la distancia cuando iOS no la proporciona. La precisión
  histórica de cada punto no está en el archivo. Una raya significa que faltan datos suficientes o
  que no hay un pico de inclinación sostenido. Un cero indica que no se detectaron eventos en los
  segmentos analizados.
- **Tiempo de conducción suave** es el porcentaje de tiempo analizado sin aceleraciones ni
  desaceleraciones fuertes confirmadas. Solo se muestra con 60 segundos útiles y al menos el 80 %
  de cobertura de movimiento. No es una valoración de seguridad ni reproduce la puntuación de
  CFMOTO. Una desaceleración puede deberse al freno motor, a una pendiente o a los frenos.

## Método de RoadTrip, versión 2

Los umbrales son elecciones de ingeniería ajustables. Falta contrastarlos en recorridos reales.

1. Se inicia un filtro independiente por viaje. Se usan intervalos de 0,75 a 2,5 segundos según la
   hora del punto. Se agrupan muestras rápidas y se interrumpe la secuencia ante paradas, posiciones
   inválidas, reloj repetido o invertido, velocidades fuera de 0–100 m/s, cambios superiores a
   12 m/s² o desplazamientos incompatibles con el promedio de velocidad. La tolerancia espacial es
   el mayor valor entre 6 m y la mitad del desplazamiento esperado.
2. Para detectar un cambio fuerte se requieren dos intervalos seguidos de al menos +2,5 m/s² o
   de −3 m/s² o menos durante 1,5 s en total como mínimo. Una vez confirmado, continúa hasta que la
   magnitud baja de la mitad del umbral o cambia de sentido. Cada maniobra cuenta una sola vez.
3. Para curvas se necesitan al menos 5 m/s y tramos de 10 m o más de 1,6 a 4,1 s. Se calcula la
   diferencia angular más corta entre rumbos consecutivos y se divide por el tiempo entre sus
   puntos medios. En una curva uniforme y plana, la inclinación equivalente en grados se aproxima
   con atan(velocidad × velocidad angular / 9,80665) × 180 / π. Se descartan saltos de 90° o más
   entre rumbos y estimaciones de más de 50°. Debe haber dos cambios consecutivos en el mismo
   sentido con al menos 12° de inclinación estimada y 20° de giro acumulado. Salvo que ambos alcancen 18°,
   se requiere un tercer cambio en el mismo sentido de al menos 7° para filtrar la deriva del GPS.
   La salida se fija en 7°. El pico es el mayor de los mínimos de dos muestras contiguas confirmadas.
   El peralte, el cuerpo del piloto, la frecuencia del GPS y las curvas cortas afectan al resultado.
   El dato representa la trayectoria y no mide la inclinación del chasis.
4. La cobertura de movimiento usa el tiempo de los intervalos aceptados en secuencias de dos
   o más. Solo se acredita el intervalo de un punto que termina en movimiento, igual que en el
   grabador. Una frenada puede confirmarse al detenerse sin sumar tiempo parado. El porcentaje de
   conducción suave conserva decimales y la pantalla evita redondearlo a 100 % si hubo cambios fuertes.
   Para cada viaje se toma como referencia el mayor entre el tiempo en movimiento guardado
   y la duración observada de los intervalos en marcha, incluidos huecos entre posiciones en
   movimiento. La cobertura de velocidad no garantiza datos de rumbo. La pantalla informa por
   separado cuántos viajes tenían muestras para cada análisis.

El cálculo se hace en memoria al abrir la pantalla. Se cancela al cambiar de periodo o salir.
No modifica el registro, el GPX, la estimación de combustible ni los diagnósticos de Bluetooth.
**Compartir resumen (JSON)** genera solo a petición del usuario un archivo de agregados con
origen roadtrip.phone-gps.v2. Omite puntos, coordenadas, horas de inicio, fechas e identificadores.
Contiene distancia, duraciones, velocidades y eventos. El GPX se comparte por separado y sí incluye
la ruta. Eliminar el viaje lo excluye de futuros cálculos.

**Compartir lecturas detalladas (JSON)** se ofrece por separado en cada viaje. El archivo
`roadtrip-trace.json` incluye tiempo desde el primer punto válido, velocidades, aceleraciones, ángulos,
lecturas disponibles del iPhone y eventos. Los campos `accelerationsAt2Mps2` y `turnsAt15Degrees`
muestran cómo variarían los conteos con otros umbrales de entrada. No alteran el conteo normal.
No contiene ruta, fecha, hora absoluta ni ID. La serie puede revelar hábitos de conducción.
Para contrastar con CFMOTO RIDE, compara el mismo trayecto en ambas apps, no un día completo con un viaje.

## Fuentes estudiadas y alcance

- [Asiern/open-cfmoto](https://github.com/Asiern/open-cfmoto/blob/main/README.md)
  y su [plan para la 450MT](https://github.com/Asiern/open-cfmoto/blob/main/docs/roadmap-450mt.md)
  separan el control BLE de la telemetría en la nube. Esa vía requiere servicios externos.
  No demuestra que todos los firmwares tengan las mismas limitaciones.
- [Pégase GPX Studio](https://github.com/kaelith-x/Pegase-GPX-Studio) es una referencia de
  análisis y visualización de trayectos de otro dispositivo. Se usan los registros de RoadTrip
  directamente, sin importar sus datos ni copiar su código.
- [Insta360 documenta el enlace de cámaras compatibles](https://onlinemanual.insta360.com/x5/en-us/operating-tutorials/connect/cfmoto).
  La lista incluye la X3 para la 450MT y requiere confirmación desde CFMOTO RIDE. La guía distingue
  dos nombres Bluetooth. La selección del dispositivo en el laboratorio sigue siendo manual.
  El enlace de cámara no documenta una interfaz para aplicaciones de iPhone.
- [SwiftOBD2](https://github.com/kkonteh97/SwiftOBD2) depende de un adaptador ELM327.
  La lectura de combustible mediante adaptador es una función independiente del análisis de viajes.
- [Data for Motorcycles](https://www.datamc.org/data-acquisition/gps-data-analysis/corner-g-and-lean-angle/)
  explica la relación física entre aceleración lateral e inclinación. El
  [estudio sobre dinámica de motocicletas con teléfonos](https://www.ifz.de/IMC/Session8/IMC2020-Session8-IFZ_2020_TUD_Paper_Smartphones_MotorcycleDynamics.pdf)
  describe los límites de estimar el ángulo con GPS.

La implementación es Swift original y usa las bibliotecas de iOS. No agrega SDK, accesos de
red, permisos ni dependencias externas. RPM, marcha, nivel de combustible, autonomía del tablero,
odómetro e inclinación real quedan pendientes de lecturas verificadas en hardware. No se asignan
señales de la moto a partir de coincidencias numéricas.

## Verificación

- Ejecutar swift test --package-path Packages/OpenCfMotoKit --filter Ride y
  swift test --package-path Packages/OpenCfMotoKit --filter TripsModelTests.
- Con un viaje guardado, abrir el análisis sin red y comparar distancia, máxima y tiempo en
  movimiento con su ficha. Comparar los totales de un día con la suma de los viajes iniciados
  ese día. Comprobar también una parada, un viaje corto y un periodo con cobertura parcial.
- Para contrastar dos apps usar el mismo tramo y distinguir tiempo total de tiempo en movimiento.
  Comparar eventos de recorridos ordinarios ya guardados. No hace falta provocar maniobras.
  Si se comparte un resumen, revisar que la exportación JSON no incluya el recorrido.
