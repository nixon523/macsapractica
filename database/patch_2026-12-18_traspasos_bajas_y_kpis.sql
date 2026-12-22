-- ============================================================================
-- PARCHE 2026-12-18: Replanteamiento de Traspasos, Bajas de Transferidos y
--                    Vistas Limpias por Área (CMMS Grupo Macsa)
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================

USE [MacsaCMMS];
GO

SET NOCOUNT ON;
GO

PRINT N'>> [1/5] Creando tabla dbo.HistorialTraspasoActivo (si no existe)...';

IF OBJECT_ID(N'dbo.HistorialTraspasoActivo', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.HistorialTraspasoActivo (
        HistorialTraspasoId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HistorialTraspasoActivo PRIMARY KEY,
        CodigoRaizOriginal  NVARCHAR(60)  NOT NULL,
        CodigoOrigen        NVARCHAR(60)  NOT NULL,
        AreaOrigen          NVARCHAR(15)  NOT NULL,
        CodigoDestino       NVARCHAR(60)  NOT NULL,
        AreaDestino         NVARCHAR(15)  NOT NULL,
        PlanesTrasladados   INT           NOT NULL CONSTRAINT DF_HTA_Planes DEFAULT (0),
        UsuarioId           INT           NULL,
        NombreUsuario       NVARCHAR(100) NULL,
        TraspasadoEn        DATETIME2(3)  NOT NULL CONSTRAINT DF_HTA_TraspasadoEn DEFAULT (SYSUTCDATETIME())
    );

    CREATE NONCLUSTERED INDEX IX_HTA_Origen ON dbo.HistorialTraspasoActivo(CodigoOrigen);
    CREATE NONCLUSTERED INDEX IX_HTA_Destino ON dbo.HistorialTraspasoActivo(CodigoDestino);
    CREATE NONCLUSTERED INDEX IX_HTA_RaizOriginal ON dbo.HistorialTraspasoActivo(CodigoRaizOriginal);
    PRINT N'  [OK] Tabla dbo.HistorialTraspasoActivo creada.';
END
ELSE
BEGIN
    PRINT N'  [OK] Tabla dbo.HistorialTraspasoActivo ya existe.';
END;
GO

PRINT N'>> [2/5] Actualizando SPs de consulta de activos (excluir transferidos por defecto)...';
GO

CREATE OR ALTER PROCEDURE dbo.uspActivoObtenerRaicesPorArea
    @AreaId NVARCHAR(15)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CodigoActivo, CodigoActivo AS AssetCode, CodigoActivo AS assetCode,
           Nombre, Nombre AS Name, Nombre AS name,
           Marca, Marca AS Brand, Marca AS brand,
           Modelo, Modelo AS Model, Modelo AS model,
           AreaId, AreaId AS areaId,
           EstacionId, EstacionId AS StationId, EstacionId AS stationId,
           CodigoActivoPadre, CodigoActivoPadre AS ParentAssetCode, CodigoActivoPadre AS parentAssetCode, CodigoActivoPadre AS parentAssetId,
           Nivel, Nivel AS [Level], Nivel AS [level],
           RutaAncestros, RutaAncestros AS AncestorsPath, RutaAncestros AS ancestorsPath,
           Estado, Estado AS [Status], Estado AS [status],
           TraspasadoACodigo, TraspasadoACodigo AS TransferredToId, TraspasadoACodigo AS transferredToId,
           Serie, Serie AS [Serial], Serie AS [serial],
           AtributosDinamicos, AtributosDinamicos AS DynamicAttributes, AtributosDinamicos AS dynamicAttributes,
           DatosImagen, DatosImagen AS ImageData, DatosImagen AS imageData,
           Observaciones, Observaciones AS observations,
           ContadorHijos, ContadorHijos AS ChildCounter,
           CreadoEn, CreadoEn AS CreatedAt,
           ActualizadoEn, ActualizadoEn AS UpdatedAt,
           EsEquipoProceso
      FROM dbo.Activo
     WHERE AreaId = @AreaId
       AND CodigoActivoPadre IS NULL
       AND Estado NOT IN ('deleted', 'transferredDeactivated')
     ORDER BY Nombre ASC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspActivoObtenerHijos
    @ParentAssetCode NVARCHAR(60) = NULL,
    @ParentCode      NVARCHAR(60) = NULL,
    @AreaId          NVARCHAR(15) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @TargetParent NVARCHAR(60) = COALESCE(@ParentAssetCode, @ParentCode);
    SELECT CodigoActivo, CodigoActivo AS AssetCode, CodigoActivo AS assetCode,
           Nombre, Nombre AS Name, Nombre AS name,
           Marca, Marca AS Brand, Marca AS brand,
           Modelo, Modelo AS Model, Modelo AS model,
           AreaId, AreaId AS areaId,
           EstacionId, EstacionId AS StationId, EstacionId AS stationId,
           CodigoActivoPadre, CodigoActivoPadre AS ParentAssetCode, CodigoActivoPadre AS parentAssetCode, CodigoActivoPadre AS parentAssetId,
           Nivel, Nivel AS [Level], Nivel AS [level],
           RutaAncestros, RutaAncestros AS AncestorsPath, RutaAncestros AS ancestorsPath,
           Estado, Estado AS [Status], Estado AS [status],
           TraspasadoACodigo, TraspasadoACodigo AS TransferredToId, TraspasadoACodigo AS transferredToId,
           Serie, Serie AS [Serial], Serie AS [serial],
           AtributosDinamicos, AtributosDinamicos AS DynamicAttributes, AtributosDinamicos AS dynamicAttributes,
           DatosImagen, DatosImagen AS ImageData, DatosImagen AS imageData,
           Observaciones, Observaciones AS observations,
           ContadorHijos, ContadorHijos AS ChildCounter,
           CreadoEn, CreadoEn AS CreatedAt,
           ActualizadoEn, ActualizadoEn AS UpdatedAt,
           EsEquipoProceso
      FROM dbo.Activo
     WHERE (@AreaId IS NULL OR AreaId = @AreaId)
       AND (
           (@TargetParent IS NULL AND CodigoActivoPadre IS NULL AND Estado NOT IN ('deleted', 'transferredDeactivated'))
           OR (@TargetParent IS NOT NULL AND CodigoActivoPadre = @TargetParent AND Estado <> 'deleted')
       )
     ORDER BY Nombre ASC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspActivoBuscar
    @Query  NVARCHAR(200) = N'',
    @AreaId NVARCHAR(15)  = NULL,
    @Level  NVARCHAR(20)  = NULL,
    @Status NVARCHAR(25)  = NULL,
    @Limit  INT           = NULL,
    @Offset INT           = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CleanQuery NVARCHAR(200) = LTRIM(RTRIM(ISNULL(@Query, N'')));

    SELECT a.CodigoActivo, a.CodigoActivo AS AssetCode, a.CodigoActivo AS assetCode,
           a.Nombre, a.Nombre AS Name, a.Nombre AS name,
           a.Marca, a.Marca AS Brand, a.Marca AS brand,
           a.Modelo, a.Modelo AS Model, a.Modelo AS model,
           a.AreaId, a.AreaId AS areaId,
           a.EstacionId, a.EstacionId AS StationId, a.EstacionId AS stationId,
           a.CodigoActivoPadre, a.CodigoActivoPadre AS ParentAssetCode, a.CodigoActivoPadre AS parentAssetCode, a.CodigoActivoPadre AS parentAssetId,
           a.Nivel, a.Nivel AS [Level], a.Nivel AS [level],
           a.RutaAncestros, a.RutaAncestros AS AncestorsPath, a.RutaAncestros AS ancestorsPath,
           a.Estado, a.Estado AS [Status], a.Estado AS [status],
           a.TraspasadoACodigo, a.TraspasadoACodigo AS TransferredToId, a.TraspasadoACodigo AS transferredToId,
           a.Serie, a.Serie AS [Serial], a.Serie AS [serial],
           a.AtributosDinamicos, a.AtributosDinamicos AS DynamicAttributes, a.AtributosDinamicos AS dynamicAttributes,
           a.DatosImagen, a.DatosImagen AS ImageData, a.DatosImagen AS imageData,
           a.Observaciones, a.Observaciones AS observations,
           a.ContadorHijos, a.ContadorHijos AS ChildCounter,
           a.CreadoEn, a.CreadoEn AS CreatedAt,
           a.ActualizadoEn, a.ActualizadoEn AS UpdatedAt,
           a.EsEquipoProceso
      FROM dbo.Activo a
     CROSS APPLY (SELECT COUNT(*) AS TokenCount FROM STRING_SPLIT(@CleanQuery, ' ') WHERE LTRIM(RTRIM(value)) <> '') cnt
     WHERE (@AreaId IS NULL OR a.AreaId = @AreaId)
       AND (@Level IS NULL OR a.Nivel = @Level)
       AND a.Estado <> 'deleted'
       AND (
           (@Status IS NULL AND a.Estado <> 'transferredDeactivated')
           OR (@Status IS NOT NULL AND a.Estado = @Status)
       )
       AND (cnt.TokenCount = 0 OR
            (SELECT COUNT(*) FROM STRING_SPLIT(@CleanQuery, ' ') t
              WHERE LTRIM(RTRIM(t.value)) <> '' AND a.TextoBusqueda LIKE '%' + LTRIM(RTRIM(t.value)) + '%') = cnt.TokenCount)
     ORDER BY a.Nombre ASC
     OFFSET ISNULL(@Offset, 0) ROWS
     FETCH NEXT CASE WHEN @Limit IS NULL OR @Limit <= 0 THEN 2147483647 ELSE @Limit END ROWS ONLY;
END;
GO

PRINT N'>> [3/5] Actualizando dbo.uspActivoTraspasar (código nuevo siempre, cadena actualizada y traslado de PlanPreventivo)...';
GO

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

        DECLARE @TargetAreaName NVARCHAR(200);
        SELECT @TargetAreaName = Nombre FROM dbo.Area WHERE AreaId = @TargetAreaId;
        IF @TargetAreaName IS NULL
            RAISERROR(N'El área destino especificada no existe.', 16, 1);

        -- Validar que no existan OTs abiertas en el activo ni en sus descendientes
        DECLARE @OTAbiertaId NVARCHAR(20);
        SELECT TOP 1 @OTAbiertaId = ot.OrdenTrabajoId
          FROM dbo.OrdenTrabajo ot WITH (UPDLOCK, HOLDLOCK)
          JOIN dbo.Activo a WITH (NOLOCK) ON ot.CodigoActivo = a.CodigoActivo
         WHERE a.AreaId = @srcArea
           AND (
               a.CodigoActivo = @SourceAssetCode
               OR a.CodigoActivoPadre = @SourceAssetCode
               OR CHARINDEX(CONCAT(N',', @SourceAssetCode, N','), CONCAT(N',', REPLACE(ISNULL(a.RutaAncestros, N''), N'/', N','), N',')) > 0
           )
           AND ot.Estado IN (N'pending', N'inProgress', N'in_progress', N'paused', N'reviewPending', N'rescheduled');

        IF @OTAbiertaId IS NOT NULL
        BEGIN
            DECLARE @MsgTraspaso NVARCHAR(250) = CONCAT(N'No se puede transferir el activo: cuenta con la orden de trabajo abierta (', @OTAbiertaId, N'). Debe concluirse o cancelarse antes del traspaso.');
            RAISERROR(@MsgTraspaso, 16, 1);
        END;

        -- Construir subárbol completo desde el origen (siempre genera código nuevo en destino)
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
            EsEquipoProceso BIT,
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
                a.AtributosDinamicos, a.DatosImagen, a.Observaciones, a.EsEquipoProceso,
                0 AS Depth,
                1 AS ChildOrder
            FROM dbo.Activo a WITH (UPDLOCK, HOLDLOCK)
            WHERE a.CodigoActivo = @SourceAssetCode

            UNION ALL

            SELECT
                c.CodigoActivo, c.Nombre, c.Marca, c.Modelo, c.EstacionId,
                c.CodigoActivoPadre, c.Nivel, c.RutaAncestros, c.Serie,
                c.AtributosDinamicos, c.DatosImagen, c.Observaciones, c.EsEquipoProceso,
                p.Depth + 1 AS Depth,
                CAST(ROW_NUMBER() OVER (PARTITION BY c.CodigoActivoPadre ORDER BY c.CodigoActivo) AS INT) AS ChildOrder
            FROM dbo.Activo c WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN SubTree p ON c.CodigoActivoPadre = p.CodigoActivo
            WHERE c.Estado <> 'deleted'
        )
        INSERT INTO #ArbolOrigen (
            OldCode, Nombre, Marca, Modelo, EstacionId, OldParentCode, Nivel,
            RutaAncestros, Serie, Atributos, DatosImagen, Observaciones, EsEquipoProceso, Depth, ChildOrder
        )
        SELECT
            CodigoActivo, Nombre, Marca, Modelo, EstacionId, CodigoActivoPadre, Nivel,
            RutaAncestros, Serie, AtributosDinamicos, DatosImagen, Observaciones, EsEquipoProceso, Depth, ChildOrder
        FROM SubTree;

        IF EXISTS (
            SELECT 1 FROM dbo.CandadoBaja cb
            INNER JOIN #ArbolOrigen o ON o.OldCode = cb.CodigoActivo
            WHERE cb.EstadoCandado = 'pending'
        )
        BEGIN
            RAISERROR(N'El activo o alguno de sus componentes tiene una solicitud de baja pendiente.', 16, 1);
        END;

        -- Reclamar nuevo consecutivo en el área destino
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
                   child.NewRuta = CASE WHEN parent.NewRuta = '' THEN parent.NewCode ELSE CONCAT(parent.NewRuta, '/', parent.NewCode) END
              FROM #ArbolOrigen child
              INNER JOIN #ArbolOrigen parent ON child.OldParentCode = parent.OldCode
             WHERE child.Depth = @currentDepth;

            SET @currentDepth += 1;
        END;

        -- Insertar nuevo subárbol activo en el área destino
        DECLARE @d INT = 0;
        WHILE @d <= 3
        BEGIN
            INSERT INTO dbo.Activo (
                CodigoActivo, Nombre, Marca, Modelo, AreaId, EstacionId,
                CodigoActivoPadre, Nivel, RutaAncestros, Estado, Serie,
                AtributosDinamicos, DatosImagen, Observaciones, EsEquipoProceso, ContadorHijos, CreadoEn
            )
            SELECT
                o.NewCode, o.Nombre, o.Marca, o.Modelo, @TargetAreaId, o.EstacionId,
                o.NewParentCode, o.Nivel, o.NewRuta, 'active', o.Serie,
                o.Atributos, o.DatosImagen, o.Observaciones, ISNULL(o.EsEquipoProceso, 0),
                (SELECT COUNT(*) FROM #ArbolOrigen c WHERE c.OldParentCode = o.OldCode),
                SYSUTCDATETIME()
            FROM #ArbolOrigen o
            WHERE o.Depth = @d;

            SET @d += 1;
        END;

        -- Marcar origen como transferido/desactivado y liberar Serie para que no colisione
        UPDATE a
           SET a.Estado = 'transferredDeactivated',
               a.TraspasadoACodigo = o.NewCode,
               a.Serie = NULL,
               a.ActualizadoEn = SYSUTCDATETIME()
          FROM dbo.Activo a
          INNER JOIN #ArbolOrigen o ON a.CodigoActivo = o.OldCode;

        -- Actualizar toda la cadena de históricos previos que apuntaban al código origen
        -- para que siempre apunten al código vigente actual (@NewRootCode / o.NewCode)
        UPDATE prev
           SET prev.TraspasadoACodigo = o.NewCode,
               prev.ActualizadoEn = SYSUTCDATETIME()
          FROM dbo.Activo prev
          INNER JOIN #ArbolOrigen o ON prev.TraspasadoACodigo = o.OldCode
         WHERE prev.Estado = 'transferredDeactivated';

        -- Cerrar historial de estado anterior y abrir nuevo en destino
        UPDATE hea
           SET FinalizadoEn = SYSUTCDATETIME()
          FROM dbo.HistorialEstadoActivo hea
          INNER JOIN #ArbolOrigen o ON hea.CodigoActivo = o.OldCode
         WHERE hea.FinalizadoEn IS NULL;

        DECLARE @UNameAudit NVARCHAR(100) = COALESCE(NULLIF(LTRIM(RTRIM(@UserName)), N''), N'SISTEMA');
        IF @UserId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
            SET @UserId = NULL;

        INSERT INTO dbo.HistorialEstadoActivo (CodigoActivo, Estado, IniciadoEn, AreaId, Motivo, UsuarioId, NombreUsuario)
        SELECT
            o.NewCode, 'active', SYSUTCDATETIME(), @TargetAreaId,
            CONCAT(N'Traspaso de subárbol desde área ', @srcArea, N' (código anterior: ', o.OldCode, N')'),
            @UserId, @UNameAudit
        FROM #ArbolOrigen o;

        -- Trasladar PlanPreventivo y sus actividades hijas al nuevo código y área destino
        DECLARE @PlanesTrasladados TABLE (PlanId NVARCHAR(20) COLLATE DATABASE_DEFAULT PRIMARY KEY);

        UPDATE pp
           SET pp.CodigoActivo = @NewRootCode,
               pp.AreaId = @TargetAreaId,
               pp.NombreArea = @TargetAreaName,
               pp.Notas = ISNULL(pp.Notas, N'') + CONCAT(
                   CASE WHEN NULLIF(LTRIM(RTRIM(ISNULL(pp.Notas, N''))), N'') IS NULL THEN N'' ELSE CONCAT(CHAR(13), CHAR(10)) END,
                   N'[Sistema]: Plan trasladado automáticamente desde ', @srcArea, N' (', @SourceAssetCode, N') a ', @TargetAreaId, N' (', @NewRootCode, N').'
               )
        OUTPUT inserted.PlanId INTO @PlanesTrasladados(PlanId)
          FROM dbo.PlanPreventivo pp
         WHERE pp.CodigoActivo = @SourceAssetCode
           AND pp.Estado IN ('active', 'paused');

        DECLARE @CountPlanes INT = (SELECT COUNT(*) FROM @PlanesTrasladados);

        IF @CountPlanes > 0
        BEGIN
            UPDATE ppa
               SET ppa.CodigoActivoHijo = o.NewCode
              FROM dbo.PlanPreventivoActividad ppa
              INNER JOIN @PlanesTrasladados pt ON ppa.PlanId = pt.PlanId
              INNER JOIN #ArbolOrigen o ON ppa.CodigoActivoHijo = o.OldCode;
        END;

        -- Determinar código raíz original de la cadena de traspasos
        DECLARE @RootOriginal NVARCHAR(60);
        SELECT TOP 1 @RootOriginal = CodigoRaizOriginal
          FROM dbo.HistorialTraspasoActivo
         WHERE CodigoDestino = @SourceAssetCode
         ORDER BY TraspasadoEn ASC;

        IF @RootOriginal IS NULL
            SET @RootOriginal = @SourceAssetCode;

        INSERT INTO dbo.HistorialTraspasoActivo
            (CodigoRaizOriginal, CodigoOrigen, AreaOrigen, CodigoDestino, AreaDestino, PlanesTrasladados, UsuarioId, NombreUsuario)
        VALUES
            (@RootOriginal, @SourceAssetCode, @srcArea, @NewRootCode, @TargetAreaId, @CountPlanes, @UserId, @UNameAudit);

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UNameAudit, 'ASSET_TRANSFER', 'ASSETS', @SourceAssetCode,
                CONCAT(N'Subárbol de ', @SourceAssetCode, N' transferido desde ', @srcArea, N' a ', @TargetAreaId, N' con nuevo código raíz ', @NewRootCode,
                       CASE WHEN @CountPlanes > 0 THEN CONCAT(N' (', @CountPlanes, N' plan(es) preventivo(s) trasladado(s))') ELSE N'' END, N'.'));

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

PRINT N'>> [4/5] Actualizando dbo.uspSolicitudBajaCrear y dbo.uspSolicitudBajaAprobar (soporte explícito a transferidos)...';
GO

CREATE OR ALTER PROCEDURE dbo.uspSolicitudBajaCrear
    @AssetCode    NVARCHAR(60) = NULL,
    @CodigoActivo NVARCHAR(60) = NULL,
    @Reason NVARCHAR(1000),
    @RequesterUserId INT = NULL,
    @RequesterUserName NVARCHAR(100) = N'',
    @UserId INT = NULL,
    @UserName NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @ResolvedAssetCode NVARCHAR(60) = NULLIF(LTRIM(RTRIM(COALESCE(@AssetCode, @CodigoActivo))), N'');
        DECLARE @ResolvedUserId INT = COALESCE(@RequesterUserId, @UserId);
        DECLARE @ResolvedUserName NVARCHAR(100) = COALESCE(
            NULLIF(LTRIM(RTRIM(@RequesterUserName)), N''),
            NULLIF(LTRIM(RTRIM(@UserName)), N''),
            N''
        );

        DECLARE @nm NVARCHAR(200), @ar NVARCHAR(15), @st NVARCHAR(25);
        SELECT @nm = Nombre, @ar = AreaId, @st = Estado
          FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK) WHERE CodigoActivo = @ResolvedAssetCode;

        IF @st IS NULL OR @st = 'deleted'
            RAISERROR(N'El activo no existe o ya está eliminado.', 16, 1);

        IF EXISTS (SELECT 1 FROM dbo.CandadoBaja WHERE CodigoActivo = @ResolvedAssetCode AND EstadoCandado = 'pending')
            RAISERROR(N'Ya existe una solicitud de baja pendiente para este activo.', 16, 1);

        -- Validar OTs abiertas en el subárbol del área
        DECLARE @OTAbiertaId NVARCHAR(20);
        SELECT TOP 1 @OTAbiertaId = ot.OrdenTrabajoId
          FROM dbo.OrdenTrabajo ot WITH (UPDLOCK, HOLDLOCK)
          JOIN dbo.Activo a WITH (NOLOCK) ON ot.CodigoActivo = a.CodigoActivo
         WHERE a.AreaId = @ar
           AND (
               a.CodigoActivo = @ResolvedAssetCode
               OR a.CodigoActivoPadre = @ResolvedAssetCode
               OR CHARINDEX(CONCAT(N',', @ResolvedAssetCode, N','), CONCAT(N',', REPLACE(ISNULL(a.RutaAncestros, N''), N'/', N','), N',')) > 0
           )
           AND ot.Estado IN (N'pending', N'inProgress', N'in_progress', N'paused', N'reviewPending', N'rescheduled');

        IF @OTAbiertaId IS NOT NULL
        BEGIN
            DECLARE @MsgBaja NVARCHAR(250) = CONCAT(N'No se puede solicitar la baja: el activo o sus subcomponentes tienen la orden de trabajo abierta (', @OTAbiertaId, N'). Debe concluirse o cancelarse primero.');
            RAISERROR(@MsgBaja, 16, 1);
        END;

        DECLARE @FinalReason NVARCHAR(1000) = CASE
            WHEN @st = 'transferredDeactivated' AND LEFT(LTRIM(@Reason), 1) <> N'['
                THEN CONCAT(N'[Registro Transferido] ', @Reason)
            ELSE @Reason
        END;

        INSERT INTO dbo.SolicitudBaja
            (CodigoActivo, NombreActivo, AreaId, Estado, Motivo,
             SolicitadoPorUsuarioId, SolicitadoPorNombreUsuario, SolicitadoEn)
        VALUES
            (@ResolvedAssetCode, @nm, @ar, 'pending', @FinalReason,
             @ResolvedUserId, @ResolvedUserName, SYSUTCDATETIME());

        DECLARE @reqId BIGINT = SCOPE_IDENTITY();

        IF EXISTS (SELECT 1 FROM dbo.CandadoBaja WHERE CodigoActivo = @ResolvedAssetCode)
            UPDATE dbo.CandadoBaja SET EstadoCandado = 'pending', ActualizadoEn = SYSUTCDATETIME() WHERE CodigoActivo = @ResolvedAssetCode;
        ELSE
            INSERT INTO dbo.CandadoBaja (CodigoActivo, EstadoCandado) VALUES (@ResolvedAssetCode, 'pending');

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@ResolvedUserId, @ResolvedUserName, 'DELETION_REQUESTED', 'ASSETS', @ResolvedAssetCode,
                CONCAT(
                    CASE WHEN @st = 'transferredDeactivated' THEN N'Solicitud de eliminación de registro transferido ' ELSE N'Solicitud de baja ' END,
                    @reqId, N' creada para ', @ResolvedAssetCode, N' (', @nm, N'). Motivo: ', @FinalReason
                ));

        COMMIT TRANSACTION;
        SELECT @reqId AS RequestId, @reqId AS SolicitudId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspSolicitudBajaAprobar
    @RequestId BIGINT,
    @ApproverUserId INT = NULL,
    @ApproverUserName NVARCHAR(100) = N'',
    @ApproveReason NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @c NVARCHAR(60), @nm NVARCHAR(200), @ar NVARCHAR(15), @st NVARCHAR(10);
        SELECT @c = CodigoActivo, @nm = NombreActivo, @ar = AreaId, @st = Estado
          FROM dbo.SolicitudBaja WITH (UPDLOCK, HOLDLOCK) WHERE SolicitudId = @RequestId;

        IF @c IS NULL OR @st <> 'pending'
            RAISERROR(N'Esta solicitud ya fue resuelta o no está pendiente.', 16, 1);

        DECLARE @AssetCurrentStatus NVARCHAR(25);
        SELECT @AssetCurrentStatus = Estado FROM dbo.Activo WITH (UPDLOCK, HOLDLOCK) WHERE CodigoActivo = @c;

        DECLARE @OTAbiertaId NVARCHAR(20);
        SELECT TOP 1 @OTAbiertaId = ot.OrdenTrabajoId
          FROM dbo.OrdenTrabajo ot WITH (UPDLOCK, HOLDLOCK)
          JOIN dbo.Activo a WITH (NOLOCK) ON ot.CodigoActivo = a.CodigoActivo
         WHERE a.AreaId = @ar
           AND (
               a.CodigoActivo = @c
               OR a.CodigoActivoPadre = @c
               OR CHARINDEX(CONCAT(N',', @c, N','), CONCAT(N',', REPLACE(ISNULL(a.RutaAncestros, N''), N'/', N','), N',')) > 0
           )
           AND ot.Estado IN (N'pending', N'inProgress', N'in_progress', N'paused', N'reviewPending', N'rescheduled');

        IF @OTAbiertaId IS NOT NULL
        BEGIN
            DECLARE @MsgBaja NVARCHAR(250) = CONCAT(N'No se puede dar de baja: el activo o sus subcomponentes tienen la orden de trabajo abierta (', @OTAbiertaId, N'). Debe concluirse o cancelarse primero.');
            RAISERROR(@MsgBaja, 16, 1);
        END;

        -- Eliminar lógicamente todo el subárbol en esa área (soporta separador / y ,)
        UPDATE a
           SET Estado = 'deleted',
               Serie = NULL,
               EliminadoEn = SYSUTCDATETIME(),
               EliminadoPorUsuarioId = @ApproverUserId,
               EliminadoPorNombreUsuario = @ApproverUserName,
               ActualizadoEn = SYSUTCDATETIME()
          FROM dbo.Activo a
         WHERE a.AreaId = @ar AND a.Estado <> 'deleted'
           AND (
               a.CodigoActivo = @c
               OR a.CodigoActivoPadre = @c
               OR CHARINDEX(CONCAT(N',', @c, N','), CONCAT(N',', REPLACE(ISNULL(a.RutaAncestros, N''), N'/', N','), N',')) > 0
           );

        -- Solo pausar planes preventivos si el activo no era un histórico ya transferido
        IF ISNULL(@AssetCurrentStatus, N'') <> 'transferredDeactivated'
        BEGIN
            UPDATE dbo.PlanPreventivo
               SET Estado = 'paused',
                   Notas = ISNULL(Notas, '') + CONCAT(CHAR(13), CHAR(10), N'[Sistema]: Plan preventivo pausado automáticamente por baja del activo.')
             WHERE CodigoActivo = @c AND Estado = 'active';
        END;

        UPDATE dbo.SolicitudBaja
           SET Estado = 'approved',
               DecididoPorUsuarioId = @ApproverUserId,
               DecididoPorNombreUsuario = @ApproverUserName,
               DecididoEn = SYSUTCDATETIME(),
               MotivoDecision = COALESCE(@ApproveReason, N'')
         WHERE SolicitudId = @RequestId;

        UPDATE dbo.CandadoBaja SET EstadoCandado = 'approved', ActualizadoEn = SYSUTCDATETIME() WHERE CodigoActivo = @c;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@ApproverUserId, @ApproverUserName, 'ASSET_DELETED', 'ASSETS', @c,
                CONCAT(
                    CASE WHEN @AssetCurrentStatus = 'transferredDeactivated'
                         THEN N'Aprobada por gerencia la eliminación de registro histórico transferido (solicitud '
                         ELSE N'Aprobada la solicitud de baja '
                    END,
                    @RequestId, N') para ', @c, N' (', @nm, N').'
                ));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'>> [5/5] Permisos EXECUTE para [macsa_app]...';
IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspActivoObtenerRaicesPorArea TO [macsa_app];
    GRANT EXECUTE ON dbo.uspActivoObtenerHijos TO [macsa_app];
    GRANT EXECUTE ON dbo.uspActivoBuscar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspActivoTraspasar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspSolicitudBajaCrear TO [macsa_app];
    GRANT EXECUTE ON dbo.uspSolicitudBajaAprobar TO [macsa_app];
END;
GO

PRINT N'>> PARCHE 2026-12-18 APLICADO CON ÉXITO.';
GO
