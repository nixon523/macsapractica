-- ============================================================================
-- PARCHE 2026-12-21: Devolución de Reportes de Avería para Edición y Reenvío
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================

USE [MacsaCMMS];
GO

SET NOCOUNT ON;
GO

PRINT N'>> [1/4] Agregando columnas de devolución y actualización de CK_RA_Estado en dbo.ReporteAveria...';

IF COL_LENGTH(N'dbo.ReporteAveria', N'MotivoDevolucion') IS NULL
    ALTER TABLE dbo.ReporteAveria ADD MotivoDevolucion NVARCHAR(500) NULL;

IF COL_LENGTH(N'dbo.ReporteAveria', N'DevueltoPorUsuarioId') IS NULL
    ALTER TABLE dbo.ReporteAveria ADD DevueltoPorUsuarioId INT NULL;

IF COL_LENGTH(N'dbo.ReporteAveria', N'DevueltoPorNombreUsuario') IS NULL
    ALTER TABLE dbo.ReporteAveria ADD DevueltoPorNombreUsuario NVARCHAR(100) NULL;

IF COL_LENGTH(N'dbo.ReporteAveria', N'DevueltoEn') IS NULL
    ALTER TABLE dbo.ReporteAveria ADD DevueltoEn DATETIME2(3) NULL;

IF COL_LENGTH(N'dbo.ReporteAveria', N'EditadoEn') IS NULL
    ALTER TABLE dbo.ReporteAveria ADD EditadoEn DATETIME2(3) NULL;
GO

IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_RA_Estado' AND parent_object_id = OBJECT_ID(N'dbo.ReporteAveria'))
    ALTER TABLE dbo.ReporteAveria DROP CONSTRAINT CK_RA_Estado;
GO

ALTER TABLE dbo.ReporteAveria
    ADD CONSTRAINT CK_RA_Estado CHECK (Estado IN ('reported','returned','inWorkOrder','resolved','rejected','pending','inProgress'));
GO

PRINT N'>> [2/4] Actualizando SPs de consulta y creación de ReporteAveria...';
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaCrear
    @AssetCode NVARCHAR(60),
    @AssetName NVARCHAR(200),
    @AreaId NVARCHAR(15),
    @Description NVARCHAR(MAX),
    @Severity NVARCHAR(10),
    @ReporterUserId INT = NULL,
    @ReporterUserName NVARCHAR(100) = N'',
    @ImageData NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.Activo WHERE CodigoActivo = @AssetCode)
            RAISERROR(N'El activo no existe.', 16, 1);

        DECLARE @ReporteExistenteId BIGINT;
        SELECT TOP 1 @ReporteExistenteId = ReporteId
          FROM dbo.ReporteAveria WITH (UPDLOCK, HOLDLOCK)
         WHERE CodigoActivo = @AssetCode
           AND Estado IN (N'reported', N'returned', N'inWorkOrder');

        IF @ReporteExistenteId IS NOT NULL
        BEGIN
            DECLARE @MsgError NVARCHAR(250) = CONCAT(N'El activo ', @AssetCode, N' ya cuenta con un reporte de avería abierto o devuelto (#', @ReporteExistenteId, N').');
            RAISERROR(@MsgError, 16, 1);
        END;

        INSERT INTO dbo.ReporteAveria (
            CodigoActivo, NombreActivo, AreaId, Descripcion, Severidad,
            ReportadoPorUsuarioId, ReportadoPorNombreUsuario, ImagenUrl
        )
        VALUES (
            @AssetCode, @AssetName, @AreaId, @Description, @Severity,
            @ReporterUserId, @ReporterUserName, @ImageData
        );
        DECLARE @rid BIGINT = SCOPE_IDENTITY();

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@ReporterUserId, @ReporterUserName, 'BREAKDOWN_REPORTED', 'BREAKDOWNS', @AssetCode,
                CONCAT(N'Reporte ', @rid, N': avería en ', @AssetCode, N' (', @AssetName, N'). Severidad: ', @Severity,
                       CASE WHEN @ImageData IS NOT NULL AND LEN(@ImageData) > 0 THEN N' [Con evidencia fotográfica]' ELSE N'' END));

        COMMIT TRANSACTION;
        SELECT @rid AS NewReportId, @rid AS ReporteId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaObtenerTodos
    @StatusFilter NVARCHAR(15) = NULL,
    @StartDate DATETIME2(3) = NULL,
    @EndDate DATETIME2(3) = NULL,
    @Limit INT = NULL,
    @Offset INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ReporteId,
           CodigoActivo AS AssetCode,
           NombreActivo AS AssetName,
           AreaId,
           Descripcion AS Description,
           Severidad AS Severity,
           ReportadoPorUsuarioId AS ReportedByUserId,
           ReportadoPorNombreUsuario AS ReportedByUserName,
           ReportadoEn AS ReportedAt,
           Estado AS Status,
           OrdenTrabajoId AS WorkOrderId,
           ResueltoPorUsuarioId AS ResolvedByUserId,
           ResueltoPorNombreUsuario AS ResolvedByUserName,
           ResueltoEn AS ResolvedAt,
           MotivoRechazo AS RejectionReason,
           RechazadoPorUsuarioId AS RejectedByUserId,
           RechazadoPorNombreUsuario AS RejectedByUserName,
           RechazadoEn AS RejectedAt,
           MotivoDevolucion AS ReturnReason,
           DevueltoPorUsuarioId AS ReturnedByUserId,
           DevueltoPorNombreUsuario AS ReturnedByUserName,
           DevueltoEn AS ReturnedAt,
           EditadoEn AS EditedAt,
           ImagenUrl AS ImageData
      FROM dbo.ReporteAveria
     WHERE (@StatusFilter IS NULL OR Estado = @StatusFilter)
       AND (@StartDate IS NULL OR ReportadoEn >= @StartDate)
       AND (@EndDate   IS NULL OR ReportadoEn <= @EndDate)
     ORDER BY ReportadoEn DESC
     OFFSET ISNULL(@Offset, 0) ROWS
     FETCH NEXT CASE WHEN @Limit IS NULL OR @Limit <= 0 THEN 2147483647 ELSE @Limit END ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaObtenerPorUsuario
    @ReporterUserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ReporteId, CodigoActivo AS AssetCode, NombreActivo AS AssetName, AreaId,
           Descripcion AS Description, Severidad AS Severity,
           ReportadoPorUsuarioId AS ReportedByUserId, ReportadoPorNombreUsuario AS ReportedByUserName,
           ReportadoEn AS ReportedAt, Estado AS Status, OrdenTrabajoId AS WorkOrderId,
           ResueltoPorUsuarioId AS ResolvedByUserId, ResueltoPorNombreUsuario AS ResolvedByUserName,
           ResueltoEn AS ResolvedAt, MotivoRechazo AS RejectionReason,
           RechazadoPorUsuarioId AS RejectedByUserId, RechazadoPorNombreUsuario AS RejectedByUserName,
           RechazadoEn AS RejectedAt,
           MotivoDevolucion AS ReturnReason,
           DevueltoPorUsuarioId AS ReturnedByUserId,
           DevueltoPorNombreUsuario AS ReturnedByUserName,
           DevueltoEn AS ReturnedAt,
           EditadoEn AS EditedAt,
           ImagenUrl AS ImageData
      FROM dbo.ReporteAveria
     WHERE ReportadoPorUsuarioId = @ReporterUserId
     ORDER BY ReportadoEn DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaObtenerAbiertos
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ReporteId, CodigoActivo AS AssetCode, NombreActivo AS AssetName, AreaId,
           Descripcion AS Description, Severidad AS Severity,
           ReportadoPorUsuarioId AS ReportedByUserId, ReportadoPorNombreUsuario AS ReportedByUserName,
           ReportadoEn AS ReportedAt, Estado AS Status, OrdenTrabajoId AS WorkOrderId,
           ResueltoPorUsuarioId AS ResolvedByUserId, ResueltoPorNombreUsuario AS ResolvedByUserName,
           ResueltoEn AS ResolvedAt, MotivoRechazo AS RejectionReason,
           RechazadoPorUsuarioId AS RejectedByUserId, RechazadoPorNombreUsuario AS RejectedByUserName,
           RechazadoEn AS RejectedAt,
           MotivoDevolucion AS ReturnReason,
           DevueltoPorUsuarioId AS ReturnedByUserId,
           DevueltoPorNombreUsuario AS ReturnedByUserName,
           DevueltoEn AS ReturnedAt,
           EditadoEn AS EditedAt,
           ImagenUrl AS ImageData
      FROM dbo.ReporteAveria
     WHERE Estado IN ('reported', 'inWorkOrder', 'pending', 'inProgress')
     ORDER BY CASE Severidad WHEN 'critical' THEN 1 WHEN 'high' THEN 2 WHEN 'medium' THEN 3 ELSE 4 END,
              ReportadoEn ASC;
END;
GO

PRINT N'>> [3/4] Creando uspReporteAveriaDevolver y uspReporteAveriaActualizarYReenviar...';
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaDevolver
    @ReportId           BIGINT,
    @Reason             NVARCHAR(500),
    @ReturnedByUserId   INT = NULL,
    @ReturnedByUserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CleanReason NVARCHAR(500) = NULLIF(LTRIM(RTRIM(@Reason)), N'');
        IF @CleanReason IS NULL
            RAISERROR(N'La observación para devolver el reporte es obligatoria.', 16, 1);

        DECLARE @CurrentStatus NVARCHAR(15), @AssetCode NVARCHAR(60);
        SELECT @CurrentStatus = Estado, @AssetCode = CodigoActivo
          FROM dbo.ReporteAveria WITH (UPDLOCK, HOLDLOCK)
         WHERE ReporteId = @ReportId;

        IF @CurrentStatus IS NULL
            RAISERROR(N'El reporte de avería no existe.', 16, 1);

        IF @CurrentStatus <> N'reported'
            RAISERROR(N'Solo se pueden regresar reportes que estén en estado pendiente (Reportada).', 16, 1);

        UPDATE dbo.ReporteAveria
           SET Estado = N'returned',
               MotivoDevolucion = @CleanReason,
               DevueltoPorUsuarioId = @ReturnedByUserId,
               DevueltoPorNombreUsuario = @ReturnedByUserName,
               DevueltoEn = SYSUTCDATETIME()
         WHERE ReporteId = @ReportId;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@ReturnedByUserId, @ReturnedByUserName, 'BREAKDOWN_RETURNED', 'BREAKDOWNS', @AssetCode,
                CONCAT(N'Reporte ', @ReportId, N' devuelto al reportador para corrección. Observación: ', @CleanReason));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspReporteAveriaActualizarYReenviar
    @ReportId       BIGINT,
    @AssetCode      NVARCHAR(60),
    @AssetName      NVARCHAR(200),
    @AreaId         NVARCHAR(15),
    @Description    NVARCHAR(MAX),
    @Severity       NVARCHAR(10),
    @ImageData      NVARCHAR(MAX) = NULL,
    @ClearImage     BIT = 0,
    @EditorUserId   INT = NULL,
    @EditorUserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CurrentStatus NVARCHAR(15), @ReporterId INT, @OldAssetCode NVARCHAR(60);
        SELECT @CurrentStatus = Estado,
               @ReporterId = ReportadoPorUsuarioId,
               @OldAssetCode = CodigoActivo
          FROM dbo.ReporteAveria WITH (UPDLOCK, HOLDLOCK)
         WHERE ReporteId = @ReportId;

        IF @CurrentStatus IS NULL
            RAISERROR(N'El reporte de avería no existe.', 16, 1);

        IF @CurrentStatus <> N'returned'
            RAISERROR(N'Solo se pueden editar reportes que hayan sido devueltos por mantenimiento.', 16, 1);

        IF @ReporterId IS NOT NULL AND @EditorUserId IS NOT NULL AND @ReporterId <> @EditorUserId
            RAISERROR(N'Solo el usuario que creó el reporte puede editarlo y reenviarlo.', 16, 1);

        IF NOT EXISTS (SELECT 1 FROM dbo.Activo WHERE CodigoActivo = @AssetCode AND Estado NOT IN ('deleted', 'transferredDeactivated'))
            RAISERROR(N'El activo seleccionado no existe o no está disponible.', 16, 1);

        DECLARE @OtroReporteId BIGINT;
        SELECT TOP 1 @OtroReporteId = ReporteId
          FROM dbo.ReporteAveria WITH (UPDLOCK, HOLDLOCK)
         WHERE CodigoActivo = @AssetCode
           AND ReporteId <> @ReportId
           AND Estado IN (N'reported', N'returned', N'inWorkOrder');

        IF @OtroReporteId IS NOT NULL
        BEGIN
            DECLARE @MsgDup NVARCHAR(250) = CONCAT(N'El activo ', @AssetCode, N' ya cuenta con otro reporte de avería abierto (#', @OtroReporteId, N').');
            RAISERROR(@MsgDup, 16, 1);
        END;

        UPDATE dbo.ReporteAveria
           SET CodigoActivo = @AssetCode,
               NombreActivo = @AssetName,
               AreaId       = @AreaId,
               Descripcion  = @Description,
               Severidad    = @Severity,
               ImagenUrl    = CASE
                                  WHEN @ClearImage = 1 THEN NULL
                                  ELSE COALESCE(@ImageData, ImagenUrl)
                              END,
               Estado       = N'reported',
               EditadoEn    = SYSUTCDATETIME()
         WHERE ReporteId = @ReportId;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@EditorUserId, @EditorUserName, 'BREAKDOWN_RESUBMITTED', 'BREAKDOWNS', @AssetCode,
                CONCAT(N'Reporte ', @ReportId, N' corregido y reenviado',
                       CASE WHEN @OldAssetCode <> @AssetCode THEN CONCAT(N' (activo cambiado de ', @OldAssetCode, N' a ', @AssetCode, N')') ELSE N'' END,
                       N'. Severidad: ', @Severity, N'.'));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'>> [4/4] Permisos EXECUTE para [macsa_app]...';
IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspReporteAveriaCrear TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteAveriaObtenerTodos TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteAveriaObtenerPorUsuario TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteAveriaObtenerAbiertos TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteAveriaDevolver TO [macsa_app];
    GRANT EXECUTE ON dbo.uspReporteAveriaActualizarYReenviar TO [macsa_app];
END;
GO

PRINT N'>> PARCHE 2026-12-21 APLICADO CON ÉXITO.';
GO
