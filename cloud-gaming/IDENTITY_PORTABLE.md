# Un superviviente por cuenta, desde cualquier navegador

## Arquitectura

- **HP:** el servidor Godot es la autoridad para el estado del mundo y de cada personaje. `server_savegame.json.players[client_id]` contiene la persistencia multijugador. El `client_id` es permanente: no se genera otro al cambiar de navegador.
- **ASUS:** el orquestador mantiene `state/players.json` (player_id → client_id) y `state/accounts.sqlite3` (cuenta → único player_id). Los dos archivos deben guardarse y restaurarse **juntos**.
- **Navegadores:** el usuario inicia sesión con nombre y contraseña. La cookie de login solo acredita la cuenta. Otra cookie independiente y rotatoria concede el control exclusivo del stream actual.

Una cuenta solo puede tener un registro en `accounts`: `player_id` es la clave primaria y `username` es único. No existen ranuras de personajes. La muerte usa la política del servidor (un nuevo superviviente en el mismo identificador), no crea una segunda identidad.

## Migración de personajes existentes (IMPORTANTE)

Antes de entrar desde otro dispositivo, abre el juego **desde el navegador que ya reconoce al personaje actual** y registra una cuenta allí. El alta vincula ese player_id y su client_id conocido. Si ya no conservas las cookies de ese navegador, abre primero su **antiguo enlace privado de superviviente** (`/p/<firma>`), que sigue disponible para migración mientras la identidad no tenga cuenta. Después regístrate. **No crees una cuenta nueva en otro navegador sin haber recuperado el vínculo antiguo**: sería un player_id nuevo, sin el personaje existente del HP.

Después de vincular una cuenta, el enlace firmado antiguo deja de reclamar esa identidad. Usa el usuario y contraseña en los otros navegadores. No publiques los enlaces ni los archivos de identidad.

## Continuar en otro navegador

1. En navegador A, entra con tu cuenta y juega.
2. En navegador B, entra con el mismo usuario y contraseña y pulsa **JUGAR**.
3. El orquestador reutiliza el **mismo contenedor/cliente Godot**, emite una nueva credencial de control y desconecta los WebSockets de vídeo/control antiguos. B recibe el stream. A no puede seguir enviando entradas.
4. Si el contenedor terminó por inactividad, el orquestador crea uno nuevo **con el mismo client_id**. El HP restaura el estado del personaje y del mundo. En la primera carga puede haber tiempo de espera del cliente Godot.
5. Para volver a A, pulsa JUGAR en A (cuenta autenticada). Reclama el control; B pierde el stream.

La selección de calidad del nuevo navegador no altera una sesión ya en ejecución. La calidad elegida se usa cuando se crea una nueva sesión.

## Seguridad y operaciones

- La base `accounts.sqlite3` contiene hash scrypt con sal individual, nunca contraseñas en claro, y sesiones con token aleatorio **almacenado solo como SHA-256**. El fichero de base de datos se crea con permisos `0600`.
- El acceso a cuentas debe servirse solo por HTTPS. Por LAN utiliza el endpoint TLS `8443`, no HTTP plano. Detrás de Cloudflare Tunnel, conserva los encabezados de host y protocolo del proxy.
- Los endpoints protegidos requieren la cuenta autenticada, no solo el antiguo `ldc_player` o el enlace privado. Una segunda cuenta no puede reclamar una identidad que ya esté registrada.
- **No borres** `state/cookie-secret`, `state/players.json` ni `state/accounts.sqlite3` durante el despliegue. Antes de empezar, para el servicio o realiza una copia consistente de la base SQLite y haz backup de esos tres archivos.
- No modifiques `user://client_id.txt` manualmente: el orquestador lo inyecta desde el registro persistente.
- La portada todavía permite migrar enlaces privados **solo de identidades que no tengan cuenta**. Una vez registradas se usa login.
- Se limita la frecuencia de intentos por nombre de usuario. Para producción pública, añade monitorización y recuperación de contraseña administrada. No expongas `players.json` ni `accounts.sqlite3` mediante el servidor web.

## Verificación previa al despliegue

```bash
python3 -m pip install -r cloud-gaming/orchestrator/requirements.txt
python3 cloud-gaming/test/test_orchestrator_static.py
python3 -m unittest -v cloud-gaming/test/test_account_identity.py
python3 -m unittest -v cloud-gaming/test/test_session_lifecycle.py
node --check cloud-gaming/web/assets/app.js
```

Antes de cambiar producción, comprueba: alta de cuenta usando la identidad antigua; apertura con Firefox en un dispositivo distinto; caída de la conexión del navegador A; retorno a A; creación de otra cuenta (debe dar **otro** personaje); reinicio de contenedor (debe conservar `client_id`); y reinicio del HP (debe restaurar el mismo jugador desde su guardado).

Este cambio afecta al modo **cloud/multijugador**. Las partidas locales single-player (`user://saves/savegame.json`) siguen siendo archivos de cada equipo y no se migran automáticamente.
