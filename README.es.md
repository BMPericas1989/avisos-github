# Avisos GitHub

[English](README.md) | **Español**

Miniprograma para **Windows** que te avisa al instante con una ventanita cuando alguien hace un commit o abre un pull request en tus repositorios de GitHub, y te enseña de un vistazo el estado de cada PR.

Sin instalar nada: usa PowerShell, que ya viene con Windows 10/11. Sin servidores ni telemetría.

## Qué hace

- **Aviso emergente** (con un sonido suave) en cada commit o PR nuevo. Se queda en pantalla hasta que lo cierres; un clic abre el PR o el commit en el navegador.
- **Panel de actividad**: clic en el icono de la bandeja y aparecen tarjetas de color con el estado de cada PR:

  | Color | Estado |
  |---|---|
  | Verde | Mergeable (sin conflictos y checks pasados) |
  | Rojo | Conflicto con la rama base |
  | Morado | Mergeado |
  | Ámbar / naranja | Checks en curso / fallando |
  | Azul | Falta revisión |
  | Gris | Cerrado o borrador |

  Filtros: Todos, Pull requests y Conflictos.
- **Estado vivo**: vuelve a mirar los PR abiertos cada minuto y avisa cuando uno pasa a conflicto, queda listo para mergear, falla un check o se mergea.
- **Icono dinámico** en la bandeja con el número de PR abiertos: rojo si hay conflicto, ámbar si hay algo pendiente, verde si todo está limpio.
- Oculta por defecto los PR y commits de bots (dependabot, etc.).
- Interfaz en **español e inglés** (se detecta según Windows, o se fija en la configuración).

> Los avisos pueden tardar 1-2 minutos: es una limitación de la API de eventos de GitHub.

## Instalación

1. Descarga el proyecto (**Code → Download ZIP**) y descomprímelo. No lo ejecutes desde dentro del zip.
2. Copia `config.example.json` a `config.json`.
3. Crea un token de GitHub (ver más abajo) y edita `config.json`:

   ```json
   {
     "token": "ghp_xxxxxxxxxxxx",
     "repos": ["dueno/repo1", "dueno/repo2"],
     "segundos": 60,
     "ignorarUsuarios": ["tu-usuario"],
     "incluirBots": false,
     "sonido": true,
     "idioma": "auto"
   }
   ```

   | Campo | Para qué sirve |
   |---|---|
   | `token` | Tu token personal de GitHub |
   | `repos` | Repositorios a vigilar, en formato `dueno/nombre` |
   | `segundos` | Cada cuánto consulta GitHub |
   | `ignorarUsuarios` | Usuarios cuyos commits/PR no avisan (por ejemplo, tú) |
   | `incluirBots` | `true` para ver también PR y commits de bots |
   | `sonido` | `false` para quitar el sonido |
   | `idioma` | `"es"`, `"en"` o `"auto"` |

4. Doble clic en `iniciar.vbs`. Aparece un icono junto al reloj.

Si Windows bloquea el archivo (Control Inteligente de Aplicaciones), quita la marca de descarga:

```powershell
Get-ChildItem .\ | Unblock-File
```

Para que arranque con Windows: `Win + R` → `shell:startup` → crea ahí un acceso directo a `iniciar.vbs`.

## Crear el token

**Opción A: token classic (la más fácil)**
1. <https://github.com/settings/tokens> → *Generate new token (classic)*.
2. Marca solo el permiso `repo` y genera el token (`ghp_...`).
3. Si el repo es de una organización con SSO, pulsa *Configure SSO* junto al token y autoriza.

**Opción B: token fine-grained (solo lectura, más seguro)**
1. <https://github.com/settings/personal-access-tokens> → *Generate new token*.
2. Resource owner: tu usuario u organización. Elige los repos a vigilar.
3. Permisos en *Read-only*: **Contents**, **Pull requests** y **Checks**.

El token es personal. **Nunca lo subas a GitHub ni lo compartas**; `config.json` está en `.gitignore` por eso.

## Uso

- Clic izquierdo en el icono de la bandeja: abre el panel. Clic derecho: *Abrir panel* / *Salir*.
- La actividad se guarda en `actividad.json` y sobrevive a reinicios.
- Si algo falla, ejecútalo con la consola visible para ver errores:

  ```powershell
  powershell -ExecutionPolicy Bypass -File .\avisos-github.ps1
  ```

## Privacidad

Todo se ejecuta en tu PC. El token solo se envía a `api.github.com`.

## Contribuir

Las traducciones son bienvenidas: añade un idioma a la tabla `$S` al principio de `avisos-github.ps1` y un `README.xx.md`. Los pull requests están abiertos.

## Cambios

Consulta [CHANGELOG.es.md](CHANGELOG.es.md).

## Licencia

[MIT](LICENSE)
