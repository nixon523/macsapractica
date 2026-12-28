-- ============================================================================
-- ACTUALIZACION CONSOLIDADA DE PRODUCCION 2026-12-28 (Release v1.0.6+7)
-- Incluye: Traspasos/Bajas (12-18), Devolucion Averias (12-21) y Preventivos (12-22)
-- Idempotente: puede ejecutarse multiples veces de forma segura.
-- ============================================================================

USE [MacsaCMMS];
GO

-- ============================================================================
-- PARCHE 2026-12-18: Replanteamiento de Traspasos, Bajas de Transferidos y
--                    Vistas Limpias por Área (CMMS Grupo Macsa)
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================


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

-- ============================================================================
-- PARCHE 2026-12-21: Devolución de Reportes de Avería para Edición y Reenvío
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================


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

-- ============================================================================
-- PARCHE 2026-12-22: Integridad de Ciclo Preventivo, Control por Actividad,
--                    Ventana Anticipada (7 días) y Avance Automático al
--                    Completar Doble Firma en OT.
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================


SET NOCOUNT ON;
GO

PRINT N'>> [1/4] Creando tabla dbo.OrdenTrabajoActividadPreventiva (si no existe)...';

IF OBJECT_ID(N'dbo.OrdenTrabajoActividadPreventiva', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.OrdenTrabajoActividadPreventiva (
        OrdenTrabajoId        NVARCHAR(20) NOT NULL,
        ActividadId           BIGINT       NOT NULL,
        PlanId                NVARCHAR(20) NOT NULL,
        FechaProgramadaCiclo  DATETIME2(3) NULL,
        Completada            BIT          NOT NULL CONSTRAINT DF_OTAP_Completada DEFAULT (0),
        CreadoEn              DATETIME2(3) NOT NULL CONSTRAINT DF_OTAP_CreadoEn DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_OrdenTrabajoActividadPreventiva PRIMARY KEY (OrdenTrabajoId, ActividadId),
        CONSTRAINT FK_OTAP_OT   FOREIGN KEY (OrdenTrabajoId) REFERENCES dbo.OrdenTrabajo(OrdenTrabajoId) ON DELETE CASCADE,
        CONSTRAINT FK_OTAP_Act  FOREIGN KEY (ActividadId)    REFERENCES dbo.PlanPreventivoActividad(ActividadId) ON DELETE CASCADE,
        CONSTRAINT FK_OTAP_Plan FOREIGN KEY (PlanId)         REFERENCES dbo.PlanPreventivo(PlanId)
    );

    CREATE NONCLUSTERED INDEX IX_OTAP_ActividadId ON dbo.OrdenTrabajoActividadPreventiva(ActividadId);
    CREATE NONCLUSTERED INDEX IX_OTAP_PlanId ON dbo.OrdenTrabajoActividadPreventiva(PlanId);
    PRINT N'  [OK] Tabla dbo.OrdenTrabajoActividadPreventiva creada.';
END
ELSE
BEGIN
    PRINT N'  [OK] Tabla dbo.OrdenTrabajoActividadPreventiva ya existe.';
END;
GO

PRINT N'>> [2/4] Creando función auxiliar dbo.fnCalcularSiguienteFechaPreventiva...';
GO

CREATE OR ALTER FUNCTION dbo.fnCalcularSiguienteFechaPreventiva (
    @FechaBase   DATETIME2(3),
    @Intervalo   INT,
    @Unidad      NVARCHAR(20),
    @Frecuencia  NVARCHAR(20),
    @FechaCorte  DATE
)
RETURNS DATETIME2(3)
AS
BEGIN
    DECLARE @Int INT = CASE WHEN ISNULL(@Intervalo, 0) > 0 THEN @Intervalo ELSE 1 END;
    DECLARE @Uni NVARCHAR(20) = LOWER(LTRIM(RTRIM(ISNULL(@Unidad, N''))));
    DECLARE @Freq NVARCHAR(20) = LOWER(LTRIM(RTRIM(ISNULL(@Frecuencia, N''))));

    -- Fallback a Frecuencia si UnidadFrecuencia viene vacía
    IF @Uni = N''
    BEGIN
        IF @Freq IN (N'daily', N'diaria') BEGIN SET @Uni = N'dias'; SET @Int = 1; END
        ELSE IF @Freq IN (N'weekly', N'semanal') BEGIN SET @Uni = N'semanas'; SET @Int = 1; END
        ELSE IF @Freq IN (N'biweekly', N'quincenal') BEGIN SET @Uni = N'dias'; SET @Int = 15; END
        ELSE IF @Freq IN (N'bimonthly', N'bimestral') BEGIN SET @Uni = N'meses'; SET @Int = 2; END
        ELSE IF @Freq IN (N'quarterly', N'trimestral') BEGIN SET @Uni = N'meses'; SET @Int = 3; END
        ELSE IF @Freq IN (N'semiannual', N'semestral') BEGIN SET @Uni = N'meses'; SET @Int = 6; END
        ELSE IF @Freq IN (N'annual', N'anual') BEGIN SET @Uni = N'anios'; SET @Int = 1; END
        ELSE IF @Freq IN (N'biannual', N'bianual') BEGIN SET @Uni = N'anios'; SET @Int = 2; END
        ELSE BEGIN SET @Uni = N'meses'; SET @Int = 1; END;
    END;

    DECLARE @Next DATETIME2(3) = @FechaBase;
    DECLARE @Guard INT = 0;

    -- Avanza manteniendo el calendario original del plan hasta quedar posterior a la fecha de corte
    WHILE @Guard < 200 AND (@Next = @FechaBase OR CAST(@Next AS DATE) <= @FechaCorte)
    BEGIN
        SET @Next = CASE
            WHEN @Uni IN (N'dia', N'dias', N'días', N'day', N'days')       THEN DATEADD(DAY, @Int, @Next)
            WHEN @Uni IN (N'semana', N'semanas', N'week', N'weeks')        THEN DATEADD(WEEK, @Int, @Next)
            WHEN @Uni IN (N'anio', N'anios', N'año', N'años', N'anos', N'year', N'years') THEN DATEADD(YEAR, @Int, @Next)
            ELSE DATEADD(MONTH, @Int, @Next)
        END;
        SET @Guard += 1;
    END;

    RETURN @Next;
END;
GO

PRINT N'>> [3/4] Actualizando dbo.uspGenerarOrdenTrabajoPreventivaMes...';
GO

CREATE OR ALTER PROCEDURE dbo.uspGenerarOrdenTrabajoPreventivaMes
    @PlanId             NVARCHAR(20),
    @Anio               INT,
    @Mes                INT,
    @CreadoPorUsuarioId INT = NULL,
    @CreadoPorNombre    NVARCHAR(100) = N'',
    @NuevaOrdenId       NVARCHAR(20) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CodigoPadre NVARCHAR(60), @NombrePadre NVARCHAR(200), @AreaId NVARCHAR(15), @NombreArea NVARCHAR(200),
                @PlanDesc NVARCHAR(MAX), @PlanStatus NVARCHAR(15), @PlanProxima DATETIME2(3);

        SELECT @CodigoPadre = CodigoActivo,
               @NombrePadre = NombreActivo,
               @AreaId      = AreaId,
               @NombreArea  = NombreArea,
               @PlanDesc    = Descripcion,
               @PlanStatus  = Estado,
               @PlanProxima = ProximaFecha
          FROM dbo.PlanPreventivo WITH (UPDLOCK, HOLDLOCK)
         WHERE PlanId = @PlanId;

        IF @CodigoPadre IS NULL
            RAISERROR(N'El plan preventivo no existe.', 16, 1);

        IF @PlanStatus <> 'active'
            RAISERROR(N'El plan preventivo no está activo.', 16, 1);

        DECLARE @Hoy DATE = CAST(SYSUTCDATETIME() AS DATE);
        DECLARE @LimiteAnticipado DATE = DATEADD(DAY, 7, @Hoy);
        DECLARE @TieneActividades BIT = 0;

        IF EXISTS (SELECT 1 FROM dbo.PlanPreventivoActividad WHERE PlanId = @PlanId AND Estado = 'active')
            SET @TieneActividades = 1;

        DECLARE @ActividadesElegibles TABLE (
            ActividadId           BIGINT PRIMARY KEY,
            CodigoHijo            NVARCHAR(60),
            NombreHijo            NVARCHAR(200),
            Tarea                 NVARCHAR(300),
            Horas                 DECIMAL(5,2),
            FechaProgramadaCiclo  DATETIME2(3)
        );

        IF @TieneActividades = 1
        BEGIN
            -- Solo actividades vencidas, de hoy o dentro de los próximos 7 días (o del mes elegido si ya está en ventana),
            -- y que NO tengan ya una OT abierta en curso.
            INSERT INTO @ActividadesElegibles (ActividadId, CodigoHijo, NombreHijo, Tarea, Horas, FechaProgramadaCiclo)
            SELECT act.ActividadId,
                   act.CodigoActivoHijo,
                   act.NombreActivoHijo,
                   act.DescripcionActividad,
                   act.HorasEstimadas,
                   act.ProximaFecha
              FROM dbo.PlanPreventivoActividad act WITH (UPDLOCK, HOLDLOCK)
             WHERE act.PlanId = @PlanId
               AND act.Estado = 'active'
               AND (
                   CAST(act.ProximaFecha AS DATE) <= @LimiteAnticipado
                   OR (YEAR(act.ProximaFecha) = @Anio AND MONTH(act.ProximaFecha) = @Mes AND CAST(act.ProximaFecha AS DATE) <= @LimiteAnticipado)
               )
               AND NOT EXISTS (
                   SELECT 1
                     FROM dbo.OrdenTrabajoActividadPreventiva otap
                     JOIN dbo.OrdenTrabajo ot ON ot.OrdenTrabajoId = otap.OrdenTrabajoId
                    WHERE otap.ActividadId = act.ActividadId
                      AND ot.Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled')
               );

            IF NOT EXISTS (SELECT 1 FROM @ActividadesElegibles)
            BEGIN
                IF EXISTS (
                    SELECT 1
                      FROM dbo.OrdenTrabajoActividadPreventiva otap
                      JOIN dbo.OrdenTrabajo ot ON ot.OrdenTrabajoId = otap.OrdenTrabajoId
                     WHERE otap.PlanId = @PlanId
                       AND ot.Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled')
                )
                    RAISERROR(N'Las actividades próximas o vencidas de este plan ya cuentan con una orden de trabajo abierta en curso.', 16, 1);
                ELSE
                    RAISERROR(N'Aún no hay actividades dentro de la ventana de 7 días previos o vencidas para generar orden de trabajo.', 16, 1);
            END;
        END
        ELSE
        BEGIN
            -- Plan general (sin actividades hijas): máximo 1 OT abierta a la vez para este plan
            DECLARE @OTExistente NVARCHAR(20);
            SELECT TOP 1 @OTExistente = OrdenTrabajoId
              FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
             WHERE PlanPreventivoId = @PlanId
               AND Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled');

            IF @OTExistente IS NOT NULL
            BEGIN
                DECLARE @MsgDup NVARCHAR(250) = CONCAT(N'Este plan preventivo general ya tiene una orden de trabajo abierta (', @OTExistente, N'). Debe completarse o cancelarse antes de generar otra.');
                RAISERROR(@MsgDup, 16, 1);
            END;

            IF CAST(@PlanProxima AS DATE) > @LimiteAnticipado
                RAISERROR(N'Solo se puede generar la OT preventiva cuando falten 7 días o menos para su fecha programada.', 16, 1);
        END;

        DECLARE @cnt TABLE (v INT NOT NULL);
        UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
           SET SiguienteNumero += 1
         OUTPUT inserted.SiguienteNumero INTO @cnt(v)
          WHERE Nombre = 'work_orders';

        DECLARE @seq INT; SELECT @seq = v FROM @cnt;
        SET @NuevaOrdenId = CONCAT('OT-', YEAR(SYSUTCDATETIME()), '-', FORMAT(@seq, '0000'));

        DECLARE @DescripcionOT NVARCHAR(MAX) =
            CONCAT(N'Mantenimiento preventivo según plan ', @PlanId, N' (', @Mes, N'/', @Anio, N') - ', @NombrePadre, N'.',
                   CASE WHEN NULLIF(LTRIM(RTRIM(COALESCE(@PlanDesc, N''))), N'') IS NOT NULL
                        THEN CONCAT(CHAR(13), CHAR(10), @PlanDesc)
                        ELSE N'' END);

        IF EXISTS (SELECT 1 FROM @ActividadesElegibles)
        BEGIN
            SET @DescripcionOT += CONCAT(CHAR(13), CHAR(10), N'Actividades en Componentes:');
            SELECT @DescripcionOT += CONCAT(CHAR(13), CHAR(10), N' • [', CodigoHijo, N' - ', NombreHijo, N']: ', Tarea)
              FROM @ActividadesElegibles;
        END;

        INSERT INTO dbo.OrdenTrabajo (
            OrdenTrabajoId, CodigoActivo, NombreActivo, AreaId, NombreArea,
            Descripcion, Estado, Prioridad, PlanPreventivoId, FechaProgramada,
            CreadoPorUsuarioId, CreadoPorNombreUsuario, CreadoEn
        )
        VALUES (
            @NuevaOrdenId, @CodigoPadre, @NombrePadre, @AreaId, @NombreArea,
            @DescripcionOT,
            'pending', 'medium', @PlanId, @PlanProxima,
            @CreadoPorUsuarioId, @CreadoPorNombre, SYSUTCDATETIME()
        );

        INSERT INTO dbo.TipoTrabajoOrdenTrabajo (OrdenTrabajoId, TipoTrabajo)
        VALUES (@NuevaOrdenId, 'preventive');

        IF EXISTS (SELECT 1 FROM @ActividadesElegibles)
        BEGIN
            INSERT INTO dbo.OrdenTrabajoActividadPreventiva (OrdenTrabajoId, ActividadId, PlanId, FechaProgramadaCiclo)
            SELECT @NuevaOrdenId, ActividadId, @PlanId, FechaProgramadaCiclo
              FROM @ActividadesElegibles;
        END;

        ;WITH TodosMateriales AS (
            SELECT Nombre AS Descripcion, Cantidad, Unidad
              FROM dbo.MaterialPreventivo
             WHERE PlanId = @PlanId
            UNION ALL
            SELECT CONCAT(m.NombreMaterial, N' (para ', act.NombreHijo, N')') AS Descripcion, m.Cantidad, m.Unidad
              FROM dbo.PlanPreventivoMaterial m
              JOIN @ActividadesElegibles act ON act.ActividadId = m.ActividadId
        )
        INSERT INTO dbo.MaterialOrdenTrabajo (OrdenTrabajoId, NumeroLinea, Descripcion, Cantidad, Unidad)
        SELECT @NuevaOrdenId, ROW_NUMBER() OVER (ORDER BY (SELECT 1)), Descripcion, Cantidad, Unidad
          FROM TodosMateriales;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@CreadoPorUsuarioId, @CreadoPorNombre, 'WORK_ORDER_CREATED', 'WORK_ORDERS', @NuevaOrdenId,
                CONCAT(N'OT preventiva ', @NuevaOrdenId, N' generada desde plan ', @PlanId, N'.'));

        COMMIT TRANSACTION;
        SELECT @NuevaOrdenId AS NewWorkOrderId, @NuevaOrdenId AS NuevaOrdenId, CAST(0 AS BIT) AS YaExistia;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'>> [4/4] Actualizando dbo.uspOrdenTrabajoActualizarEstado (avanzar ciclo preventivo al completar doble firma)...';
GO

-- Leer y actualizar solo el comportamiento al completar OT preventiva:
-- Si la OT tiene PlanPreventivoId, avanza las actividades incluidas (o el plan general) siguiendo el calendario del plan.
CREATE OR ALTER PROCEDURE dbo.uspPlanPreventivoCompletarDesdeOT
    @WorkOrderId NVARCHAR(20),
    @UserId      INT = NULL,
    @UserName    NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @PlanId NVARCHAR(20);
    SELECT @PlanId = PlanPreventivoId FROM dbo.OrdenTrabajo WHERE OrdenTrabajoId = @WorkOrderId;
    IF @PlanId IS NULL RETURN;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();
    DECLARE @Hoy DATE = CAST(@Ahora AS DATE);

    -- 1. Si hay actividades específicas vinculadas a esta OT, avanzar cada una manteniendo su calendario
    IF EXISTS (SELECT 1 FROM dbo.OrdenTrabajoActividadPreventiva WHERE OrdenTrabajoId = @WorkOrderId)
    BEGIN
        UPDATE dbo.OrdenTrabajoActividadPreventiva
           SET Completada = 1
         WHERE OrdenTrabajoId = @WorkOrderId;

        UPDATE act
           SET act.FechaUltimaEjecucion = @Ahora,
               act.ProximaFecha = dbo.fnCalcularSiguienteFechaPreventiva(
                   act.ProximaFecha,
                   act.IntervaloFrecuencia,
                   act.UnidadFrecuencia,
                   NULL,
                   @Hoy
               )
          FROM dbo.PlanPreventivoActividad act
          INNER JOIN dbo.OrdenTrabajoActividadPreventiva otap
             ON otap.ActividadId = act.ActividadId
         WHERE otap.OrdenTrabajoId = @WorkOrderId;

        -- Recalcular ProximaFecha del plan padre como la mínima actividad activa
        DECLARE @MinActDate DATETIME2(3);
        SELECT @MinActDate = MIN(ProximaFecha)
          FROM dbo.PlanPreventivoActividad
         WHERE PlanId = @PlanId AND Estado = 'active';

        UPDATE dbo.PlanPreventivo
           SET UltimaCompletada = @Ahora,
               UltimaOrdenTrabajoId = @WorkOrderId,
               ProximaFecha = COALESCE(@MinActDate, ProximaFecha)
         WHERE PlanId = @PlanId;
    END
    ELSE
    BEGIN
        -- 2. Plan general (o sin actividades registradas en tabla puente): avanzar el plan padre manteniendo su calendario
        UPDATE dbo.PlanPreventivo
           SET UltimaCompletada = @Ahora,
               UltimaOrdenTrabajoId = @WorkOrderId,
               ProximaFecha = dbo.fnCalcularSiguienteFechaPreventiva(
                   ProximaFecha,
                   IntervaloFrecuencia,
                   UnidadFrecuencia,
                   Frecuencia,
                   @Hoy
               )
         WHERE PlanId = @PlanId;
    END;

    INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
    VALUES (@UserId, @UserName, 'PREVENTIVE_PLAN_EXECUTED', 'PREVENTIVE', @PlanId,
            CONCAT(N'Ciclo preventivo actualizado automáticamente al completar OT ', @WorkOrderId, N'.'));
END;
GO

IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspGenerarOrdenTrabajoPreventivaMes TO [macsa_app];
    GRANT EXECUTE ON dbo.uspPlanPreventivoCompletarDesdeOT TO [macsa_app];
END;
GO

PRINT N'>> Parte 1 lista. Ahora actualizando uspOrdenTrabajoActualizarEstado...';
GO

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

                EXEC dbo.uspPlanPreventivoCompletarDesdeOT @WorkOrderId = @WorkOrderId, @UserId = @UserId, @UserName = @UserName;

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
IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL GRANT EXECUTE ON dbo.uspOrdenTrabajoActualizarEstado TO [macsa_app];
GO
PRINT N'>> PARCHE 2026-12-22 APLICADO CON ÉXITO.';
GO
