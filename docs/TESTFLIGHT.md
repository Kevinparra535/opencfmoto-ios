# Instalar en el iPhone sin Mac (TestFlight)

> **¿Solo quieres probar la app?** Únete a la beta pública: <https://testflight.apple.com/join/aWur6hxp>.
> Esta guía es para compilar tu propia copia. · **Just want to try the app?** Join the public beta:
> <https://testflight.apple.com/join/aWur6hxp>. This guide is for building your own copy.

*Español primero · [English below](#english)*

GitHub compila la app en un Mac en la nube, la firma con tu cuenta de Apple Developer y la sube a
**TestFlight**. Tú la instalas en el iPhone con la app TestFlight. No necesitas un Mac: todo se hace
desde el navegador. La primera vez lleva unos 30–45 minutos, casi todo de espera.

Tu copia es solo para ti (pruebas internas de TestFlight). Distribuirla a otras personas requiere el
permiso de los autores originales (ver [Seguridad y licencia](#seguridad-y-licencia)).

> **Tu propia copia (fork).** Necesitas una cuenta **de pago** de Apple Developer (99 USD al año; la
> inscripción, en developer.apple.com o en la app Apple Developer, suele tardar de 1 a 2 días) y cerca
> de una hora la primera vez. Antes del paso 1: entra en GitHub, pulsa **Fork** en este repositorio y,
> en tu fork, abre la pestaña **Actions** y activa los workflows. Cada compilación dura 90 días en
> TestFlight: después lanzas otra. ¿Sin cuenta de pago? Instala el IPA de prueba con un Apple ID
> gratuito: [INSTALAR.md](INSTALAR.md).

## Qué necesitas

- Tu cuenta **de pago** de Apple Developer (como titular de la cuenta).
- Un navegador. Para copiar la clave del paso 1 viene bien una computadora (Windows o Linux sirven).
- Un iPhone con **iOS 17** o posterior y la app **TestFlight** (gratis en la App Store).

En los pasos siguientes, `com.kevinparra535` es el prefijo de los identificadores: por defecto es
`com.` seguido del dueño del repositorio en GitHub, en minúsculas. En tu propia copia (*fork*) es
`com.` + tu usuario en minúsculas (por ejemplo `com.tunombre.opencfmoto`). Si creas la variable
`BUNDLE_ID_PREFIX` (paso 2, opcional), se usa el prefijo que pongas ahí. El resumen del paso 3 muestra
los identificadores exactos.

## 1. Crea una clave de la API de App Store Connect

1. Entra en [appstoreconnect.apple.com](https://appstoreconnect.apple.com) ▸ **Usuarios y acceso**
   (*Users and Access*) ▸ **Integraciones** (*Integrations*) ▸ **API de App Store Connect**
   (*App Store Connect API*).
2. Si es la primera vez, pulsa **Solicitar acceso** (*Request Access*) y acepta las condiciones.
3. En **Claves de equipo** (*Team Keys*) pulsa **+** (*Generate API Key*):
   - Nombre: `GitHub`
   - Acceso: **Administrador** (*Admin*). Hace falta para crear el certificado temporal y los
     perfiles de firma.
4. Anota el **ID del emisor** (*Issuer ID*, encima de la tabla) y el **ID de la clave** (*Key ID*).
5. Pulsa **Descargar** (*Download API Key*). Apple solo deja descargarla **una vez**: es un archivo
   `AuthKey_XXXXXXXXXX.p8`.

## 2. Guarda la clave en GitHub

En el repositorio: **Settings** ▸ **Secrets and variables** ▸ **Actions** ▸ **New repository
secret**. Crea estos tres secretos:

| Nombre | Valor |
|---|---|
| `ASC_KEY_ID` | El *Key ID* (10 caracteres) |
| `ASC_ISSUER_ID` | El *Issuer ID* (con guiones, por ejemplo `69a6de7e-…`) |
| `ASC_PRIVATE_KEY` | Todo el contenido del archivo `.p8`: ábrelo con el Bloc de notas (o cualquier editor de texto) y copia desde `-----BEGIN PRIVATE KEY-----` hasta `-----END PRIVATE KEY-----`, ambas líneas incluidas |

Después guarda el `.p8` en un lugar seguro o bórralo: con él se puede administrar tu cuenta de App
Store Connect.

*Opcional:* en la pestaña **Variables** puedes crear `BUNDLE_ID_PREFIX` con otro prefijo. Si no
existe, se usa `com.` + el dueño del repositorio en minúsculas (aquí, `com.kevinparra535`).

### Recomendado: protege la clave con un «Environment»

Así la clave solo llega a ejecuciones lanzadas desde `main`: ni otra rama ni un workflow modificado en
otra rama pueden leerla. El workflow ya usa el environment `testflight`; si no lo creas, GitHub crea
uno sin protección y los secretos del repositorio siguen funcionando.

1. **Settings** ▸ **Environments** ▸ **New environment** ▸ nombre exacto `testflight` ▸ **Configure
   environment**.
2. **Deployment branches and tags** ▸ **Selected branches and tags** ▸ **Add deployment branch or tag
   rule** ▸ *Ref type* **Branch**, *Name pattern* `main` ▸ **Add rule**.
3. *Opcional:* **Required reviewers** ▸ tú mismo ▸ **Save protection rules**. Cada ejecución esperará
   tu aprobación en cada uno de sus tres trabajos (botón **Review deployments**); si no la quieres,
   no lo marques: la regla de la rama ya protege la clave.
4. **Environment secrets** ▸ **Add environment secret**: crea `ASC_KEY_ID`, `ASC_ISSUER_ID` y
   `ASC_PRIVATE_KEY` con los mismos valores del paso 2. GitHub no deja ver los secretos guardados: si
   ya no tienes el `.p8`, crea una clave nueva (paso 1), usa sus valores aquí y revoca la antigua en
   App Store Connect cuando el paso 5 funcione.
5. Comprueba: **Actions** ▸ **TestFlight** ▸ **Run workflow** desde `main` con **Solo preparar**. El
   trabajo «Prepare» debe terminar en verde y la ejecución muestra el environment `testflight`.
6. Borra los secretos del repositorio: **Settings** ▸ **Secrets and variables** ▸ **Actions** ▸ en
   **Repository secrets** borra `ASC_KEY_ID`, `ASC_ISSUER_ID` y `ASC_PRIVATE_KEY` (los de
   **Environment secrets** se quedan). Repite el paso 5: si sigue en verde, terminaste.

La variable `BUNDLE_ID_PREFIX`, si la usas, puede quedarse en el repositorio: no es secreta. Con la
regla de la rama, lanzar el workflow desde otra rama falla con «… is not allowed to deploy to
testflight»: lánzalo desde `main`.

## 3. Prepara (registra los identificadores)

En GitHub: **Actions** ▸ **TestFlight** ▸ **Run workflow** ▸ marca **Solo preparar** ▸ **Run
workflow**.

En un minuto termina. Abre la ejecución: el resumen confirma que tu clave funciona, muestra los dos
identificadores que registró en tu cuenta (`com.kevinparra535.opencfmoto` para la app y
`com.kevinparra535.opencfmoto.mirror` para la extensión de espejo) y lo que falta.

## 4. Crea el App Group y asígnalo

La API de Apple no permite este paso, así que se hace en la web:

1. [developer.apple.com/account](https://developer.apple.com/account) ▸ **Certificates, IDs &
   Profiles** ▸ **Identifiers** ▸ botón **+** ▸ **App Groups** ▸ **Continue**.
2. *Description*: `OpenCfMoto` · *Identifier*: `group.com.kevinparra535.opencfmoto` ▸ **Continue** ▸
   **Register**.
3. En **Identifiers**, cambia el filtro de arriba a la derecha a **App IDs** y abre
   `com.kevinparra535.opencfmoto`. En la fila **App Groups** pulsa **Configure** (o **Edit**), marca
   `group.com.kevinparra535.opencfmoto` ▸ **Continue** ▸ **Save** ▸ **Confirm**.
4. Repite el punto 3 con `com.kevinparra535.opencfmoto.mirror`.

### iCloud (opcional)

«Copia en iCloud» necesita un permiso más en el App ID de la app. El workflow intenta activarlo solo en cada
ejecución; si Apple no lo deja, avisa («ICLOUD: sin activar / not enabled») y la build sale igual, sin esa función.
Para activarlo a mano:

1. **Identifiers** ▸ **App IDs** ▸ `com.kevinparra535.opencfmoto` (solo la app; la extensión no lo necesita).
2. Marca **iCloud** (si pide elegir, la opción con CloudKit). No crees ni elijas ningún contenedor ▸ **Save** ▸
   **Confirm**.
3. Lanza una ejecución nueva: el resumen dice «iCloud: sí / yes».

## 5. Crea la app en App Store Connect

[appstoreconnect.apple.com](https://appstoreconnect.apple.com) ▸ **Apps** ▸ **+** ▸ **Nueva app**
(*New App*):

- Plataforma: **iOS**
- Nombre: `OpenCfMoto`. Si dice que está ocupado, usa otro, por ejemplo `OpenCfMoto KP`: solo lo ves tú.
- Idioma principal: **Español**
- ID del paquete (*Bundle ID*): `com.kevinparra535.opencfmoto`
- SKU: `opencfmoto`
- Acceso de usuario: **Acceso completo**

Pulsa **Crear**. No hace falta rellenar nada más, porque no se publica en la App Store.

## 6. Compila y sube

**Actions** ▸ **TestFlight** ▸ **Run workflow**, ahora **sin** marcar *Solo preparar*. Es una
ejecución nueva: el botón *Re-run* de la ejecución del paso 3 repetiría «Solo preparar». Tarda unos
20–40 minutos, repartidos en tres trabajos (*jobs*):

1. **Prepare (App Store Connect)**, un minuto: comprueba la clave, los identificadores y la app.
2. **Build, sign and upload (macOS)**: un Mac de GitHub elige el número de build, compila la app con
   Xcode 26, la firma con un certificado temporal y la sube a App Store Connect.
3. **Processing, TestFlight group, keep or revoke the certificate**: espera a que Apple la procese
   (de 5 a 30 minutos) y te añade al grupo de pruebas internas «OpenCfMoto (interno)» (solo a ti, el
   titular de la cuenta). Si Apple acepta la build, su certificado temporal se queda hasta que acepte
   una más reciente (ver [El certificado de la última build](#el-certificado-de-la-última-build)); si
   no, lo revoca.

Al terminar en verde, el apartado «TestFlight — resultado / result» del resumen dice si la build ya
está lista en TestFlight. Si Apple tarda más de 90 minutos en procesarla, la ejecución también acaba
en verde, pero con el aviso «La build sigue en proceso / Build still processing»: la build aparecerá
en TestFlight cuando Apple termine.

## 7. Instálala en el iPhone

1. Instala **TestFlight** desde la App Store.
2. Abre TestFlight con el mismo Apple ID de tu cuenta de desarrollador. Si te llegó el correo de
   invitación de TestFlight (Apple suele enviarlo), también puedes abrirlo en el iPhone y pulsar
   **Ver en TestFlight**.
3. **OpenCfMoto** ▸ **Instalar**.

Si no aparece, comprueba que TestFlight usa ese mismo Apple ID y mira si la ejecución dejó el aviso
«TestFlight: añade el tester a mano / add the tester by hand».

Para la primera prueba con la moto sigue [PRUEBA-EN-LA-MOTO.md](PRUEBA-EN-LA-MOTO.md). Sáltate la
parte de Xcode: la app ya está instalada.

## Actualizar

Cuando quieras una versión nueva (por ejemplo, después de un arreglo), lanza una ejecución nueva:
**Actions** ▸ **TestFlight** ▸ **Run workflow**. El número de build sube solo y TestFlight suele
avisarte.
Cada build caduca a los 90 días; para seguir usando la app, lanza otra ejecución.

## Pruebas externas (el enlace público)

Así llega una build a la beta pública de este repositorio (en tu propia copia, solo con el permiso
del que habla [Seguridad y licencia](#seguridad-y-licencia)): App Store Connect ▸ **Apps** ▸
OpenCfMoto ▸ **TestFlight** ▸ el grupo externo (aquí, «Comunidad») ▸ **Add Builds** (o **+** junto
a *Builds* si el grupo ya tiene alguna) ▸ elige la build ▸ escribe **What to Test** (qué probar) y
deja marcada **Automatically notify testers** ▸ **Submit Review**. Apple la revisa (la primera build
de cada versión, más a fondo) y después la reciben quienes usan el enlace público. Si no marcaste
esa casilla, cuando Apple la apruebe: **TestFlight** ▸ **Builds** ▸ **iOS** ▸ esa build ▸ **Notify
Testers**.

- Envía siempre **la build más reciente** que Apple aceptó: es la que conserva su certificado. Las
  anteriores (salvo una que ya esté en revisión) y todas las que se subieron antes de que el
  workflow conservara el certificado ya no lo tienen: siguen sirviendo para tus pruebas internas,
  pero Apple las marcaría **Invalid Binary** en las externas. Si aún no hay una build nueva, lanza
  una ejecución y envía esa.
- Si una build aparece como **Invalid Binary** con el código **ITMS-90035** (firma no válida), esa
  build ya no tiene arreglo: lanza una ejecución nueva (**Actions** ▸ **TestFlight** ▸ **Run
  workflow**) y envía la build nueva.

## El certificado de la última build

Cada ejecución firma con un certificado *Apple Distribution* propio. Su clave privada solo existe en
el Mac de GitHub y se borra al terminar el trabajo: nadie puede volver a firmar con él. Aun así, el
certificado tiene que seguir válido: la revisión de TestFlight vuelve a comprobar la firma de la build
cuando la envías, y Apple marca **Invalid Binary** (ITMS-90035) la que firmó un certificado revocado.

Por eso el workflow conserva el certificado (y sus dos perfiles «OpenCfMoto CI … bN app» y
«… bN mirror», con N el número de la build) de la última build que Apple aceptó, hasta que acepte una más reciente; también el de una
build que espera la revisión de TestFlight o está en ella. Lo demás lo revoca en cuanto lo sabe: lo
de una build que Apple rechazó, que no llegó a subirse o que ya caducó. Normalmente queda un certificado, dos
mientras corre una ejecución.

En developer.apple.com ▸ **Certificates** verás, entonces, uno o dos certificados *Apple
Distribution* del workflow (uno más por cada build anterior que esté en revisión). **No los
revoques** mientras su build esté en revisión o sea la que vas a enviar a las pruebas externas.
Cuando ya no hacen falta se revocan solos, con la nota «Certificados anteriores revocados / Older
certificates revoked».

## Si algo falla

Una ejecución en rojo explica el motivo y lo que hay que hacer, en español y en inglés, en el cuadro
**Annotations** de la ejecución y en su resumen. Copia ese texto: describe el problema y es lo que
hace falta para pedir ayuda (por ejemplo, en un *issue* del repositorio). Los títulos más comunes:

| Título del aviso | Qué hacer |
|---|---|
| Faltan secretos / Missing secrets<br>ASC_PRIVATE_KEY no válida / invalid<br>Clave de API rechazada / API key rejected (401) | Revisa los tres secretos del paso 2: el `.p8` completo, sin cortar, y el *Key ID* y el *Issuer ID* de una clave **de equipo** |
| Permiso denegado / Not allowed (403) | La clave no es de **Administrador**: crea otra en el paso 1 y actualiza `ASC_KEY_ID` y `ASC_PRIVATE_KEY` (si ya lo es, mira la fila siguiente) |
| Acuerdos pendientes / Agreements to accept (403) | Como titular, entra en [developer.apple.com/account](https://developer.apple.com/account) y acepta el acuerdo que aparece arriba; después, en App Store Connect ▸ **Negocios** (*Business*), acepta lo que esté pendiente |
| Bundle ID no disponible / Bundle ID not available<br>Prefijo no válido / Invalid prefix | Crea o corrige la variable `BUNDLE_ID_PREFIX` (paso 2) con un prefijo tuyo, como `com.tunombre`. Si «Bundle ID no disponible» sale en la primera ejecución, prueba antes con una ejecución nueva: puede ser pasajero |
| Falta la app en App Store Connect / App record missing | Pasos 4 y 5 |
| Falta el App Group en los perfiles / App Group missing from the profiles<br>TestFlight: App Group | Paso 4, en los **dos** identificadores |
| Límite de certificados / Certificate limit | developer.apple.com ▸ **Certificates**: revoca los *Apple Distribution* que no uses, pero ninguno de los que conserva el workflow (el aviso dice de qué builds son y cuándo caducan). Si todos son del workflow, espera a que termine la revisión de TestFlight (o a que Apple termine con la build) y lanza una ejecución nueva |
| Apple rechazó la subida / Apple rejected the upload<br>Apple rechazó la build / Apple rejected the build | El motivo (códigos `ITMS-…`) viene en el correo de Apple o en los avisos titulados «App Store Connect». Suele hacer falta un cambio en el código: pide ayuda con ese texto |
| La build ya existe / Build already exists<br>Fallo temporal de Apple / Temporary Apple error (404)<br>Error de red / Network error<br>App Store Connect no responde / not responding (5xx)<br>Límite de peticiones / Rate limited (429) | Nada que corregir: espera unos minutos (una hora si es el 429) y lanza una ejecución nueva |
| La build sigue en proceso / Build still processing (aviso, en una ejecución en verde) | Nada: Apple tarda más de lo normal; la build aparecerá en TestFlight cuando termine |
| **Invalid Binary** con ITMS-90035 en App Store Connect (en una build que enviaste a pruebas externas) | Lanza una ejecución nueva y envía la build nueva (ver [Pruebas externas](#pruebas-externas-el-enlace-público)) |
| Certificados sin comprobar / Certificates not checked (aviso) | Nada: no se revocó ningún certificado del workflow; la próxima ejecución lo comprueba |
| TestFlight: añade el tester a mano / add the tester by hand (aviso) | Añádete tú, como dice el aviso: App Store Connect ▸ **Apps** ▸ OpenCfMoto ▸ **TestFlight** ▸ **Pruebas internas** ▸ el grupo ▸ **Testers** **+** |
| Limpieza incompleta / Cleanup incomplete<br>Revoca a mano / Revoke by hand<br>Certificado sin confirmar / Certificate not confirmed<br>Certificado sin decidir / Certificate not settled | Lo que diga el aviso. A veces no hace falta nada (la próxima ejecución lo intenta otra vez). Si pide revocar a mano, en developer.apple.com: solo el certificado *Apple Distribution* que describe (**Certificates**: el creado hoy, o el de la fecha de caducidad que da) y solo los perfiles que nombra (**Profiles**: los de esa ejecución, nunca todos los «OpenCfMoto CI …»), nunca el que el workflow conserva para la última build aceptada. El *id* entre paréntesis es solo una referencia: esas listas no lo muestran |
| Cualquier otro | Haz lo que diga el aviso y lanza una ejecución nueva; si se repite, pide ayuda con ese texto |

**Para reintentar**, cuando hayas hecho lo que dice el aviso, lanza siempre una ejecución **nueva**:
**Actions** ▸ **TestFlight** ▸ **Run workflow**. El botón **Re-run jobs** de una ejecución terminada
repite el mismo commit (sin los arreglos subidos después) y las mismas opciones (con «Solo preparar»,
no compila).

Lo que el workflow resuelve solo:

- Cada ejecución elige su número de build (uno más que el último que tiene Apple): ni una ejecución
  nueva ni un *Re-run* chocan con una build anterior.
- Si el archivo ya llegó a Apple y después algo falla en el trabajo «Build, sign and upload (macOS)»,
  el trabajo «Processing, TestFlight group, keep or revoke the certificate» espera igualmente a la
  build y luego conserva o revoca el certificado temporal.
- Si una ejecución se interrumpe (por ejemplo, si la cancelas) y deja restos (perfiles
  «OpenCfMoto CI …» y su certificado temporal), los borra el último trabajo de esa ejecución o, si
  no, la siguiente al prepararse, con la nota «Restos borrados / Leftovers removed». No tienes que
  hacer nada. Solo se borran perfiles con el nombre exacto que les da el workflow: los de este
  repositorio siempre (salvo los que conserva para una build); los de otro repositorio (un *fork*)
  con nombres sin « bN», o de un Mac con la misma cuenta, solo si tienen más de 12 horas, porque
  esa otra ejecución podría seguir en marcha; los que otro repositorio conserva para sus builds
  («… bN app» y «… bN mirror»), nunca. Tus propios perfiles no se tocan, ni ningún certificado que
  use alguno de ellos.
- El certificado que se conserva para una build aceptada lo revoca el workflow, sin que hagas nada,
  cuando Apple acepta una build más reciente y la revisión de la suya ha terminado, o cuando esa
  build caduca. Si App Store Connect no deja leer el estado de las builds, no se revoca ninguno
  («Certificados sin comprobar / Certificates not checked»): la siguiente ejecución lo comprueba.
  El que conserve otro repositorio no se toca nunca.
- Apple puede enviarte un correo por cada certificado temporal revocado (uno por ejecución, alguno
  más si se borraron restos). Es normal.

## Seguridad y licencia

- La clave queda cifrada en los secretos de GitHub. Solo quien puede escribir en el repositorio
  puede lanzar el workflow, y la clave nunca aparece en los registros, que son públicos porque el
  repositorio lo es. No se publica ningún archivo de la app como artefacto.
- Tampoco aparece quién firma: el certificado de Apple lleva el nombre legal del titular de la cuenta
  y el Team ID, así que el workflow solo cuenta la identidad de firma y tapa ese nombre y el Team ID
  en los mensajes de Xcode que muestra. El Team ID y el nombre del titular no se imprimen nunca.
- Lo que sí se ve en el registro: los identificadores de la app y de la extensión (bundle ids), el App
  Group, los nombres de los perfiles «OpenCfMoto CI …», la versión y el número de compilación. Cada
  petición a la API aparece con su ruta, pero con cada id de recurso y cada valor de la consulta
  cambiados por «…», y los resúmenes nombran lo creado o borrado por su tipo, nombre y fecha. Los ids
  de App Store Connect (certificado, perfiles) solo aparecen cuando quizá tengas que revocar o borrar
  algo a mano, y dentro de los propios mensajes de error de Apple. Además, GitHub muestra en la
  cabecera de cada paso las variables de entorno que el workflow pasa entre trabajos: ahí se ven los
  ids de la app en App Store Connect, de los identificadores de paquete, del certificado y de los
  perfiles. No son secretos: sin tu clave de API no sirven de nada.
- El certificado que se conserva para la última build aceptada no es un riesgo: su clave privada se
  borró con el Mac de GitHub, así que nadie puede firmar con él; solo mantiene válida la firma de esa
  build.
- Si crees que la clave se filtró, revócala en App Store Connect (paso 1) y crea otra.
- **Solo pruebas internas, para ti.** La licencia AGPL del proyecto original es difícil de
  compatibilizar con las condiciones de la App Store. Distribuir la app a otras personas, ya sea con
  pruebas externas, un enlace público de TestFlight o la App Store, requiere el permiso de sus
  titulares. Para que otras personas la prueben está el IPA de Releases, que cada una firma con su
  propio Apple ID ([INSTALAR.md](INSTALAR.md)): eso sí es distribución AGPL normal, con el código
  fuente en la misma página. La beta pública de este repositorio es una prueba abierta a la comunidad
  mientras se pide ese permiso (ver [Limitaciones conocidas](../README.md#limitaciones-conocidas) en
  el README).

---

## English

GitHub builds the app on a cloud Mac, signs it with your Apple Developer account and uploads it to
**TestFlight**. You install it with the TestFlight app. No Mac needed: everything happens in a browser.

> **Your own copy (fork).** You need a **paid** Apple Developer account (99 USD a year; enrolment, on
> developer.apple.com or in the Apple Developer app, usually takes 1 to 2 days) and about an hour the
> first time. Before step 1: on GitHub, press **Fork** on this repository, then open your fork's
> **Actions** tab and enable workflows. Each build lasts 90 days in TestFlight: then start another.
> No paid account? Install the sideload IPA with a free Apple ID: [INSTALAR.md](INSTALAR.md#english).

1. **API key**: App Store Connect ▸ Users and Access ▸ Integrations ▸ App Store Connect API ▸ (Request
   Access) ▸ Team Keys ▸ **+**, access **Admin**. Note the Issuer ID and the Key ID, then download the
   `.p8` (one download only).
2. **GitHub secrets** (Settings ▸ Secrets and variables ▸ Actions): `ASC_KEY_ID`, `ASC_ISSUER_ID`,
   `ASC_PRIVATE_KEY` (the whole `.p8` text). Optional variable `BUNDLE_ID_PREFIX`; the default prefix
   is `com.` + the repository owner in lower case (here `com.kevinparra535`). In a fork it is `com.` +
   your user name in lower case (enable workflows in the fork's **Actions** tab first, see above).
   **Recommended: a protected environment.** The workflow's jobs use the environment `testflight`, so
   the key can live there and reach only runs from `main`: Settings ▸ Environments ▸ New environment
   `testflight` ▸ Deployment branches and tags ▸ Selected branches and tags ▸ add the branch rule
   `main` (optionally Required reviewers: you, then each of the run's three jobs waits for your
   approval) ▸ Environment secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` with the same
   values (GitHub never shows stored secrets: if you no longer have the `.p8`, create a new key and
   revoke the old one once it works). Check with a *Solo preparar* run from `main`, then delete the
   three **Repository secrets** and run it again. Without the environment, GitHub creates an
   unprotected one and repository secrets keep working.
3. Actions ▸ **TestFlight** ▸ Run workflow with **Solo preparar** (setup only). This checks the key and
   registers `<prefix>.opencfmoto` and `<prefix>.opencfmoto.mirror` (its summary shows the exact
   identifiers).
4. developer.apple.com ▸ Identifiers: register the App Group `group.<prefix>.opencfmoto` and assign it to
   **both** App IDs (App Groups ▸ Configure). The API cannot do this. Optional, for "iCloud copy": the workflow
   enables **iCloud** on the app's App ID by itself; if Apple refuses, it warns and the build goes out without that
   feature. By hand: tick **iCloud** there (with CloudKit if it asks, no container) ▸ Save, then a new run.
5. App Store Connect ▸ Apps ▸ **+** New App: iOS, any free name, bundle ID `<prefix>.opencfmoto`, SKU
   `opencfmoto`. The API cannot create apps.
6. Start a new run without *Solo preparar* (a *Re-run* of step 3 would repeat setup only). Its jobs:
   **Prepare (App Store Connect)**; **Build, sign and upload (macOS)** picks the build number, builds
   with Xcode 26, signs with a temporary distribution certificate and uploads; **Processing,
   TestFlight group, keep or revoke the certificate** waits for Apple's processing and adds only the
   Account Holder (you) to the internal group "OpenCfMoto (interno)". If Apple accepts the build, its
   temporary certificate stays until Apple accepts a newer one (see below); otherwise it is revoked.
   On a green run, the "TestFlight — resultado / result" summary says whether the build is ready. If
   Apple takes longer than the 90-minute wait, the run still ends green, with the warning "La build
   sigue en proceso / Build still processing", and the build shows up in TestFlight once Apple is done.
7. On the iPhone: install TestFlight, open it with your developer account's Apple ID (or the
   invitation e-mail, which Apple usually sends) and install OpenCfMoto.

**External testing (the public link).** This repository's public beta gets a build like this (in
your own copy, only with the permission described below): App Store Connect ▸ Apps ▸ OpenCfMoto ▸
TestFlight ▸ the external group (here "Comunidad") ▸ **Add Builds** (or **+** next to *Builds* if
the group has one already) ▸ the build ▸ **What to Test**, leaving **Automatically notify testers**
ticked ▸ **Submit Review**. Apple reviews it (the first build of each version more thoroughly), then
those who use the public link get it. If you did not tick that box, once Apple approves the build:
**TestFlight** ▸ **Builds** ▸ **iOS** ▸ that build ▸ **Notify Testers**. Always submit **the newest
build** Apple accepted: it is the one whose certificate is kept. Older builds (except one already in
review), and every build uploaded before the workflow kept certificates, no longer have theirs: they
still work for your internal testing, but Apple would mark them **Invalid Binary** in external
testing; if there is no new build yet, start a run and submit that one. If a build shows **Invalid
Binary** with **ITMS-90035** (invalid signature), that build cannot be fixed: start a new run and
submit the new build.

**The certificate of the latest accepted build stays.** Each run signs with an *Apple Distribution*
certificate of its own, whose private key exists only on GitHub's Mac and is deleted when the job
ends: nobody can sign with it again. It must stay valid all the same: TestFlight beta review checks
the build's signature again when you submit it, and Apple marks a build signed by a revoked
certificate **Invalid Binary** (ITMS-90035). So the workflow keeps the certificate (and its two
profiles "OpenCfMoto CI … bN app" and "… bN mirror", N being the build number) of the latest build
Apple accepted until Apple accepts a newer one, and the one of a build waiting for or in beta review;
everything else goes as soon as the workflow knows (a refused, never uploaded or expired build's).
developer.apple.com may therefore show one or two *Apple Distribution* certificates of the workflow
(one more for each older build in review): **do not revoke them** while their build is in review or
is the one you will send to external testing. The workflow revokes them, with nothing for you to do,
once Apple accepts a newer build and their own build's review is over, or once their build expires
("Certificados anteriores revocados / Older certificates revoked"); if App Store Connect does not let
the builds' states be read, none is revoked ("Certificados sin comprobar / Certificates not
checked") and the next run checks. Another repository's are never touched. If Apple's certificate
limit is reached, revoke another one you do not use, none of the workflow's: the "Límite de
certificados / Certificate limit" error names them; if all of them are the workflow's, wait for the
TestFlight review to end (or for Apple to finish with the build) and start a new run.

**If a run fails**, its Annotations box and summary say why and what to do, in Spanish and English; the
table under [Si algo falla](#si-algo-falla) lists the usual titles.

- Fix it, then start a **new** run (Actions ▸ TestFlight ▸ Run workflow): *Re-run jobs* repeats the
  same commit and inputs.
- Each run picks its own build number (one above Apple's highest), so new runs and re-runs never
  collide.
- If the file already reached Apple when something in the build job fails, the last job still waits
  for the build, then keeps or revokes the temporary certificate.
- Leftovers of an interrupted run ("OpenCfMoto CI …" profiles and their temporary certificate) are
  removed by that run's last job or by the next run's preparation, with the notice "Restos borrados /
  Leftovers removed": nothing to do. Only profiles with the exact names the workflow gives are
  removed: this repository's always (except those it keeps for a build); another repository's (a
  fork) with names without " bN", or a Mac's with the same account, only when older than 12 hours,
  as that run may still be going; those another repository keeps for its builds ("… bN app" and
  "… bN mirror"), never. Your own profiles are never touched, nor any certificate one of them uses.
- Apple may e-mail you about each revoked temporary certificate; that is expected.

Builds expire after 90 days: start a new run to keep using the app.

The logs are public, so they show neither the key nor who signs: the signing identity (the account
holder's legal name and team ID) is only counted, and Xcode's messages are shown with that name and
the team ID blanked out. The team ID and the account holder's name are never printed. What the logs
do show: the app's and the extension's bundle identifiers, the App Group, the «OpenCfMoto CI …»
profile names, the version and the build number. Each API request is shown with its path, but with
every resource id and query value replaced by «…», and the summaries name what was created or removed
by type, name and date. App Store Connect ids (certificate, profiles) appear only where you may have to
revoke or delete something by hand, and inside Apple's own error messages. GitHub also lists, in each
step's header, the environment variables the workflow passes between jobs: the ids of the App Store
Connect app record, of the bundle identifiers, of the certificate and of the profiles show there. They
are not secrets: they are useless without your API key.

Your copy is for internal testing only: distributing it to anyone else needs permission from the
upstream AGPL copyright holders. To let others try it, there is the sideload IPA on Releases, which each
rider signs with their own Apple ID ([INSTALAR.md](INSTALAR.md#english)): that is ordinary AGPL
distribution, with the source on the same page. This repository's public beta is a test open to the
community while that permission is being requested (see
[Known limitations](../README.md#known-limitations) in the README).
