/* ============================================================================
   MACSA CMMS - PARCHE 2026-12-02:
   1. Normalización 3FN de asignaciones de personal a OTs (dbo.OrdenTrabajoPersonal)
      con TVP dbo.TipoListaEnteros, índices de cobertura y backfill histórico.
   2. Soporte normalizado de trabajos ejecutados por personal externo / contratistas
      (dbo.OrdenTrabajo.EsPersonalExterno BIT), manteniendo creación y doble firma.
   3. Fecha de ingreso opcional en dbo.Empleado para seguimiento de antigüedad.
   4. Nuevo SP dbo.uspDashboardProductividadPersonal (trabajos realizados, horas
      reales, tiempos en curso en vivo, promedio por OT, pausas y antigüedad).
   5. Actualización de uspDashboardObtenerEstadisticas (interno vs externo) y SPs de OTs.
   ============================================================================ */

USE [MacsaCMMS];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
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
