-- ============================================================================
-- MACSA CMMS - PARCHE 2026-12-01: DOBLE APROBACION DE ORDENES DE TRABAJO
-- (JEFATURA DE MANTENIMIENTO + CALIDAD / INOCUIDAD)
-- ============================================================================
-- 1. Rol 'calidad' y permiso 'work_order.approve_quality'
-- 2. Columnas en dbo.OrdenTrabajo para aprobacion de Calidad
-- 3. Actualizacion de dbo.uspOrdenTrabajoActualizarEstado:
--    - Soporta @TipoAprobacion ('maintenance' | 'quality')
--    - Mantiene la OT en 'reviewPending' mientras falte una de las 2 firmas
--    - Cierra a 'completed' y resuelve averia vinculada al completarse ambas
--    - Limpia aprobaciones parciales al reabrir ('reviewPending' -> 'inProgress')
-- 4. Actualizacion de uspOrdenTrabajoObtenerTodas y uspOrdenTrabajoObtenerAbiertas
-- ============================================================================

USE [MacsaCMMS];
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
GO

-- 1. CATALOGO DE ROLES Y PERMISOS PARA CALIDAD
IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE CodigoRol = 'calidad')
BEGIN
    INSERT INTO dbo.Rol (CodigoRol, Nombre) VALUES ('calidad', N'Calidad / Inocuidad');
END;

IF NOT EXISTS (SELECT 1 FROM dbo.Permiso WHERE CodigoPermiso = 'work_order.approve_quality')
BEGIN
    INSERT INTO dbo.Permiso (CodigoPermiso) VALUES ('work_order.approve_quality');
END;

-- Permisos por defecto para rol 'calidad'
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

-- Asegurar permiso en 'admin'
IF NOT EXISTS (SELECT 1 FROM dbo.RolPermiso WHERE CodigoRol = 'admin' AND CodigoPermiso = 'work_order.approve_quality')
    INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso) VALUES ('admin', 'work_order.approve_quality');
GO

-- 2. COLUMNAS DE APROBACION DE CALIDAD EN dbo.OrdenTrabajo
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.OrdenTrabajo') AND name = 'AprobadoCalidadPorUsuarioId')
BEGIN
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadPorUsuarioId INT NULL;
END;

IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.OrdenTrabajo') AND name = 'AprobadoCalidadPorNombreUsuario')
BEGIN
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadPorNombreUsuario NVARCHAR(100) NULL;
END;

IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.OrdenTrabajo') AND name = 'AprobadoCalidadEn')
BEGIN
    ALTER TABLE dbo.OrdenTrabajo ADD AprobadoCalidadEn DATETIME2(3) NULL;
END;
GO

-- 3. PROCEDIMIENTO: ACTUALIZAR ESTADO DE ORDEN DE TRABAJO CON DOBLE APROBACION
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

        SELECT @EstadoActual = Estado,
               @FInicio = FechaInicioReal,
               @FUltimaPausa = FechaUltimaPausa,
               @MinPausa = COALESCE(MinutosPausaAcumulados, 0),
               @MantAprobadaEn = AprobadoEn,
               @CalidadAprobadaEn = AprobadoCalidadEn,
               @RepId = ReporteId
          FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
         WHERE OrdenTrabajoId = @WorkOrderId;

        IF @EstadoActual IS NULL
        BEGIN
            RAISERROR(N'La orden de trabajo no existe.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        DECLARE @KardexAccion NVARCHAR(40) = 'WORK_ORDER_STATUS_CHANGED';
        DECLARE @KardexDetalle NVARCHAR(500) = CONCAT(N'Estado de OT ', @WorkOrderId, N' cambiado de ', @EstadoActual, N' a ', @NewStatus, N'.');
        DECLARE @EstadoResultante NVARCHAR(20) = @NewStatus;
        DECLARE @DobleAprobacionCompleta BIT = 0;

        -- Transición: Iniciar o Reanudar ('inProgress')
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
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' iniciada por técnico ', @UserName, N'.');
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
        -- Transición: Reabrir / Devolver desde 'reviewPending' a 'inProgress'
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
        -- Transición: Pausar ('paused')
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
        -- Transición: Enviar a Revisión / Finalizar Técnico ('reviewPending')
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
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' finalizada por técnico ', @UserName, N'. Enviada a doble validación (Horas reales: ', CAST(@HorasFinales AS VARCHAR(10)), N'h).');
        END
        -- Transición: Aprobar Mantenimiento o Calidad ('completed' con doble aprobación)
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

            -- Verificar si ya existen ambas aprobaciones
            IF @MantAprobadaEn IS NOT NULL AND @CalidadAprobadaEn IS NOT NULL
            BEGIN
                SET @EstadoResultante = 'completed';
                SET @DobleAprobacionCompleta = 1;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'completed',
                       EstaCompletada = 1,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                -- Resolver reporte de avería vinculado si aplica
                IF @RepId IS NOT NULL
                BEGIN
                    UPDATE dbo.ReporteAveria
                       SET Estado = 'resolved',
                           ResueltoPorUsuarioId = @UserId,
                           ResueltoPorNombreUsuario = @UserName,
                           ResueltoEn = SYSUTCDATETIME()
                     WHERE ReporteId = @RepId;
                END;

                -- Registrar la firma individual en Kardex y el cierre definitivo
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
        -- Transición: Reprogramar ('rescheduled' o 'unfulfilled')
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
        -- Cualquier otro cambio genérico (ej. 'cancelled')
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

        -- Registrar evento en Bitácora Kardex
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

-- 4. ACTUALIZAR PROCEDIMIENTO: uspOrdenTrabajoObtenerTodas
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
           -- Aliases de compatibilidad directa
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
     WHERE (@StatusFilter IS NULL OR ot.Estado = @StatusFilter)
       AND (@AreaFilter IS NULL OR ot.AreaId = @AreaFilter)
       AND (@PriorityFilter IS NULL OR ot.Prioridad = @PriorityFilter)
     ORDER BY ot.CreadoEn DESC
    OFFSET @Offset ROWS
    FETCH NEXT COALESCE(@Limit, 5000) ROWS ONLY;
END;
GO

-- 5. ACTUALIZAR PROCEDIMIENTO: uspOrdenTrabajoObtenerAbiertas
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
           -- Aliases camelCase
           ot.OrdenTrabajoId AS WorkOrderId,
           ot.CodigoActivo AS AssetCode,
           ot.NombreActivo AS AssetName,
           ot.Descripcion AS Description,
           ot.Estado AS Status,
           ot.Prioridad AS Priority
      FROM dbo.OrdenTrabajo ot
      LEFT JOIN dbo.ReporteAveria ra ON ot.ReporteId = ra.ReporteId
     WHERE ot.Estado IN ('pending', 'inProgress', 'paused', 'reviewPending')
     ORDER BY CASE ot.Prioridad WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
              ot.CreadoEn ASC;
END;
GO
