# Control de Versiones y Despliegues a Producción — Macsa CMMS

Registro oficial de versiones desplegadas en el servidor de producción (Frontend Web/APK, API Node.js y Base de Datos SQL Server).

---

## v1.0.6+7 — `2026-12-28` (Actualización Consolidada)

### 1. Base de Datos (`SQL Server`)
- **Script a ejecutar:** `database/update_produccion_2026-12-28.sql` (100 % idempotente, UTF-8 con BOM).
- **Contenido:**
  - **Traspasos, bajas y vistas limpias (12-18):** `dbo.HistorialTraspasoActivo`, código nuevo consecutivo en traspasos en cadena (`A → B → C`), actualización de punteros históricos, traslado automático de `PlanPreventivo` y sus actividades hijas al nuevo código/área, exclusión de `transferredDeactivated` en vista principal de áreas, y eliminación de registros transferidos con aprobación de Gerencia.
  - **Devolución y edición de averías (12-21):** estado `returned` en `dbo.ReporteAveria`, `uspReporteAveriaDevolver` (observación obligatoria) y `uspReporteAveriaActualizarYReenviar` (edición completa por el reportador).
  - **Ciclo de OTs preventivas (12-22):** `dbo.OrdenTrabajoActividadPreventiva`, `dbo.fnCalcularSiguienteFechaPreventiva`, control por actividad para evitar duplicados, ventana de generación anticipada de 7 días y avance automático del ciclo al completar doble firma en `uspOrdenTrabajoActualizarEstado` (`uspPlanPreventivoCompletarDesdeOT`).

### 2. API Node.js (`macsa-api`)
- **Commit de referencia:** `1cca9d4` (cambios desde `7c225b7`).
- **Archivos modificados a actualizar en el servidor (5 archivos):**
  - `src/controllers/asset.controller.js`
  - `src/controllers/breakdown.controller.js`
  - `src/routes/breakdown.routes.js`
  - `src/services/asset.service.js`
  - `src/services/breakdown.service.js`
- **EXCLUIR SIEMPRE:** `src/image/`, `.env`, `node_modules/`, y `files/apk/` (salvo al subir un APK nuevo).

### 3. Frontend Flutter (`macsapracticaSQL`)
- **Versión (`pubspec.yaml` / `AppVersion`):** `1.0.6+7`
- **Novedades incluidas:**
  - Traspasos múltiples consistentes, filtro separado de "Transferidos", eliminación de transferidos con autorización de Gerencia y KPIs de reportes estrictamente a nivel de Activo Padre.
  - Flujo de devolución, edición completa y reenvío de averías + conteo exacto de pestañas en *Reportes de Averías*.
  - Notificaciones nativas Web (`Web Notification API`), segundo plano en Android con `WorkManager` (LAN e Internet), ciclo completo de OTs, recordatorios preventivos (7 días antes / vencidos, silenciados si ya hay OT en curso) y alertas de bajas para Gerencia.
  - Generación preventiva controlada por actividad, confirmación en generación anticipada (≤ 7 días) y actualización automática de ciclo al completar doble firma.

---

## v1.0.5+6 — `2026-12-17` (Actualización Consolidada)

### 1. Base de Datos (`SQL Server`)
- **Script a ejecutar:** `database/update_produccion_2026-12-17.sql` (100 % idempotente, UTF-8 con BOM).
- **Contenido:**
  - Catálogos técnicos (`UnidadMedida`, `AtributoCatalogo`, `Marca`), plantillas de activos y `Observaciones`.
  - Control de Sesiones (`dbo.SesionUsuario` + `CerradoEn` / `MotivoCierre`, concurrencia máx. 2 FIFO, cierre automático a 60 min, panel de presencia En línea/Ausente, ranking de uso y cierre remoto).
  - Reportes de operación diaria (Disponibilidad / OEE / MTBF / MTTR).
  - Doble aprobación independiente en OTs (Calidad/Inocuidad + Jefatura de Mantenimiento), rol `calidad` y `OrdenTrabajoPersonal`.
  - RBAC granular (36 permisos, 7 roles, `PermisosPersonalizados`).
  - Correcciones en `SolicitudBaja` (`CantidadSubarbol`, rechazo) y actividades hijas en `PlanPreventivo`.
  - `GRANT EXECUTE` para `[macsa_app]` en los 59 SPs actualizados.

### 2. API Node.js (`macsa-api`)
- **Commit de referencia:** `7c225b7` (cambios desde `71fdf57`).
- **Carpetas/archivos a actualizar en el servidor:**
  - `src/controllers/`, `src/middleware/`, `src/routes/`, `src/security/`, `src/services/`
  - **EXCLUIR SIEMPRE:** `src/image/`, `.env`, `node_modules/` (salvo cambios en `package.json`), y `files/apk/` (salvo al subir un APK nuevo).

### 3. Frontend Flutter (`macsapracticaSQL`)
- **Versión (`pubspec.yaml` / `AppVersion`):** `1.0.5+6`
- **Novedades incluidas:**
  - Conexión unificada Debug/USB (`adb reverse`) y Producción (`ApiClient.serverHost = 192.168.1.15`).
  - Responsividad móvil completa (`320–390 px`) y rediseño sobrio de reportes PDF y Excel (sin saturación de colores, tipos numéricos reales, columnas ajustadas).
  - Doble firma independiente Calidad / Mantenimiento en OTs + corrección de zona horaria (UTC → hora local, formato 12 h `a. m.` / `p. m.`).
  - Selector con buscador de atributos técnicos y unidades de medida en formulario de activos.
  - Bienvenida persistente en barra superior con reloj 12 h en vivo, fecha y sol/luna.
  - Módulo **Control de Sesiones** en *Administración del Sistema*.
  - Arquetipo Visual Institucional (fuente local `Inter`) y **Modo Oscuro** con selector en barra superior (Login fijo en azul claro `#0055A5` y formato de impresión de OT intacto).

---

## v1.0.4+5 — `2026-11-18` / `2026-11-22` (Despliegue Anterior)
- **SQL:** `database/update_produccion_2026-11-18.sql`
- **API:** commit `71fdf57`
- **Contenido:** catálogos dinámicos, plantillas de activos, marcas, centros de costo, paginación y concurrencia base de sesiones.
