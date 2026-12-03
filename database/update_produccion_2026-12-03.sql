-- ============================================================================
-- MACSA CMMS - SCRIPT CONSOLIDADO DE ACTUALIZACIÓN A PRODUCCIÓN
-- Fecha de corte: 2026-12-02 (Cambios acumulados desde 2026-11-18 hasta hoy)
--
-- Incluye de forma 100% IDEMPOTENTE (seguro para re-ejecutar):
--   1. [2026-11-20] Seguridad: bloqueo 15 min, tabla dbo.SesionUsuario (máx. 2 sesiones FIFO) y SPs de sesión
--   2. [2026-11-24] Disponibilidad y OEE: fix error 500 al guardar reporte diario, MTBF/MTTR y equipos de proceso
--   3. [2026-11-27] Flujo técnico OTs: rol 'tecnico', permisos execute/approve, tiempos, pausas y estado reviewPending
--   4. [2026-12-01] Doble aprobación OTs: rol 'calidad', permiso work_order.approve_quality y firma dual Mtto + Calidad
--   5. [2026-12-01/02] Dashboard ejecutivo: Activos Padre, diferenciación Proceso/General y filtros por fecha
--   6. Permisos GRANT SELECT/INSERT/UPDATE/DELETE/EXECUTE para el usuario de aplicación [macsa_app]
--
-- NOTA: Si en el servidor de producción la BD se llama distinto (ej. bdMacsaCMMS),
--       ajuste la instrucción USE [MacsaCMMS] de la línea 20 antes de ejecutar.
-- ============================================================================

USE [MacsaCMMS];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
GO

PRINT N'>> [1/6] Aplicando seguridad de sesiones y bloqueo (2026-11-20)...';
GO

CREATE OR ALTER PROCEDURE dbo.uspLoginRegistrarFallo
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.Usuario
       SET IntentosFallidos = IntentosFallidos + 1,
           BloqueadoHasta   = CASE WHEN IntentosFallidos + 1 >= 5 THEN DATEADD(MINUTE, 15, SYSUTCDATETIME()) ELSE BloqueadoHasta END,
           ActualizadoEn    = SYSUTCDATETIME()
     WHERE UsuarioId = @UserId;
END;
GO

IF OBJECT_ID(N'dbo.SesionUsuario', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.SesionUsuario (
        SesionId          BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_SesionUsuario PRIMARY KEY,
        UsuarioId         INT NOT NULL,
        TokenId           NVARCHAR(64) NOT NULL,
        IpOrigen          NVARCHAR(45) NULL,
        UserAgent         NVARCHAR(255) NULL,
        CreadoEn          DATETIME2(3) NOT NULL CONSTRAINT DF_SesionUsuario_CreadoEn DEFAULT (SYSUTCDATETIME()),
        UltimaActividad   DATETIME2(3) NOT NULL CONSTRAINT DF_SesionUsuario_UltimaActividad DEFAULT (SYSUTCDATETIME()),
        Activa            BIT NOT NULL CONSTRAINT DF_SesionUsuario_Activa DEFAULT (1),
        CONSTRAINT FK_SesionUsuario_Usuario FOREIGN KEY (UsuarioId) REFERENCES dbo.Usuario(UsuarioId) ON DELETE CASCADE
    );

    CREATE NONCLUSTERED INDEX IX_SesionUsuario_Usuario_Activa
        ON dbo.SesionUsuario (UsuarioId, Activa, CreadoEn DESC);

    CREATE UNIQUE NONCLUSTERED INDEX UX_SesionUsuario_TokenId
        ON dbo.SesionUsuario (TokenId);
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspSesionRegistrar
    @UsuarioId INT,
    @TokenId   NVARCHAR(64),
    @IpOrigen  NVARCHAR(45) = NULL,
    @UserAgent NVARCHAR(255) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRANSACTION;
    BEGIN TRY
        INSERT INTO dbo.SesionUsuario (UsuarioId, TokenId, IpOrigen, UserAgent, CreadoEn, UltimaActividad, Activa)
        VALUES (@UsuarioId, @TokenId, @IpOrigen, @UserAgent, SYSUTCDATETIME(), SYSUTCDATETIME(), 1);

        ;WITH SesionesOrdenadas AS (
            SELECT SesionId,
                   ROW_NUMBER() OVER (ORDER BY CreadoEn DESC, SesionId DESC) AS Fila
              FROM dbo.SesionUsuario
             WHERE UsuarioId = @UsuarioId
               AND Activa = 1
        )
        UPDATE s
           SET Activa = 0
          FROM dbo.SesionUsuario s
          JOIN SesionesOrdenadas o ON s.SesionId = o.SesionId
         WHERE o.Fila > 2;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspSesionVerificar
    @UsuarioId INT,
    @TokenId   NVARCHAR(64)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Activa BIT = 0;

    SELECT TOP (1) @Activa = Activa
      FROM dbo.SesionUsuario
     WHERE UsuarioId = @UsuarioId
       AND TokenId = @TokenId;

    IF @Activa = 1
    BEGIN
        UPDATE dbo.SesionUsuario
           SET UltimaActividad = SYSUTCDATETIME()
         WHERE UsuarioId = @UsuarioId
           AND TokenId = @TokenId;
    END;

    SELECT ISNULL(@Activa, 0) AS Activa;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspSesionCerrar
    @UsuarioId INT,
    @TokenId   NVARCHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.SesionUsuario
       SET Activa = 0,
           UltimaActividad = SYSUTCDATETIME()
     WHERE UsuarioId = @UsuarioId
       AND TokenId = @TokenId;
END;
GO

PRINT N'>> [2/6] Aplicando reportes de operación / disponibilidad OEE (2026-11-24)...';
GO

IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Activo') AND name = 'EsEquipoProceso')
BEGIN
    ALTER TABLE dbo.Activo ADD EsEquipoProceso BIT NOT NULL CONSTRAINT DF_Activo_EsEquipoProceso DEFAULT (0);
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteOperacionRegistrar
    @CodigoActivo               NVARCHAR(60),
    @FechaOperacion             DATE,
    @HorasTotalesJornada        DECIMAL(5,2) = 24.0,
    @HorasOperacion             DECIMAL(5,2) = 0.0,
    @HorasParoFalla             DECIMAL(5,2) = 0.0,
    @HorasParoMantPrev          DECIMAL(5,2) = 0.0,
    @HorasParoMantCorr          DECIMAL(5,2) = 0.0,
    @HorasParoPlanificado       DECIMAL(5,2) = 0.0,
    @HorasParoExterno           DECIMAL(5,2) = 0.0,
    @HorasParoOtros             DECIMAL(5,2) = 0.0,
    @Observaciones              NVARCHAR(1000) = NULL,
    @Comentarios                NVARCHAR(1000) = NULL,
    @UsuarioId                  INT = NULL,
    @NombreUsuario              NVARCHAR(200) = N'',
    @RegistradoPorUsuarioId     INT = NULL,
    @RegistradoPorNombreUsuario NVARCHAR(200) = N'',
    @AreaId                     NVARCHAR(15) = NULL,
    @UnidadesProducidas         DECIMAL(12,2) = NULL,
    @UnidadesEsperadas          DECIMAL(12,2) = NULL,
    @UnidadesConformes          DECIMAL(12,2) = NULL,
    @RendimientoDirectoPct      DECIMAL(5,2) = NULL,
    @CalidadDirectoPct          DECIMAL(5,2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @ResAreaId NVARCHAR(15) = @AreaId;
        IF @ResAreaId IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.Area WHERE AreaId = @ResAreaId)
        BEGIN
            SELECT @ResAreaId = AreaId FROM dbo.Activo WHERE CodigoActivo = @CodigoActivo;
        END;
        IF @ResAreaId IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.Area WHERE AreaId = @ResAreaId)
        BEGIN
            SELECT TOP 1 @ResAreaId = AreaId FROM dbo.Area ORDER BY AreaId ASC;
        END;

        DECLARE @Obs NVARCHAR(1000) = COALESCE(@Observaciones, @Comentarios);
        DECLARE @UID INT = COALESCE(@RegistradoPorUsuarioId, @UsuarioId);
        DECLARE @UName NVARCHAR(200) = COALESCE(NULLIF(LTRIM(RTRIM(@RegistradoPorNombreUsuario)), N''),
                                                NULLIF(LTRIM(RTRIM(@NombreUsuario)), N''),
                                                N'Sistema');

        IF EXISTS (SELECT 1 FROM dbo.ReporteOperacionDiaria WHERE CodigoActivo = @CodigoActivo AND FechaOperacion = @FechaOperacion)
        BEGIN
            UPDATE dbo.ReporteOperacionDiaria
               SET AreaId                     = COALESCE(@ResAreaId, AreaId),
                   HorasTotalesJornada        = @HorasTotalesJornada,
                   HorasOperacion             = @HorasOperacion,
                   HorasParoFalla             = @HorasParoFalla,
                   HorasParoMantPrev          = @HorasParoMantPrev,
                   HorasParoMantCorr          = @HorasParoMantCorr,
                   HorasParoPlanificado       = @HorasParoPlanificado,
                   HorasParoExterno           = @HorasParoExterno,
                   Observaciones              = @Obs,
                   RegistradoPorUsuarioId     = @UID,
                   RegistradoPorNombreUsuario = @UName,
                   ActualizadoEn              = SYSUTCDATETIME()
             WHERE CodigoActivo = @CodigoActivo AND FechaOperacion = @FechaOperacion;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.ReporteOperacionDiaria
                (CodigoActivo, AreaId, FechaOperacion, HorasTotalesJornada, HorasOperacion,
                 HorasParoFalla, HorasParoMantPrev, HorasParoMantCorr, HorasParoPlanificado,
                 HorasParoExterno, Observaciones, RegistradoPorUsuarioId, RegistradoPorNombreUsuario, RegistradoEn)
            VALUES
                (@CodigoActivo, @ResAreaId, @FechaOperacion, @HorasTotalesJornada, @HorasOperacion,
                 @HorasParoFalla, @HorasParoMantPrev, @HorasParoMantCorr, @HorasParoPlanificado,
                 @HorasParoExterno, @Obs, @UID, @UName, SYSUTCDATETIME());
        END;

        COMMIT TRANSACTION;

        SELECT TOP 1
            r.ReporteId,
            r.CodigoActivo,
            COALESCE(a.Nombre, r.CodigoActivo) AS NombreActivo,
            r.AreaId,
            COALESCE(ar.Nombre, r.AreaId) AS NombreArea,
            r.FechaOperacion,
            r.HorasTotalesJornada,
            r.HorasOperacion,
            r.HorasParoFalla,
            r.HorasParoMantPrev,
            r.HorasParoMantCorr,
            r.HorasParoPlanificado,
            r.HorasParoExterno,
            r.Observaciones,
            CONCAT(DATEPART(YEAR, r.FechaOperacion), '-W', RIGHT('0' + CAST(DATEPART(ISO_WEEK, r.FechaOperacion) AS VARCHAR(2)), 2)) AS SemanaISO,
            r.RegistradoPorUsuarioId,
            r.RegistradoPorNombreUsuario,
            r.RegistradoEn,
            r.ActualizadoEn,
            CAST(ROUND(CASE WHEN r.HorasTotalesJornada > 0 THEN (r.HorasOperacion / r.HorasTotalesJornada) * 100.0 ELSE 0.0 END, 2) AS DECIMAL(5,2)) AS DisponibilidadPct
        FROM dbo.ReporteOperacionDiaria r
        LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
        LEFT JOIN dbo.Area ar ON ar.AreaId = r.AreaId
        WHERE r.CodigoActivo = @CodigoActivo AND r.FechaOperacion = @FechaOperacion;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteOperacionMetricas
    @CodigoActivo NVARCHAR(60) = NULL,
    @AreaId       NVARCHAR(15) = NULL,
    @FechaDesde   DATE = NULL,
    @FechaHasta   DATE = NULL,
    @FechaInicio  DATE = NULL,
    @FechaFin     DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Inicio DATE = COALESCE(@FechaDesde, @FechaInicio, DATEADD(DAY, -30, CAST(SYSUTCDATETIME() AS DATE)));
    DECLARE @Fin DATE = COALESCE(@FechaHasta, @FechaFin, CAST(SYSUTCDATETIME() AS DATE));

    SELECT
        COUNT(1)                                    AS DiasConReporte,
        @CodigoActivo                               AS CodigoActivo,
        @Inicio                                     AS FechaDesde,
        @Fin                                        AS FechaHasta,
        COUNT(DISTINCT r.CodigoActivo)              AS TotalEquiposMonitoreados,
        COALESCE(SUM(r.HorasTotalesJornada), 0.00)  AS TotalHorasJornada,
        COALESCE(SUM(r.HorasOperacion), 0.00)       AS TotalHorasOperacion,
        COALESCE(SUM(r.HorasParoFalla), 0.00)       AS TotalParoFalla,
        COALESCE(SUM(r.HorasParoMantPrev), 0.00)    AS TotalParoMantPrev,
        COALESCE(SUM(r.HorasParoMantCorr), 0.00)    AS TotalParoMantCorr,
        COALESCE(SUM(r.HorasParoPlanificado), 0.00) AS TotalParoPlanificado,
        COALESCE(SUM(r.HorasParoExterno), 0.00)     AS TotalParoExterno,
        COALESCE(SUM(r.HorasParoMantPrev), 0.00)    AS TotalHorasParoPreventivo,
        COALESCE(SUM(r.HorasParoMantCorr), 0.00)    AS TotalHorasParoCorrectivo,
        CASE WHEN SUM(r.HorasTotalesJornada) > 0
             THEN ROUND((SUM(r.HorasOperacion) / SUM(r.HorasTotalesJornada)) * 100.0, 2)
             ELSE 0.00 END AS DisponibilidadPct,
        CASE WHEN SUM(r.HorasTotalesJornada) > 0
             THEN ROUND((SUM(r.HorasOperacion) / SUM(r.HorasTotalesJornada)) * 100.0, 2)
             ELSE 0.00 END AS PorcentajeDisponibilidadGlobal,
        CASE WHEN SUM(CASE WHEN r.HorasParoFalla > 0 THEN 1 ELSE 0 END) > 0
             THEN ROUND(SUM(r.HorasOperacion) / NULLIF(SUM(CASE WHEN r.HorasParoFalla > 0 THEN 1 ELSE 0 END), 0), 2)
             ELSE NULL END AS MTBF_Horas,
        CASE WHEN SUM(CASE WHEN r.HorasParoFalla > 0 THEN 1 ELSE 0 END) > 0
             THEN ROUND(SUM(r.HorasParoFalla) / NULLIF(SUM(CASE WHEN r.HorasParoFalla > 0 THEN 1 ELSE 0 END), 0), 2)
             ELSE NULL END AS MTTR_Horas
      FROM dbo.ReporteOperacionDiaria r
     WHERE (@CodigoActivo IS NULL OR r.CodigoActivo = @CodigoActivo)
       AND (@AreaId IS NULL OR r.AreaId = @AreaId)
       AND r.FechaOperacion BETWEEN @Inicio AND @Fin;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteOperacionObtenerPorSemana
    @AreaId          NVARCHAR(15),
    @LunesDeLaSemana DATE = NULL,
    @FechaInicio     DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @BaseDate DATE = COALESCE(@LunesDeLaSemana, @FechaInicio, CAST(SYSUTCDATETIME() AS DATE));
    DECLARE @Lunes DATE = DATEADD(DAY, - (DATEPART(WEEKDAY, @BaseDate) + 5) % 7, @BaseDate);
    DECLARE @Domingo DATE = DATEADD(DAY, 6, @Lunes);

    SELECT r.ReporteId,
           r.CodigoActivo,
           COALESCE(a.Nombre, r.CodigoActivo) AS NombreActivo,
           r.AreaId,
           COALESCE(ar.Nombre, r.AreaId) AS NombreArea,
           r.FechaOperacion,
           r.HorasTotalesJornada,
           r.HorasOperacion,
           r.HorasParoFalla,
           r.HorasParoMantPrev,
           r.HorasParoMantCorr,
           r.HorasParoPlanificado,
           r.HorasParoExterno,
           r.Observaciones,
           CONCAT(DATEPART(YEAR, r.FechaOperacion), '-W', RIGHT('0' + CAST(DATEPART(ISO_WEEK, r.FechaOperacion) AS VARCHAR(2)), 2)) AS SemanaISO,
           r.RegistradoPorUsuarioId,
           r.RegistradoPorNombreUsuario,
           r.RegistradoEn,
           r.ActualizadoEn,
           CAST(ROUND(CASE WHEN r.HorasTotalesJornada > 0 THEN (r.HorasOperacion / r.HorasTotalesJornada) * 100.0 ELSE 0.0 END, 2) AS DECIMAL(5,2)) AS DisponibilidadPct
      FROM dbo.ReporteOperacionDiaria r
      LEFT JOIN dbo.Activo a ON r.CodigoActivo = a.CodigoActivo
      LEFT JOIN dbo.Area ar ON r.AreaId = ar.AreaId
     WHERE (@AreaId IS NULL OR r.AreaId = @AreaId)
       AND r.FechaOperacion BETWEEN @Lunes AND @Domingo
     ORDER BY r.FechaOperacion DESC, r.CodigoActivo ASC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspEquipoProcesoListarPorArea
    @AreaId NVARCHAR(15) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.CodigoActivo,
           a.Nombre,
           a.Marca,
           a.Modelo,
           a.AreaId,
           ar.Nombre AS NombreArea,
           a.EsEquipoProceso
      FROM dbo.Activo a
      LEFT JOIN dbo.Area ar ON ar.AreaId = a.AreaId
     WHERE (@AreaId IS NULL OR a.AreaId = @AreaId)
       AND a.Nivel = 'equipment'
       AND a.Estado <> 'deleted'
       AND a.EsEquipoProceso = 1
     ORDER BY a.CodigoActivo ASC;
END;
GO

PRINT N'>> [3/6] Aplicando roles técnico/calidad, permisos y columnas de OTs (2026-11-27 + 2026-12-01)...';
GO

-- Roles nuevos
IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE CodigoRol = 'tecnico')
    INSERT INTO dbo.Rol (CodigoRol, Nombre) VALUES ('tecnico', N'Personal de Mantenimiento');
IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE CodigoRol = 'calidad')
    INSERT INTO dbo.Rol (CodigoRol, Nombre) VALUES ('calidad', N'Calidad / Inocuidad');

-- Permisos nuevos
IF NOT EXISTS (SELECT 1 FROM dbo.Permiso WHERE CodigoPermiso = 'work_order.execute')
    INSERT INTO dbo.Permiso (CodigoPermiso) VALUES ('work_order.execute');
IF NOT EXISTS (SELECT 1 FROM dbo.Permiso WHERE CodigoPermiso = 'work_order.approve')
    INSERT INTO dbo.Permiso (CodigoPermiso) VALUES ('work_order.approve');
IF NOT EXISTS (SELECT 1 FROM dbo.Permiso WHERE CodigoPermiso = 'work_order.approve_quality')
    INSERT INTO dbo.Permiso (CodigoPermiso) VALUES ('work_order.approve_quality');

-- Asignación RolPermiso para 'tecnico'
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'work_order.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'work_order.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'work_order.execute')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'work_order.execute');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'work_order.print')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'work_order.print');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'asset.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'asset.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'breakdown.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'breakdown.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'tecnico' AND CodigoPermiso = 'breakdown.report')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('tecnico', 'breakdown.report');

-- Asignación RolPermiso para 'calidad'
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'dashboard.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'dashboard.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'asset.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'asset.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'work_order.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'work_order.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'work_order.approve_quality')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'work_order.approve_quality');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'work_order.print')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'work_order.print');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'preventive.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'preventive.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'breakdown.report')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'breakdown.report');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'breakdown.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'breakdown.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'operation_report.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'operation_report.view');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'calidad' AND CodigoPermiso = 'kardex.view')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('calidad', 'kardex.view');

-- Asignación RolPermiso para 'jefe' y 'admin'
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'jefe' AND CodigoPermiso = 'work_order.execute')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('jefe', 'work_order.execute');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'jefe' AND CodigoPermiso = 'work_order.approve')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('jefe', 'work_order.approve');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'admin' AND CodigoPermiso = 'work_order.execute')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('admin', 'work_order.execute');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'admin' AND CodigoPermiso = 'work_order.approve')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('admin', 'work_order.approve');
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'admin' AND CodigoPermiso = 'work_order.approve_quality')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('admin', 'work_order.approve_quality');
GO

-- Columnas de tiempos, pausas y doble aprobación en dbo.OrdenTrabajo
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'FechaInicioReal')
    ALTER TABLE dbo.OrdenTrabajo ADD FechaInicioReal DATETIME2(3) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'FechaFinReal')
    ALTER TABLE dbo.OrdenTrabajo ADD FechaFinReal DATETIME2(3) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'MinutosPausaAcumulados')
    ALTER TABLE dbo.OrdenTrabajo ADD MinutosPausaAcumulados INT NOT NULL CONSTRAINT DF_OT_MinutosPausa DEFAULT (0);
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'FechaUltimaPausa')
    ALTER TABLE dbo.OrdenTrabajo ADD FechaUltimaPausa DATETIME2(3) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'MotivoPausa')
    ALTER TABLE dbo.OrdenTrabajo ADD MotivoPausa NVARCHAR(500) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoPorUsuarioId')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoPorUsuarioId INT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoPorNombreUsuario')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoPorNombreUsuario NVARCHAR(100) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoEn')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoEn DATETIME2(3) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoCalidadPorUsuarioId')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadPorUsuarioId INT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoCalidadPorNombreUsuario')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadPorNombreUsuario NVARCHAR(100) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'AprobadoCalidadEn')
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadEn DATETIME2(3) NULL;
GO

-- Actualizar CHECK constraint CK_OT_Estado
DECLARE @chkName NVARCHAR(128);
SELECT @chkName = name
  FROM sys.check_constraints
 WHERE parent_object_id = OBJECT_ID(N'dbo.OrdenTrabajo')
   AND definition LIKE '%Estado%';
IF @chkName IS NOT NULL
    EXEC(N'ALTER TABLE dbo.OrdenTrabajo DROP CONSTRAINT [' + @chkName + N'];');
ALTER TABLE dbo.OrdenTrabajo ADD CONSTRAINT CK_OT_Estado
    CHECK (Estado IN ('pending','inProgress','paused','reviewPending','completed','cancelled','unfulfilled','rescheduled'));
GO


-- ----------------------------------------------------------------------------
-- 1. TVP NORMALIZADO PARA LISTAS DE ENTEROS (EmpleadoId)
-- ----------------------------------------------------------------------------
IF TYPE_ID(N'dbo.TipoListaEnteros') IS NULL
BEGIN
    CREATE TYPE dbo.TipoListaEnteros AS TABLE (
        Valor INT NOT NULL
    );
END;
GO

-- ----------------------------------------------------------------------------
-- 2. COLUMNA EsPersonalExterno EN dbo.OrdenTrabajo + FechaIngreso EN dbo.Empleado
-- ----------------------------------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.OrdenTrabajo') AND name = 'EsPersonalExterno')
BEGIN
    ALTER TABLE dbo.OrdenTrabajo
        ADD EsPersonalExterno BIT NOT NULL CONSTRAINT DF_OT_EsPersonalExterno DEFAULT (0);
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_OrdenTrabajo_EsPersonalExterno' AND object_id = OBJECT_ID(N'dbo.OrdenTrabajo'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_OrdenTrabajo_EsPersonalExterno
        ON dbo.OrdenTrabajo (EsPersonalExterno, Estado)
        INCLUDE (CreadoEn, FechaProgramada, HorasReales, HorasEstimadas, AprobadoEn, AprobadoCalidadEn, FechaFinReal, FechaInicioReal, MinutosPausaAcumulados);
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Empleado') AND name = 'FechaIngreso')
BEGIN
    ALTER TABLE dbo.Empleado ADD FechaIngreso DATE NULL;
END;
GO

-- ----------------------------------------------------------------------------
-- 3. TABLA PUENTE NORMALIZADA 3FN: dbo.OrdenTrabajoPersonal
-- ----------------------------------------------------------------------------
IF OBJECT_ID(N'dbo.OrdenTrabajoPersonal', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.OrdenTrabajoPersonal (
        OrdenTrabajoId NVARCHAR(20) NOT NULL,
        EmpleadoId     INT          NOT NULL,
        EsResponsable  BIT          NOT NULL CONSTRAINT DF_OTP_EsResp DEFAULT (0),
        AsignadoEn     DATETIME2(3) NOT NULL CONSTRAINT DF_OTP_AsignadoEn DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_OrdenTrabajoPersonal PRIMARY KEY (OrdenTrabajoId, EmpleadoId),
        CONSTRAINT FK_OTP_OrdenTrabajo FOREIGN KEY (OrdenTrabajoId) REFERENCES dbo.OrdenTrabajo(OrdenTrabajoId) ON DELETE CASCADE,
        CONSTRAINT FK_OTP_Empleado     FOREIGN KEY (EmpleadoId)     REFERENCES dbo.Empleado(EmpleadoId)
    );

    CREATE NONCLUSTERED INDEX IX_OrdenTrabajoPersonal_EmpleadoId
        ON dbo.OrdenTrabajoPersonal (EmpleadoId)
        INCLUDE (OrdenTrabajoId, AsignadoEn);
END;
GO

-- Backfill idempotente de asignaciones históricas registradas como texto en AsignadoA / ResponsableMantenimiento
;WITH NombresOT AS (
    SELECT ot.OrdenTrabajoId,
           LTRIM(RTRIM(s.value)) AS Nombre
      FROM dbo.OrdenTrabajo ot
      CROSS APPLY STRING_SPLIT(COALESCE(ot.AsignadoA, N''), N',') s
     WHERE ot.EsPersonalExterno = 0
       AND NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL
    UNION
    SELECT ot.OrdenTrabajoId,
           LTRIM(RTRIM(s.value)) AS Nombre
      FROM dbo.OrdenTrabajo ot
      CROSS APPLY STRING_SPLIT(COALESCE(ot.ResponsableMantenimiento, N''), N',') s
     WHERE ot.EsPersonalExterno = 0
       AND NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL
)
INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
SELECT DISTINCT n.OrdenTrabajoId, e.EmpleadoId, 0
  FROM NombresOT n
  JOIN dbo.Empleado e
    ON LTRIM(RTRIM(e.NombreCompleto)) COLLATE DATABASE_DEFAULT = n.Nombre COLLATE DATABASE_DEFAULT
 WHERE NOT EXISTS (
     SELECT 1
       FROM dbo.OrdenTrabajoPersonal otp
      WHERE otp.OrdenTrabajoId = n.OrdenTrabajoId
        AND otp.EmpleadoId = e.EmpleadoId
 );
GO

-- ----------------------------------------------------------------------------
-- 4. ACTUALIZAR PROCEDIMIENTO: dbo.uspOrdenTrabajoCrear
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoCrear
    @AssetCode           NVARCHAR(60) = N'',
    @AssetName           NVARCHAR(200),
    @AreaId              NVARCHAR(15) = NULL,
    @AreaName            NVARCHAR(200) = NULL,
    @Description         NVARCHAR(MAX),
    @Priority            NVARCHAR(10) = N'medium',
    @AssignedTo          NVARCHAR(200) = NULL,
    @AssignedStaffCount  INT = NULL,
    @EstimatedHours      DECIMAL(6,2) = NULL,
    @ScheduledDate       DATETIME2(3) = NULL,
    @ReportId            BIGINT = NULL,
    @CreatedByUserId     INT = NULL,
    @CreatedByUserName   NVARCHAR(100) = N'',
    @Materials           dbo.TipoMaterialOrdenTrabajo READONLY,
    @WorkTypes           dbo.TipoListaTexto READONLY,
    @EsPersonalExterno   BIT = 0,
    @AssignedEmployeeIds dbo.TipoListaEnteros READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        IF NULLIF(@AssetCode, '') IS NOT NULL
        BEGIN
            DECLARE @OTExistenteId NVARCHAR(20);
            SELECT TOP 1 @OTExistenteId = OrdenTrabajoId
              FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
             WHERE CodigoActivo = @AssetCode
               AND Estado IN (N'pending', N'inProgress', N'in_progress', N'paused');

            IF @OTExistenteId IS NOT NULL
            BEGIN
                DECLARE @MsgOT NVARCHAR(250) = CONCAT(N'El activo ', @AssetCode, N' ya cuenta con una orden de trabajo abierta (', @OTExistenteId, N'). Debe concluirse o cancelarse antes de emitir una nueva.');
                RAISERROR(@MsgOT, 16, 1);
            END;
        END;

        DECLARE @IsExternal BIT = COALESCE(@EsPersonalExterno, 0);
        DECLARE @FinalAssignedTo NVARCHAR(200) = NULLIF(LTRIM(RTRIM(@AssignedTo)), N'');
        DECLARE @FinalStaffCount INT = @AssignedStaffCount;

        DECLARE @MatchedEmployees TABLE (
            EmpleadoId     INT NOT NULL PRIMARY KEY,
            NombreCompleto NVARCHAR(150) NOT NULL
        );

        IF @IsExternal = 1
        BEGIN
            SET @FinalAssignedTo = COALESCE(@FinalAssignedTo, N'Personal Externo (Contratista)');
            IF @FinalStaffCount IS NULL OR @FinalStaffCount < 1
                SET @FinalStaffCount = 1;
        END
        ELSE
        BEGIN
            INSERT INTO @MatchedEmployees (EmpleadoId, NombreCompleto)
            SELECT DISTINCT e.EmpleadoId, e.NombreCompleto
              FROM @AssignedEmployeeIds ids
              JOIN dbo.Empleado e ON e.EmpleadoId = ids.Valor;

            -- Compatibilidad con clientes/pruebas que envíen solo nombres exactos
            IF NOT EXISTS (SELECT 1 FROM @MatchedEmployees) AND @FinalAssignedTo IS NOT NULL
            BEGIN
                INSERT INTO @MatchedEmployees (EmpleadoId, NombreCompleto)
                SELECT DISTINCT e.EmpleadoId, e.NombreCompleto
                  FROM STRING_SPLIT(@FinalAssignedTo, N',') s
                  JOIN dbo.Empleado e
                    ON LTRIM(RTRIM(e.NombreCompleto)) COLLATE DATABASE_DEFAULT = LTRIM(RTRIM(s.value)) COLLATE DATABASE_DEFAULT
                 WHERE NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL;
            END;

            IF @FinalAssignedTo IS NULL AND EXISTS (SELECT 1 FROM @MatchedEmployees)
            BEGIN
                SELECT @FinalAssignedTo = STRING_AGG(NombreCompleto, N', ')
                  FROM @MatchedEmployees;
            END;

            IF @FinalStaffCount IS NULL AND EXISTS (SELECT 1 FROM @MatchedEmployees)
            BEGIN
                SELECT @FinalStaffCount = COUNT(*) FROM @MatchedEmployees;
            END;
        END;

        DECLARE @cCount TABLE (v INT NOT NULL);
        UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
           SET SiguienteNumero += 1
         OUTPUT deleted.SiguienteNumero INTO @cCount(v)
          WHERE Nombre = 'work_orders';

        DECLARE @seq INT; SELECT @seq = v FROM @cCount;
        DECLARE @woId NVARCHAR(20) = CONCAT('OT-', YEAR(SYSUTCDATETIME()), '-', FORMAT(@seq, '0000'));

        INSERT INTO dbo.OrdenTrabajo
            (OrdenTrabajoId, CodigoActivo, NombreActivo, AreaId, NombreArea, Descripcion,
             Estado, Prioridad, AsignadoA, CantidadPersonalAsignado, HorasEstimadas,
             FechaProgramada, ReporteId, CreadoPorUsuarioId, CreadoPorNombreUsuario,
             EsPersonalExterno, CreadoEn)
        VALUES
            (@woId, NULLIF(@AssetCode, ''), @AssetName, @AreaId, @AreaName, @Description,
             'pending', @Priority, @FinalAssignedTo, @FinalStaffCount, @EstimatedHours,
             @ScheduledDate, @ReportId, @CreatedByUserId, @CreatedByUserName,
             @IsExternal, SYSUTCDATETIME());

        IF @IsExternal = 0 AND EXISTS (SELECT 1 FROM @MatchedEmployees)
        BEGIN
            INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
            SELECT @woId, EmpleadoId, 1
              FROM @MatchedEmployees;
        END;

        INSERT INTO dbo.MaterialOrdenTrabajo (OrdenTrabajoId, NumeroLinea, Descripcion, Cantidad, Unidad)
        SELECT @woId, ROW_NUMBER() OVER (ORDER BY NumeroLinea), Descripcion, Cantidad, ISNULL(Unidad, 'pz')
          FROM @Materials;

        INSERT INTO dbo.TipoTrabajoOrdenTrabajo (OrdenTrabajoId, TipoTrabajo)
        SELECT DISTINCT @woId, LTRIM(RTRIM(Valor)) FROM @WorkTypes WHERE LTRIM(RTRIM(Valor)) <> '';

        IF @ReportId IS NOT NULL
        BEGIN
            UPDATE dbo.ReporteAveria
               SET OrdenTrabajoId = @woId, Estado = 'inWorkOrder'
             WHERE ReporteId = @ReportId;
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@CreatedByUserId, @CreatedByUserName, 'WORK_ORDER_CREATED', 'WORK_ORDERS', @woId,
                CONCAT(N'OT creada: ', @woId, N' para ', @AssetName,
                       CASE WHEN @IsExternal = 1 THEN N' [Personal Externo]' ELSE N'' END,
                       N' (Prioridad: ', @Priority, N').'));

        COMMIT TRANSACTION;
        SELECT @woId AS WorkOrderId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ----------------------------------------------------------------------------
-- 5. ACTUALIZAR PROCEDIMIENTO: dbo.uspOrdenTrabajoActualizarDetalles
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoActualizarDetalles
    @WorkOrderId                  NVARCHAR(20),
    @Description                  NVARCHAR(MAX) = NULL,
    @Priority                     NVARCHAR(10) = NULL,
    @AssignedTo                   NVARCHAR(200) = NULL,
    @AssignedStaffCount           INT = NULL,
    @EstimatedHours               DECIMAL(6,2) = NULL,
    @ActualHours                  DECIMAL(6,2) = NULL,
    @WorkDoneDescription          NVARCHAR(MAX) = NULL,
    @WorkDescription              NVARCHAR(MAX) = NULL,
    @IsCompleted                  BIT = NULL,
    @UnfulfillmentReason          NVARCHAR(500) = NULL,
    @UnfulfilledReason            NVARCHAR(500) = NULL,
    @ReprogramDate                DATETIME2(3) = NULL,
    @RescheduledDate              DATETIME2(3) = NULL,
    @AccHaccpResponsible          NVARCHAR(200) = NULL,
    @ResponsableAccHaccp          NVARCHAR(200) = NULL,
    @MaintenanceResponsible       NVARCHAR(200) = NULL,
    @ResponsableMantenimiento     NVARCHAR(200) = NULL,
    @ResponsableJefeArea          NVARCHAR(200) = NULL,
    @ResponsableJefeMantenimiento NVARCHAR(200) = NULL,
    @ScheduledDate                DATETIME2(3) = NULL,
    @UserId                       INT = NULL,
    @UserName                     NVARCHAR(100) = N'',
    @Materials                    dbo.TipoMaterialOrdenTrabajo READONLY,
    @WorkTypes                    dbo.TipoListaTexto READONLY,
    @EsPersonalExterno            BIT = NULL,
    @AssignedEmployeeIds          dbo.TipoListaEnteros READONLY,
    @SyncAssignedEmployees        BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CurrentExternal BIT = 0;
        SELECT @CurrentExternal = EsPersonalExterno
          FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
         WHERE OrdenTrabajoId = @WorkOrderId;

        DECLARE @EffectiveExternal BIT = COALESCE(@EsPersonalExterno, @CurrentExternal);
        DECLARE @FinalAssignedTo NVARCHAR(200) = @AssignedTo;

        IF @EffectiveExternal = 1 AND NULLIF(LTRIM(RTRIM(COALESCE(@FinalAssignedTo, N''))), N'') IS NULL
        BEGIN
            SET @FinalAssignedTo = N'Personal Externo (Contratista)';
        END;

        IF @EffectiveExternal = 0 AND @SyncAssignedEmployees = 1 AND NULLIF(LTRIM(RTRIM(COALESCE(@FinalAssignedTo, N''))), N'') IS NULL
        BEGIN
            SELECT @FinalAssignedTo = STRING_AGG(e.NombreCompleto, N', ')
              FROM @AssignedEmployeeIds ids
              JOIN dbo.Empleado e ON e.EmpleadoId = ids.Valor;
        END;

        UPDATE dbo.OrdenTrabajo
           SET Descripcion                  = COALESCE(@Description, Descripcion),
               Prioridad                    = COALESCE(@Priority, Prioridad),
               EsPersonalExterno            = @EffectiveExternal,
               AsignadoA                    = COALESCE(@FinalAssignedTo, AsignadoA),
               CantidadPersonalAsignado     = COALESCE(@AssignedStaffCount, CantidadPersonalAsignado),
               HorasEstimadas               = COALESCE(@EstimatedHours, HorasEstimadas),
               HorasReales                  = COALESCE(@ActualHours, HorasReales),
               DescripcionTrabajoRealizado  = COALESCE(@WorkDoneDescription, @WorkDescription, DescripcionTrabajoRealizado),
               EstaCompletada               = COALESCE(@IsCompleted, EstaCompletada),
               MotivoIncumplimiento         = COALESCE(@UnfulfillmentReason, @UnfulfilledReason, MotivoIncumplimiento),
               FechaReprogramacion          = COALESCE(@ReprogramDate, @RescheduledDate, FechaReprogramacion),
               ResponsableAccHaccp          = COALESCE(@AccHaccpResponsible, @ResponsableAccHaccp, ResponsableAccHaccp),
               ResponsableMantenimiento     = COALESCE(@MaintenanceResponsible, @ResponsableMantenimiento, ResponsableMantenimiento),
               ResponsableJefeArea          = COALESCE(@ResponsableJefeArea, ResponsableJefeArea),
               ResponsableJefeMantenimiento = COALESCE(@ResponsableJefeMantenimiento, ResponsableJefeMantenimiento),
               FechaProgramada              = COALESCE(@ScheduledDate, FechaProgramada),
               ActualizadoEn                = SYSUTCDATETIME()
         WHERE OrdenTrabajoId = @WorkOrderId;

        IF @EffectiveExternal = 1
        BEGIN
            DELETE FROM dbo.OrdenTrabajoPersonal WHERE OrdenTrabajoId = @WorkOrderId;
        END
        ELSE IF @SyncAssignedEmployees = 1
        BEGIN
            DELETE FROM dbo.OrdenTrabajoPersonal WHERE OrdenTrabajoId = @WorkOrderId;

            INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
            SELECT DISTINCT @WorkOrderId, e.EmpleadoId, 1
              FROM @AssignedEmployeeIds ids
              JOIN dbo.Empleado e ON e.EmpleadoId = ids.Valor;
        END
        ELSE IF NULLIF(LTRIM(RTRIM(COALESCE(@AssignedTo, N''))), N'') IS NOT NULL
             OR NULLIF(LTRIM(RTRIM(COALESCE(@MaintenanceResponsible, @ResponsableMantenimiento, N''))), N'') IS NOT NULL
        BEGIN
            ;WITH NombresExtra AS (
                SELECT LTRIM(RTRIM(s.value)) AS Nombre
                  FROM STRING_SPLIT(COALESCE(@AssignedTo, N''), N',') s
                 WHERE NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL
                UNION
                SELECT LTRIM(RTRIM(s.value)) AS Nombre
                  FROM STRING_SPLIT(COALESCE(@MaintenanceResponsible, @ResponsableMantenimiento, N''), N',') s
                 WHERE NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL
            )
            INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
            SELECT DISTINCT @WorkOrderId, e.EmpleadoId, 0
              FROM NombresExtra nx
              JOIN dbo.Empleado e
                ON LTRIM(RTRIM(e.NombreCompleto)) COLLATE DATABASE_DEFAULT = nx.Nombre COLLATE DATABASE_DEFAULT
             WHERE NOT EXISTS (
                 SELECT 1 FROM dbo.OrdenTrabajoPersonal otp
                  WHERE otp.OrdenTrabajoId = @WorkOrderId AND otp.EmpleadoId = e.EmpleadoId
             );
        END;

        IF EXISTS (SELECT 1 FROM @Materials)
        BEGIN
            DELETE FROM dbo.MaterialOrdenTrabajo WHERE OrdenTrabajoId = @WorkOrderId;
            INSERT INTO dbo.MaterialOrdenTrabajo (OrdenTrabajoId, NumeroLinea, Descripcion, Cantidad, Unidad)
            SELECT @WorkOrderId, NumeroLinea, Descripcion, Cantidad, Unidad FROM @Materials;
        END;

        IF EXISTS (SELECT 1 FROM @WorkTypes)
        BEGIN
            DELETE FROM dbo.TipoTrabajoOrdenTrabajo WHERE OrdenTrabajoId = @WorkOrderId;
            INSERT INTO dbo.TipoTrabajoOrdenTrabajo (OrdenTrabajoId, TipoTrabajo)
            SELECT @WorkOrderId, Valor FROM @WorkTypes;
        END;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ----------------------------------------------------------------------------
-- 6. ACTUALIZAR dbo.uspOrdenTrabajoActualizarEstado (registra técnico ejecutor en 3FN)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoActualizarEstado
    @WorkOrderId           NVARCHAR(20),
    @NewStatus             NVARCHAR(20),
    @UserId                INT = NULL,
    @UserName              NVARCHAR(100) = N'',
    @MotivoPausa           NVARCHAR(500) = NULL,
    @MotivoReprogramacion  NVARCHAR(500) = NULL,
    @FechaReprogramacion   DATETIME2(3) = NULL,
    @HorasReales           DECIMAL(6,2) = NULL,
    @TrabajoRealizado      NVARCHAR(MAX) = NULL,
    @Observaciones         NVARCHAR(MAX) = NULL,
    @TipoAprobacion        NVARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual NVARCHAR(20);
        DECLARE @FInicio DATETIME2(3);
        DECLARE @FUltimaPausa DATETIME2(3);
        DECLARE @MinPausa INT;
        DECLARE @MantAprobadaEn DATETIME2(3);
        DECLARE @CalidadAprobadaEn DATETIME2(3);
        DECLARE @RepId BIGINT;
        DECLARE @EsExterno BIT;

        SELECT @EstadoActual = Estado,
               @FInicio = FechaInicioReal,
               @FUltimaPausa = FechaUltimaPausa,
               @MinPausa = COALESCE(MinutosPausaAcumulados, 0),
               @MantAprobadaEn = AprobadoEn,
               @CalidadAprobadaEn = AprobadoCalidadEn,
               @RepId = ReporteId,
               @EsExterno = EsPersonalExterno
          FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
         WHERE OrdenTrabajoId = @WorkOrderId;

        IF @EstadoActual IS NULL
        BEGIN
            RAISERROR(N'La orden de trabajo no existe.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Si ejecuta personal interno y el usuario está vinculado a un EmpleadoId,
        -- garantizar vínculo normalizado en dbo.OrdenTrabajoPersonal.
        IF @EsExterno = 0 AND @UserId IS NOT NULL AND @NewStatus IN ('inProgress', 'reviewPending')
        BEGIN
            DECLARE @ExecutorEmpId INT = NULL;
            SELECT @ExecutorEmpId = EmpleadoId FROM dbo.Usuario WHERE UsuarioId = @UserId;
            IF @ExecutorEmpId IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM dbo.OrdenTrabajoPersonal WHERE OrdenTrabajoId = @WorkOrderId AND EmpleadoId = @ExecutorEmpId)
            BEGIN
                INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
                VALUES (@WorkOrderId, @ExecutorEmpId, 1);
            END;
        END;

        DECLARE @KardexAccion NVARCHAR(40) = 'WORK_ORDER_STATUS_CHANGED';
        DECLARE @KardexDetalle NVARCHAR(500) = CONCAT(N'Estado de OT ', @WorkOrderId, N' cambiado de ', @EstadoActual, N' a ', @NewStatus, N'.');
        DECLARE @EstadoResultante NVARCHAR(20) = @NewStatus;
        DECLARE @DobleAprobacionCompleta BIT = 0;

        IF @NewStatus = 'inProgress' AND @EstadoActual <> 'reviewPending'
        BEGIN
            IF @FInicio IS NULL
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       FechaInicioReal = SYSUTCDATETIME(),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_STARTED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' iniciada por ', CASE WHEN @EsExterno = 1 THEN N'Personal Externo (reg. por ' + @UserName + N')' ELSE N'técnico ' + @UserName END, N'.');
            END
            ELSE IF @EstadoActual = 'paused' AND @FUltimaPausa IS NOT NULL
            BEGIN
                DECLARE @MinPausaTranscurridos INT = DATEDIFF(MINUTE, @FUltimaPausa, SYSUTCDATETIME());
                IF @MinPausaTranscurridos < 0 SET @MinPausaTranscurridos = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       MinutosPausaAcumulados = @MinPausa + @MinPausaTranscurridos,
                       FechaUltimaPausa = NULL,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_RESUMED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reanudada por ', @UserName, N'.');
            END
            ELSE
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @EstadoActual = 'reviewPending' AND @NewStatus = 'inProgress'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'inProgress',
                   AprobadoPorUsuarioId = NULL,
                   AprobadoPorNombreUsuario = NULL,
                   AprobadoEn = NULL,
                   AprobadoCalidadPorUsuarioId = NULL,
                   AprobadoCalidadPorNombreUsuario = NULL,
                   AprobadoCalidadEn = NULL,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_REOPENED';
            SET @KardexDetalle = CONCAT(
                N'OT ', @WorkOrderId, N' reabierta y devuelta a ejecución por ', @UserName,
                CASE WHEN NULLIF(LTRIM(RTRIM(COALESCE(@Observaciones, N''))), N'') IS NOT NULL
                     THEN CONCAT(N'. Observaciones: ', LTRIM(RTRIM(@Observaciones)))
                     ELSE N'.' END
            );
        END
        ELSE IF @NewStatus = 'paused'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'paused',
                   FechaUltimaPausa = SYSUTCDATETIME(),
                   MotivoPausa = COALESCE(@MotivoPausa, N'Pausa temporal'),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_PAUSED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' pausada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoPausa, N'Sin motivo'));
        END
        ELSE IF @NewStatus = 'reviewPending'
        BEGIN
            DECLARE @FInicioCalc DATETIME2(3) = COALESCE(@FInicio, SYSUTCDATETIME());
            DECLARE @MinutosTotales INT = DATEDIFF(MINUTE, @FInicioCalc, SYSUTCDATETIME()) - @MinPausa;
            IF @MinutosTotales < 1 SET @MinutosTotales = 1;

            DECLARE @HorasCalculadas DECIMAL(6,2) = CAST(ROUND(CAST(@MinutosTotales AS DECIMAL(10,2)) / 60.0, 2) AS DECIMAL(6,2));
            DECLARE @HorasFinales DECIMAL(6,2) = COALESCE(@HorasReales, @HorasCalculadas);

            UPDATE dbo.OrdenTrabajo
               SET Estado = 'reviewPending',
                   FechaFinReal = SYSUTCDATETIME(),
                   HorasReales = @HorasFinales,
                   DescripcionTrabajoRealizado = COALESCE(@TrabajoRealizado, @Observaciones, DescripcionTrabajoRealizado),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_SUBMITTED_FOR_REVIEW';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' finalizada ', CASE WHEN @EsExterno = 1 THEN N'(Personal Externo) ' ELSE N'por ' + @UserName + N' ' END, N'y enviada a doble validación (Horas reales: ', CAST(@HorasFinales AS VARCHAR(10)), N'h).');
        END
        ELSE IF @NewStatus = 'completed'
        BEGIN
            IF @EstadoActual = 'completed'
            BEGIN
                RAISERROR(N'La orden de trabajo ya está aprobada y cerrada.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            DECLARE @TipoAprob NVARCHAR(20) = LOWER(LTRIM(RTRIM(COALESCE(@TipoAprobacion, N'maintenance'))));
            IF @TipoAprob NOT IN ('maintenance', 'quality')
            BEGIN
                RAISERROR(N'Tipo de aprobación inválido. Debe ser maintenance o quality.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            IF @TipoAprob = 'quality'
            BEGIN
                IF @CalidadAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Calidad.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @CalidadAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoCalidadPorUsuarioId = @UserId,
                       AprobadoCalidadPorNombreUsuario = @UserName,
                       AprobadoCalidadEn = @CalidadAprobadaEn,
                       ResponsableAccHaccp = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableAccHaccp)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_QUALITY_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Calidad (', @UserName, N').');
            END
            ELSE
            BEGIN
                IF @MantAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Mantenimiento.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @MantAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoPorUsuarioId = @UserId,
                       AprobadoPorNombreUsuario = @UserName,
                       AprobadoEn = @MantAprobadaEn,
                       ResponsableJefeMantenimiento = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableJefeMantenimiento)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_MAINTENANCE_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Jefatura de Mantenimiento (', @UserName, N').');
            END;

            IF @MantAprobadaEn IS NOT NULL AND @CalidadAprobadaEn IS NOT NULL
            BEGIN
                SET @EstadoResultante = 'completed';
                SET @DobleAprobacionCompleta = 1;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'completed',
                       EstaCompletada = 1,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                IF @RepId IS NOT NULL
                BEGIN
                    UPDATE dbo.ReporteAveria
                       SET Estado = 'resolved',
                           ResueltoPorUsuarioId = @UserId,
                           ResueltoPorNombreUsuario = @UserName,
                           ResueltoEn = SYSUTCDATETIME()
                     WHERE ReporteId = @RepId;
                END;

                INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
                VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

                SET @KardexAccion = 'WORK_ORDER_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cerrada definitivamente al completar doble aprobación (Mantenimiento + Calidad). Última firma: ', @UserName, N'.');
            END
            ELSE
            BEGIN
                SET @EstadoResultante = 'reviewPending';
                SET @DobleAprobacionCompleta = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'reviewPending',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @NewStatus IN ('rescheduled', 'unfulfilled') OR @FechaReprogramacion IS NOT NULL
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   FechaReprogramacion = COALESCE(@FechaReprogramacion, FechaReprogramacion),
                   MotivoIncumplimiento = COALESCE(@MotivoReprogramacion, @Observaciones, MotivoIncumplimiento),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_RESCHEDULED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reprogramada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoReprogramacion, N'Sin motivo'));
        END
        ELSE
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            IF @NewStatus = 'cancelled'
            BEGIN
                SET @KardexAccion = 'WORK_ORDER_CANCELLED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cancelada por ', @UserName, N'.');
            END;
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

        COMMIT TRANSACTION;

        SELECT OrdenTrabajoId AS WorkOrderId,
               Estado AS Status,
               AprobadoPorUsuarioId,
               AprobadoPorNombreUsuario,
               AprobadoEn,
               AprobadoCalidadPorUsuarioId,
               AprobadoCalidadPorNombreUsuario,
               AprobadoCalidadEn,
               EsPersonalExterno,
               @DobleAprobacionCompleta AS DoubleApprovalComplete
          FROM dbo.OrdenTrabajo
         WHERE OrdenTrabajoId = @WorkOrderId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ----------------------------------------------------------------------------
-- 7. ACTUALIZAR CONSULTAS DE OTs (incluyendo EsPersonalExterno y AssignedEmployeeIdsCsv)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoObtenerTodas
    @StatusFilter   NVARCHAR(20) = NULL,
    @AreaFilter     NVARCHAR(15) = NULL,
    @PriorityFilter NVARCHAR(10) = NULL,
    @Limit          INT = NULL,
    @Offset         INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF @Offset < 0 SET @Offset = 0;

    SELECT ot.OrdenTrabajoId AS WorkOrderId,
           ot.CodigoActivo AS AssetCode,
           ot.NombreActivo AS AssetName,
           ot.AreaId,
           COALESCE(ar.Nombre, ot.NombreArea) AS AreaName,
           ot.Descripcion AS Description,
           ot.Estado AS Status,
           ot.Prioridad AS Priority,
           ot.AsignadoA AS AssignedTo,
           ot.CantidadPersonalAsignado AS AssignedStaffCount,
           ot.EsPersonalExterno,
           emp.AssignedEmployeeIdsCsv,
           ot.HorasEstimadas AS EstimatedHours,
           ot.HorasReales AS ActualHours,
           ot.DescripcionTrabajoRealizado AS WorkDoneDescription,
           ot.EstaCompletada AS IsCompleted,
           ot.MotivoIncumplimiento AS UnfulfillmentReason,
           ot.FechaReprogramacion AS ReprogramDate,
           ot.ResponsableAccHaccp AS AccHaccpResponsible,
           ot.ResponsableMantenimiento AS MaintenanceResponsible,
           ot.ResponsableJefeArea AS AreaHeadResponsible,
           ot.ResponsableJefeMantenimiento AS MaintenanceHeadResponsible,
           ot.FechaProgramada AS ScheduledDate,
           ot.ReporteId AS ReportId,
           ot.CreadoPorUsuarioId AS CreatedByUserId,
           ot.CreadoPorNombreUsuario AS CreatedByUserName,
           ot.CreadoEn AS CreatedAt,
           ot.FechaInicioReal,
           ot.FechaFinReal,
           ot.MinutosPausaAcumulados,
           ot.FechaUltimaPausa,
           ot.MotivoPausa,
           ot.AprobadoPorUsuarioId,
           ot.AprobadoPorNombreUsuario,
           ot.AprobadoEn,
           ot.AprobadoCalidadPorUsuarioId,
           ot.AprobadoCalidadPorNombreUsuario,
           ot.AprobadoCalidadEn,
           ra.ImagenUrl AS BreakdownImageData,
           m.MaterialsJson,
           t.WorkTypesCsv,
           ot.OrdenTrabajoId,
           ot.CodigoActivo,
           ot.NombreActivo,
           ot.NombreArea,
           ot.Descripcion,
           ot.Estado,
           ot.Prioridad,
           ot.AsignadoA,
           ot.CantidadPersonalAsignado,
           ot.HorasEstimadas,
           ot.HorasReales,
           ot.FechaProgramada
      FROM dbo.OrdenTrabajo ot
      LEFT JOIN dbo.Area ar ON ot.AreaId = ar.AreaId
      LEFT JOIN dbo.ReporteAveria ra ON ot.ReporteId = ra.ReporteId
      OUTER APPLY (
          SELECT (
              SELECT NumeroLinea AS lineNum, Descripcion AS description, Cantidad AS quantity, Unidad AS unit
                FROM dbo.MaterialOrdenTrabajo
               WHERE OrdenTrabajoId = ot.OrdenTrabajoId
               ORDER BY NumeroLinea ASC
                 FOR JSON PATH
          ) AS MaterialsJson
      ) m
      OUTER APPLY (
          SELECT STRING_AGG(TipoTrabajo, ',') AS WorkTypesCsv
            FROM dbo.TipoTrabajoOrdenTrabajo
           WHERE OrdenTrabajoId = ot.OrdenTrabajoId
      ) t
      OUTER APPLY (
          SELECT STRING_AGG(CAST(EmpleadoId AS NVARCHAR(20)), ',') AS AssignedEmployeeIdsCsv
            FROM dbo.OrdenTrabajoPersonal
           WHERE OrdenTrabajoId = ot.OrdenTrabajoId
      ) emp
     WHERE (@StatusFilter IS NULL OR ot.Estado = @StatusFilter)
       AND (@AreaFilter IS NULL OR ot.AreaId = @AreaFilter)
       AND (@PriorityFilter IS NULL OR ot.Prioridad = @PriorityFilter)
     ORDER BY ot.CreadoEn DESC
    OFFSET @Offset ROWS
    FETCH NEXT COALESCE(@Limit, 5000) ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoObtenerAbiertas
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ot.OrdenTrabajoId,
           ot.CodigoActivo,
           ot.NombreActivo,
           ot.AreaId,
           ot.NombreArea,
           ot.Descripcion,
           ot.Estado,
           ot.Prioridad,
           ot.AsignadoA,
           ot.CantidadPersonalAsignado,
           ot.EsPersonalExterno,
           emp.AssignedEmployeeIdsCsv,
           ot.HorasEstimadas,
           ot.HorasReales,
           ot.DescripcionTrabajoRealizado,
           ot.EstaCompletada,
           ot.MotivoIncumplimiento,
           ot.FechaReprogramacion,
           ot.ResponsableAccHaccp,
           ot.ResponsableMantenimiento,
           ot.ResponsableJefeArea,
           ot.ResponsableJefeMantenimiento,
           ot.FechaProgramada,
           ot.ReporteId,
           ot.CreadoPorUsuarioId,
           ot.CreadoPorNombreUsuario,
           ot.CreadoEn,
           ot.FechaInicioReal,
           ot.FechaFinReal,
           ot.MinutosPausaAcumulados,
           ot.FechaUltimaPausa,
           ot.MotivoPausa,
           ot.AprobadoPorUsuarioId,
           ot.AprobadoPorNombreUsuario,
           ot.AprobadoEn,
           ot.AprobadoCalidadPorUsuarioId,
           ot.AprobadoCalidadPorNombreUsuario,
           ot.AprobadoCalidadEn,
           ra.ImagenUrl AS BreakdownImageData,
           ot.OrdenTrabajoId AS WorkOrderId,
           ot.CodigoActivo AS AssetCode,
           ot.NombreActivo AS AssetName,
           ot.Descripcion AS Description,
           ot.Estado AS Status,
           ot.Prioridad AS Priority
      FROM dbo.OrdenTrabajo ot
      LEFT JOIN dbo.ReporteAveria ra ON ot.ReporteId = ra.ReporteId
      OUTER APPLY (
          SELECT STRING_AGG(CAST(EmpleadoId AS NVARCHAR(20)), ',') AS AssignedEmployeeIdsCsv
            FROM dbo.OrdenTrabajoPersonal
           WHERE OrdenTrabajoId = ot.OrdenTrabajoId
      ) emp
     WHERE ot.Estado IN ('pending', 'inProgress', 'paused', 'reviewPending')
     ORDER BY CASE ot.Prioridad WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
              ot.CreadoEn ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- 8. NUEVO SP: dbo.uspDashboardProductividadPersonal (Normalizado 3FN + Escalable)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspDashboardProductividadPersonal
    @FechaInicio       DATETIME2(3) = NULL,
    @FechaFin          DATETIME2(3) = NULL,
    @SoloActivos       BIT = 1,
    @SoloMantenimiento BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();

    ;WITH OTsFiltradas AS (
        SELECT
            ot.OrdenTrabajoId,
            ot.Estado,
            ot.HorasEstimadas,
            ot.HorasReales,
            ot.FechaInicioReal,
            ot.MinutosPausaAcumulados,
            ot.PlanPreventivoId,
            ot.ReporteId,
            COALESCE(
                CASE
                    WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                        THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                    ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                END,
                ot.FechaFinReal,
                ot.FechaInicioReal,
                ot.ActualizadoEn,
                ot.CreadoEn
            ) AS FechaActividad,
            CASE
                WHEN ot.Estado = 'completed' THEN COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                )
                ELSE COALESCE(ot.FechaProgramada, ot.CreadoEn)
            END AS FechaReferencia,
            CASE
                WHEN ot.PlanPreventivoId IS NOT NULL
                     OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo tt WHERE tt.OrdenTrabajoId = ot.OrdenTrabajoId AND tt.TipoTrabajo = 'preventive')
                THEN 1 ELSE 0
            END AS EsPreventiva
        FROM dbo.OrdenTrabajo ot
        WHERE ot.EsPersonalExterno = 0
          AND ot.Estado <> 'cancelled'
    ),
    Participaciones AS (
        SELECT
            otp.EmpleadoId,
            f.*
        FROM dbo.OrdenTrabajoPersonal otp
        JOIN OTsFiltradas f ON f.OrdenTrabajoId = otp.OrdenTrabajoId
        WHERE (@FechaInicio IS NULL OR f.FechaReferencia >= @FechaInicio)
          AND (@FechaFin IS NULL OR f.FechaReferencia <= @FechaFin)
    )
    SELECT
        e.EmpleadoId,
        e.NombreCompleto,
        e.PuestoId,
        COALESCE(pu.Nombre, e.Puesto) AS Puesto,
        e.AreaId,
        COALESCE(ar.Nombre, e.NombreArea, N'General') AS NombreArea,
        e.EsMantenimiento,
        e.Activo,
        COALESCE(CAST(e.FechaIngreso AS DATETIME2(3)), e.CreadoEn) AS FechaIngreso,
        DATEDIFF(DAY, COALESCE(CAST(e.FechaIngreso AS DATETIME2(3)), e.CreadoEn), @Ahora) AS DiasAntiguedad,
        COUNT(p.OrdenTrabajoId) AS TotalOrdenes,
        SUM(CASE WHEN p.Estado = 'completed' THEN 1 ELSE 0 END) AS OrdenesCompletadas,
        SUM(CASE WHEN p.Estado IN ('inProgress', 'paused', 'reviewPending') THEN 1 ELSE 0 END) AS OrdenesEnProceso,
        SUM(CASE WHEN p.Estado IN ('pending', 'rescheduled') THEN 1 ELSE 0 END) AS OrdenesPendientes,
        SUM(CASE WHEN p.EsPreventiva = 1 THEN 1 ELSE 0 END) AS OrdenesPreventivas,
        SUM(CASE WHEN p.EsPreventiva = 0 THEN 1 ELSE 0 END) AS OrdenesCorrectivas,
        CAST(COALESCE(SUM(CASE WHEN p.HorasReales IS NOT NULL THEN p.HorasReales ELSE 0.0 END), 0.0) AS DECIMAL(10,2)) AS HorasRealesTotales,
        CAST(COALESCE(SUM(CASE WHEN p.HorasEstimadas IS NOT NULL THEN p.HorasEstimadas ELSE 0.0 END), 0.0) AS DECIMAL(10,2)) AS HorasEstimadasTotales,
        CAST(
            CASE
                WHEN SUM(CASE WHEN p.HorasReales > 0 THEN 1 ELSE 0 END) > 0
                    THEN SUM(CASE WHEN p.HorasReales > 0 THEN p.HorasReales ELSE 0.0 END)
                         / SUM(CASE WHEN p.HorasReales > 0 THEN 1 ELSE 0 END)
                ELSE 0.0
            END AS DECIMAL(10,2)
        ) AS PromedioHorasPorOrden,
        COALESCE(SUM(p.MinutosPausaAcumulados), 0) AS MinutosPausaTotales,
        COALESCE(SUM(
            CASE
                WHEN p.Estado = 'inProgress' AND p.FechaInicioReal IS NOT NULL
                    THEN CASE
                        WHEN (DATEDIFF(MINUTE, p.FechaInicioReal, @Ahora) - COALESCE(p.MinutosPausaAcumulados, 0)) > 0
                            THEN (DATEDIFF(MINUTE, p.FechaInicioReal, @Ahora) - COALESCE(p.MinutosPausaAcumulados, 0))
                        ELSE 0
                    END
                ELSE 0
            END
        ), 0) AS MinutosEnCursoActual,
        MAX(p.FechaActividad) AS UltimaActividadEn
    FROM dbo.Empleado e
    LEFT JOIN dbo.Puesto pu ON pu.PuestoId = e.PuestoId
    LEFT JOIN dbo.Area ar ON ar.AreaId = e.AreaId
    LEFT JOIN Participaciones p ON p.EmpleadoId = e.EmpleadoId
    WHERE (@SoloActivos = 0 OR e.Activo = 1)
      AND (@SoloMantenimiento = 0 OR e.EsMantenimiento = 1)
    GROUP BY
        e.EmpleadoId,
        e.NombreCompleto,
        e.PuestoId,
        COALESCE(pu.Nombre, e.Puesto),
        e.AreaId,
        COALESCE(ar.Nombre, e.NombreArea, N'General'),
        e.EsMantenimiento,
        e.Activo,
        COALESCE(CAST(e.FechaIngreso AS DATETIME2(3)), e.CreadoEn)
    ORDER BY
        OrdenesCompletadas DESC,
        HorasRealesTotales DESC,
        TotalOrdenes DESC,
        e.NombreCompleto ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- 9. ACTUALIZAR dbo.uspDashboardObtenerEstadisticas (incluyendo Interno vs Externo)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspDashboardObtenerEstadisticas
    @FechaInicio DATETIME2(3) = NULL,
    @FechaFin    DATETIME2(3) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();
    DECLARE @En7Dias DATETIME2(3) = DATEADD(DAY, 7, @Ahora);

    DECLARE @ActivePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo WHERE Estado = 'active'
    );
    DECLARE @OverduePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo
         WHERE Estado = 'active'
           AND ProximaFecha < @Ahora
           AND (@FechaFin IS NULL OR ProximaFecha <= @FechaFin)
    );

    DECLARE @PeriodPmCompleted INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado = 'completed'
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) <= @FechaFin)
    );

    DECLARE @PeriodPmOpen INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) <= @FechaFin)
    );

    DECLARE @PeriodPmTotal INT = @PeriodPmCompleted + @PeriodPmOpen;

    SELECT
        -- 1. Fotografía de Activos a nivel Padre (Nivel = 'equipment')
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS TotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS ParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'inactive')
            AS ParentInactiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'transferredDeactivated')
            AS ParentTransferredAssets,

        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 1)
            AS ProcessParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 1)
            AS ProcessParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 0)
            AS GeneralParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 0)
            AS GeneralParentTotalAssets,

        -- 2. Averías filtradas al rango + Backlog global vigente
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS PendingBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS OpenBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado <> 'rejected'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS TotalBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'resolved'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS ResolvedBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'reported'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS UnassignedBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND (ISNULL(a.EsEquipoProceso, 0) = 1 OR ISNULL(p.EsEquipoProceso, 0) = 1))
            AS OpenProcessBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND ISNULL(a.EsEquipoProceso, 0) = 0
            AND ISNULL(p.EsEquipoProceso, 0) = 0)
            AS OpenGeneralBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado IN ('reported', 'inWorkOrder'))
            AS GlobalOpenBreakdowns,

        -- 3. Órdenes de Trabajo filtradas al rango
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS OpenWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'pending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS WaitingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'inProgress'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS InProgressWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'paused'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PausedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'reviewPending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS ReviewPendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'rescheduled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS RescheduledWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled'))
            AS GlobalOpenWorkOrders,

        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) <= @FechaFin))
            AS CompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'completed')
            AS GlobalCompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'cancelled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS CancelledWorkOrders,

        -- Distinción Interno vs Personal Externo (Contratistas) en el periodo
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS ExternalWorkOrdersInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS ExternalCompletedInPeriod,
        (SELECT CAST(COALESCE(SUM(COALESCE(HorasReales, 0.0)), 0.0) AS DECIMAL(10,2)) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS ExternalRealHoursInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 0
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS InternalWorkOrdersInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 0
            AND Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS InternalCompletedInPeriod,

        -- 4. Preventivos
        @ActivePm AS ActivePreventiveSchedules,
        @OverduePm AS OverduePreventiveSchedules,
        (SELECT COUNT(*) FROM dbo.PlanPreventivo
          WHERE Estado = 'active' AND ProximaFecha BETWEEN @Ahora AND @En7Dias)
            AS UrgentPreventiveSchedules,
        @PeriodPmTotal AS PeriodPmTotal,
        @PeriodPmCompleted AS PeriodPmCompleted,
        CASE
            WHEN @FechaInicio IS NOT NULL AND @PeriodPmTotal > 0
                THEN CAST((@PeriodPmCompleted * 100.0) / @PeriodPmTotal AS DECIMAL(5,1))
            WHEN @ActivePm = 0 THEN CAST(100.0 AS DECIMAL(5,1))
            ELSE CAST(((@ActivePm - @OverduePm) * 100.0) / @ActivePm AS DECIMAL(5,1))
        END AS PmComplianceRate,

        -- 5. Kardex
        (SELECT COUNT(*) FROM dbo.BitacoraKardex
          WHERE (@FechaInicio IS NULL OR RegistradoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR RegistradoEn <= @FechaFin))
            AS TotalKardexLogs;
END;
GO

-- Permisos de aplicación
IF DATABASE_PRINCIPAL_ID('macsa_app') IS NOT NULL
BEGIN
    GRANT SELECT, INSERT, UPDATE, DELETE ON dbo.OrdenTrabajoPersonal TO [macsa_app];
    GRANT EXECUTE ON TYPE::dbo.TipoListaEnteros TO [macsa_app];
    GRANT EXECUTE ON dbo.uspDashboardProductividadPersonal TO [macsa_app];
    GRANT EXECUTE ON dbo.uspDashboardObtenerEstadisticas TO [macsa_app];
    GRANT EXECUTE ON dbo.uspOrdenTrabajoCrear TO [macsa_app];
    GRANT EXECUTE ON dbo.uspOrdenTrabajoActualizarDetalles TO [macsa_app];
    GRANT EXECUTE ON dbo.uspOrdenTrabajoActualizarEstado TO [macsa_app];
    GRANT EXECUTE ON dbo.uspOrdenTrabajoObtenerTodas TO [macsa_app];
    GRANT EXECUTE ON dbo.uspOrdenTrabajoObtenerAbiertas TO [macsa_app];
END;
GO

IF DATABASE_PRINCIPAL_ID('macsa_app') IS NOT NULL
BEGIN
    GRANT SELECT, INSERT, UPDATE, DELETE ON dbo.SesionUsuario TO [macsa_app];
    GRANT EXECUTE ON dbo.uspLoginRegistrarFallo TO [macsa_app];
    GRANT EXECUTE ON dbo.uspSesionRegistrar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspSesionVerificar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspSesionCerrar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteOperacionRegistrar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteOperacionMetricas TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteOperacionObtenerPorSemana TO [macsa_app];
    GRANT EXECUTE ON dbo.uspEquipoProcesoListarPorArea TO [macsa_app];
    PRINT N'  - Permisos GRANT completos aplicados a [macsa_app].';
END;
GO

PRINT N'>> [7/7] Reparando codificación UTF-8 / tildes en SPs y catálogos/Kardex (2026-12-02)...';
GO

CREATE OR ALTER FUNCTION dbo.fnLimpiarMojibake (@Texto NVARCHAR(MAX))
RETURNS NVARCHAR(MAX)
AS
BEGIN
    IF @Texto IS NULL RETURN NULL;

    DECLARE @Res NVARCHAR(MAX) = @Texto;

    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(161)) COLLATE Latin1_General_BIN, N'á');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(169)) COLLATE Latin1_General_BIN, N'é');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(173)) COLLATE Latin1_General_BIN, N'í');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(179)) COLLATE Latin1_General_BIN, N'ó');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(186)) COLLATE Latin1_General_BIN, N'ú');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(177)) COLLATE Latin1_General_BIN, N'ñ');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(188)) COLLATE Latin1_General_BIN, N'ü');

    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(129))  COLLATE Latin1_General_BIN, N'Á');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(137))  COLLATE Latin1_General_BIN, N'É');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(8240)) COLLATE Latin1_General_BIN, N'É');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(141))  COLLATE Latin1_General_BIN, N'Í');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(147))  COLLATE Latin1_General_BIN, N'Ó');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(8220)) COLLATE Latin1_General_BIN, N'Ó');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(154))  COLLATE Latin1_General_BIN, N'Ú');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(353))  COLLATE Latin1_General_BIN, N'Ú');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(145))  COLLATE Latin1_General_BIN, N'Ñ');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(195) + NCHAR(8216)) COLLATE Latin1_General_BIN, N'Ñ');

    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(191)) COLLATE Latin1_General_BIN, N'¿');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(161)) COLLATE Latin1_General_BIN, N'¡');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(176)) COLLATE Latin1_General_BIN, N'°');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(178)) COLLATE Latin1_General_BIN, N'²');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(179)) COLLATE Latin1_General_BIN, N'³');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(170)) COLLATE Latin1_General_BIN, N'ª');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(186)) COLLATE Latin1_General_BIN, N'º');
    SET @Res = REPLACE(@Res COLLATE Latin1_General_BIN, (NCHAR(194) + NCHAR(183)) COLLATE Latin1_General_BIN, N'·');

    RETURN @Res COLLATE Modern_Spanish_CI_AS;
END;
GO

-- Fuente: database/fase2_preventivos_ejecucion_fechas.sql
-- ============================================================================
-- 1. Función de Cálculo de Próxima Fecha Preventiva
-- ============================================================================
CREATE OR ALTER FUNCTION dbo.fnCalcularProximaFechaPreventiva (
    @FechaBase    DATETIME2(3),
    @Intervalo    INT,
    @Unidad       NVARCHAR(20)
)
RETURNS DATETIME2(3)
AS
BEGIN
    DECLARE @Resultado DATETIME2(3) = @FechaBase;
    DECLARE @Int INT = ISNULL(@Intervalo, 1);
    DECLARE @Uni NVARCHAR(20) = LOWER(LTRIM(RTRIM(ISNULL(@Unidad, 'meses'))));

    IF @Int <= 0 SET @Int = 1;

    IF @Uni IN ('dias', 'dia', 'days', 'day', 'diaria', 'daily')
        SET @Resultado = DATEADD(day, @Int, @FechaBase);
    ELSE IF @Uni IN ('semanas', 'semana', 'weeks', 'week', 'semanal', 'weekly')
        SET @Resultado = DATEADD(week, @Int, @FechaBase);
    ELSE IF @Uni IN ('meses', 'mes', 'months', 'month', 'mensual', 'monthly')
        SET @Resultado = DATEADD(month, @Int, @FechaBase);
    ELSE IF @Uni IN ('anios', 'anio', 'anos', 'ano', 'years', 'year', 'anual', 'annual')
        SET @Resultado = DATEADD(year, @Int, @FechaBase);
    ELSE IF @Uni IN ('bianual', 'biannual', '2anios', '2anos')
        SET @Resultado = DATEADD(year, @Int * 2, @FechaBase);
    ELSE
        SET @Resultado = DATEADD(month, @Int, @FechaBase);

    RETURN @Resultado;
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspActivoActualizar
    @CodigoActivo NVARCHAR(60) = NULL,
    @AssetCode NVARCHAR(60) = NULL,
    @Name NVARCHAR(200) = NULL,
    @Brand NVARCHAR(100) = NULL,
    @Model NVARCHAR(100) = NULL,
    @StationId NVARCHAR(100) = NULL,
    @Serial NVARCHAR(100) = NULL,
    @DynamicAttributes NVARCHAR(MAX) = NULL,
    @ImageData NVARCHAR(500) = NULL,
    @Status NVARCHAR(25) = NULL,
    @Estado NVARCHAR(25) = NULL,
    @Observaciones NVARCHAR(MAX) = NULL,
    @UserId INT = NULL,
    @UserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @TargetCode NVARCHAR(60) = COALESCE(NULLIF(LTRIM(RTRIM(@AssetCode)), ''), NULLIF(LTRIM(RTRIM(@CodigoActivo)), ''));

        IF @TargetCode IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.Activo WHERE CodigoActivo = @TargetCode)
            RAISERROR(N'El activo no existe.', 16, 1);

        DECLARE @currStatus NVARCHAR(25), @currArea NVARCHAR(15), @oldSerial NVARCHAR(100);
        SELECT @currStatus = Estado, @currArea = AreaId, @oldSerial = Serie
          FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK)
         WHERE CodigoActivo = @TargetCode;

        DECLARE @NewCleanSerial NVARCHAR(100) = NULLIF(LTRIM(RTRIM(@Serial)), '');

        -- Validar unicidad del número de serie
        IF @NewCleanSerial IS NOT NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Activo WHERE Serie = @NewCleanSerial AND CodigoActivo <> @TargetCode AND Estado <> 'deleted')
                RAISERROR(N'El número de serie ya está en uso por otro activo activo.', 16, 1);
        END;

        DECLARE @DesiredStatus NVARCHAR(25) = COALESCE(NULLIF(LTRIM(RTRIM(@Status)), N''), NULLIF(LTRIM(RTRIM(@Estado)), N''));

        UPDATE dbo.Activo
           SET Nombre             = COALESCE(@Name, Nombre),
               Marca              = @Brand,
               Modelo             = @Model,
               EstacionId         = COALESCE(@StationId, EstacionId, ''),
               Serie              = @NewCleanSerial,
               AtributosDinamicos = COALESCE(@DynamicAttributes, AtributosDinamicos),
               DatosImagen        = COALESCE(@ImageData, DatosImagen),
               Observaciones      = COALESCE(@Observaciones, Observaciones),
               Estado             = COALESCE(@DesiredStatus, Estado),
               ActualizadoEn      = SYSUTCDATETIME()
         WHERE CodigoActivo = @TargetCode;

        IF @DesiredStatus IS NOT NULL AND @DesiredStatus <> @currStatus
        BEGIN
            UPDATE dbo.HistorialEstadoActivo
               SET FinalizadoEn = SYSUTCDATETIME()
             WHERE CodigoActivo = @TargetCode AND FinalizadoEn IS NULL;

            INSERT INTO dbo.HistorialEstadoActivo (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
            VALUES (@TargetCode, @DesiredStatus, SYSUTCDATETIME(), @currArea, N'Modificación de estado en edición de activo', @UserId, COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA'));
        END;

        IF @UserId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
        BEGIN
            SELECT @UserId = UsuarioId FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@UserName)));
            IF @UserId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
                SET @UserId = NULL;
        END;

        DECLARE @UNameAuditUpd NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');

        -- Auditoría obligatoria en Bitácora Kardex si el número de serie cambió
        IF ISNULL(@NewCleanSerial, N'') <> ISNULL(@oldSerial, N'')
        BEGIN
            INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
            VALUES (@UserId, @UNameAuditUpd, 'ASSET_SERIAL_CHANGED', 'ASSETS', @TargetCode,
                    CONCAT(N'Número de serie del activo ', @TargetCode, N' modificado de "', ISNULL(@oldSerial, N'(sin serie)'), N'" a "', ISNULL(@NewCleanSerial, N'(sin serie)'), N'".'));
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UNameAuditUpd, 'ASSET_UPDATED', 'ASSETS', @TargetCode,
                CONCAT(N'Activo actualizado: ', @TargetCode, N' (', COALESCE(@Name, @TargetCode), N').'));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspActivoAlternarEstado
    @AssetCode    NVARCHAR(60) = NULL,
    @CodigoActivo NVARCHAR(60) = NULL,
    @NewStatus    NVARCHAR(25) = NULL,
    @Status       NVARCHAR(25) = NULL,
    @Reason       NVARCHAR(500) = NULL,
    @UserId       INT = NULL,
    @UserName     NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @Code NVARCHAR(60) = COALESCE(NULLIF(LTRIM(RTRIM(@AssetCode)), N''), NULLIF(LTRIM(RTRIM(@CodigoActivo)), N''));
        DECLARE @TargetStatus NVARCHAR(25) = COALESCE(NULLIF(LTRIM(RTRIM(@NewStatus)), N''), NULLIF(LTRIM(RTRIM(@Status)), N''));

        IF @Code IS NULL
            RAISERROR(N'Debe especificarse el código del activo.', 16, 1);

        IF @TargetStatus IS NULL
            RAISERROR(N'Debe especificarse el nuevo estado del activo.', 16, 1);

        DECLARE @currStatus NVARCHAR(25), @ar NVARCHAR(15), @nm NVARCHAR(200);
        SELECT @currStatus = Estado, @ar = AreaId, @nm = Nombre
          FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK)
         WHERE CodigoActivo = @Code;

        IF @currStatus IS NULL
            RAISERROR(N'El activo no existe.', 16, 1);

        UPDATE dbo.Activo
           SET Estado = @TargetStatus,
               ActualizadoEn = SYSUTCDATETIME()
         WHERE CodigoActivo = @Code;

        UPDATE dbo.HistorialEstadoActivo
           SET FinalizadoEn = SYSUTCDATETIME()
         WHERE CodigoActivo = @Code AND FinalizadoEn IS NULL;

        INSERT INTO dbo.HistorialEstadoActivo (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
        VALUES (@Code, @TargetStatus, SYSUTCDATETIME(), @ar, @Reason, @UserId, COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA'));

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA'), 'ASSET_STATUS_CHANGED', 'ASSETS', @Code,
                CONCAT(N'Estado de ', @Code, N' cambiado a: ', @TargetStatus, N'.'));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspActivoClonarArbol
    @CodigoActivoOrigen NVARCHAR(60),
    @AreaDestinoId      NVARCHAR(15),
    @NuevoNombreRaiz    NVARCHAR(200) = NULL,
    @NuevoSerialRaiz    NVARCHAR(100) = NULL,
    @Observaciones      NVARCHAR(MAX) = NULL,
    @CopiarAtributos    BIT = 1,
    @UserId             INT = NULL,
    @UserName           NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1. Validar que exista el activo de origen
        IF NOT EXISTS (SELECT 1 FROM dbo.Activo WHERE CodigoActivo = @CodigoActivoOrigen AND Estado <> 'deleted')
            RAISERROR(N'El activo de origen no existe o se encuentra eliminado.', 16, 1);

        -- 2. Validar que exista el área destino
        IF NOT EXISTS (SELECT 1 FROM dbo.Area WHERE AreaId = @AreaDestinoId AND Activo = 1)
            RAISERROR(N'El área destino especificada no existe o se encuentra inactiva.', 16, 1);

        -- 3. Validar serial si fue especificado para la nueva raíz
        IF @NuevoSerialRaiz IS NOT NULL AND LTRIM(RTRIM(@NuevoSerialRaiz)) <> ''
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Activo WHERE Serie = @NuevoSerialRaiz AND Estado <> 'deleted')
                RAISERROR(N'El número de serie indicado para la nueva raíz ya está en uso por otro activo activo.', 16, 1);
        END;

        -- 4. Obtener datos de la raíz de origen
        DECLARE @OrigNombre NVARCHAR(200), @OrigMarca NVARCHAR(100), @OrigModelo NVARCHAR(100);
        DECLARE @OrigNivel NVARCHAR(20), @OrigEstacion NVARCHAR(100), @OrigAtributos NVARCHAR(MAX);
        DECLARE @OrigObservaciones NVARCHAR(MAX);

        SELECT @OrigNombre = Nombre,
               @OrigMarca = Marca,
               @OrigModelo = Modelo,
               @OrigNivel = Nivel,
               @OrigEstacion = EstacionId,
               @OrigAtributos = AtributosDinamicos,
               @OrigObservaciones = Observaciones
          FROM dbo.Activo
         WHERE CodigoActivo = @CodigoActivoOrigen;

        -- 5. Generar código correlativo para la nueva raíz en el área destino
        DECLARE @acTable TABLE (val INT NOT NULL);
        UPDATE dbo.Area WITH (UPDLOCK, HOLDLOCK)
           SET ContadorActivos += 1
         OUTPUT inserted.ContadorActivos INTO @acTable(val)
          WHERE AreaId = @AreaDestinoId;

        DECLARE @ac INT; SELECT @ac = val FROM @acTable;
        DECLARE @NuevoCodigoRaiz NVARCHAR(60) = CONCAT(@AreaDestinoId, '-', FORMAT(@ac, '000'));

        DECLARE @NombreFinalRaiz NVARCHAR(200) = COALESCE(NULLIF(LTRIM(RTRIM(@NuevoNombreRaiz)), N''), @OrigNombre);
        DECLARE @ObsFinalRaiz NVARCHAR(MAX) = COALESCE(@Observaciones, @OrigObservaciones);
        DECLARE @AtributosRaiz NVARCHAR(MAX) = CASE WHEN @CopiarAtributos = 1 THEN @OrigAtributos ELSE NULL END;

        -- 6. Insertar activo raíz clonado (sin imagen y con serial opcional)
        INSERT INTO dbo.Activo (
            CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId, CodigoActivoPadre,
            Nivel, RutaAncestros, Estado, Serie, AtributosDinamicos, DatosImagen,
            Observaciones, ContadorHijos, CreadoEn
        )
        VALUES (
            @NuevoCodigoRaiz, @NombreFinalRaiz, @OrigMarca, @OrigModelo, @AreaDestinoId,
            @OrigEstacion, NULL, @OrigNivel, '', 'active', NULLIF(@NuevoSerialRaiz, ''),
            @AtributosRaiz, NULL, @ObsFinalRaiz, 0, SYSUTCDATETIME()
        );

        -- Tabla de mapeo de códigos Origen -> Nuevo
        DECLARE @Mapeo TABLE (
            CodigoOrigen NVARCHAR(60) COLLATE DATABASE_DEFAULT PRIMARY KEY,
            CodigoNuevo  NVARCHAR(60) COLLATE DATABASE_DEFAULT NOT NULL,
            RutaAncestros NVARCHAR(400) COLLATE DATABASE_DEFAULT NOT NULL
        );
        INSERT INTO @Mapeo (CodigoOrigen, CodigoNuevo, RutaAncestros)
        VALUES (@CodigoActivoOrigen, @NuevoCodigoRaiz, '');

        -- Tabla temporal de descendientes con COLLATE DATABASE_DEFAULT
        CREATE TABLE #Descendientes (
            Orden         INT IDENTITY(1,1),
            CodigoOrigen  NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            PadreOrigen   NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            Nombre        NVARCHAR(200) COLLATE DATABASE_DEFAULT,
            Marca         NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Modelo        NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Nivel         NVARCHAR(20) COLLATE DATABASE_DEFAULT,
            Observaciones NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Atributos     NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Profundidad   INT
        );

        -- Recorrido jerárquico por niveles de profundidad
        WITH ArbolDesc AS (
            SELECT CodigoActivo, CodigoActivoPadre, Nombre, Marca, Modelo, Nivel, Observaciones, AtributosDinamicos, 1 AS Profundidad
              FROM dbo.Activo
             WHERE CodigoActivoPadre = @CodigoActivoOrigen
               AND Estado <> 'deleted'
            UNION ALL
            SELECT c.CodigoActivo, c.CodigoActivoPadre, c.Nombre, c.Marca, c.Modelo, c.Nivel, c.Observaciones, c.AtributosDinamicos, a.Profundidad + 1
              FROM dbo.Activo c
              INNER JOIN ArbolDesc a ON c.CodigoActivoPadre = a.CodigoActivo
             WHERE c.Estado <> 'deleted'
        )
        INSERT INTO #Descendientes (CodigoOrigen, PadreOrigen, Nombre, Marca, Modelo, Nivel, Observaciones, Atributos, Profundidad)
        SELECT CodigoActivo, CodigoActivoPadre, Nombre, Marca, Modelo, Nivel, Observaciones, AtributosDinamicos, Profundidad
          FROM ArbolDesc
         ORDER BY Profundidad ASC, CodigoActivo ASC;

        -- Clonar cada descendiente asignándole su nuevo padre
        DECLARE @MaxOrden INT = (SELECT ISNULL(MAX(Orden), 0) FROM #Descendientes);
        DECLARE @i INT = 1;
        DECLARE @TotalClonados INT = 1; -- contando la raíz

        WHILE @i <= @MaxOrden
        BEGIN
            DECLARE @cOrigen NVARCHAR(60), @pOrigen NVARCHAR(60), @cNombre NVARCHAR(200);
            DECLARE @cMarca NVARCHAR(100), @cModelo NVARCHAR(100), @cNivel NVARCHAR(20);
            DECLARE @cObs NVARCHAR(MAX), @cAttr NVARCHAR(MAX);

            SELECT @cOrigen = CodigoOrigen,
                   @pOrigen = PadreOrigen,
                   @cNombre = Nombre,
                   @cMarca = Marca,
                   @cModelo = Modelo,
                   @cNivel = Nivel,
                   @cObs = Observaciones,
                   @cAttr = Atributos
              FROM #Descendientes
             WHERE Orden = @i;

            DECLARE @NuevoPadreCode NVARCHAR(60);
            DECLARE @RutaAncestrosPadre NVARCHAR(400);

            SELECT @NuevoPadreCode = CodigoNuevo,
                   @RutaAncestrosPadre = RutaAncestros
              FROM @Mapeo
             WHERE CodigoOrigen = @pOrigen;

            IF @NuevoPadreCode IS NOT NULL
            BEGIN
                DECLARE @childCounterTable TABLE (cnt INT NOT NULL);
                UPDATE dbo.Activo WITH (UPDLOCK, HOLDLOCK)
                   SET ContadorHijos += 1
                 OUTPUT inserted.ContadorHijos INTO @childCounterTable(cnt)
                  WHERE CodigoActivo = @NuevoPadreCode;

                DECLARE @chCnt INT; SELECT @chCnt = cnt FROM @childCounterTable;
                DELETE FROM @childCounterTable;

                DECLARE @NuevoCodigoHijo NVARCHAR(60) = CONCAT(@NuevoPadreCode, '-', FORMAT(@chCnt, '00'));
                DECLARE @RutaAncestrosHijo NVARCHAR(400) = CASE 
                    WHEN @RutaAncestrosPadre = '' THEN @NuevoPadreCode 
                    ELSE CONCAT(@RutaAncestrosPadre, '/', @NuevoPadreCode) 
                END;

                DECLARE @AtributosHijo NVARCHAR(MAX) = CASE WHEN @CopiarAtributos = 1 THEN @cAttr ELSE NULL END;

                INSERT INTO dbo.Activo (
                    CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId, CodigoActivoPadre,
                    Nivel, RutaAncestros, Estado, Serie, AtributosDinamicos, DatosImagen,
                    Observaciones, ContadorHijos, CreadoEn
                )
                VALUES (
                    @NuevoCodigoHijo, @cNombre, @cMarca, @cModelo, @AreaDestinoId,
                    '', @NuevoPadreCode, @cNivel, @RutaAncestrosHijo, 'active', NULL,
                    @AtributosHijo, NULL, @cObs, 0, SYSUTCDATETIME()
                );

                INSERT INTO @Mapeo (CodigoOrigen, CodigoNuevo, RutaAncestros)
                VALUES (@cOrigen, @NuevoCodigoHijo, @RutaAncestrosHijo);

                SET @TotalClonados += 1;
            END;

            SET @i += 1;
        END;

        DROP TABLE #Descendientes;

        -- Registrar en Historial y Bitácora Kardex
        DECLARE @AuditUser INT = @UserId;
        IF @AuditUser IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @AuditUser)
            SET @AuditUser = NULL;
        DECLARE @UName NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');

        INSERT INTO dbo.HistorialEstadoActivo (
            CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario
        )
        SELECT CodigoNuevo, 'active', SYSUTCDATETIME(), @AreaDestinoId,
               CONCAT(N'Clonado desde el activo ', CodigoOrigen), @AuditUser, @UName
          FROM @Mapeo;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (
            @AuditUser, @UName, 'ASSET_TREE_CLONED', 'ASSETS', @NuevoCodigoRaiz,
            CONCAT(N'Árbol completo clonado desde ', @CodigoActivoOrigen, N' hacia ', @NuevoCodigoRaiz, 
                   N' en área ', @AreaDestinoId, N' con ', @TotalClonados, N' elementos en total.')
        );

        COMMIT TRANSACTION;

        SELECT @NuevoCodigoRaiz AS CodigoActivo,
               @NuevoCodigoRaiz AS assetCode,
               @NuevoCodigoRaiz AS id,
               @NombreFinalRaiz AS Nombre,
               @AreaDestinoId   AS AreaId,
               @TotalClonados   AS totalNodos;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF OBJECT_ID('tempdb..#Descendientes') IS NOT NULL DROP TABLE #Descendientes;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspActivoCrear
    @Name NVARCHAR(200),
    @Brand NVARCHAR(100) = NULL,
    @Model NVARCHAR(100) = NULL,
    @AreaId NVARCHAR(15),
    @StationId NVARCHAR(100) = '',
    @Level NVARCHAR(20),
    @ParentAssetCode NVARCHAR(60) = NULL,
    @Status NVARCHAR(25) = 'active',
    @Serial NVARCHAR(100) = NULL,
    @DynamicAttributes NVARCHAR(MAX) = NULL,
    @ImageData NVARCHAR(500) = NULL,
    @Observaciones NVARCHAR(MAX) = NULL,
    @UserId INT = NULL,
    @UserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        IF @Serial IS NOT NULL AND LTRIM(RTRIM(@Serial)) <> ''
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Activo WHERE Serie = @Serial AND Estado <> 'deleted')
                RAISERROR(N'El número de serie ya está en uso por otro activo activo.', 16, 1);
        END;

        DECLARE @NewAssetCode NVARCHAR(60);
        DECLARE @AncestorsPath NVARCHAR(400) = '';

        IF @ParentAssetCode IS NULL OR LTRIM(RTRIM(@ParentAssetCode)) = ''
        BEGIN
            DECLARE @acTable TABLE (val INT NOT NULL);
            UPDATE dbo.Area WITH (UPDLOCK, HOLDLOCK)
               SET ContadorActivos += 1
             OUTPUT inserted.ContadorActivos INTO @acTable(val)
              WHERE AreaId = @AreaId;

            DECLARE @ac INT; SELECT @ac = val FROM @acTable;
            IF @ac IS NULL
                RAISERROR(N'El área no existe.', 16, 1);

            SET @NewAssetCode = CONCAT(@AreaId, '-', FORMAT(@ac, '000'));
        END
        ELSE
        BEGIN
            DECLARE @parentStatus NVARCHAR(25), @parentAncestors NVARCHAR(400);
            DECLARE @pcTable TABLE (val INT NOT NULL);

            SELECT @parentStatus = Estado, @parentAncestors = RutaAncestros
              FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK)
             WHERE CodigoActivo = @ParentAssetCode;

            IF @parentStatus IS NULL
                RAISERROR(N'El activo padre no existe.', 16, 1);
            IF @parentStatus <> 'active'
                RAISERROR(N'El activo padre no está activo.', 16, 1);
            IF EXISTS (SELECT 1 FROM dbo.CandadoBaja WHERE CodigoActivo = @ParentAssetCode AND EstadoCandado = 'pending')
                RAISERROR(N'El activo padre tiene una solicitud de baja pendiente.', 16, 1);

            UPDATE dbo.Activo WITH (UPDLOCK, HOLDLOCK)
               SET ContadorHijos += 1
             OUTPUT inserted.ContadorHijos INTO @pcTable(val)
              WHERE CodigoActivo = @ParentAssetCode;

            DECLARE @pc INT; SELECT @pc = val FROM @pcTable;
            SET @NewAssetCode = CONCAT(@ParentAssetCode, '-', FORMAT(@pc, '00'));
            SET @AncestorsPath = CASE WHEN @parentAncestors = '' THEN @ParentAssetCode
                                      ELSE CONCAT(@parentAncestors, '/', @ParentAssetCode) END;
        END;

        DECLARE @CleanStation NVARCHAR(100) = ISNULL(@StationId, '');

        INSERT INTO dbo.Activo
            (CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId, CodigoActivoPadre,
             Nivel, RutaAncestros, Estado, Serie, AtributosDinamicos, DatosImagen,
             Observaciones, ContadorHijos, CreadoEn)
        VALUES
            (@NewAssetCode, @Name, @Brand, @Model, @AreaId, @CleanStation, @ParentAssetCode,
             @Level, @AncestorsPath, @Status, NULLIF(@Serial, ''), @DynamicAttributes, @ImageData,
             @Observaciones,
             0, SYSUTCDATETIME());

        IF @UserId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
        BEGIN
            SELECT @UserId = UsuarioId FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@UserName)));
            IF @UserId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
                SET @UserId = NULL;
        END;

        DECLARE @UNameAudit NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');

        INSERT INTO dbo.HistorialEstadoActivo
            (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
        VALUES
            (@NewAssetCode, @Status, SYSUTCDATETIME(), @AreaId, N'Alta inicial del activo', @UserId, @UNameAudit);

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UNameAudit, 'ASSET_CREATED', 'ASSETS', @NewAssetCode,
                CONCAT(N'Activo creado: ', @NewAssetCode, N' (', @Name, N') en área ', @AreaId, N'.'));

        COMMIT TRANSACTION;
        SELECT @NewAssetCode AS CodigoActivo, 
               @NewAssetCode AS assetCode, 
               @NewAssetCode AS NewAssetCode,
               @NewAssetCode AS newAssetCode;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspActivoTraspasar
    @SourceAssetCode NVARCHAR(60),
    @TargetAreaId    NVARCHAR(15),
    @UserId          INT = NULL,
    @UserName        NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @srcArea NVARCHAR(15), @srcName NVARCHAR(200), @srcStatus NVARCHAR(25), @srcLevel NVARCHAR(20);
        SELECT @srcArea = AreaId, @srcName = Nombre, @srcStatus = Estado, @srcLevel = Nivel
          FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK)
         WHERE CodigoActivo = @SourceAssetCode;

        IF @srcArea IS NULL OR @srcStatus = 'deleted'
            RAISERROR(N'El activo origen no existe o está eliminado.', 16, 1);

        IF @srcStatus = 'transferredDeactivated'
            RAISERROR(N'El activo ya fue transferido anteriormente y se encuentra desactivado. Debe gestionarlo desde su nueva área.', 16, 1);

        IF @srcArea = @TargetAreaId
            RAISERROR(N'El área destino debe ser distinta al área actual del activo.', 16, 1);

        IF NOT EXISTS (SELECT 1 FROM dbo.Area WHERE AreaId = @TargetAreaId)
            RAISERROR(N'El área destino especificada no existe.', 16, 1);

        -- Validar que no existan OTs abiertas en el activo ni en sus descendientes
        DECLARE @OTAbiertaId NVARCHAR(20);
        SELECT TOP 1 @OTAbiertaId = ot.OrdenTrabajoId
          FROM dbo.OrdenTrabajo ot WITH (UPDLOCK, HOLDLOCK)
          JOIN dbo.Activo a WITH (NOLOCK) ON ot.CodigoActivo = a.CodigoActivo
         WHERE a.AreaId = @srcArea
           AND (a.CodigoActivo = @SourceAssetCode OR CHARINDEX(CONCAT(N',', @SourceAssetCode, N','), CONCAT(N',', a.RutaAncestros, N',')) > 0)
           AND ot.Estado IN (N'pending', N'inProgress', N'in_progress', N'paused');

        IF @OTAbiertaId IS NOT NULL
        BEGIN
            DECLARE @MsgTraspaso NVARCHAR(250) = CONCAT(N'No se puede transferir el activo: cuenta con la orden de trabajo abierta (', @OTAbiertaId, N'). Debe concluirse o cancelarse antes del traspaso.');
            RAISERROR(@MsgTraspaso, 16, 1);
        END;

        -- Retorno a área original si ya había sido transferido
        DECLARE @PreviousOriginCode NVARCHAR(60);
        SELECT @PreviousOriginCode = CodigoActivo
          FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK)
         WHERE AreaId = @TargetAreaId
           AND TraspasadoACodigo = @SourceAssetCode
           AND Estado = 'transferredDeactivated'
           AND Nivel = 'equipment';

        IF @PreviousOriginCode IS NOT NULL
        BEGIN
            UPDATE a
               SET a.Estado = 'active',
                   a.TraspasadoACodigo = NULL,
                   a.ActualizadoEn = SYSUTCDATETIME()
              FROM dbo.Activo a
             WHERE a.CodigoActivo = @PreviousOriginCode
                OR a.RutaAncestros = @PreviousOriginCode
                OR a.RutaAncestros LIKE @PreviousOriginCode + ',%';

            UPDATE a
               SET a.Estado = 'transferredDeactivated',
                   a.TraspasadoACodigo = @PreviousOriginCode,
                   a.ActualizadoEn = SYSUTCDATETIME()
              FROM dbo.Activo a
             WHERE a.CodigoActivo = @SourceAssetCode
                OR a.RutaAncestros = @SourceAssetCode
                OR a.RutaAncestros LIKE @SourceAssetCode + ',%';

            UPDATE hea
               SET FinalizadoEn = SYSUTCDATETIME()
              FROM dbo.HistorialEstadoActivo hea
             WHERE (hea.CodigoActivo = @SourceAssetCode OR hea.CodigoActivo LIKE @SourceAssetCode + '-%')
               AND hea.FinalizadoEn IS NULL;

            INSERT INTO dbo.HistorialEstadoActivo (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
            VALUES (@PreviousOriginCode, 'active', SYSUTCDATETIME(), @TargetAreaId,
                    CONCAT(N'Retorno a su área original desde ', @srcArea, N' (código intermedio: ', @SourceAssetCode, N')'),
                    @UserId, @UserName);

            UPDATE dbo.PlanPreventivo
               SET Estado = 'active',
                   Notas = ISNULL(Notas, '') + CONCAT(CHAR(13), CHAR(10), N'[Sistema]: Plan reactivado automáticamente por retorno a su área original.')
             WHERE CodigoActivo = @PreviousOriginCode AND Estado = 'paused';

            INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
            VALUES (@UserId, @UserName, 'ASSET_TRANSFER', 'ASSETS', @SourceAssetCode,
                    CONCAT(N'Activo ', @SourceAssetCode, N' retornado a su área y código original ', @PreviousOriginCode, N' en ', @TargetAreaId, N'.'));

            COMMIT TRANSACTION;
            SELECT @PreviousOriginCode AS NewAssetCode, @PreviousOriginCode AS CodigoActivo;
            RETURN;
        END;

        -- Subárbol nuevo en destino (CTE Recursiva con COLLATE DATABASE_DEFAULT)
        CREATE TABLE #ArbolOrigen (
            OldCode       NVARCHAR(60) COLLATE DATABASE_DEFAULT PRIMARY KEY,
            Nombre        NVARCHAR(200) COLLATE DATABASE_DEFAULT,
            Marca         NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Modelo        NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            EstacionId    NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            OldParentCode NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            Nivel         NVARCHAR(20) COLLATE DATABASE_DEFAULT,
            RutaAncestros NVARCHAR(400) COLLATE DATABASE_DEFAULT,
            Serie         NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Atributos     NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            DatosImagen   NVARCHAR(500) COLLATE DATABASE_DEFAULT,
            Observaciones NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Depth         INT,
            ChildOrder    INT,
            NewCode       NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            NewParentCode NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            NewRuta       NVARCHAR(400) COLLATE DATABASE_DEFAULT
        );

        WITH SubTree AS (
            SELECT 
                a.CodigoActivo, a.Nombre, a.Marca, a.Modelo, a.EstacionId,
                a.CodigoActivoPadre, a.Nivel, a.RutaAncestros, a.Serie,
                a.AtributosDinamicos, a.DatosImagen, a.Observaciones,
                0 AS Depth,
                1 AS ChildOrder
            FROM dbo.Activo a WITH (UPDLOCK, HOLDLOCK)
            WHERE a.CodigoActivo = @SourceAssetCode

            UNION ALL

            SELECT 
                c.CodigoActivo, c.Nombre, c.Marca, c.Modelo, c.EstacionId,
                c.CodigoActivoPadre, c.Nivel, c.RutaAncestros, c.Serie,
                c.AtributosDinamicos, c.DatosImagen, c.Observaciones,
                p.Depth + 1 AS Depth,
                CAST(ROW_NUMBER() OVER (PARTITION BY c.CodigoActivoPadre ORDER BY c.CodigoActivo) AS INT) AS ChildOrder
            FROM dbo.Activo c WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN SubTree p ON c.CodigoActivoPadre = p.CodigoActivo
            WHERE c.Estado <> 'deleted'
        )
        INSERT INTO #ArbolOrigen (
            OldCode, Nombre, Marca, Modelo, EstacionId, OldParentCode, Nivel,
            RutaAncestros, Serie, Atributos, DatosImagen, Observaciones, Depth, ChildOrder
        )
        SELECT 
            CodigoActivo, Nombre, Marca, Modelo, EstacionId, CodigoActivoPadre, Nivel,
            RutaAncestros, Serie, AtributosDinamicos, DatosImagen, Observaciones, Depth, ChildOrder
        FROM SubTree;

        IF EXISTS (
            SELECT 1 FROM dbo.CandadoBaja cb
            INNER JOIN #ArbolOrigen o ON o.OldCode = cb.CodigoActivo
            WHERE cb.EstadoCandado = 'pending'
        )
        BEGIN
            RAISERROR(N'El activo o alguno de sus componentes tiene una solicitud de baja pendiente.', 16, 1);
        END;

        DECLARE @targetCounter TABLE (val INT NOT NULL);
        UPDATE dbo.Area WITH (UPDLOCK, HOLDLOCK)
           SET ContadorActivos += 1
         OUTPUT inserted.ContadorActivos INTO @targetCounter(val)
          WHERE AreaId = @TargetAreaId;

        DECLARE @nextRoot INT; SELECT @nextRoot = val FROM @targetCounter;
        DECLARE @NewRootCode NVARCHAR(60) = CONCAT(@TargetAreaId, '-', FORMAT(@nextRoot, '000'));

        UPDATE #ArbolOrigen 
           SET NewCode = @NewRootCode, 
               NewParentCode = NULL,
               NewRuta = ''
         WHERE Depth = 0;

        DECLARE @currentDepth INT = 1;
        WHILE @currentDepth <= 3
        BEGIN
            UPDATE child
               SET child.NewParentCode = parent.NewCode,
                   child.NewCode = CONCAT(parent.NewCode, '-', FORMAT(child.ChildOrder, '00')),
                   child.NewRuta = CASE WHEN parent.NewRuta = '' THEN parent.NewCode ELSE CONCAT(parent.NewRuta, ',', parent.NewCode) END
              FROM #ArbolOrigen child
              INNER JOIN #ArbolOrigen parent ON child.OldParentCode = parent.OldCode
             WHERE child.Depth = @currentDepth;

            SET @currentDepth += 1;
        END;

        DECLARE @d INT = 0;
        WHILE @d <= 3
        BEGIN
            INSERT INTO dbo.Activo (
                CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId,
                CodigoActivoPadre, Nivel, RutaAncestros, Estado, Serie,
                AtributosDinamicos, DatosImagen, Observaciones, ContadorHijos, CreadoEn
            )
            SELECT 
                o.NewCode, o.Nombre, o.Marca, o.Modelo, @TargetAreaId, o.EstacionId,
                o.NewParentCode, o.Nivel, o.NewRuta, 'active', o.Serie,
                o.Atributos, o.DatosImagen, o.Observaciones,
                (SELECT COUNT(*) FROM #ArbolOrigen c WHERE c.OldParentCode = o.OldCode),
                SYSUTCDATETIME()
            FROM #ArbolOrigen o
            WHERE o.Depth = @d;

            SET @d += 1;
        END;

        UPDATE a
           SET a.Estado = 'transferredDeactivated',
               a.TraspasadoACodigo = o.NewCode,
               a.ActualizadoEn = SYSUTCDATETIME()
          FROM dbo.Activo a
          INNER JOIN #ArbolOrigen o ON a.CodigoActivo = o.OldCode;

        UPDATE hea
           SET FinalizadoEn = SYSUTCDATETIME()
          FROM dbo.HistorialEstadoActivo hea
          INNER JOIN #ArbolOrigen o ON hea.CodigoActivo = o.OldCode
         WHERE hea.FinalizadoEn IS NULL;

        INSERT INTO dbo.HistorialEstadoActivo (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
        SELECT 
            o.NewCode, 'active', SYSUTCDATETIME(), @TargetAreaId,
            CONCAT(N'Traspaso de subárbol desde área ', @srcArea, N' (código anterior: ', o.OldCode, N')'),
            @UserId, @UserName
        FROM #ArbolOrigen o;

        UPDATE dbo.PlanPreventivo
           SET Estado = 'paused',
               Notas = ISNULL(Notas, '') + CONCAT(CHAR(13), CHAR(10), N'[Sistema]: Plan pausado automáticamente por traspaso del equipo a otra área.')
         WHERE CodigoActivo = @SourceAssetCode AND Estado = 'active';

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UserName, 'ASSET_TRANSFER', 'ASSETS', @SourceAssetCode,
                CONCAT(N'Subárbol de ', @SourceAssetCode, N' transferido desde ', @srcArea, N' a ', @TargetAreaId, N' con nuevo código raíz ', @NewRootCode, N'.'));

        DROP TABLE #ArbolOrigen;

        COMMIT TRANSACTION;
        SELECT @NewRootCode AS NewAssetCode, @NewRootCode AS CodigoActivo;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspAtributoCatalogoEliminar
    @AtributoId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM dbo.AtributoCatalogo WHERE AtributoId = @AtributoId)
            RAISERROR(N'El atributo no existe.', 16, 1);

        UPDATE dbo.AtributoCatalogo
           SET Activo = 0,
               ActualizadoEn = SYSUTCDATETIME()
         WHERE AtributoId = @AtributoId;

        SELECT 1 AS success, N'Atributo retirado del catálogo exitosamente.' AS message;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspCatalogosObtener
AS
BEGIN
    SET NOCOUNT ON;
    -- 1. Roles
    SELECT CodigoRol, Nombre
      FROM dbo.Rol
     ORDER BY CASE CodigoRol 
                WHEN 'admin' THEN 1 
                WHEN 'jefe' THEN 2 
                WHEN 'jefe_area' THEN 3 
                WHEN 'reportador' THEN 4 
                WHEN 'lector' THEN 5 
                ELSE 6 END;

    -- 2. Permisos
    SELECT CodigoPermiso
      FROM dbo.Permiso
     ORDER BY CodigoPermiso ASC;

    -- 3. Matriz Rol-Permiso
    SELECT CodigoRol, CodigoPermiso
      FROM dbo.RolPermiso
     ORDER BY CodigoRol, CodigoPermiso;

    -- 4. Puestos Activos
    SELECT PuestoId, Nombre, EsMantenimiento
      FROM dbo.Puesto
     WHERE Activo = 1
     ORDER BY Nombre ASC;

    -- 5. Unidades de Medida Activas
    SELECT UnidadMedidaId AS id, Codigo AS code, Nombre AS name
      FROM dbo.UnidadMedida
     WHERE Activo = 1
     ORDER BY Codigo ASC;

    -- 6. Atributos de Catálogo Activos
    SELECT a.AtributoId AS id, a.Nombre AS name, a.Descripcion AS description,
           a.UnidadMedidaIdDefecto AS defaultUnitId, u.Codigo AS defaultUnitCode
      FROM dbo.AtributoCatalogo a
      LEFT JOIN dbo.UnidadMedida u ON a.UnidadMedidaIdDefecto = u.UnidadMedidaId
     WHERE a.Activo = 1
     ORDER BY a.Nombre ASC;

    -- 7. Marcas Activas
    SELECT MarcaId AS id, Nombre AS name, Descripcion AS description
      FROM dbo.Marca
     WHERE Activo = 1
     ORDER BY Nombre ASC;
END;
GO

-- Fuente: database/patch_2026-12-02_personal_productividad_y_externos.sql
-- ----------------------------------------------------------------------------
-- 9. ACTUALIZAR dbo.uspDashboardObtenerEstadisticas (incluyendo Interno vs Externo)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspDashboardObtenerEstadisticas
    @FechaInicio DATETIME2(3) = NULL,
    @FechaFin    DATETIME2(3) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();
    DECLARE @En7Dias DATETIME2(3) = DATEADD(DAY, 7, @Ahora);

    DECLARE @ActivePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo WHERE Estado = 'active'
    );
    DECLARE @OverduePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo
         WHERE Estado = 'active'
           AND ProximaFecha < @Ahora
           AND (@FechaFin IS NULL OR ProximaFecha <= @FechaFin)
    );

    DECLARE @PeriodPmCompleted INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado = 'completed'
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) <= @FechaFin)
    );

    DECLARE @PeriodPmOpen INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) <= @FechaFin)
    );

    DECLARE @PeriodPmTotal INT = @PeriodPmCompleted + @PeriodPmOpen;

    SELECT
        -- 1. Fotografía de Activos a nivel Padre (Nivel = 'equipment')
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS TotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS ParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'inactive')
            AS ParentInactiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'transferredDeactivated')
            AS ParentTransferredAssets,

        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 1)
            AS ProcessParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 1)
            AS ProcessParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 0)
            AS GeneralParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 0)
            AS GeneralParentTotalAssets,

        -- 2. Averías filtradas al rango + Backlog global vigente
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS PendingBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS OpenBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado <> 'rejected'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS TotalBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'resolved'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS ResolvedBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'reported'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS UnassignedBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND (ISNULL(a.EsEquipoProceso, 0) = 1 OR ISNULL(p.EsEquipoProceso, 0) = 1))
            AS OpenProcessBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND ISNULL(a.EsEquipoProceso, 0) = 0
            AND ISNULL(p.EsEquipoProceso, 0) = 0)
            AS OpenGeneralBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado IN ('reported', 'inWorkOrder'))
            AS GlobalOpenBreakdowns,

        -- 3. Órdenes de Trabajo filtradas al rango
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS OpenWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'pending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS WaitingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'inProgress'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS InProgressWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'paused'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PausedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'reviewPending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS ReviewPendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'rescheduled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS RescheduledWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled'))
            AS GlobalOpenWorkOrders,

        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) <= @FechaFin))
            AS CompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'completed')
            AS GlobalCompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'cancelled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS CancelledWorkOrders,

        -- Distinción Interno vs Personal Externo (Contratistas) en el periodo
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS ExternalWorkOrdersInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS ExternalCompletedInPeriod,
        (SELECT CAST(COALESCE(SUM(COALESCE(HorasReales, 0.0)), 0.0) AS DECIMAL(10,2)) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 1
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS ExternalRealHoursInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 0
            AND Estado <> 'cancelled'
            AND (@FechaInicio IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) >= @FechaInicio)
            AND (@FechaFin IS NULL OR (CASE WHEN Estado = 'completed' THEN COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) ELSE COALESCE(FechaProgramada, CreadoEn) END) <= @FechaFin))
            AS InternalWorkOrdersInPeriod,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE EsPersonalExterno = 0
            AND Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(AprobadoCalidadEn, AprobadoEn, FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS InternalCompletedInPeriod,

        -- 4. Preventivos
        @ActivePm AS ActivePreventiveSchedules,
        @OverduePm AS OverduePreventiveSchedules,
        (SELECT COUNT(*) FROM dbo.PlanPreventivo
          WHERE Estado = 'active' AND ProximaFecha BETWEEN @Ahora AND @En7Dias)
            AS UrgentPreventiveSchedules,
        @PeriodPmTotal AS PeriodPmTotal,
        @PeriodPmCompleted AS PeriodPmCompleted,
        CASE
            WHEN @FechaInicio IS NOT NULL AND @PeriodPmTotal > 0
                THEN CAST((@PeriodPmCompleted * 100.0) / @PeriodPmTotal AS DECIMAL(5,1))
            WHEN @ActivePm = 0 THEN CAST(100.0 AS DECIMAL(5,1))
            ELSE CAST(((@ActivePm - @OverduePm) * 100.0) / @ActivePm AS DECIMAL(5,1))
        END AS PmComplianceRate,

        -- 5. Kardex
        (SELECT COUNT(*) FROM dbo.BitacoraKardex
          WHERE (@FechaInicio IS NULL OR RegistradoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR RegistradoEn <= @FechaFin))
            AS TotalKardexLogs;
END;
GO

-- Fuente: database/patch_2026-11-14_empleados_usuarios_actualizaciones.sql
-- ----------------------------------------------------------------------------
-- 5. PROCEDIMIENTOS ALMACENADOS DE EMPLEADOS
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspEmpleadoActualizar
    @EmpleadoId       INT,
    @NombreCompleto   NVARCHAR(150),
    @AreaId           NVARCHAR(15) = NULL,
    @Puesto           NVARCHAR(100) = NULL,
    @PuestoId         INT = NULL,
    @EsMantenimiento  BIT = 1,
    @Activo           BIT = 1,
    @UsuarioId        INT = NULL,
    @NombreUsuario    NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM dbo.Empleado WHERE EmpleadoId = @EmpleadoId)
            RAISERROR(N'El empleado no existe.', 16, 1);

        DECLARE @NombreLimpio NVARCHAR(150) = LTRIM(RTRIM(ISNULL(@NombreCompleto, N'')));
        DECLARE @PuestoLimpio NVARCHAR(100) = LTRIM(RTRIM(ISNULL(@Puesto, N'')));

        IF NULLIF(@NombreLimpio, N'') IS NULL
            RAISERROR(N'El nombre completo del empleado es obligatorio.', 16, 1);

        IF @PuestoId IS NOT NULL
        BEGIN
            SELECT @PuestoLimpio = Nombre
              FROM dbo.Puesto
             WHERE PuestoId = @PuestoId;

            IF NULLIF(@PuestoLimpio, N'') IS NULL
                RAISERROR(N'El puesto especificado no existe.', 16, 1);
        END
        ELSE
        BEGIN
            IF NULLIF(@PuestoLimpio, N'') IS NULL
                RAISERROR(N'El puesto o cargo del empleado es obligatorio.', 16, 1);

            SELECT TOP 1 @PuestoId = PuestoId,
                         @PuestoLimpio = Nombre
              FROM dbo.Puesto
             WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio)
                OR Nombre = @PuestoLimpio;

            IF @PuestoId IS NULL
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM dbo.Puesto WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio))
                BEGIN
                    INSERT INTO dbo.Puesto (Nombre, EsMantenimiento, Activo, CreadoEn, ActualizadoEn)
                    VALUES (@PuestoLimpio, @EsMantenimiento, 1, SYSUTCDATETIME(), SYSUTCDATETIME());
                    SET @PuestoId = SCOPE_IDENTITY();
                END
                ELSE
                BEGIN
                    SELECT TOP 1 @PuestoId = PuestoId, @PuestoLimpio = Nombre
                      FROM dbo.Puesto
                     WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio);
                END;
            END;
        END;

        DECLARE @NombreArea NVARCHAR(200) = NULL;
        IF @AreaId IS NOT NULL
        BEGIN
            SELECT @NombreArea = Nombre FROM dbo.Area WHERE AreaId = @AreaId;
        END;

        UPDATE dbo.Empleado
           SET NombreCompleto  = @NombreLimpio,
               AreaId          = @AreaId,
               NombreArea      = @NombreArea,
               PuestoId        = @PuestoId,
               Puesto          = @PuestoLimpio,
               EsMantenimiento = @EsMantenimiento,
               Activo          = @Activo,
               ActualizadoEn   = SYSUTCDATETIME()
         WHERE EmpleadoId = @EmpleadoId;

        -- Validar UsuarioId para auditoría
        IF @UsuarioId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UsuarioId)
        BEGIN
            SELECT @UsuarioId = UsuarioId FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@NombreUsuario)));
            IF @UsuarioId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UsuarioId)
                SET @UsuarioId = NULL;
        END;

        DECLARE @UNameAudit NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@NombreUsuario)), N''), N'SISTEMA');

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UsuarioId, @UNameAudit, 'EMPLOYEE_UPDATED', 'EMPLOYEES', CAST(@EmpleadoId AS NVARCHAR(20)),
                CONCAT(N'Empleado actualizado: ', @NombreLimpio, N' (Puesto: ', @PuestoLimpio, N', Activo: ', CASE WHEN @Activo = 1 THEN N'Sí' ELSE N'No' END, N').'));

        COMMIT TRANSACTION;

        SELECT
            e.EmpleadoId,
            e.NombreCompleto,
            e.AreaId,
            COALESCE(a.Nombre, e.NombreArea, N'Sin Área Asignada') AS NombreArea,
            e.PuestoId,
            COALESCE(p.Nombre, e.Puesto) AS Puesto,
            e.EsMantenimiento,
            e.Activo,
            e.CreadoEn,
            e.ActualizadoEn
        FROM dbo.Empleado e
        LEFT JOIN dbo.Puesto p ON e.PuestoId = p.PuestoId
        LEFT JOIN dbo.Area a ON e.AreaId = a.AreaId
        WHERE e.EmpleadoId = @EmpleadoId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/patch_2026-11-14_empleados_usuarios_actualizaciones.sql
CREATE OR ALTER PROCEDURE dbo.uspEmpleadoCrear
    @NombreCompleto   NVARCHAR(150),
    @AreaId           NVARCHAR(15) = NULL,
    @Puesto           NVARCHAR(100) = NULL,
    @PuestoId         INT = NULL,
    @EsMantenimiento  BIT = 1,
    @UsuarioId        INT = NULL,
    @NombreUsuario    NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @NombreLimpio NVARCHAR(150) = LTRIM(RTRIM(ISNULL(@NombreCompleto, N'')));
        DECLARE @PuestoLimpio NVARCHAR(100) = LTRIM(RTRIM(ISNULL(@Puesto, N'')));

        IF NULLIF(@NombreLimpio, N'') IS NULL
            RAISERROR(N'El nombre completo del empleado es obligatorio.', 16, 1);

        IF @PuestoId IS NOT NULL
        BEGIN
            SELECT @PuestoLimpio = Nombre,
                   @EsMantenimiento = EsMantenimiento
              FROM dbo.Puesto
             WHERE PuestoId = @PuestoId AND Activo = 1;

            IF NULLIF(@PuestoLimpio, N'') IS NULL
                RAISERROR(N'El puesto especificado no existe o está inactivo.', 16, 1);
        END
        ELSE
        BEGIN
            IF NULLIF(@PuestoLimpio, N'') IS NULL
                RAISERROR(N'El puesto o cargo del empleado es obligatorio.', 16, 1);

            SELECT @PuestoId = PuestoId,
                   @PuestoLimpio = Nombre
              FROM dbo.Puesto
             WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio);

            IF @PuestoId IS NULL
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM dbo.Puesto WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio))
                BEGIN
                    INSERT INTO dbo.Puesto (Nombre, EsMantenimiento, Activo, CreadoEn, ActualizadoEn)
                    VALUES (@PuestoLimpio, @EsMantenimiento, 1, SYSUTCDATETIME(), SYSUTCDATETIME());
                    SET @PuestoId = SCOPE_IDENTITY();
                END
                ELSE
                BEGIN
                    SELECT TOP 1 @PuestoId = PuestoId, @PuestoLimpio = Nombre
                      FROM dbo.Puesto
                     WHERE UPPER(LTRIM(RTRIM(Nombre))) = UPPER(@PuestoLimpio);
                END;
            END
            ELSE
            BEGIN
                UPDATE dbo.Puesto
                   SET Activo = 1, ActualizadoEn = SYSUTCDATETIME()
                 WHERE PuestoId = @PuestoId AND Activo = 0;
            END;
        END;

        DECLARE @NombreArea NVARCHAR(200) = NULL;
        IF @AreaId IS NOT NULL
        BEGIN
            SELECT @NombreArea = Nombre FROM dbo.Area WHERE AreaId = @AreaId;
        END;

        INSERT INTO dbo.Empleado (NombreCompleto, AreaId, NombreArea, PuestoId, Puesto, EsMantenimiento, Activo, CreadoEn, ActualizadoEn)
        VALUES (@NombreLimpio, @AreaId, @NombreArea, @PuestoId, @PuestoLimpio, @EsMantenimiento, 1, SYSUTCDATETIME(), SYSUTCDATETIME());

        DECLARE @NuevoId INT = SCOPE_IDENTITY();

        IF @UsuarioId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UsuarioId)
        BEGIN
            SELECT @UsuarioId = UsuarioId FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@NombreUsuario)));
            IF @UsuarioId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UsuarioId) SET @UsuarioId = NULL;
        END;

        DECLARE @UNameAudit NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@NombreUsuario)), N''), N'SISTEMA');

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UsuarioId, @UNameAudit, 'EMPLOYEE_CREATED', 'EMPLOYEES', CAST(@NuevoId AS NVARCHAR(20)),
                CONCAT(N'Empleado registrado: ', @NombreLimpio, N' (Puesto: ', @PuestoLimpio, N').'));

        COMMIT TRANSACTION;

        SELECT
            e.EmpleadoId,
            e.NombreCompleto,
            e.AreaId,
            COALESCE(a.Nombre, e.NombreArea, N'Sin Área') AS NombreArea,
            e.PuestoId,
            COALESCE(p.Nombre, e.Puesto) AS Puesto,
            COALESCE(p.EsMantenimiento, e.EsMantenimiento) AS EsMantenimiento,
            e.Activo,
            e.CreadoEn,
            e.ActualizadoEn
        FROM dbo.Empleado e
        LEFT JOIN dbo.Puesto p ON e.PuestoId = p.PuestoId
        LEFT JOIN dbo.Area a ON e.AreaId = a.AreaId
        WHERE e.EmpleadoId = @NuevoId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspMarcaEliminar
    @MarcaId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        DECLARE @BrandName NVARCHAR(100);
        SELECT @BrandName = Nombre FROM dbo.Marca WHERE MarcaId = @MarcaId;

        IF @BrandName IS NULL
            RAISERROR(N'La marca especificada no existe.', 16, 1);

        DECLARE @ActivosEnUso INT = 0;
        SELECT @ActivosEnUso = COUNT(*)
          FROM dbo.Activo
         WHERE UPPER(LTRIM(RTRIM(Marca))) = UPPER(LTRIM(RTRIM(@BrandName)))
           AND Estado <> 'deleted';

        IF @ActivosEnUso > 0
        BEGIN
            UPDATE dbo.Marca
               SET Activo = 0,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE MarcaId = @MarcaId;

            SELECT 1 AS success, 1 AS inactivatedOnly, @ActivosEnUso AS assetsCount,
                   CONCAT(N'La marca está en uso por ', @ActivosEnUso, N' activo(s). Se ha desactivado del catálogo para preservar la integridad.') AS message;
            RETURN;
        END;

        DELETE FROM dbo.Marca WHERE MarcaId = @MarcaId;

        SELECT 1 AS success, 0 AS inactivatedOnly, 0 AS assetsCount, N'Marca eliminada correctamente.' AS message;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH
END;
GO

-- Fuente: database/patch_2026-12-02_personal_productividad_y_externos.sql
-- ----------------------------------------------------------------------------
-- 6. ACTUALIZAR dbo.uspOrdenTrabajoActualizarEstado (registra técnico ejecutor en 3FN)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoActualizarEstado
    @WorkOrderId           NVARCHAR(20),
    @NewStatus             NVARCHAR(20),
    @UserId                INT = NULL,
    @UserName              NVARCHAR(100) = N'',
    @MotivoPausa           NVARCHAR(500) = NULL,
    @MotivoReprogramacion  NVARCHAR(500) = NULL,
    @FechaReprogramacion   DATETIME2(3) = NULL,
    @HorasReales           DECIMAL(6,2) = NULL,
    @TrabajoRealizado      NVARCHAR(MAX) = NULL,
    @Observaciones         NVARCHAR(MAX) = NULL,
    @TipoAprobacion        NVARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual NVARCHAR(20);
        DECLARE @FInicio DATETIME2(3);
        DECLARE @FUltimaPausa DATETIME2(3);
        DECLARE @MinPausa INT;
        DECLARE @MantAprobadaEn DATETIME2(3);
        DECLARE @CalidadAprobadaEn DATETIME2(3);
        DECLARE @RepId BIGINT;
        DECLARE @EsExterno BIT;

        SELECT @EstadoActual = Estado,
               @FInicio = FechaInicioReal,
               @FUltimaPausa = FechaUltimaPausa,
               @MinPausa = COALESCE(MinutosPausaAcumulados, 0),
               @MantAprobadaEn = AprobadoEn,
               @CalidadAprobadaEn = AprobadoCalidadEn,
               @RepId = ReporteId,
               @EsExterno = EsPersonalExterno
          FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
         WHERE OrdenTrabajoId = @WorkOrderId;

        IF @EstadoActual IS NULL
        BEGIN
            RAISERROR(N'La orden de trabajo no existe.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Si ejecuta personal interno y el usuario está vinculado a un EmpleadoId,
        -- garantizar vínculo normalizado en dbo.OrdenTrabajoPersonal.
        IF @EsExterno = 0 AND @UserId IS NOT NULL AND @NewStatus IN ('inProgress', 'reviewPending')
        BEGIN
            DECLARE @ExecutorEmpId INT = NULL;
            SELECT @ExecutorEmpId = EmpleadoId FROM dbo.Usuario WHERE UsuarioId = @UserId;
            IF @ExecutorEmpId IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM dbo.OrdenTrabajoPersonal WHERE OrdenTrabajoId = @WorkOrderId AND EmpleadoId = @ExecutorEmpId)
            BEGIN
                INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
                VALUES (@WorkOrderId, @ExecutorEmpId, 1);
            END;
        END;

        DECLARE @KardexAccion NVARCHAR(40) = 'WORK_ORDER_STATUS_CHANGED';
        DECLARE @KardexDetalle NVARCHAR(500) = CONCAT(N'Estado de OT ', @WorkOrderId, N' cambiado de ', @EstadoActual, N' a ', @NewStatus, N'.');
        DECLARE @EstadoResultante NVARCHAR(20) = @NewStatus;
        DECLARE @DobleAprobacionCompleta BIT = 0;

        IF @NewStatus = 'inProgress' AND @EstadoActual <> 'reviewPending'
        BEGIN
            IF @FInicio IS NULL
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       FechaInicioReal = SYSUTCDATETIME(),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_STARTED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' iniciada por ', CASE WHEN @EsExterno = 1 THEN N'Personal Externo (reg. por ' + @UserName + N')' ELSE N'técnico ' + @UserName END, N'.');
            END
            ELSE IF @EstadoActual = 'paused' AND @FUltimaPausa IS NOT NULL
            BEGIN
                DECLARE @MinPausaTranscurridos INT = DATEDIFF(MINUTE, @FUltimaPausa, SYSUTCDATETIME());
                IF @MinPausaTranscurridos < 0 SET @MinPausaTranscurridos = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       MinutosPausaAcumulados = @MinPausa + @MinPausaTranscurridos,
                       FechaUltimaPausa = NULL,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_RESUMED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reanudada por ', @UserName, N'.');
            END
            ELSE
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @EstadoActual = 'reviewPending' AND @NewStatus = 'inProgress'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'inProgress',
                   AprobadoPorUsuarioId = NULL,
                   AprobadoPorNombreUsuario = NULL,
                   AprobadoEn = NULL,
                   AprobadoCalidadPorUsuarioId = NULL,
                   AprobadoCalidadPorNombreUsuario = NULL,
                   AprobadoCalidadEn = NULL,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_REOPENED';
            SET @KardexDetalle = CONCAT(
                N'OT ', @WorkOrderId, N' reabierta y devuelta a ejecución por ', @UserName,
                CASE WHEN NULLIF(LTRIM(RTRIM(COALESCE(@Observaciones, N''))), N'') IS NOT NULL
                     THEN CONCAT(N'. Observaciones: ', LTRIM(RTRIM(@Observaciones)))
                     ELSE N'.' END
            );
        END
        ELSE IF @NewStatus = 'paused'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'paused',
                   FechaUltimaPausa = SYSUTCDATETIME(),
                   MotivoPausa = COALESCE(@MotivoPausa, N'Pausa temporal'),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_PAUSED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' pausada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoPausa, N'Sin motivo'));
        END
        ELSE IF @NewStatus = 'reviewPending'
        BEGIN
            DECLARE @FInicioCalc DATETIME2(3) = COALESCE(@FInicio, SYSUTCDATETIME());
            DECLARE @MinutosTotales INT = DATEDIFF(MINUTE, @FInicioCalc, SYSUTCDATETIME()) - @MinPausa;
            IF @MinutosTotales < 1 SET @MinutosTotales = 1;

            DECLARE @HorasCalculadas DECIMAL(6,2) = CAST(ROUND(CAST(@MinutosTotales AS DECIMAL(10,2)) / 60.0, 2) AS DECIMAL(6,2));
            DECLARE @HorasFinales DECIMAL(6,2) = COALESCE(@HorasReales, @HorasCalculadas);

            UPDATE dbo.OrdenTrabajo
               SET Estado = 'reviewPending',
                   FechaFinReal = SYSUTCDATETIME(),
                   HorasReales = @HorasFinales,
                   DescripcionTrabajoRealizado = COALESCE(@TrabajoRealizado, @Observaciones, DescripcionTrabajoRealizado),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_SUBMITTED_FOR_REVIEW';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' finalizada ', CASE WHEN @EsExterno = 1 THEN N'(Personal Externo) ' ELSE N'por ' + @UserName + N' ' END, N'y enviada a doble validación (Horas reales: ', CAST(@HorasFinales AS VARCHAR(10)), N'h).');
        END
        ELSE IF @NewStatus = 'completed'
        BEGIN
            IF @EstadoActual = 'completed'
            BEGIN
                RAISERROR(N'La orden de trabajo ya está aprobada y cerrada.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            DECLARE @TipoAprob NVARCHAR(20) = LOWER(LTRIM(RTRIM(COALESCE(@TipoAprobacion, N'maintenance'))));
            IF @TipoAprob NOT IN ('maintenance', 'quality')
            BEGIN
                RAISERROR(N'Tipo de aprobación inválido. Debe ser maintenance o quality.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            IF @TipoAprob = 'quality'
            BEGIN
                IF @CalidadAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Calidad.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @CalidadAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoCalidadPorUsuarioId = @UserId,
                       AprobadoCalidadPorNombreUsuario = @UserName,
                       AprobadoCalidadEn = @CalidadAprobadaEn,
                       ResponsableAccHaccp = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableAccHaccp)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_QUALITY_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Calidad (', @UserName, N').');
            END
            ELSE
            BEGIN
                IF @MantAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Mantenimiento.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @MantAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoPorUsuarioId = @UserId,
                       AprobadoPorNombreUsuario = @UserName,
                       AprobadoEn = @MantAprobadaEn,
                       ResponsableJefeMantenimiento = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableJefeMantenimiento)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_MAINTENANCE_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Jefatura de Mantenimiento (', @UserName, N').');
            END;

            IF @MantAprobadaEn IS NOT NULL AND @CalidadAprobadaEn IS NOT NULL
            BEGIN
                SET @EstadoResultante = 'completed';
                SET @DobleAprobacionCompleta = 1;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'completed',
                       EstaCompletada = 1,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                IF @RepId IS NOT NULL
                BEGIN
                    UPDATE dbo.ReporteAveria
                       SET Estado = 'resolved',
                           ResueltoPorUsuarioId = @UserId,
                           ResueltoPorNombreUsuario = @UserName,
                           ResueltoEn = SYSUTCDATETIME()
                     WHERE ReporteId = @RepId;
                END;

                INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
                VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

                SET @KardexAccion = 'WORK_ORDER_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cerrada definitivamente al completar doble aprobación (Mantenimiento + Calidad). Última firma: ', @UserName, N'.');
            END
            ELSE
            BEGIN
                SET @EstadoResultante = 'reviewPending';
                SET @DobleAprobacionCompleta = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'reviewPending',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @NewStatus IN ('rescheduled', 'unfulfilled') OR @FechaReprogramacion IS NOT NULL
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   FechaReprogramacion = COALESCE(@FechaReprogramacion, FechaReprogramacion),
                   MotivoIncumplimiento = COALESCE(@MotivoReprogramacion, @Observaciones, MotivoIncumplimiento),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_RESCHEDULED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reprogramada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoReprogramacion, N'Sin motivo'));
        END
        ELSE
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            IF @NewStatus = 'cancelled'
            BEGIN
                SET @KardexAccion = 'WORK_ORDER_CANCELLED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cancelada por ', @UserName, N'.');
            END;
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

        COMMIT TRANSACTION;

        SELECT OrdenTrabajoId AS WorkOrderId,
               Estado AS Status,
               AprobadoPorUsuarioId,
               AprobadoPorNombreUsuario,
               AprobadoEn,
               AprobadoCalidadPorUsuarioId,
               AprobadoCalidadPorNombreUsuario,
               AprobadoCalidadEn,
               EsPersonalExterno,
               @DobleAprobacionCompleta AS DoubleApprovalComplete
          FROM dbo.OrdenTrabajo
         WHERE OrdenTrabajoId = @WorkOrderId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/patch_2026-12-02_personal_productividad_y_externos.sql
-- ----------------------------------------------------------------------------
-- 4. ACTUALIZAR PROCEDIMIENTO: dbo.uspOrdenTrabajoCrear
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoCrear
    @AssetCode           NVARCHAR(60) = N'',
    @AssetName           NVARCHAR(200),
    @AreaId              NVARCHAR(15) = NULL,
    @AreaName            NVARCHAR(200) = NULL,
    @Description         NVARCHAR(MAX),
    @Priority            NVARCHAR(10) = N'medium',
    @AssignedTo          NVARCHAR(200) = NULL,
    @AssignedStaffCount  INT = NULL,
    @EstimatedHours      DECIMAL(6,2) = NULL,
    @ScheduledDate       DATETIME2(3) = NULL,
    @ReportId            BIGINT = NULL,
    @CreatedByUserId     INT = NULL,
    @CreatedByUserName   NVARCHAR(100) = N'',
    @Materials           dbo.TipoMaterialOrdenTrabajo READONLY,
    @WorkTypes           dbo.TipoListaTexto READONLY,
    @EsPersonalExterno   BIT = 0,
    @AssignedEmployeeIds dbo.TipoListaEnteros READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        IF NULLIF(@AssetCode, '') IS NOT NULL
        BEGIN
            DECLARE @OTExistenteId NVARCHAR(20);
            SELECT TOP 1 @OTExistenteId = OrdenTrabajoId
              FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
             WHERE CodigoActivo = @AssetCode
               AND Estado IN (N'pending', N'inProgress', N'in_progress', N'paused');

            IF @OTExistenteId IS NOT NULL
            BEGIN
                DECLARE @MsgOT NVARCHAR(250) = CONCAT(N'El activo ', @AssetCode, N' ya cuenta con una orden de trabajo abierta (', @OTExistenteId, N'). Debe concluirse o cancelarse antes de emitir una nueva.');
                RAISERROR(@MsgOT, 16, 1);
            END;
        END;

        DECLARE @IsExternal BIT = COALESCE(@EsPersonalExterno, 0);
        DECLARE @FinalAssignedTo NVARCHAR(200) = NULLIF(LTRIM(RTRIM(@AssignedTo)), N'');
        DECLARE @FinalStaffCount INT = @AssignedStaffCount;

        DECLARE @MatchedEmployees TABLE (
            EmpleadoId     INT NOT NULL PRIMARY KEY,
            NombreCompleto NVARCHAR(150) NOT NULL
        );

        IF @IsExternal = 1
        BEGIN
            SET @FinalAssignedTo = COALESCE(@FinalAssignedTo, N'Personal Externo (Contratista)');
            IF @FinalStaffCount IS NULL OR @FinalStaffCount < 1
                SET @FinalStaffCount = 1;
        END
        ELSE
        BEGIN
            INSERT INTO @MatchedEmployees (EmpleadoId, NombreCompleto)
            SELECT DISTINCT e.EmpleadoId, e.NombreCompleto
              FROM @AssignedEmployeeIds ids
              JOIN dbo.Empleado e ON e.EmpleadoId = ids.Valor;

            -- Compatibilidad con clientes/pruebas que envíen solo nombres exactos
            IF NOT EXISTS (SELECT 1 FROM @MatchedEmployees) AND @FinalAssignedTo IS NOT NULL
            BEGIN
                INSERT INTO @MatchedEmployees (EmpleadoId, NombreCompleto)
                SELECT DISTINCT e.EmpleadoId, e.NombreCompleto
                  FROM STRING_SPLIT(@FinalAssignedTo, N',') s
                  JOIN dbo.Empleado e
                    ON LTRIM(RTRIM(e.NombreCompleto)) COLLATE DATABASE_DEFAULT = LTRIM(RTRIM(s.value)) COLLATE DATABASE_DEFAULT
                 WHERE NULLIF(LTRIM(RTRIM(s.value)), N'') IS NOT NULL;
            END;

            IF @FinalAssignedTo IS NULL AND EXISTS (SELECT 1 FROM @MatchedEmployees)
            BEGIN
                SELECT @FinalAssignedTo = STRING_AGG(NombreCompleto, N', ')
                  FROM @MatchedEmployees;
            END;

            IF @FinalStaffCount IS NULL AND EXISTS (SELECT 1 FROM @MatchedEmployees)
            BEGIN
                SELECT @FinalStaffCount = COUNT(*) FROM @MatchedEmployees;
            END;
        END;

        DECLARE @cCount TABLE (v INT NOT NULL);
        UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
           SET SiguienteNumero += 1
         OUTPUT deleted.SiguienteNumero INTO @cCount(v)
          WHERE Nombre = 'work_orders';

        DECLARE @seq INT; SELECT @seq = v FROM @cCount;
        DECLARE @woId NVARCHAR(20) = CONCAT('OT-', YEAR(SYSUTCDATETIME()), '-', FORMAT(@seq, '0000'));

        INSERT INTO dbo.OrdenTrabajo
            (OrdenTrabajoId, CodigoActivo, NombreActivo, AreaId, NombreArea, Descripcion,
             Estado, Prioridad, AsignadoA, CantidadPersonalAsignado, HorasEstimadas,
             FechaProgramada, ReporteId, CreadoPorUsuarioId, CreadoPorNombreUsuario,
             EsPersonalExterno, CreadoEn)
        VALUES
            (@woId, NULLIF(@AssetCode, ''), @AssetName, @AreaId, @AreaName, @Description,
             'pending', @Priority, @FinalAssignedTo, @FinalStaffCount, @EstimatedHours,
             @ScheduledDate, @ReportId, @CreatedByUserId, @CreatedByUserName,
             @IsExternal, SYSUTCDATETIME());

        IF @IsExternal = 0 AND EXISTS (SELECT 1 FROM @MatchedEmployees)
        BEGIN
            INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
            SELECT @woId, EmpleadoId, 1
              FROM @MatchedEmployees;
        END;

        INSERT INTO dbo.MaterialOrdenTrabajo (OrdenTrabajoId, NumeroLinea, Descripcion, Cantidad, Unidad)
        SELECT @woId, ROW_NUMBER() OVER (ORDER BY NumeroLinea), Descripcion, Cantidad, ISNULL(Unidad, 'pz')
          FROM @Materials;

        INSERT INTO dbo.TipoTrabajoOrdenTrabajo (OrdenTrabajoId, TipoTrabajo)
        SELECT DISTINCT @woId, LTRIM(RTRIM(Valor)) FROM @WorkTypes WHERE LTRIM(RTRIM(Valor)) <> '';

        IF @ReportId IS NOT NULL
        BEGIN
            UPDATE dbo.ReporteAveria
               SET OrdenTrabajoId = @woId, Estado = 'inWorkOrder'
             WHERE ReporteId = @ReportId;
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@CreatedByUserId, @CreatedByUserName, 'WORK_ORDER_CREATED', 'WORK_ORDERS', @woId,
                CONCAT(N'OT creada: ', @woId, N' para ', @AssetName,
                       CASE WHEN @IsExternal = 1 THEN N' [Personal Externo]' ELSE N'' END,
                       N' (Prioridad: ', @Priority, N').'));

        COMMIT TRANSACTION;
        SELECT @woId AS WorkOrderId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspPlanPreventivoCrear
    @Title NVARCHAR(200),
    @AssetCode NVARCHAR(60),
    @AssetName NVARCHAR(200),
    @AreaId NVARCHAR(15),
    @AreaName NVARCHAR(200),
    @MaintenanceType NVARCHAR(100),
    @Frequency NVARCHAR(20),
    @Description NVARCHAR(MAX) = NULL,
    @EstimatedHours DECIMAL(6,2) = NULL,
    @StartDate DATETIME2(3),
    @NextDate DATETIME2(3),
    @LastCompleted DATETIME2(3) = NULL,
    @LastWorkOrderId NVARCHAR(20) = NULL,
    @Status NVARCHAR(15) = 'active',
    @Notes NVARCHAR(500) = NULL,
    @CreatedByUserId INT = NULL,
    @CreatedByUserName NVARCHAR(100) = N'',
    @IntervaloFrecuencia INT = 1,
    @UnidadFrecuencia NVARCHAR(20) = 'meses',
    @ActividadesJson NVARCHAR(MAX) = NULL,
    @Materials dbo.TipoMaterialPreventivo READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- Regla de Integridad: Solo 1 plan preventivo activo por activo
        IF EXISTS (SELECT 1 FROM dbo.PlanPreventivo WHERE CodigoActivo = @AssetCode AND Estado = 'active')
        BEGIN
            DECLARE @ExistingPlanId NVARCHAR(20);
            SELECT TOP 1 @ExistingPlanId = PlanId FROM dbo.PlanPreventivo WHERE CodigoActivo = @AssetCode AND Estado = 'active';
            DECLARE @MsgPrev NVARCHAR(250) = CONCAT(N'El activo ', @AssetCode, N' ya cuenta con el plan preventivo activo ', @ExistingPlanId, N'. No se permiten múltiples planes preventivos simultáneos.');
            RAISERROR(@MsgPrev, 16, 1);
        END;

        DECLARE @yearPM INT = YEAR(SYSUTCDATETIME());
        DECLARE @prefixPM NVARCHAR(10) = CONCAT('PM-', @yearPM, '-');

        DECLARE @maxNumPM INT = 0;
        SELECT @maxNumPM = ISNULL(MAX(
            TRY_CAST(SUBSTRING(PlanId, 9, 10) AS INT)
        ), 0)
        FROM dbo.PlanPreventivo WITH (UPDLOCK, HOLDLOCK)
        WHERE PlanId LIKE @prefixPM + '%';

        DECLARE @seq INT;
        DECLARE @pCount TABLE (v INT NOT NULL);

        IF NOT EXISTS (SELECT 1 FROM dbo.Contador WITH (UPDLOCK, HOLDLOCK) WHERE Nombre = 'preventive_schedules')
        BEGIN
            SET @seq = @maxNumPM + 1;
            INSERT INTO dbo.Contador (Nombre, SiguienteNumero) VALUES ('preventive_schedules', @seq + 1);
        END
        ELSE
        BEGIN
            UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
               SET SiguienteNumero = CASE 
                   WHEN SiguienteNumero <= @maxNumPM THEN @maxNumPM + 2
                   ELSE SiguienteNumero + 1
               END
             OUTPUT deleted.SiguienteNumero INTO @pCount(v)
              WHERE Nombre = 'preventive_schedules';

            SELECT @seq = v FROM @pCount;
            IF @seq <= @maxNumPM
            BEGIN
                SET @seq = @maxNumPM + 1;
            END;
        END;

        DECLARE @pId NVARCHAR(20) = CONCAT(@prefixPM, FORMAT(@seq, '0000'));

        WHILE EXISTS (SELECT 1 FROM dbo.PlanPreventivo WHERE PlanId = @pId)
        BEGIN
            SET @seq += 1;
            SET @pId = CONCAT(@prefixPM, FORMAT(@seq, '0000'));
            UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
               SET SiguienteNumero = @seq + 1
             WHERE Nombre = 'preventive_schedules';
        END;

        INSERT INTO dbo.PlanPreventivo
            (PlanId, Titulo, CodigoActivo, NombreActivo, AreaId, NombreArea,
             TipoMantenimiento, Frecuencia, Descripcion, HorasEstimadas,
             FechaInicio, ProximaFecha, Estado, Notas,
             CreadoPorUsuarioId, CreadoPorNombreUsuario, CreadoEn)
        VALUES
            (@pId, @Title, @AssetCode, @AssetName, @AreaId, @AreaName,
             @MaintenanceType, @Frequency, @Description, @EstimatedHours,
             @StartDate, @NextDate, 'active', @Notes,
             @CreatedByUserId, @CreatedByUserName, SYSUTCDATETIME());

        INSERT INTO dbo.MaterialPreventivo (PlanId, NumeroLinea, Nombre, Cantidad, Unidad)
        SELECT @pId, ROW_NUMBER() OVER (ORDER BY NumeroLinea), Nombre, Cantidad, ISNULL(Unidad, 'pza')
          FROM @Materials;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@CreatedByUserId, @CreatedByUserName, 'PREVENTIVE_PLAN_CREATED', 'PREVENTIVE', @pId,
                CONCAT(N'Plan preventivo creado: ', @pId, N' (', @Title, N') para ', @AssetCode, N'. Frecuencia: ', @Frequency));

        COMMIT TRANSACTION;
        SELECT @pId AS PlanId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspPlantillaActivoGuardarDesdeActivo
    @CodigoActivoOrigen NVARCHAR(60),
    @NombrePlantilla    NVARCHAR(150),
    @Descripcion        NVARCHAR(255) = NULL,
    @UserId             INT = NULL,
    @UserName           NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CleanName NVARCHAR(150) = LTRIM(RTRIM(@NombrePlantilla));
        IF @CleanName IS NULL OR @CleanName = N''
            RAISERROR(N'El nombre de la plantilla es obligatorio.', 16, 1);

        IF NOT EXISTS (SELECT 1 FROM dbo.Activo WHERE CodigoActivo = @CodigoActivoOrigen AND Estado <> 'deleted')
            RAISERROR(N'El activo de origen no existe.', 16, 1);

        IF EXISTS (SELECT 1 FROM dbo.PlantillaActivo WHERE UPPER(Nombre) = UPPER(@CleanName) AND Activo = 1)
            RAISERROR(N'Ya existe una plantilla activa con ese nombre.', 16, 1);

        DECLARE @OrigNivelRaiz NVARCHAR(20);
        SELECT @OrigNivelRaiz = Nivel FROM dbo.Activo WHERE CodigoActivo = @CodigoActivoOrigen;

        -- 1. Crear cabecera
        INSERT INTO dbo.PlantillaActivo (Nombre, Descripcion, NivelRaiz, TotalNodos, Activo, CreadoEn, ActualizadoEn)
        VALUES (@CleanName, NULLIF(LTRIM(RTRIM(@Descripcion)), N''), @OrigNivelRaiz, 1, 1, SYSUTCDATETIME(), SYSUTCDATETIME());

        DECLARE @NewPlantillaId INT = SCOPE_IDENTITY();

        -- 2. Insertar nodo raíz de la plantilla
        DECLARE @NodoRaizId INT;
        INSERT INTO dbo.PlantillaActivoNodo (
            PlantillaId, NodoPadreId, Nombre, Marca, Modelo, Nivel, Orden, AtributosDinamicos, Observaciones
        )
        SELECT @NewPlantillaId, NULL, Nombre, Marca, Modelo, Nivel, 1, AtributosDinamicos, Observaciones
          FROM dbo.Activo
         WHERE CodigoActivo = @CodigoActivoOrigen;

        SET @NodoRaizId = SCOPE_IDENTITY();

        -- Mapeo de CodigoActivo -> NodoId
        DECLARE @MapeoNodos TABLE (
            CodigoActivo NVARCHAR(60) COLLATE DATABASE_DEFAULT PRIMARY KEY,
            NodoId       INT NOT NULL
        );
        INSERT INTO @MapeoNodos (CodigoActivo, NodoId) VALUES (@CodigoActivoOrigen, @NodoRaizId);

        -- Tabla temporal de descendientes con COLLATE DATABASE_DEFAULT
        CREATE TABLE #DescPlantilla (
            Orden         INT IDENTITY(2,1),
            CodigoActivo  NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            PadreCodigo   NVARCHAR(60) COLLATE DATABASE_DEFAULT,
            Nombre        NVARCHAR(200) COLLATE DATABASE_DEFAULT,
            Marca         NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Modelo        NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Nivel         NVARCHAR(20) COLLATE DATABASE_DEFAULT,
            Atributos     NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Observaciones NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Profundidad   INT
        );

        WITH ArbolDesc AS (
            SELECT CodigoActivo, CodigoActivoPadre, Nombre, Marca, Modelo, Nivel, AtributosDinamicos, Observaciones, 1 AS Profundidad
              FROM dbo.Activo
             WHERE CodigoActivoPadre = @CodigoActivoOrigen AND Estado <> 'deleted'
            UNION ALL
            SELECT c.CodigoActivo, c.CodigoActivoPadre, c.Nombre, c.Marca, c.Modelo, c.Nivel, c.AtributosDinamicos, c.Observaciones, a.Profundidad + 1
              FROM dbo.Activo c
              INNER JOIN ArbolDesc a ON c.CodigoActivoPadre = a.CodigoActivo
             WHERE c.Estado <> 'deleted'
        )
        INSERT INTO #DescPlantilla (CodigoActivo, PadreCodigo, Nombre, Marca, Modelo, Nivel, Atributos, Observaciones, Profundidad)
        SELECT CodigoActivo, CodigoActivoPadre, Nombre, Marca, Modelo, Nivel, AtributosDinamicos, Observaciones, Profundidad
          FROM ArbolDesc
         ORDER BY Profundidad ASC, CodigoActivo ASC;

        DECLARE @MaxDesc INT = (SELECT ISNULL(MAX(Orden), 1) FROM #DescPlantilla);
        DECLARE @curr INT = 2;
        DECLARE @TotalNodos INT = 1;

        WHILE @curr <= @MaxDesc
        BEGIN
            DECLARE @ca NVARCHAR(60), @cp NVARCHAR(60), @nm NVARCHAR(200);
            DECLARE @mc NVARCHAR(100), @md NVARCHAR(100), @nv NVARCHAR(20);
            DECLARE @at NVARCHAR(MAX), @ob NVARCHAR(MAX);

            SELECT @ca = CodigoActivo, @cp = PadreCodigo, @nm = Nombre,
                   @mc = Marca, @md = Modelo, @nv = Nivel,
                   @at = Atributos, @ob = Observaciones
              FROM #DescPlantilla
             WHERE Orden = @curr;

            DECLARE @ParentNodoId INT;
            SELECT @ParentNodoId = NodoId FROM @MapeoNodos WHERE CodigoActivo = @cp;

            IF @ParentNodoId IS NOT NULL
            BEGIN
                INSERT INTO dbo.PlantillaActivoNodo (
                    PlantillaId, NodoPadreId, Nombre, Marca, Modelo, Nivel, Orden, AtributosDinamicos, Observaciones
                )
                VALUES (
                    @NewPlantillaId, @ParentNodoId, @nm, @mc, @md, @nv, @curr, @at, @ob
                );

                DECLARE @NewNodoId INT = SCOPE_IDENTITY();
                INSERT INTO @MapeoNodos (CodigoActivo, NodoId) VALUES (@ca, @NewNodoId);
                SET @TotalNodos += 1;
            END;

            SET @curr += 1;
        END;

        DROP TABLE #DescPlantilla;

        -- Actualizar contador total en la plantilla
        UPDATE dbo.PlantillaActivo
           SET TotalNodos = @TotalNodos,
               ActualizadoEn = SYSUTCDATETIME()
         WHERE PlantillaId = @NewPlantillaId;

        -- Auditoría Kardex
        DECLARE @AuditUser INT = @UserId;
        IF @AuditUser IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @AuditUser)
            SET @AuditUser = NULL;
        DECLARE @UName NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (
            @AuditUser, @UName, 'TEMPLATE_CREATED', 'ASSETS', CAST(@NewPlantillaId AS NVARCHAR(30)),
            CONCAT(N'Plantilla "', @CleanName, N'" guardada desde activo ', @CodigoActivoOrigen, N' con ', @TotalNodos, N' partes.')
        );

        COMMIT TRANSACTION;

        SELECT PlantillaId AS id, PlantillaId, Nombre, TotalNodos, CreadoEn
          FROM dbo.PlantillaActivo
         WHERE PlantillaId = @NewPlantillaId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF OBJECT_ID('tempdb..#DescPlantilla') IS NOT NULL DROP TABLE #DescPlantilla;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspPlantillaActivoInstanciar
    @PlantillaId     INT,
    @AreaDestinoId   NVARCHAR(15),
    @NuevoNombreRaiz NVARCHAR(200) = NULL,
    @NuevoSerialRaiz NVARCHAR(100) = NULL,
    @Observaciones   NVARCHAR(MAX) = NULL,
    @CopiarAtributos BIT = 1,
    @UserId          INT = NULL,
    @UserName        NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM dbo.PlantillaActivo WHERE PlantillaId = @PlantillaId AND Activo = 1)
            RAISERROR(N'La plantilla especificada no existe o se encuentra inactiva.', 16, 1);

        IF NOT EXISTS (SELECT 1 FROM dbo.Area WHERE AreaId = @AreaDestinoId AND Activo = 1)
            RAISERROR(N'El área destino especificada no existe o se encuentra inactiva.', 16, 1);

        IF @NuevoSerialRaiz IS NOT NULL AND LTRIM(RTRIM(@NuevoSerialRaiz)) <> ''
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Activo WHERE Serie = @NuevoSerialRaiz AND Estado <> 'deleted')
                RAISERROR(N'El número de serie indicado ya está en uso por otro activo activo.', 16, 1);
        END;

        -- 1. Obtener nodo raíz de la plantilla
        DECLARE @RootNodoId INT, @RootNombre NVARCHAR(200), @RootMarca NVARCHAR(100), @RootModelo NVARCHAR(100);
        DECLARE @RootNivel NVARCHAR(20), @RootAtributos NVARCHAR(MAX), @RootObs NVARCHAR(MAX);

        SELECT @RootNodoId = NodoId,
               @RootNombre = Nombre,
               @RootMarca = Marca,
               @RootModelo = Modelo,
               @RootNivel = Nivel,
               @RootAtributos = AtributosDinamicos,
               @RootObs = Observaciones
          FROM dbo.PlantillaActivoNodo
         WHERE PlantillaId = @PlantillaId AND NodoPadreId IS NULL;

        -- 2. Generar correlativo para la nueva raíz
        DECLARE @acTable TABLE (val INT NOT NULL);
        UPDATE dbo.Area WITH (UPDLOCK, HOLDLOCK)
           SET ContadorActivos += 1
         OUTPUT inserted.ContadorActivos INTO @acTable(val)
          WHERE AreaId = @AreaDestinoId;

        DECLARE @ac INT; SELECT @ac = val FROM @acTable;
        DECLARE @NuevoCodigoRaiz NVARCHAR(60) = CONCAT(@AreaDestinoId, '-', FORMAT(@ac, '000'));

        DECLARE @NombreFinalRaiz NVARCHAR(200) = COALESCE(NULLIF(LTRIM(RTRIM(@NuevoNombreRaiz)), N''), @RootNombre);
        DECLARE @ObsFinalRaiz NVARCHAR(MAX) = COALESCE(@Observaciones, @RootObs);
        DECLARE @AtributosRaiz NVARCHAR(MAX) = CASE WHEN @CopiarAtributos = 1 THEN @RootAtributos ELSE NULL END;

        -- 3. Insertar raíz en dbo.Activo
        INSERT INTO dbo.Activo (
            CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId, CodigoActivoPadre,
            Nivel, RutaAncestros, Estado, Serie, AtributosDinamicos, DatosImagen,
            Observaciones, ContadorHijos, CreadoEn
        )
        VALUES (
            @NuevoCodigoRaiz, @NombreFinalRaiz, @RootMarca, @RootModelo, @AreaDestinoId,
            '', NULL, @RootNivel, '', 'active', NULLIF(@NuevoSerialRaiz, ''),
            @AtributosRaiz, NULL, @ObsFinalRaiz, 0, SYSUTCDATETIME()
        );

        -- Tabla de mapeo NodoId -> CodigoActivo
        DECLARE @Mapeo TABLE (
            NodoId        INT PRIMARY KEY,
            CodigoActivo  NVARCHAR(60) COLLATE DATABASE_DEFAULT NOT NULL,
            RutaAncestros NVARCHAR(400) COLLATE DATABASE_DEFAULT NOT NULL
        );
        INSERT INTO @Mapeo (NodoId, CodigoActivo, RutaAncestros)
        VALUES (@RootNodoId, @NuevoCodigoRaiz, '');

        -- Tabla temporal para procesar descendientes en orden con COLLATE DATABASE_DEFAULT
        CREATE TABLE #NodosInstanciar (
            Orden         INT IDENTITY(1,1),
            NodoId        INT,
            NodoPadreId   INT,
            Nombre        NVARCHAR(200) COLLATE DATABASE_DEFAULT,
            Marca         NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Modelo        NVARCHAR(100) COLLATE DATABASE_DEFAULT,
            Nivel         NVARCHAR(20) COLLATE DATABASE_DEFAULT,
            Atributos     NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Observaciones NVARCHAR(MAX) COLLATE DATABASE_DEFAULT,
            Profundidad   INT
        );

        WITH ArbolNodos AS (
            SELECT NodoId, NodoPadreId, Nombre, Marca, Modelo, Nivel, Orden, AtributosDinamicos, Observaciones, 1 AS Profundidad
              FROM dbo.PlantillaActivoNodo
             WHERE PlantillaId = @PlantillaId AND NodoPadreId = @RootNodoId
            UNION ALL
            SELECT c.NodoId, c.NodoPadreId, c.Nombre, c.Marca, c.Modelo, c.Nivel, c.Orden, c.AtributosDinamicos, c.Observaciones, a.Profundidad + 1
              FROM dbo.PlantillaActivoNodo c
              INNER JOIN ArbolNodos a ON c.NodoPadreId = a.NodoId
             WHERE c.PlantillaId = @PlantillaId
        )
        INSERT INTO #NodosInstanciar (NodoId, NodoPadreId, Nombre, Marca, Modelo, Nivel, Atributos, Observaciones, Profundidad)
        SELECT NodoId, NodoPadreId, Nombre, Marca, Modelo, Nivel, AtributosDinamicos, Observaciones, Profundidad
          FROM ArbolNodos
         ORDER BY Profundidad ASC, Orden ASC;

        DECLARE @MaxNodos INT = (SELECT ISNULL(MAX(Orden), 0) FROM #NodosInstanciar);
        DECLARE @k INT = 1;
        DECLARE @TotalInstanciados INT = 1;

        WHILE @k <= @MaxNodos
        BEGIN
            DECLARE @nId INT, @pId INT, @nName NVARCHAR(200);
            DECLARE @nBrand NVARCHAR(100), @nModel NVARCHAR(100), @nLevel NVARCHAR(20);
            DECLARE @nAttr NVARCHAR(MAX), @nObs NVARCHAR(MAX);

            SELECT @nId = NodoId, @pId = NodoPadreId, @nName = Nombre,
                   @nBrand = Marca, @nModel = Modelo, @nLevel = Nivel,
                   @nAttr = Atributos, @nObs = Observaciones
              FROM #NodosInstanciar
             WHERE Orden = @k;

            DECLARE @PadreCode NVARCHAR(60);
            DECLARE @PadreRuta NVARCHAR(400);

            SELECT @PadreCode = CodigoActivo,
                   @PadreRuta = RutaAncestros
              FROM @Mapeo
             WHERE NodoId = @pId;

            IF @PadreCode IS NOT NULL
            BEGIN
                DECLARE @chTable TABLE (cnt INT NOT NULL);
                UPDATE dbo.Activo WITH (UPDLOCK, HOLDLOCK)
                   SET ContadorHijos += 1
                 OUTPUT inserted.ContadorHijos INTO @chTable(cnt)
                  WHERE CodigoActivo = @PadreCode;

                DECLARE @chCnt INT; SELECT @chCnt = cnt FROM @chTable;
                DELETE FROM @chTable;

                DECLARE @HijoCode NVARCHAR(60) = CONCAT(@PadreCode, '-', FORMAT(@chCnt, '00'));
                DECLARE @HijoRuta NVARCHAR(400) = CASE 
                    WHEN @PadreRuta = '' THEN @PadreCode 
                    ELSE CONCAT(@PadreRuta, '/', @PadreCode) 
                END;

                DECLARE @HijoAttr NVARCHAR(MAX) = CASE WHEN @CopiarAtributos = 1 THEN @nAttr ELSE NULL END;

                INSERT INTO dbo.Activo (
                    CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId, CodigoActivoPadre,
                    Nivel, RutaAncestros, Estado, Serie, AtributosDinamicos, DatosImagen,
                    Observaciones, ContadorHijos, CreadoEn
                )
                VALUES (
                    @HijoCode, @nName, @nBrand, @nModel, @AreaDestinoId,
                    '', @PadreCode, @nLevel, @HijoRuta, 'active', NULL,
                    @HijoAttr, NULL, @nObs, 0, SYSUTCDATETIME()
                );

                INSERT INTO @Mapeo (NodoId, CodigoActivo, RutaAncestros)
                VALUES (@nId, @HijoCode, @HijoRuta);

                SET @TotalInstanciados += 1;
            END;

            SET @k += 1;
        END;

        DROP TABLE #NodosInstanciar;

        -- Auditoría e historial
        DECLARE @AuditUser INT = @UserId;
        IF @AuditUser IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @AuditUser)
            SET @AuditUser = NULL;
        DECLARE @UName NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');

        INSERT INTO dbo.HistorialEstadoActivo (
            CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario
        )
        SELECT CodigoActivo, 'active', SYSUTCDATETIME(), @AreaDestinoId,
               CONCAT(N'Creado a partir de plantilla ID ', @PlantillaId), @AuditUser, @UName
          FROM @Mapeo;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (
            @AuditUser, @UName, 'ASSET_CREATED_FROM_TEMPLATE', 'ASSETS', @NuevoCodigoRaiz,
            CONCAT(N'Activo ', @NuevoCodigoRaiz, N' y su estructura creados a partir de plantilla ID ', 
                   @PlantillaId, N' en área ', @AreaDestinoId, N' con ', @TotalInstanciados, N' elementos.')
        );

        COMMIT TRANSACTION;

        SELECT @NuevoCodigoRaiz AS CodigoActivo,
               @NuevoCodigoRaiz AS assetCode,
               @NuevoCodigoRaiz AS id,
               @NombreFinalRaiz AS Nombre,
               @AreaDestinoId   AS AreaId,
               @TotalInstanciados AS totalNodos;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF OBJECT_ID('tempdb..#NodosInstanciar') IS NOT NULL DROP TABLE #NodosInstanciar;
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspPlantillaActivoObtenerDetalle
    @PlantillaId INT
AS
BEGIN
    SET NOCOUNT ON;
    -- 1. Encabezado de la plantilla
    SELECT PlantillaId AS id,
           PlantillaId,
           Nombre AS name,
           Nombre,
           Descripcion AS description,
           Descripcion,
           NivelRaiz AS rootLevel,
           NivelRaiz,
           TotalNodos AS totalNodes,
           TotalNodos,
           Activo AS isActive,
           Activo,
           CreadoEn AS createdAt,
           ActualizadoEn AS updatedAt
      FROM dbo.PlantillaActivo
     WHERE PlantillaId = @PlantillaId;

    -- 2. Nodos del árbol
    SELECT NodoId AS id,
           NodoId,
           PlantillaId,
           NodoPadreId AS parentNodeId,
           NodoPadreId,
           Nombre AS name,
           Nombre,
           Marca AS brand,
           Marca,
           Modelo AS model,
           Modelo,
           Nivel AS [level],
           Nivel,
           Orden AS [order],
           Orden,
           AtributosDinamicos AS dynamicAttributes,
           AtributosDinamicos,
           Observaciones AS observations,
           Observaciones
      FROM dbo.PlantillaActivoNodo
     WHERE PlantillaId = @PlantillaId
     ORDER BY Orden ASC, NodoId ASC;
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaVincularOrdenTrabajo
    @ReportId BIGINT,
    @WorkOrderId NVARCHAR(20),
    @UserId INT = NULL,
    @UserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;

    -- Validar que la orden de trabajo exista para evitar conflicto de clave foránea FK_RA_OrdenTrabajo
    IF NOT EXISTS (SELECT 1 FROM dbo.OrdenTrabajo WHERE OrdenTrabajoId = @WorkOrderId)
    BEGIN
        -- Si la OT no existe, salimos sin error para no interrumpir el flujo del cliente
        RETURN;
    END;

    UPDATE dbo.ReporteAveria
       SET OrdenTrabajoId = @WorkOrderId,
           Estado = 'inWorkOrder'
     WHERE ReporteId = @ReportId;
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspUnidadMedidaActualizar
    @UnidadMedidaId INT,
    @Codigo NVARCHAR(20),
    @Nombre NVARCHAR(100),
    @Activo BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        DECLARE @CleanCode NVARCHAR(20) = LTRIM(RTRIM(@Codigo));
        DECLARE @CleanName NVARCHAR(100) = LTRIM(RTRIM(@Nombre));

        IF NOT EXISTS (SELECT 1 FROM dbo.UnidadMedida WHERE UnidadMedidaId = @UnidadMedidaId)
            RAISERROR(N'La unidad de medida especificada no existe.', 16, 1);

        IF @CleanCode IS NULL OR @CleanCode = N''
            RAISERROR(N'El código o símbolo de la unidad de medida es obligatorio.', 16, 1);
        IF @CleanName IS NULL OR @CleanName = N''
            RAISERROR(N'El nombre de la unidad de medida es obligatorio.', 16, 1);

        IF EXISTS (SELECT 1 FROM dbo.UnidadMedida WHERE UPPER(Codigo) = UPPER(@CleanCode) AND UnidadMedidaId <> @UnidadMedidaId)
            RAISERROR(N'Ya existe otra unidad de medida con el código especificado.', 16, 1);

        UPDATE dbo.UnidadMedida
           SET Codigo = @CleanCode,
               Nombre = @CleanName,
               Activo = COALESCE(@Activo, Activo),
               ActualizadoEn = SYSUTCDATETIME()
         WHERE UnidadMedidaId = @UnidadMedidaId;

        SELECT UnidadMedidaId AS id, UnidadMedidaId, Codigo AS code, Codigo, Nombre AS name, Nombre, Activo AS isActive
          FROM dbo.UnidadMedida
         WHERE UnidadMedidaId = @UnidadMedidaId;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspUnidadMedidaCrear
    @Codigo NVARCHAR(20),
    @Nombre NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        DECLARE @CleanCode NVARCHAR(20) = LTRIM(RTRIM(@Codigo));
        DECLARE @CleanName NVARCHAR(100) = LTRIM(RTRIM(@Nombre));

        IF @CleanCode IS NULL OR @CleanCode = N''
            RAISERROR(N'El código o símbolo de la unidad de medida es obligatorio.', 16, 1);
        IF @CleanName IS NULL OR @CleanName = N''
            RAISERROR(N'El nombre de la unidad de medida es obligatorio.', 16, 1);

        IF EXISTS (SELECT 1 FROM dbo.UnidadMedida WHERE UPPER(Codigo) = UPPER(@CleanCode))
        BEGIN
            UPDATE dbo.UnidadMedida
               SET Nombre = @CleanName,
                   Activo = 1,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE UPPER(Codigo) = UPPER(@CleanCode);

            SELECT UnidadMedidaId AS id, UnidadMedidaId, Codigo AS code, Codigo, Nombre AS name, Nombre, Activo AS isActive
              FROM dbo.UnidadMedida
             WHERE UPPER(Codigo) = UPPER(@CleanCode);
            RETURN;
        END;

        INSERT INTO dbo.UnidadMedida (Codigo, Nombre, Activo, CreadoEn, ActualizadoEn)
        VALUES (@CleanCode, @CleanName, 1, SYSUTCDATETIME(), SYSUTCDATETIME());

        DECLARE @NewId INT = SCOPE_IDENTITY();
        SELECT UnidadMedidaId AS id, UnidadMedidaId, Codigo AS code, Codigo, Nombre AS name, Nombre, Activo AS isActive
          FROM dbo.UnidadMedida
         WHERE UnidadMedidaId = @NewId;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH
END;
GO

-- Fuente: database/update_produccion_2026-11-18.sql
CREATE OR ALTER PROCEDURE dbo.uspUnidadMedidaEliminar
    @UnidadMedidaId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM dbo.UnidadMedida WHERE UnidadMedidaId = @UnidadMedidaId)
            RAISERROR(N'La unidad de medida no existe.', 16, 1);

        IF EXISTS (SELECT 1 FROM dbo.AtributoCatalogo WHERE UnidadMedidaIdDefecto = @UnidadMedidaId AND Activo = 1)
        BEGIN
            UPDATE dbo.UnidadMedida
               SET Activo = 0,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE UnidadMedidaId = @UnidadMedidaId;

            SELECT 1 AS success, N'La unidad de medida fue desactivada porque está vinculada a atributos del catálogo.' AS message;
            RETURN;
        END;

        UPDATE dbo.UnidadMedida
           SET Activo = 0,
               ActualizadoEn = SYSUTCDATETIME()
         WHERE UnidadMedidaId = @UnidadMedidaId;

        SELECT 1 AS success, N'Unidad de medida eliminada exitosamente.' AS message;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH
END;
GO

-- Fuente: database/patch_2026-11-14_empleados_usuarios_actualizaciones.sql
-- ----------------------------------------------------------------------------
-- 6. ACTUALIZAR PROCEDIMIENTO dbo.uspUsuarioActualizar (SOPORTE DE CAMBIO DE USERNAME)
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.uspUsuarioActualizar
    @UserId INT, 
    @DisplayName NVARCHAR(100) = NULL, 
    @NewRoleCode NVARCHAR(20) = NULL,
    @NewSalt NVARCHAR(64) = NULL, 
    @NewHash NVARCHAR(128) = NULL, 
    @NewIterations INT = NULL,
    @MustChangePassword BIT = NULL,
    @HasCustomPermissions BIT = 0,
    @Permissions dbo.TipoListaTexto READONLY,
    @EmployeeId INT = NULL,
    @Username NVARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
        BEGIN
            RAISERROR(N'El usuario especificado no existe.', 16, 1);
        END;

        DECLARE @NuevoUsuario NVARCHAR(50) = UPPER(LTRIM(RTRIM(ISNULL(@Username, N''))));
        IF NULLIF(@NuevoUsuario, N'') IS NOT NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE UPPER(NombreUsuario) = @NuevoUsuario AND UsuarioId <> @UserId)
            BEGIN
                RAISERROR(N'Ya existe otro usuario con ese nombre de usuario.', 16, 1);
            END;
        END;

        IF @EmployeeId IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Usuario WHERE EmpleadoId = @EmployeeId AND UsuarioId <> @UserId)
        BEGIN
            RAISERROR(N'El empleado seleccionado ya está vinculado a otro usuario.', 16, 1);
        END;

        IF @NewSalt IS NOT NULL
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario       = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto      = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol           = COALESCE(@NewRoleCode, CodigoRol),
                   PasswordSalt        = @NewSalt,
                   PasswordHash        = @NewHash,
                   IteracionesPassword = COALESCE(@NewIterations, IteracionesPassword, 20000),
                   DebeCambiarPassword = 1,
                   SolicitudReinicioPassword = 0,
                   SolicitadoEn        = NULL,
                   IntentosFallidos    = 0,
                   BloqueadoHasta      = NULL,
                   EmpleadoId          = COALESCE(@EmployeeId, EmpleadoId),
                   ActualizadoEn       = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;

            UPDATE dbo.SolicitudReinicioPassword
               SET Estado = 'resolved'
             WHERE UsuarioId = @UserId AND Estado = 'pending';
        END
        ELSE
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario       = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto      = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol           = COALESCE(@NewRoleCode, CodigoRol),
                   DebeCambiarPassword = COALESCE(@MustChangePassword, DebeCambiarPassword),
                   EmpleadoId          = COALESCE(@EmployeeId, EmpleadoId),
                   ActualizadoEn       = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;
        END

        IF @HasCustomPermissions = 1 AND EXISTS (SELECT 1 FROM @Permissions)
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT DISTINCT @UserId, Valor FROM @Permissions WHERE Valor IS NOT NULL AND LTRIM(RTRIM(Valor)) <> '';
        END
        ELSE IF @NewRoleCode IS NOT NULL
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT @UserId, CodigoPermiso FROM dbo.RolPermiso WHERE CodigoRol = @NewRoleCode;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Limpieza de datos históricos con mojibake (comparación binaria exacta)
IF OBJECT_ID('dbo.BitacoraKardex', 'U') IS NOT NULL
BEGIN
    IF OBJECT_ID('dbo.TR_BitacoraKardex_SoloInsercion', 'TR') IS NOT NULL
        DISABLE TRIGGER dbo.TR_BitacoraKardex_SoloInsercion ON dbo.BitacoraKardex;

    BEGIN TRY
        UPDATE dbo.BitacoraKardex
           SET Detalles = dbo.fnLimpiarMojibake(Detalles),
               NombreUsuario = dbo.fnLimpiarMojibake(NombreUsuario)
         WHERE Detalles COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
            OR Detalles COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%'
            OR NombreUsuario COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%';
    END TRY
    BEGIN CATCH
        IF OBJECT_ID('dbo.TR_BitacoraKardex_SoloInsercion', 'TR') IS NOT NULL
            ENABLE TRIGGER dbo.TR_BitacoraKardex_SoloInsercion ON dbo.BitacoraKardex;
        THROW;
    END CATCH;

    IF OBJECT_ID('dbo.TR_BitacoraKardex_SoloInsercion', 'TR') IS NOT NULL
        ENABLE TRIGGER dbo.TR_BitacoraKardex_SoloInsercion ON dbo.BitacoraKardex;
END;
GO

IF OBJECT_ID('dbo.HistorialEstadoActivo', 'U') IS NOT NULL
BEGIN
    UPDATE dbo.HistorialEstadoActivo
       SET Motivo = dbo.fnLimpiarMojibake(Motivo),
           NombreUsuario = dbo.fnLimpiarMojibake(NombreUsuario)
     WHERE Motivo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR Motivo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%'
        OR NombreUsuario COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%';
END;
GO

IF OBJECT_ID('dbo.UnidadMedida', 'U') IS NOT NULL
BEGIN
    -- Si existen filas duplicadas por mojibake (ej. °C vs °C), reasignar referencias y eliminar duplicado
    IF OBJECT_ID('dbo.AtributoCatalogo', 'U') IS NOT NULL
    BEGIN
        UPDATE ac
           SET ac.UnidadMedidaIdDefecto = uClean.UnidadMedidaId
          FROM dbo.AtributoCatalogo ac
          JOIN dbo.UnidadMedida uBad ON ac.UnidadMedidaIdDefecto = uBad.UnidadMedidaId
          JOIN dbo.UnidadMedida uClean
            ON uClean.Codigo = dbo.fnLimpiarMojibake(uBad.Codigo)
           AND uClean.UnidadMedidaId <> uBad.UnidadMedidaId
         WHERE uBad.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
            OR uBad.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';
    END;

    DELETE uBad
      FROM dbo.UnidadMedida uBad
      JOIN dbo.UnidadMedida uClean
        ON uClean.Codigo = dbo.fnLimpiarMojibake(uBad.Codigo)
       AND uClean.UnidadMedidaId <> uBad.UnidadMedidaId
     WHERE uBad.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR uBad.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';

    UPDATE u
       SET u.Codigo = CASE
               WHEN EXISTS (
                   SELECT 1 FROM dbo.UnidadMedida u2
                    WHERE u2.Codigo = dbo.fnLimpiarMojibake(u.Codigo)
                      AND u2.UnidadMedidaId <> u.UnidadMedidaId
               ) THEN u.Codigo
               ELSE dbo.fnLimpiarMojibake(u.Codigo)
           END,
           u.Nombre = dbo.fnLimpiarMojibake(u.Nombre)
      FROM dbo.UnidadMedida u
     WHERE u.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR u.Codigo COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%'
        OR u.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR u.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';
END;
GO

IF OBJECT_ID('dbo.AtributoCatalogo', 'U') IS NOT NULL
BEGIN
    DELETE aBad
      FROM dbo.AtributoCatalogo aBad
      JOIN dbo.AtributoCatalogo aClean
        ON aClean.Nombre = dbo.fnLimpiarMojibake(aBad.Nombre)
       AND aClean.AtributoId <> aBad.AtributoId
     WHERE aBad.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR aBad.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';

    UPDATE a
       SET a.Nombre = CASE
               WHEN EXISTS (
                   SELECT 1 FROM dbo.AtributoCatalogo a2
                    WHERE a2.Nombre = dbo.fnLimpiarMojibake(a.Nombre)
                      AND a2.AtributoId <> a.AtributoId
               ) THEN a.Nombre
               ELSE dbo.fnLimpiarMojibake(a.Nombre)
           END,
           a.Descripcion = dbo.fnLimpiarMojibake(a.Descripcion)
      FROM dbo.AtributoCatalogo a
     WHERE a.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR a.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%'
        OR a.Descripcion COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR a.Descripcion COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';
END;
GO

IF OBJECT_ID('dbo.Marca', 'U') IS NOT NULL
BEGIN
    UPDATE m
       SET m.Nombre = CASE
               WHEN EXISTS (
                   SELECT 1 FROM dbo.Marca m2
                    WHERE m2.Nombre = dbo.fnLimpiarMojibake(m.Nombre)
                      AND m2.MarcaId <> m.MarcaId
               ) THEN m.Nombre
               ELSE dbo.fnLimpiarMojibake(m.Nombre)
           END,
           m.Descripcion = dbo.fnLimpiarMojibake(m.Descripcion)
      FROM dbo.Marca m
     WHERE m.Nombre COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR m.Descripcion COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
        OR m.Descripcion COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(194) + N'[°²³¿¡·]%';
END;
GO

-- Permisos macsa_app
IF DATABASE_PRINCIPAL_ID('macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.fnLimpiarMojibake TO [macsa_app];
    IF OBJECT_ID('dbo.uspActivoActualizar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspActivoActualizar TO [macsa_app];
    IF OBJECT_ID('dbo.uspActivoAlternarEstado', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspActivoAlternarEstado TO [macsa_app];
    IF OBJECT_ID('dbo.uspActivoClonarArbol', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspActivoClonarArbol TO [macsa_app];
    IF OBJECT_ID('dbo.uspActivoCrear', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspActivoCrear TO [macsa_app];
    IF OBJECT_ID('dbo.uspActivoTraspasar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspActivoTraspasar TO [macsa_app];
    IF OBJECT_ID('dbo.uspAtributoCatalogoEliminar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspAtributoCatalogoEliminar TO [macsa_app];
    IF OBJECT_ID('dbo.uspCatalogosObtener', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspCatalogosObtener TO [macsa_app];
    IF OBJECT_ID('dbo.uspDashboardObtenerEstadisticas', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspDashboardObtenerEstadisticas TO [macsa_app];
    IF OBJECT_ID('dbo.uspEmpleadoActualizar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspEmpleadoActualizar TO [macsa_app];
    IF OBJECT_ID('dbo.uspEmpleadoCrear', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspEmpleadoCrear TO [macsa_app];
    IF OBJECT_ID('dbo.uspMarcaEliminar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspMarcaEliminar TO [macsa_app];
    IF OBJECT_ID('dbo.uspOrdenTrabajoActualizarEstado', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspOrdenTrabajoActualizarEstado TO [macsa_app];
    IF OBJECT_ID('dbo.uspOrdenTrabajoCrear', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspOrdenTrabajoCrear TO [macsa_app];
    IF OBJECT_ID('dbo.uspPlanPreventivoCrear', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspPlanPreventivoCrear TO [macsa_app];
    IF OBJECT_ID('dbo.uspPlantillaActivoGuardarDesdeActivo', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspPlantillaActivoGuardarDesdeActivo TO [macsa_app];
    IF OBJECT_ID('dbo.uspPlantillaActivoInstanciar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspPlantillaActivoInstanciar TO [macsa_app];
    IF OBJECT_ID('dbo.uspPlantillaActivoObtenerDetalle', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspPlantillaActivoObtenerDetalle TO [macsa_app];
    IF OBJECT_ID('dbo.uspReporteAveriaVincularOrdenTrabajo', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspReporteAveriaVincularOrdenTrabajo TO [macsa_app];
    IF OBJECT_ID('dbo.uspUnidadMedidaActualizar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspUnidadMedidaActualizar TO [macsa_app];
    IF OBJECT_ID('dbo.uspUnidadMedidaCrear', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspUnidadMedidaCrear TO [macsa_app];
    IF OBJECT_ID('dbo.uspUnidadMedidaEliminar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspUnidadMedidaEliminar TO [macsa_app];
    IF OBJECT_ID('dbo.uspUsuarioActualizar', 'P') IS NOT NULL GRANT EXECUTE ON dbo.uspUsuarioActualizar TO [macsa_app];
END;
GO
GO



PRINT N'>> [8/8] Aplicando RBAC granular y permisos personalizados por usuario (2026-12-03)...';
GO

-- 1. Columna PermisosPersonalizados en dbo.Usuario
IF COL_LENGTH('dbo.Usuario', 'PermisosPersonalizados') IS NULL
BEGIN
    ALTER TABLE dbo.Usuario
        ADD PermisosPersonalizados BIT NOT NULL CONSTRAINT DF_Usuario_PermisosPersonalizados DEFAULT (0);
    PRINT N'  + Columna PermisosPersonalizados agregada a dbo.Usuario.';
END;
GO

-- 2. Catálogo completo de permisos granulares (34 permisos)
DECLARE @Permisos TABLE (CodigoPermiso NVARCHAR(50) NOT NULL PRIMARY KEY);
INSERT INTO @Permisos (CodigoPermiso) VALUES
    (N'dashboard.view'),
    (N'dashboard.export'),
    (N'operation_report.view'),
    (N'operation_report.edit'),
    (N'area.manage'),
    (N'asset.view'),
    (N'asset.create'),
    (N'asset.edit'),
    (N'asset.export'),
    (N'asset.transfer'),
    (N'asset.template_manage'),
    (N'catalog.manage'),
    (N'asset.delete.request'),
    (N'asset.delete.approve'),
    (N'work_order.view'),
    (N'work_order.create'),
    (N'work_order.execute'),
    (N'work_order.pause'),
    (N'work_order.reschedule'),
    (N'work_order.approve'),
    (N'work_order.approve_quality'),
    (N'work_order.reopen'),
    (N'work_order.cancel'),
    (N'work_order.print'),
    (N'preventive.view'),
    (N'preventive.manage'),
    (N'preventive.export'),
    (N'kardex.view'),
    (N'breakdown.report'),
    (N'breakdown.view'),
    (N'breakdown.manage'),
    (N'breakdown.export'),
    (N'employee.view'),
    (N'employee.manage'),
    (N'user.manage'),
    (N'app_update.manage');

INSERT INTO dbo.Permiso (CodigoPermiso)
SELECT p.CodigoPermiso
  FROM @Permisos p
 WHERE NOT EXISTS (
     SELECT 1 FROM dbo.Permiso ex WHERE ex.CodigoPermiso = p.CodigoPermiso
 );
GO

-- 3. Matriz oficial dbo.RolPermiso por defecto
DECLARE @Matriz TABLE (CodigoRol NVARCHAR(20) NOT NULL, CodigoPermiso NVARCHAR(50) NOT NULL);

-- admin: todos los permisos
INSERT INTO @Matriz (CodigoRol, CodigoPermiso)
SELECT N'admin', CodigoPermiso FROM dbo.Permiso;

-- jefe (Jefe de Mantenimiento): sin work_order.approve_quality ni user/app_update por defecto; incluye work_order.approve
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'jefe', N'dashboard.view'),
    (N'jefe', N'dashboard.export'),
    (N'jefe', N'operation_report.view'),
    (N'jefe', N'operation_report.edit'),
    (N'jefe', N'area.manage'),
    (N'jefe', N'asset.view'),
    (N'jefe', N'asset.create'),
    (N'jefe', N'asset.edit'),
    (N'jefe', N'asset.export'),
    (N'jefe', N'asset.transfer'),
    (N'jefe', N'asset.template_manage'),
    (N'jefe', N'catalog.manage'),
    (N'jefe', N'asset.delete.request'),
    (N'jefe', N'work_order.view'),
    (N'jefe', N'work_order.create'),
    (N'jefe', N'work_order.execute'),
    (N'jefe', N'work_order.pause'),
    (N'jefe', N'work_order.reschedule'),
    (N'jefe', N'work_order.approve'),
    (N'jefe', N'work_order.reopen'),
    (N'jefe', N'work_order.cancel'),
    (N'jefe', N'work_order.print'),
    (N'jefe', N'preventive.view'),
    (N'jefe', N'preventive.manage'),
    (N'jefe', N'preventive.export'),
    (N'jefe', N'kardex.view'),
    (N'jefe', N'breakdown.report'),
    (N'jefe', N'breakdown.view'),
    (N'jefe', N'breakdown.manage'),
    (N'jefe', N'breakdown.export'),
    (N'jefe', N'employee.view'),
    (N'jefe', N'employee.manage');

-- calidad (Calidad / Inocuidad): 2da firma de calidad y devolución a ejecución
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'calidad', N'dashboard.view'),
    (N'calidad', N'operation_report.view'),
    (N'calidad', N'asset.view'),
    (N'calidad', N'work_order.view'),
    (N'calidad', N'work_order.approve_quality'),
    (N'calidad', N'work_order.reopen'),
    (N'calidad', N'work_order.print'),
    (N'calidad', N'preventive.view'),
    (N'calidad', N'kardex.view'),
    (N'calidad', N'breakdown.report'),
    (N'calidad', N'breakdown.view');

-- jefe_area (Jefe de Área / Operaciones)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'jefe_area', N'dashboard.view'),
    (N'jefe_area', N'operation_report.view'),
    (N'jefe_area', N'operation_report.edit'),
    (N'jefe_area', N'asset.view'),
    (N'jefe_area', N'work_order.view'),
    (N'jefe_area', N'work_order.print'),
    (N'jefe_area', N'preventive.view'),
    (N'jefe_area', N'breakdown.report'),
    (N'jefe_area', N'breakdown.view');

-- tecnico (Personal de Mantenimiento)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'tecnico', N'asset.view'),
    (N'tecnico', N'work_order.view'),
    (N'tecnico', N'work_order.execute'),
    (N'tecnico', N'work_order.print'),
    (N'tecnico', N'breakdown.report'),
    (N'tecnico', N'breakdown.view');

-- reportador (Supervisor / Reportador)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'reportador', N'breakdown.report'),
    (N'reportador', N'breakdown.view');

-- lector (Gerente - Solo Lectura / Auditoría; aprobaciones son opcionales por usuario)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'lector', N'dashboard.view'),
    (N'lector', N'dashboard.export'),
    (N'lector', N'operation_report.view'),
    (N'lector', N'asset.view'),
    (N'lector', N'asset.export'),
    (N'lector', N'work_order.view'),
    (N'lector', N'work_order.print'),
    (N'lector', N'preventive.view'),
    (N'lector', N'preventive.export'),
    (N'lector', N'kardex.view'),
    (N'lector', N'breakdown.view'),
    (N'lector', N'breakdown.export'),
    (N'lector', N'employee.view');

DELETE rp
  FROM dbo.RolPermiso rp
 WHERE NOT EXISTS (
     SELECT 1 FROM @Matriz m
      WHERE m.CodigoRol = rp.CodigoRol AND m.CodigoPermiso = rp.CodigoPermiso
 );

INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso)
SELECT m.CodigoRol, m.CodigoPermiso
  FROM @Matriz m
 WHERE EXISTS (SELECT 1 FROM dbo.Rol r WHERE r.CodigoRol = m.CodigoRol)
   AND NOT EXISTS (
       SELECT 1 FROM dbo.RolPermiso rp
        WHERE rp.CodigoRol = m.CodigoRol AND rp.CodigoPermiso = m.CodigoPermiso
   );

-- Limpiar cualquier permiso de aprobación asignado indebidamente a roles no autorizados
DELETE up
  FROM dbo.UsuarioPermiso up
  JOIN dbo.Usuario u ON u.UsuarioId = up.UsuarioId
 WHERE up.CodigoPermiso IN (N'work_order.approve', N'asset.delete.approve')
   AND u.CodigoRol NOT IN (N'admin', N'jefe', N'lector');

DELETE up
  FROM dbo.UsuarioPermiso up
  JOIN dbo.Usuario u ON u.UsuarioId = up.UsuarioId
 WHERE up.CodigoPermiso = N'work_order.approve_quality'
   AND u.CodigoRol NOT IN (N'admin', N'calidad', N'lector');

-- Backfill idempotente: para usuarios NO personalizados, asegurar los nuevos permisos granulares de su rol
INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
SELECT u.UsuarioId, rp.CodigoPermiso
  FROM dbo.Usuario u
  JOIN dbo.RolPermiso rp ON rp.CodigoRol = u.CodigoRol
 WHERE u.PermisosPersonalizados = 0
   AND rp.CodigoPermiso IN (
       N'dashboard.export', N'area.manage', N'asset.export', N'asset.template_manage',
       N'catalog.manage', N'work_order.pause', N'work_order.reschedule',
       N'work_order.reopen', N'work_order.cancel',
       N'preventive.export', N'breakdown.export', N'employee.view', N'app_update.manage'
   )
   AND NOT EXISTS (
       SELECT 1 FROM dbo.UsuarioPermiso up
        WHERE up.UsuarioId = u.UsuarioId AND up.CodigoPermiso = rp.CodigoPermiso
   );
GO

-- 4. Actualizar SPs de autenticación y usuarios para soportar PermisosPersonalizados
CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerParaLogin
    @Username NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.PasswordSalt,
           u.PasswordHash,
           u.IteracionesPassword AS PasswordIterations,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.IntentosFallidos AS FailedLoginAttempts,
           u.BloqueadoHasta AS LockedUntil,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
     WHERE u.NombreUsuario = @Username;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerTodos
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.SolicitadoEn AS PasswordResetRequestedAt,
           u.CreadoEn AS CreatedAt,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           e.Puesto AS EmployeePosition,
           e.AreaId AS EmployeeAreaId,
           e.NombreArea AS EmployeeAreaName,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
      LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
     ORDER BY u.NombreUsuario;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerPorId
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.PasswordSalt,
           u.PasswordHash,
           u.IteracionesPassword AS PasswordIterations,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.SolicitadoEn AS PasswordResetRequestedAt,
           u.IntentosFallidos AS FailedLoginAttempts,
           u.BloqueadoHasta AS LockedUntil,
           u.CreadoEn AS CreatedAt,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           e.Puesto AS EmployeePosition,
           e.AreaId AS EmployeeAreaId,
           e.NombreArea AS EmployeeAreaName,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
      LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
     WHERE u.UsuarioId = @UserId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioCrear
    @Username NVARCHAR(50),
    @DisplayName NVARCHAR(100),
    @RoleCode NVARCHAR(20),
    @PasswordSalt NVARCHAR(64),
    @PasswordHash NVARCHAR(128),
    @PasswordIterations INT = 20000,
    @MustChangePassword BIT = 1,
    @HasCustomPermissions BIT = 0,
    @Permissions dbo.TipoListaTexto READONLY,
    @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@Username))))
        BEGIN
            RAISERROR(N'El nombre de usuario ya está en uso.', 16, 1);
        END;

        IF @EmployeeId IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Usuario WHERE EmpleadoId = @EmployeeId)
        BEGIN
            RAISERROR(N'El empleado seleccionado ya cuenta con un usuario asignado en el sistema.', 16, 1);
        END;

        INSERT INTO dbo.Usuario
            (NombreUsuario, NombreCompleto, CodigoRol, PasswordSalt, PasswordHash,
             IteracionesPassword, DebeCambiarPassword, SolicitudReinicioPassword, SolicitadoEn,
             IntentosFallidos, BloqueadoHasta, EmpleadoId, PermisosPersonalizados, CreadoEn, ActualizadoEn)
        VALUES
            (LTRIM(RTRIM(@Username)), LTRIM(RTRIM(@DisplayName)), @RoleCode, @PasswordSalt, @PasswordHash,
             @PasswordIterations, @MustChangePassword, 0, NULL,
             0, NULL, @EmployeeId, @HasCustomPermissions, SYSUTCDATETIME(), SYSUTCDATETIME());

        DECLARE @uid INT = SCOPE_IDENTITY();

        IF @HasCustomPermissions = 1
        BEGIN
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT DISTINCT @uid, p.Valor
              FROM @Permissions p
             WHERE p.Valor IS NOT NULL
               AND LTRIM(RTRIM(p.Valor)) <> N''
               AND EXISTS (SELECT 1 FROM dbo.Permiso cat WHERE cat.CodigoPermiso = p.Valor);
        END
        ELSE
        BEGIN
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT @uid, CodigoPermiso FROM dbo.RolPermiso WHERE CodigoRol = @RoleCode;
        END

        COMMIT TRANSACTION;

        SELECT u.UsuarioId AS UserId,
               u.NombreUsuario AS Username,
               u.NombreCompleto AS DisplayName,
               u.CodigoRol AS RoleCode,
               u.Deshabilitado AS Disabled,
               u.DebeCambiarPassword AS MustChangePassword,
               u.SolicitudReinicioPassword AS PasswordResetRequested,
               u.SolicitadoEn AS PasswordResetRequestedAt,
               u.CreadoEn AS CreatedAt,
               u.EmpleadoId AS EmployeeId,
               u.PermisosPersonalizados AS HasCustomPermissions,
               e.Puesto AS EmployeePosition,
               e.AreaId AS EmployeeAreaId,
               e.NombreArea AS EmployeeAreaName,
               (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
          FROM dbo.Usuario u
          LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
         WHERE u.UsuarioId = @uid;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioActualizar
    @UserId INT,
    @DisplayName NVARCHAR(100) = NULL,
    @NewRoleCode NVARCHAR(20) = NULL,
    @NewSalt NVARCHAR(64) = NULL,
    @NewHash NVARCHAR(128) = NULL,
    @NewIterations INT = NULL,
    @MustChangePassword BIT = NULL,
    @HasCustomPermissions BIT = 0,
    @Permissions dbo.TipoListaTexto READONLY,
    @EmployeeId INT = NULL,
    @Username NVARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
        BEGIN
            RAISERROR(N'El usuario especificado no existe.', 16, 1);
        END;

        DECLARE @NuevoUsuario NVARCHAR(50) = UPPER(LTRIM(RTRIM(ISNULL(@Username, N''))));
        IF NULLIF(@NuevoUsuario, N'') IS NOT NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE UPPER(NombreUsuario) = @NuevoUsuario AND UsuarioId <> @UserId)
            BEGIN
                RAISERROR(N'Ya existe otro usuario con ese nombre de usuario.', 16, 1);
            END;
        END;

        IF @EmployeeId IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Usuario WHERE EmpleadoId = @EmployeeId AND UsuarioId <> @UserId)
        BEGIN
            RAISERROR(N'El empleado seleccionado ya está vinculado a otro usuario.', 16, 1);
        END;

        IF @NewSalt IS NOT NULL
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario          = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto         = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol              = COALESCE(@NewRoleCode, CodigoRol),
                   PasswordSalt           = @NewSalt,
                   PasswordHash           = @NewHash,
                   IteracionesPassword    = COALESCE(@NewIterations, IteracionesPassword, 20000),
                   DebeCambiarPassword    = 1,
                   SolicitudReinicioPassword = 0,
                   SolicitadoEn           = NULL,
                   IntentosFallidos       = 0,
                   BloqueadoHasta         = NULL,
                   EmpleadoId             = COALESCE(@EmployeeId, EmpleadoId),
                   PermisosPersonalizados = CASE WHEN @HasCustomPermissions = 1 THEN 1 WHEN @NewRoleCode IS NOT NULL THEN 0 ELSE PermisosPersonalizados END,
                   ActualizadoEn          = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;

            UPDATE dbo.SolicitudReinicioPassword
               SET Estado = 'resolved'
             WHERE UsuarioId = @UserId AND Estado = 'pending';
        END
        ELSE
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario          = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto         = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol              = COALESCE(@NewRoleCode, CodigoRol),
                   DebeCambiarPassword    = COALESCE(@MustChangePassword, DebeCambiarPassword),
                   EmpleadoId             = COALESCE(@EmployeeId, EmpleadoId),
                   PermisosPersonalizados = CASE WHEN @HasCustomPermissions = 1 THEN 1 WHEN @NewRoleCode IS NOT NULL THEN 0 ELSE PermisosPersonalizados END,
                   ActualizadoEn          = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;
        END

        IF @HasCustomPermissions = 1
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT DISTINCT @UserId, p.Valor
              FROM @Permissions p
             WHERE p.Valor IS NOT NULL
               AND LTRIM(RTRIM(p.Valor)) <> N''
               AND EXISTS (SELECT 1 FROM dbo.Permiso cat WHERE cat.CodigoPermiso = p.Valor);
        END
        ELSE IF @NewRoleCode IS NOT NULL
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT @UserId, CodigoPermiso FROM dbo.RolPermiso WHERE CodigoRol = @NewRoleCode;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspCatalogosObtener
AS
BEGIN
    SET NOCOUNT ON;
    -- 1. Roles
    SELECT CodigoRol, Nombre
      FROM dbo.Rol
     ORDER BY CASE CodigoRol
                WHEN 'admin' THEN 1
                WHEN 'jefe' THEN 2
                WHEN 'calidad' THEN 3
                WHEN 'jefe_area' THEN 4
                WHEN 'tecnico' THEN 5
                WHEN 'reportador' THEN 6
                WHEN 'lector' THEN 7
                ELSE 8 END;

    -- 2. Permisos
    SELECT CodigoPermiso
      FROM dbo.Permiso
     ORDER BY CodigoPermiso ASC;

    -- 3. Matriz Rol-Permiso
    SELECT CodigoRol, CodigoPermiso
      FROM dbo.RolPermiso
     ORDER BY CodigoRol, CodigoPermiso;

    -- 4. Puestos Activos
    SELECT PuestoId, Nombre, EsMantenimiento
      FROM dbo.Puesto
     WHERE Activo = 1
     ORDER BY Nombre ASC;

    -- 5. Unidades de Medida Activas
    SELECT UnidadMedidaId AS id, Codigo AS code, Nombre AS name
      FROM dbo.UnidadMedida
     WHERE Activo = 1
     ORDER BY Codigo ASC;

    -- 6. Atributos de Catálogo Activos
    SELECT a.AtributoId AS id, a.Nombre AS name, a.Descripcion AS description,
           a.UnidadMedidaIdDefecto AS defaultUnitId, u.Codigo AS defaultUnitCode
      FROM dbo.AtributoCatalogo a
      LEFT JOIN dbo.UnidadMedida u ON a.UnidadMedidaIdDefecto = u.UnidadMedidaId
     WHERE a.Activo = 1
     ORDER BY a.Nombre ASC;

    -- 7. Marcas Activas
    SELECT MarcaId AS id, Nombre AS name, Descripcion AS description
      FROM dbo.Marca
     WHERE Activo = 1
     ORDER BY Nombre ASC;
END;
GO

IF DATABASE_PRINCIPAL_ID('macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspUsuarioObtenerParaLogin TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioObtenerTodos TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioObtenerPorId TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioCrear TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioActualizar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspCatalogosObtener TO [macsa_app];
END;
GO
GO

PRINT N'>> ACTUALIZACIÓN CONSOLIDADA 2026-12-03 COMPLETADA CON ÉXITO.';
GO
